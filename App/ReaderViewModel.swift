import Foundation
import Observation
import UIKit
import AVFoundation
import MediaPlayer

/// The smallest trustworthy join between the canonical reader cursor and the
/// retained PDF. Geometry remains page-normalized so the same value can drive a
/// compact Source Lens crop or the full native PDFKit page viewer.
struct ReaderPDFSourceContext: Identifiable, Equatable {
    var documentID: String
    var sectionID: String
    var blockID: String
    var sourceURL: URL
    var pageIndex: Int
    var region: PDFNormalizedRect
    var highlights: [PDFNormalizedRect]
    var granularity: SourceAlignmentGranularity
    var confidence: Double
    var sourceRegion: SourceRegion

    var id: String { "\(blockID):\(pageIndex):\(region.x):\(region.y)" }

    var matchLabel: String {
        switch granularity {
        case .word: return "Exact word match"
        case .sentence: return "Matched sentence"
        case .block: return "Matched passage"
        case .page: return "Matched page"
        case .unmapped: return "Approximate source"
        }
    }
}

/// The durable outcome of asking Source Lens to flag its matched passage.
/// Callers distinguish a newly committed insert from a pre-existing flag and
/// from a storage failure, so the UI never celebrates work that was not saved.
enum PDFSourceFlagResult: Equatable {
    case inserted
    case alreadyFlagged
    case failed
}

/// Owns the reading session: clipboard loading, tokenization, the playback loop,
/// and the reader state machine. The view layer only reads this and forwards
/// gesture intent (`startHolding` / `stopHolding`).
@MainActor
@Observable
final class ReaderViewModel {
    enum ReadAloudStatus: Equatable {
        case idle
        case preparing
        case speaking
        case paused
        case failed(String)
    }

    /// Whether the full-text narration surface is following the media clock or
    /// temporarily honoring a reader-selected viewport/seek preview. Keeping this
    /// separate from `ReadAloudStatus` means browsing never lies about transport.
    enum ReadAloudFollowState: Equatable {
        case following
        case browsing
        case previewing(Int)
        case seeking(Int)
    }

    private(set) var tokens: [ReadingToken] = []
    /// UTF-16 word-start offsets into the canonical text, by token index — the
    /// durable half of the resume position (survives re-segmentation).
    private var anchors: [Int] = []
    /// Display grouping for phrase reading; empty when the option is off. The
    /// word stream stays the canonical model — these only shape what's shown.
    private var phrases: [PhraseToken] = []
    private var phraseOfWord: [Int] = []
    /// Display-only LaTeX groups over the durable word stream. A formula may span
    /// several whitespace tokens, but it never changes their indices.
    private(set) var latexSpans: [LatexSpan] = []
    private var latexSpanOfWord: [Int] = []
    private(set) var currentIndex = 0
    private(set) var state: ReaderState = .idle {
        // The one choke point every visual-reader transition flows through — pause,
        // completion, and teardown all mutate `state`, so the screen-wake side
        // effect can't be forgotten on any path. Read-aloud is intentionally not
        // part of this: it behaves like audio and may continue on the Lock Screen.
        // didSet never fires for the initial value, hence the explicit
        // `applyScreenWake()` at the end of `init`.
        didSet {
            applyScreenWake()
            if state == .ready || state == .paused {
                refreshPDFSourceContext()
            } else if state == .idle || state == .completed {
                pdfSourceContext = nil
            }
        }
    }

    /// Mirrors `ScreenWake.shouldStayAwake` into UIKit: the screen stays lit
    /// while words advance (a cruise has no touches to keep it awake) and the
    /// idle timer is restored the moment the reader parks.
    private func applyScreenWake() {
        UIApplication.shared.isIdleTimerDisabled = ScreenWake.shouldStayAwake(state)
    }

    /// Bumped whenever the reader settles somewhere the paused Threadline should
    /// recenter on: entering pause, and each scrub step while paused. The viewport
    /// keys its auto-center off this, so a manual scroll (which never bumps it) is
    /// never yanked back, but the next pause/scrub recenters cleanly on the active
    /// word. A monotonic counter, not the index, so re-renders don't recenter.
    private(set) var contextRecenterTick = 0
    private func bumpRecenter() { contextRecenterTick += 1 }

    /// The reader asked to re-center the paused context on the active word (tapped
    /// the "back to word" locator). Only meaningful while paused — the context is
    /// hidden otherwise. Drives `contextRecenterTick`, the one recenter signal.
    func recenterContext() {
        guard state == .paused else { return }
        bumpRecenter()
        haptics.tick(.recenter)
    }

    /// Current reading speed. Adjusted live by sliding the thumb vertically
    /// during a hold (see `setBandIndex`).
    private(set) var band: SpeedBand = .cruise

    /// How playback is currently driven. Flips to `.cruise` on hands-free
    /// autoplay and back to `.precisionHeld` when the thumb takes over again.
    private(set) var mode: ReadingMode = .precisionHeld

    /// All bands ordered slow → fast, for the vertical slide control.
    let bands: [SpeedBand] = SpeedBand.allCases.sorted { $0.rawValue < $1.rawValue }

    /// Which hand drives the thumb rail. Mirrors the control surface, the word's
    /// offset, and the speed rail to the chosen side. Persisted so it's set once.
    var isLeftHanded: Bool = UserDefaults.standard.bool(forKey: "skim.isLeftHanded") {
        didSet { UserDefaults.standard.set(isLeftHanded, forKey: "skim.isLeftHanded") }
    }

    /// The user's configured default *cruising* speed, in words-per-minute — the
    /// raw stored preference set in Settings. Every explicit "read this now" path
    /// accelerates toward this (resolved through `defaultCruisingBand`), and a fresh
    /// manual read opens here; the live vertical slide still moves speed freely
    /// within a read. Persisted. Defaults to the calm `cruise` band (currently 400),
    /// but 400 is just today's default — change this and every auto-start follows.
    var defaultWpm: Int = UserDefaults.standard.object(forKey: "skim.defaultWpm") as? Int
        ?? SpeedBand.cruise.wpm {
        didSet {
            UserDefaults.standard.set(defaultWpm, forKey: "skim.defaultWpm")
            // The "time at default" estimates are speed-relative, so a changed
            // default speed invalidates every cached one.
            readTimeCache.removeAll()
        }
    }

    /// Whether a freshly loaded manual read begins streaming hands-free immediately
    /// (cruise) instead of waiting at `.ready` for a thumb. Imports always cruise;
    /// this controls the clipboard/paste path. Persisted. Off by default — the calm
    /// default is to wait for the thumb.
    var startInCruise: Bool = UserDefaults.standard.bool(forKey: "skim.startInCruise") {
        didSet { UserDefaults.standard.set(startInCruise, forKey: "skim.startInCruise") }
    }

    /// Phrase reading: little function words ride with the word they lean on —
    /// *of the world*, *and then* — so meaning arrives together instead of one
    /// beat at a time. Display-only: the word stream stays canonical (counts,
    /// progress, persistence, exports unchanged) and each phrase holds the screen
    /// for exactly the time its words would have taken in sequence. Numbers,
    /// code, and anything dense fall back to single words on their own. Persisted;
    /// off by default. Toggling mid-read re-groups instantly.
    var phraseReading: Bool = UserDefaults.standard.bool(forKey: "skim.phraseReading") {
        didSet {
            guard phraseReading != oldValue else { return }
            UserDefaults.standard.set(phraseReading, forKey: "skim.phraseReading")
            rebuildPhrases()
            alignToPhraseStart()
        }
    }

    /// The three reader typography calibrations. Defaults are opinionated toward
    /// an immersive focal word and generously led 20-point context prose, while
    /// keeping a compact and an accessibility-forward choice one tap away.
    var focusSize: FocusSizePreference = UserDefaults.standard.string(forKey: "skim.focusSize")
        .flatMap(FocusSizePreference.init(rawValue:)) ?? .balanced {
        didSet { UserDefaults.standard.set(focusSize.rawValue, forKey: "skim.focusSize") }
    }

    var proseSize: ProseSizePreference = UserDefaults.standard.string(forKey: "skim.proseSize")
        .flatMap(ProseSizePreference.init(rawValue:)) ?? .comfortable {
        didSet { UserDefaults.standard.set(proseSize.rawValue, forKey: "skim.proseSize") }
    }

    var proseSpacing: ProseSpacingPreference = UserDefaults.standard.string(forKey: "skim.proseSpacing")
        .flatMap(ProseSpacingPreference.init(rawValue:)) ?? .open {
        didSet { UserDefaults.standard.set(proseSpacing.rawValue, forKey: "skim.proseSpacing") }
    }

    /// The selected color theme. Persisted, and mirrored into `SkimTheme.current`
    /// (which every `Color.reading*` accessor resolves through); `ContentView`
    /// keys the whole surface on this so a change swaps every screen at once.
    var theme: SkimTheme = SkimTheme.current {
        didSet {
            guard theme != oldValue else { return }
            SkimTheme.current = theme
            UserDefaults.standard.set(theme.rawValue, forKey: SkimTheme.defaultsKey)
            haptics.tick(.themeChange)
        }
    }

    /// Whether the Settings sheet is up. Held here — not per-screen — because the
    /// sheet is presented once at the app level in `ContentView`, *outside* the
    /// theme identity boundary, so picking a theme never tears the sheet down.
    var showingSettings = false

    /// Open Settings from any screen. Pauses a running cruise first (same overlay
    /// contract as Ideas); `ContentView`'s onDismiss calls `overlayDismissed()`,
    /// which resumes only if cruise was On.
    func presentSettings() {
        overlayPresented()
        showingSettings = true
    }

    /// The configured default cruising speed resolved to a real, in-range detent —
    /// the single source of truth every auto-start ramp accelerates toward, and the
    /// band a parked fresh manual read displays before playback. Clamps a stored
    /// preference that's somehow
    /// out of range back onto the speed grid (see `SpeedBand.nearest`), so no call
    /// site has to. Not a hardcoded constant: changing the Settings speed moves the
    /// ramp target everywhere at once.
    private var defaultCruisingBand: SpeedBand { SpeedBand.nearest(to: defaultWpm) }

    /// The default cruising speed as whole WPM — what the ramp call sites pass as
    /// their target.
    private var defaultCruisingWpm: Int { defaultCruisingBand.wpm }

    /// True while a finger is dragging the progress scrubber. Playback is held the
    /// whole time; the view reads this to show the position readout/handle.
    private(set) var isScrubbing = false

    /// Whether playback was actually running (cruise or held) when the current
    /// scrub began — so releasing the scrubber resumes only if it was already On.
    private var scrubWasPlaying = false

    /// The quarter (0…4) the scrub last passed, so the 25/50/75% haptics fire once
    /// each per sweep instead of buzzing continuously.
    private var scrubQuarter = -1
    /// Narration keeps playing while its progress thumb previews. Track whether
    /// the finger actually chose another token so a stationary tap never detaches
    /// merely because the audio cursor advanced underneath it.
    private var readAloudScrubStartIndex: Int?
    private var readAloudScrubMoved = false

    private var playbackTask: Task<Void, Never>?

    /// Read-aloud is deliberately a second transport over the same canonical
    /// token cursor, not another ReaderState. Keeping the reader `.paused` leaves
    /// the Threadline mounted while narration moves `currentIndex` from measured
    /// word timestamp to measured word timestamp.
    private let readAloudProvider: (any ReadAloudProviding)?
    /// Touch-down time of the most recent reading-surface press. Gesture
    /// bookkeeping only (the view bounds tap-vs-hold resolution with it), so it
    /// is unobserved: writing it never re-renders the reader. It deliberately does
    /// not live in `ReadingView` @State — adding one more @State there measurably
    /// kept the app from idling during narration (ReadAloudUITests timing).
    @ObservationIgnored var surfacePressBeganAt: Date?
    /// Set once the current surface press starts a hold-read or commits a steer
    /// (slide/scrub). Such a press is never also a tap: SwiftUI's single-tap
    /// gesture still fires when a long, still press lifts, and without this guard
    /// releasing a hold would immediately start Cruise. Reset on touch-down.
    @ObservationIgnored var surfacePressBecameHold = false
    /// Horizontal surface scrub bookkeeping for the current press: the word index
    /// and the finger's x translation at the moment the scrub (re)anchored, so the
    /// offset is relative and the word never jumps when the scrub commits.
    @ObservationIgnored var surfaceScrubAnchor: (index: Int, dx: Double)?
    @ObservationIgnored private var readAloudTask: Task<Void, Never>?
    @ObservationIgnored private var readAloudPrefetchTask: Task<PreparedReadAloudChunk, Error>?
    @ObservationIgnored private var readAloudSeekTask: Task<Void, Never>?
    @ObservationIgnored private var readAloudFailureTask: Task<Void, Never>?
    @ObservationIgnored private var readAloudPlayer: AVAudioPlayer?
    @ObservationIgnored private var readAloudCues: [SpeechCue] = []
    @ObservationIgnored private var readAloudLoadedRange: Range<Int>?
    @ObservationIgnored private var audioSessionObservers: [NSObjectProtocol] = []
    private var resumeReadAloudAfterInterruption = false
    private var readAloudSessionID: UUID?
    private var readAloudSeekID: UUID?
    private(set) var readAloudStatus: ReadAloudStatus = .idle {
        didSet { updateSystemPlaybackPresentation() }
    }
    /// Observed separately from the AVAudioPlayer so the compact transport
    /// enables replay the instant a prepared chunk becomes seekable.
    private(set) var canRewindReadAloud = false
    private static let readAloudRates: [Double] = [0.75, 1, 1.25, 1.5, 1.75, 2]
    private(set) var readAloudRate: Double = 1
    /// Canonical token under the real media clock. During narration this is the
    /// only cursor allowed to update `currentIndex` or durable reading progress.
    private(set) var readAloudAudioCursorIndex: Int?
    /// Viewport/seek intent only. It never mutates `currentIndex` until the user
    /// explicitly chooses “Jump audio here.”
    private(set) var readAloudFollowState: ReadAloudFollowState = .following
    /// A failed cross-chunk jump leaves the preview intact and explains why the
    /// primary action changed to Retry. Normal narration failures use `failed`.
    private(set) var readAloudSeekError: String?
    /// Handler tokens are retained for the lifetime of the app's single reader
    /// model. The command center retains the handlers too; keeping the tokens here
    /// makes ownership explicit and prevents accidental duplicate registration.
    @ObservationIgnored private var remoteCommandTargets: [(MPRemoteCommand, Any)] = []

    /// When the reader last settled into `.paused` — the clock the resume glide
    /// reads. Set on every pause path, consumed (nilled) by `planResumeGlide`.
    private var pausedAt: Date?

    /// Whether the user moved the cursor while paused (flick or scrub). A chosen
    /// spot is respected: the next resume skips the glide's back-step and keeps
    /// only the pacing ease.
    private var pausedRepositioned = false

    /// The re-entry ease in flight, if any: the next `glideTokenCount`-th token
    /// runs at `activeGlide.multiplier(atToken:)` times its normal delay. Felt,
    /// not shown — the band and gauge never move. Cleared when the ease settles
    /// or the engine stops.
    private var activeGlide: ResumeGlide?
    private var glideTokenCount = 0

    /// True for the brief beat between paragraphs while playing: the word canvas
    /// clears, the thread stays, and the new paragraph opens on a fresh breath.
    /// Visual only — no haptic — and only ever true mid-playback.
    private(set) var paragraphBreath = false

    /// How long the between-paragraphs beat holds the canvas clear.
    private static let paragraphBreathSeconds = 0.2

    /// True only while a read is armed for its first hands-free start. This is
    /// explicit session state rather than an `index == 0` inference: an unfinished
    /// resume can be saved at token zero, and a pause on the first token is still a
    /// resume, not another cold start.
    private var gentleStartEligible = false

    /// A running auto-start speed ramp (gentle acceleration up to cruising speed).
    /// Lives independently of the playback loop, which simply reads the live `band`
    /// each word — so the ramp just nudges `band` along its curve and the pacing,
    /// gauge, and warm colors all follow. Cancelled the instant the user takes
    /// manual control (speed change, pause, scrub). `nil` when no ramp is in flight.
    private var rampTask: Task<Void, Never>?

    /// While a ramp is live, the speed it's climbing toward. Persistence uses this
    /// instead of the transient ramping band, so pausing or saving mid-ramp banks
    /// the *intended* cruising speed as the read's resume speed — never the slow
    /// opening WPM. `nil` when not ramping.
    private var rampTargetWpm: Int?

    private let haptics = Haptics()

    /// In-memory memo of formatted "time at default" estimates, keyed by
    /// `ReadItem.id`, so a list of recent reads doesn't re-tokenize each body every
    /// time a card re-renders. Deliberately *not* observed — it's a pure render-time
    /// cache, never UI state — and cleared whenever `defaultWpm` changes, since the
    /// estimate is speed-relative.
    @ObservationIgnored private var readTimeCache: [String: String] = [:]

    /// The local persistence store, shared with the Ideas panel. `nil` only if it
    /// failed to open — every store call is optional so reading never depends on it.
    let store: SkimStore?

    /// Drives optional post-read comprehension checks. `nil` if AI features aren't
    /// wired (e.g. previews). Pre-generation is kicked off here on load.
    let comprehension: ComprehensionService?

    /// Long-form, document-owned narration is separate from the transient
    /// highlighted-word Read Aloud transport, but both remain coordinated here
    /// so only one system audio route is active at a time.
    let documentAudio: DocumentAudioGenerationCoordinator
    let documentAudioPlayer: DocumentAudioPlayer

    /// The `read_items.id` of the record backing the current session, set when a
    /// read is recorded on load. Lets a jotted idea point back at this read, and
    /// drives position autosave. `nil` with nothing loaded.
    private(set) var currentReadId: String?

    /// Whether cruise should resume when a covering overlay (the Ideas panel) is
    /// dismissed — true only if we were actively cruising when it opened.
    private var resumeCruiseAfterOverlay = false

    init(store: SkimStore? = nil, comprehension: ComprehensionService? = nil,
         readAloudProvider: (any ReadAloudProviding)? = nil,
         documentAudio: DocumentAudioGenerationCoordinator? = nil,
         documentAudioPlayer: DocumentAudioPlayer? = nil) {
        self.store = store
        self.comprehension = comprehension
        self.readAloudProvider = readAloudProvider
        self.documentAudio = documentAudio ?? DocumentAudioGenerationCoordinator(
            store: store,
            assets: nil,
            speech: UnavailableSpeechGenerationService())
        self.documentAudioPlayer = documentAudioPlayer ?? DocumentAudioPlayer()
        let savedNarrationRate = UserDefaults.standard.double(forKey: "skim.readAloudRate")
        if savedNarrationRate > 0 {
            readAloudRate = Self.readAloudRates.min {
                abs($0 - savedNarrationRate) < abs($1 - savedNarrationRate)
            } ?? 1
        }
        // Open at the user's preferred default speed so a cold start agrees with the
        // Settings choice rather than the hardcoded cruise constant.
        band = defaultCruisingBand
        // Property initialization skips didSet, so put the idle timer in a known
        // state for a fresh launch explicitly.
        applyScreenWake()
        configureSystemPlayback()
        configureAudioSessionEvents()
    }

    /// The text currently loaded into the reader, so re-grabbing the clipboard
    /// on every foreground only reloads when the copied text actually changed —
    /// a brief switch away and back never resets your place.
    private var loadedText: String?

    /// Pasteboard generation we last inspected. Comparing change counts is
    /// prompt-free; only reading the contents triggers iOS's "Allow Paste". So we
    /// read — and risk the prompt — only when something was copied since we last
    /// looked. Returning to the app without copying never prompts. Persisted so a
    /// cold launch can tell "nothing new was copied since last time" (→ offer
    /// resume) from "fresh text is waiting" (→ clipboard-first auto-load).
    private var lastPasteboardChange: Int {
        get { UserDefaults.standard.object(forKey: "skim.lastPasteboardChange") as? Int ?? -1 }
        set { UserDefaults.standard.set(newValue, forKey: "skim.lastPasteboardChange") }
    }

    /// A resumable past read offered on the entry screen when there's no fresh
    /// clipboard text to open. Drives `ResumeView` (resume candidate + recents).
    /// `nil` whenever a read is loaded or there's nothing to resume.
    private(set) var pendingResume: ReadItem?

    /// The recent reads backing the library list. Observable so swipe-deletes and
    /// resumes update the list live; refreshed whenever `ResumeView` appears.
    private(set) var recents: [ReadItem] = []

    /// Every read the user has pinned, newest-read first. This is loaded
    /// independently of the 20-item Recent shelf so an older pin never vanishes.
    private(set) var pinnedReads: [ReadItem] = []

    /// Ready imported PDFs are top-level library entries. Their generated child
    /// reads intentionally stay out of the legacy recents arrays above.
    private(set) var documentSummaries: [ImportedDocumentSummary] = []
    private(set) var documentReadItems: [String: [ReadItem]] = [:]

    /// A document-only library still needs a route even when there is no legacy
    /// read available to act as `pendingResume`'s hero card.
    private(set) var isLibraryPresented = false

    /// PDF lineage for the currently loaded section and cursor. Nil for ordinary
    /// notes, unavailable/deleted sources, and blocks without honest geometry.
    private(set) var pdfSourceContext: ReaderPDFSourceContext?
    private(set) var currentDocument: ImportedDocument?
    private(set) var currentDocumentSection: DocumentSection?
    private(set) var nextDocumentSection: DocumentSection?

    /// A short, non-blocking result message for destructive library operations.
    /// The shelf renders this as a calm inline note rather than inventing alerts
    /// for successful work.
    private(set) var documentLibraryMessage: String?

    /// True when the New Text (paste) screen was opened *from* Reads — so it can
    /// show a "‹ Reads" back button that actually leads somewhere. Reads is the
    /// home/root: New Text is a create-flow reached from it, and `returnToReads()`
    /// goes back. False on a cold launch with no library (New Text is then the only
    /// screen, with nothing behind it) and cleared the moment a read loads.
    private(set) var canReturnToReads = false

    /// A URL delivered by a `skim://read?url=…` deep link, awaiting the user's
    /// choice on the fallback card. v1 doesn't extract article text, so the URL
    /// is parked here (the reader is left untouched) and `ContentView` shows
    /// `LinkFallbackView` while it's set. `nil` when no link is pending.
    private(set) var pendingLink: String?

    // MARK: Derived state

    var currentToken: ReadingToken? {
        tokens.indices.contains(currentIndex) ? tokens[currentIndex] : nil
    }

    var progress: Double {
        guard !tokens.isEmpty else { return 0 }
        return Double(currentIndex) / Double(tokens.count)
    }

    /// Progress shown by the line/thumb. A narration preview follows the finger,
    /// while the real `progress` and saved cursor keep describing the audio.
    var displayedProgress: Double {
        guard !tokens.isEmpty else { return 0 }
        return Double(readAloudPreviewIndex ?? currentIndex) / Double(tokens.count)
    }

    var hasText: Bool { !tokens.isEmpty }

    var isReadingAloud: Bool {
        readAloudStatus == .preparing || readAloudStatus == .speaking
            || readAloudStatus == .paused
    }

    var isReadAloudPlaying: Bool { readAloudStatus == .speaking }
    var isReadAloudPaused: Bool { readAloudStatus == .paused }
    var readAloudPreviewIndex: Int? {
        switch readAloudFollowState {
        case .previewing(let index), .seeking(let index): index
        case .following, .browsing: nil
        }
    }
    var isReadAloudFollowingAudio: Bool {
        isReadingAloud && readAloudFollowState == .following
    }
    var isReadAloudBrowsing: Bool {
        isReadingAloud && readAloudFollowState == .browsing
    }
    var isReadAloudSeeking: Bool {
        if case .seeking = readAloudFollowState { return true }
        return false
    }
    var showsReadAloudPreviewActions: Bool { readAloudPreviewIndex != nil }
    /// Threadline centers on a preview while detached, but always highlights the
    /// audio cursor. Outside narration both collapse to the canonical cursor.
    var threadlineScrollTargetIndex: Int {
        readAloudPreviewIndex ?? readAloudAudioCursorIndex ?? currentIndex
    }
    var threadlineHighlightedIndex: Int {
        readAloudAudioCursorIndex ?? currentIndex
    }
    var canSlowReadAloud: Bool { readAloudRate > Self.readAloudRates.first! }
    var canSpeedReadAloud: Bool { readAloudRate < Self.readAloudRates.last! }
    var readAloudRateLabel: String {
        if readAloudRate.rounded() == readAloudRate {
            return "\(Int(readAloudRate))×"
        }
        var value = String(format: "%.2f", readAloudRate)
        while value.last == "0" { value.removeLast() }
        return "\(value)×"
    }

    /// The overflow command is present only when the shared BYOK key exists and
    /// the paused/ready reading surface is on screen. While narration is active it
    /// remains present as the Stop command even if another state changes briefly.
    var canReadAloud: Bool {
        readAloudProvider != nil && comprehension?.hasKey == true && hasText
            && (isParked || isReadingAloud)
    }

    // MARK: Reading-mode semantics — Pause and Cruise are modes; Hold is the clutch
    //
    // The engine keeps a fine-grained `ReaderState` machine (idle/ready/precisionHeld/
    // paused/cruisePlaying/completed) because gestures and persistence lean on it. But
    // the *UI* only ever needs to know one of three things — am I parked, am I driving
    // by myself, or am I temporarily reading because a finger is down — so every view
    // reads these derived flags instead of switching on the raw state. That keeps a
    // contradictory combination (context visible while words advance, "Cruise" while
    // merely holding, pause chrome during a hold) impossible to express.

    /// Temporarily reading because the thumb is held — the clutch, not a mode. Maps
    /// to the engine's `precisionHeld`; never a peer of paused/cruise in the UI.
    var isHoldingToRead: Bool { state == .precisionHeld }

    /// Driving hands-free.
    var isCruising: Bool { state == .cruisePlaying }

    /// Parked: stopped and not holding — the calm orientation surface (the pre-start
    /// `ready` and a mid-read `paused` are the same chrome: stopped, inspectable).
    var isParked: Bool { state == .ready || state == .paused }

    /// Words are advancing — by cruise autopilot or under a held thumb.
    var isActivelyReading: Bool { isCruising || isHoldingToRead }

    /// The pause context map shows only while parked with text — never mid-read.
    var shouldShowContext: Bool { hasText && isParked }

    /// Pause chrome (left utility rail, back button) shows only while parked.
    var shouldShowPauseChrome: Bool { hasText && isParked }

    /// Number of words in the loaded text — the one clean metric the end-of-read
    /// review shows.
    var wordCount: Int { tokens.count }

    /// The whole text reassembled from its tokens (paragraphs preserved) for the
    /// end-of-read review's scroll view. Clean reading prose — Markdown is already
    /// stripped at tokenize time.
    var reviewText: String { ReadingContext.fullText(tokens) }

    /// The current read's stored title, for prefilling an export's title card.
    /// `nil` when nothing is loaded or no saved record backs the session.
    var currentTitle: String? {
        guard let store, let id = currentReadId, let item = try? store.readItem(id: id) else { return nil }
        return item.title
    }

    /// Reader context for an idea jotted right now: which read, the position, the
    /// speed, and a short phrase around the active word. Empty when nothing's
    /// loaded. Lets "word jitters here" be tied back to the exact spot later.
    var ideaCapture: IdeaCapture {
        guard hasText else { return IdeaCapture() }
        let w = ReadingContext.window(tokens: tokens, index: currentIndex, before: 4, after: 4)
        let snippet = [w.before, w.current, w.after]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return IdeaCapture(readId: currentReadId,
                           tokenIndex: currentIndex,
                           wpm: wpm,
                           snippet: snippet.isEmpty ? nil : snippet)
    }

    /// Position of the current band within `bands` (0 = slowest).
    var bandIndex: Int { bands.firstIndex(of: band) ?? 0 }

    /// Whole-number words-per-minute for the current band.
    var wpm: Int { Int(band.rawValue) }

    /// Reading "temperature" of the current band, 0 (calm/slow) → 1 (warm/fast).
    /// Drives the speed-responsive vermillion accents on the reading surface — the
    /// background glow, dial, pivot letter, and progress bar all warm as you
    /// throttle up. Updates reactively whenever the band changes.
    var speedWarmth: Double { band.warmth }

    /// Time left in the current read at the live speed — "~4 min", "~0:42" —
    /// answering "can I finish this?" instead of reporting progress math. Shown
    /// only while parked or scrubbing; never a live countdown during playback.
    /// Empty when nothing is loaded so callers can simply hide it.
    var remainingTimeLabel: String {
        guard !tokens.isEmpty else { return "" }
        return "~" + ReadTimeEstimate.compact(
            ReadTimeEstimate.remainingSeconds(
                tokens: tokens, from: readAloudPreviewIndex ?? currentIndex, wpm: wpm))
    }

    // MARK: Read-time estimate ("time at default")

    /// A compact estimated reading time for arbitrary text — the paste draft —
    /// computed with Skim's real pacing (clause/sentence/paragraph/long-word
    /// multipliers) at the configured default cruising speed, never a hardcoded
    /// WPM. Returns `nil` for empty/whitespace text so the caller can hide the
    /// label rather than show "0:00".
    func readTimeEstimate(forText text: String) -> String? {
        // Estimate what will actually be read: the same strip-then-clean pipeline
        // the import runs.
        let tokens = Tokenizer.tokenize(TextCleanup.clean(Markdown.strip(text)).text)
        guard !tokens.isEmpty else { return nil }
        return ReadTimeEstimate.compact(
            ReadTimeEstimate.seconds(tokens: tokens, wpm: defaultCruisingWpm))
    }

    /// The same estimate for a stored read, memoized by id so the resume/recents
    /// surfaces don't re-tokenize a body on every render. `nil` if the body
    /// tokenizes to nothing.
    func readTimeEstimate(for item: ReadItem) -> String? {
        if let cached = readTimeCache[item.id] { return cached }
        guard let estimate = readTimeEstimate(forText: item.body) else { return nil }
        readTimeCache[item.id] = estimate
        return estimate
    }

    // MARK: Speed control

    /// Set the band by index along the slide track, clamped to the available
    /// range. Fires a haptic tick on each *actual* change so a speed shift is
    /// felt, not just seen. The playback loop reads `band` each tick, so a new
    /// speed takes effect on the very next word.
    func setBandIndex(_ index: Int) {
        // Manual speed input always wins: a deliberate slide cancels the auto-start
        // ramp so it can't keep climbing past where the user just parked the speed.
        cancelRamp()
        let clamped = max(0, min(bands.count - 1, index))
        let newBand = bands[clamped]
        guard newBand != band else { return }
        band = newBand
        haptics.tick(.bandChange)
    }

    // MARK: Loading

    /// Grab the clipboard only when there is no read loaded. Once a document is
    /// open, foreground clipboard changes are banked but otherwise ignored; the
    /// explicit New Text flow is the sole authority for replacing the session.
    func loadClipboard() {
        let change = UIPasteboard.general.changeCount
        // Nothing copied since we last looked → don't touch the contents, so iOS
        // never shows the paste prompt just for coming back to the app. With
        // nothing loaded, this is the "no new input" case: offer to resume the most
        // recent read (falling back to the paste screen if there's nothing to resume).
        guard change != lastPasteboardChange else {
            if !hasText { offerResumeOrIdle() }
            return
        }
        lastPasteboardChange = change
        guard !hasText else { return }
        readPasteboard()
    }

    /// Explicit "Check Clipboard" tap — always reads the current contents, even
    /// when the change count hasn't moved, so the manual fallback can recover text
    /// that iOS withheld from the automatic foreground read.
    func pasteFromClipboard() {
        lastPasteboardChange = UIPasteboard.general.changeCount
        readPasteboard()
    }

    /// Route an inbound `skim://read` deep link. Text loads straight into
    /// hands-free Cruise at the configured default speed; a URL is parked on the
    /// fallback card. Invalid/empty links are ignored so they never disturb a
    /// current read or crash. The link is authoritative over the clipboard: we bank the
    /// current pasteboard change count up front so the foreground re-read can't
    /// clobber the link or trigger iOS's paste prompt (resolves the cold-launch
    /// race between `onOpenURL` and `scenePhase == .active`, in either order).
    func handleDeepLink(_ url: URL) {
        lastPasteboardChange = UIPasteboard.general.changeCount
        switch DeepLinkParser.parse(url) {
        case .text(let text):
            pendingLink = nil
            loadAndCruise(text, source: .deepLink)
        case .url(let link):
            pendingLink = link
        case nil:
            break
        }
    }

    /// The deep-link "just start reading" path: load text and hand straight off to
    /// hands-free cruise — no `.ready` pause, no thumb start. Text arriving from a
    /// Shortcut, the Share Sheet, or the Action Button opens at the 300-WPM floor
    /// and gently reaches the configured default cruising speed. Reuses `load` +
    /// `startFreshCruise` so the start policy isn't duplicated, and
    /// leaves normal manual paste/input (which routes through `load` alone, arming
    /// `.ready`) untouched. Empty text never reaches here — the parser rejects it —
    /// but we guard so a non-`.ready` load is a quiet no-op.
    private func loadAndCruise(_ text: String, source: ReadSource, sourcePath: String? = nil) {
        load(text, source: source, sourcePath: sourcePath)
        guard state == .ready else { return }
        startFreshCruise()
    }

    /// Route an inbound *file* URL — a `.txt` opened into Skim from a Shortcut,
    /// the Action Button, the Share Sheet, or the Files app. This is the path for
    /// large text: the file carries the whole document (no URL truncation) and we
    /// read it directly, so the pasteboard is never touched. Reads UTF-8, trims,
    /// and quietly ignores an empty/unreadable file (no paste screen, no error),
    /// then loads straight into hands-free Cruise at the configured default speed —
    /// no `.ready` pause, preserving the selected hand and current UI. Like the deep
    /// link, the file is authoritative over the clipboard, so we bank the change
    /// count up front to neutralize the cold-launch foreground re-read race.
    func handleFileURL(_ url: URL) {
        lastPasteboardChange = UIPasteboard.general.changeCount
        guard let text = Self.readImportedText(from: url) else { return }
        pendingLink = nil
        loadAndCruise(text, source: .file, sourcePath: url.path)
    }

    /// Read a `.txt` file's contents as sanitized text, or `nil` if it can't be
    /// read or is empty. Wraps the security-scoped-resource dance for files
    /// opened in place (a no-op for files iOS already copied into our Inbox), and
    /// decodes leniently as UTF-8 so a stray byte never rejects the whole file.
    private static func readImportedText(from url: URL) -> String? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return nil }
        return ImportedText.sanitize(String(decoding: data, as: UTF8.self))
    }

    /// The reader dismissed the fallback card without opening the link — drop it
    /// and fall back to whatever was showing before (paste screen if idle).
    func dismissLink() {
        pendingLink = nil
    }

    /// "Copy Link" on the fallback card: put the URL on the pasteboard and
    /// re-bank the change count so the link we just copied doesn't loop back as
    /// readable clipboard text on the next foreground.
    func copyLink() {
        guard let link = pendingLink else { return }
        UIPasteboard.general.string = link
        lastPasteboardChange = UIPasteboard.general.changeCount
    }

    /// Copy the full prose of the current read to the system pasteboard, so the
    /// user can grab the text back out while parked. Re-banks the change count so
    /// the foreground clipboard-watch never mistakes our own write for freshly
    /// copied text. Fires a soft confirmation haptic; the view shows a brief
    /// in-place checkmark. A no-op when there's nothing loaded.
    func copyCurrentText() {
        let text = reviewText
        guard !text.isEmpty else { return }
        UIPasteboard.general.string = text
        lastPasteboardChange = UIPasteboard.general.changeCount
        haptics.tick(.copy)
    }

    private func readPasteboard() {
        if let text = UIPasteboard.general.string,
           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard text != loadedText else { return }
            load(text)
        } else if !hasText {
            state = .idle
        }
    }

    /// Tokenize freshly loaded text, arm the reader at the first word, and record a
    /// durable `read_items` row so the read can be resumed and listed under recents.
    /// `source` notes where the text came from (manual paste, file, deep link, …).
    func load(_ text: String, source: ReadSource = .manual, sourcePath: String? = nil) {
        cancelPlayback()
        // The import pipeline from docs/text-cleanup-spec.md: Markdown stripping,
        // then cleanup — zero-widths and debris lines out, bracket citations
        // dropped, inline URLs collapsed to [link], soft wraps repaired — then
        // tokenization, so pasted articles stream without potholes. The cleaned
        // text is what's stored and resumed. (Order matters: cleanup before
        // stripping would rewrite a markdown link's URL and orphan its label.)
        let cleaned = TextCleanup.clean(Markdown.strip(text)).text
        loadedText = cleaned
        let result = Ledger.tokenize(cleaned)
        tokens = result.readingTokens
        anchors = result.anchors
        rebuildPhrases()
        currentIndex = 0
        clearPDFReadingContext()
        state = tokens.isEmpty ? .idle : .ready
        gentleStartEligible = !tokens.isEmpty
        pendingResume = nil
        isLibraryPresented = false
        canReturnToReads = false
        // A parked manual read shows the user's chosen cruising band. Once a fresh
        // hands-free start begins, `startFreshCruise` installs the opening floor.
        if source == .manual { band = defaultCruisingBand }
        recordLoadedRead(cleaned, source: source, sourcePath: sourcePath)
        // Honor the "start in cruise" preference for manual loads with the same
        // gentle start as imports. An empty load stays idle.
        if source == .manual, startInCruise, state == .ready {
            startFreshCruise()
        }
    }

    /// Create the persistent record for freshly loaded text and adopt its id as the
    /// current read. Empty text (or a missing store) records nothing and clears the
    /// id — so empty/failed imports never leave a row behind.
    private func recordLoadedRead(_ text: String, source: ReadSource, sourcePath: String?) {
        guard let store, !tokens.isEmpty else {
            currentReadId = nil
            comprehension?.handleReadLoaded(readId: nil, text: "", title: nil, wordCount: 0)
            return
        }
        let now = Date()
        let item = ReadItem(
            title: ReadItem.deriveTitle(from: text),
            body: text,
            source: source,
            sourcePath: sourcePath,
            textHash: TextHash.of(text),
            wordCount: tokens.count,
            createdAt: now,
            updatedAt: now,
            lastTokenIndex: 0,
            lastWpm: persistedWpm,
            readingHand: handString,
            status: .active
        )
        try? store.upsertReadItem(item)
        currentReadId = item.id
        comprehension?.handleReadLoaded(readId: item.id, text: reviewText,
                                        title: item.title, wordCount: tokens.count)
    }

    func restart() {
        cancelPlayback()
        currentIndex = 0
        state = tokens.isEmpty ? .idle : .ready
        gentleStartEligible = !tokens.isEmpty
    }

    /// "Read Again" from the end-of-read review: jump back to the top and start
    /// streaming hands-free — explicit imported text earns an immediate On start.
    /// Like the imports, it warms from the floor to the user's default cruising
    /// speed. The reading hand and UI style are untouched. Re-entrant: each tap
    /// cancels any running loop/ramp first, so repeated taps can't stack playback
    /// tasks. A no-op with
    /// nothing loaded.
    func readAgain() {
        guard hasText else { return }
        cancelPlayback()
        isScrubbing = false
        currentIndex = 0
        state = .ready
        gentleStartEligible = true
        reactivateRead()
        startFreshCruise()
    }

    /// Flip a finished read back to `active` at the top, so a "Read Again" leaves it
    /// resumable again rather than stranded as completed. A no-op without a record.
    private func reactivateRead() {
        guard let store, let id = currentReadId, var item = try? store.readItem(id: id) else { return }
        item.status = .active
        item.completedAt = nil
        item.lastTokenIndex = 0
        item.lastWpm = persistedWpm
        item.updatedAt = Date()
        try? store.upsertReadItem(item)
    }

    /// When the user *starts reading* a read that's reopened from a completed state
    /// (a finished item tapped in Recents, opened at index 0 by `resume`), flip it
    /// back to an active session at the beginning. Reading start — not the mere
    /// reopen — is the moment a completed read becomes "in progress" again, so the
    /// completion history survives a peek but a real re-read tracks from 0. Detected
    /// from the persisted status, which is `completed` only in exactly this case
    /// (a finished read finishes into `.completed`, never `.ready`/`.paused`), so the
    /// current index is always 0 here. A no-op for any normal active read.
    private func reactivateIfCompleted() {
        guard let store, let id = currentReadId,
              let item = try? store.readItem(id: id), item.status == .completed else { return }
        reactivateRead()
    }

    /// Drop the loaded text and return to the calm empty state. Backs the reader's
    /// "back" chevron — Skim is clipboard-first, so this means "read something
    /// else," handing off to whatever you copy next.
    func clearText() {
        cancelPlayback()
        comprehension?.cancelIfActive(readId: currentReadId)
        // The read stays on disk (resumable); we just let go of it here.
        saveProgress()
        tokens = []
        anchors = []
        phrases = []
        phraseOfWord = []
        loadedText = nil
        currentIndex = 0
        currentReadId = nil
        clearPDFReadingContext()
        state = .idle
        canReturnToReads = false
        // Back out to the library if there's anything to resume, else the paste
        // screen — so recents stay reachable, not just offered at cold launch.
        refreshPendingResume()
        refreshRecents()
        isLibraryPresented = pendingResume != nil || !documentSummaries.isEmpty
    }

    // MARK: Navigation (rail flicks)

    /// How far a horizontal rail flick jumps. A fixed, predictable step — no
    /// A transient confirmation of the last flick, for the view to flash and
    /// fade. `seq` bumps on every flick so two identical flicks in a row still
    /// re-trigger the animation; the view keys its fade off it.
    struct NavFlash: Equatable {
        enum Kind { case replaySentence, replayPreviousSentence, skipSentence }
        let kind: Kind
        let seq: Int
    }

    /// The most recent flick. `nil` until the first flick of a session.
    private(set) var navFlash: NavFlash?
    private var navFlashSeq = 0

    /// Flick left: replay the sentence you're in from its start — or, inside the
    /// grace window right after a sentence opens, the previous one ("wait, what
    /// did that say?" means the one before, not the two words just shown). Never
    /// changes the reader's state, so a flick while paused stays paused, while
    /// reading keeps reading, and while cruising keeps cruising. Mid-play the
    /// landing gets the soft re-entry ease; the flick chose the spot, so no
    /// back-step.
    func replaySentence() {
        guard !tokens.isEmpty else { return }
        if isReadingAloud { cancelReadAloudPlayback() }
        let from = min(max(0, currentIndex), tokens.count - 1)
        let target = SentenceNavigation.replayTarget(tokens: tokens, from: from)
        let reachedPrevious = tokens[target].sentenceIndex != tokens[from].sentenceIndex
        let moved = from != target
        currentIndex = target
        if moved { emitNavFlash(reachedPrevious ? .replayPreviousSentence : .replaySentence) }
        haptics.tick(reachedPrevious ? .replayPreviousSentence : .replaySentence)
        if state == .precisionHeld || state == .cruisePlaying {
            beginGlide(ResumeGlide.landing())
            startPlayback()
        } else if state == .paused {
            pausedRepositioned = true
            bumpRecenter()
            refreshPDFSourceContext()
        }
    }

    /// Flick right: skip to the start of the next sentence. In the last sentence
    /// it lands on the final word so playback runs out and completes naturally.
    /// Forward motion is deliberate, so no landing ease.
    func skipSentence() {
        guard !tokens.isEmpty else { return }
        if isReadingAloud { cancelReadAloudPlayback() }
        let from = min(max(0, currentIndex), tokens.count - 1)
        currentIndex = SentenceNavigation.skipTarget(tokens: tokens, from: from)
        if currentIndex != from { emitNavFlash(.skipSentence) }
        haptics.tick(.skipSentence)
        restartPlaybackIfPlaying()
        if state == .paused {
            pausedRepositioned = true
            bumpRecenter()
            refreshPDFSourceContext()
        }
    }

    /// Publish a flick confirmation. A flick that moved nothing (already pinned at
    /// an edge) shows no label — the edge haptic alone marks the boundary, and a
    /// no-move flash would only clutter the sacred surface.
    private func emitNavFlash(_ kind: NavFlash.Kind) {
        navFlashSeq += 1
        navFlash = NavFlash(kind: kind, seq: navFlashSeq)
    }

    /// After a jump, if the engine is running, restart the pacing loop so the
    /// landed-on word gets a full beat instead of the leftover of the current
    /// sleep. A no-op when paused/ready, so a flick there never starts playback.
    private func restartPlaybackIfPlaying() {
        if state == .precisionHeld || state == .cruisePlaying { startPlayback() }
    }

    // MARK: Scrubbing (drag the progress bar to seek)

    /// A finger touched down on the progress scrubber. Pause immediately and
    /// remember whether we were actually reading, so release can resume only if so.
    /// Speed, reading hand, and mode are all left untouched — scrubbing only moves
    /// the *position*. A no-op with no text, on the idle/completed screens, or if a
    /// scrub is somehow already in flight.
    func beginScrub() {
        if isReadingAloud {
            guard hasText, !isScrubbing, state == .paused else { return }
            let start = readAloudAudioCursorIndex ?? currentIndex
            isScrubbing = true
            readAloudScrubStartIndex = start
            readAloudScrubMoved = false
            readAloudSeekError = nil
            readAloudFollowState = .previewing(start)
            scrubQuarter = Int(displayedProgress * 4)
            bumpRecenter()
            haptics.prepare()
            return
        }
        guard hasText, !isScrubbing,
              state == .ready || state == .paused ||
              state == .precisionHeld || state == .cruisePlaying else { return }
        scrubWasPlaying = (state == .precisionHeld || state == .cruisePlaying)
        cancelPlayback()
        isScrubbing = true
        state = .paused
        notePaused()
        scrubQuarter = Int(progress * 4)
        bumpRecenter()
        haptics.prepare()
    }

    /// Map a 0…1 drag position to a token and preview it live. The active word and
    /// the context paragraph both read off `currentIndex`, so updating it here
    /// updates the whole preview. A soft tick marks each quarter crossed (bounded
    /// to three per sweep, so a fast drag never buzzes). Clamped to valid indices,
    /// so dragging to either extreme is always safe.
    func scrub(toProgress p: Double) {
        guard isScrubbing, !tokens.isEmpty else { return }
        let clamped = min(max(0, p), 1)
        let target = min(tokens.count - 1, max(0, Int((clamped * Double(tokens.count - 1)).rounded())))

        let quarter = min(3, Int(clamped * 4))
        if quarter != scrubQuarter {
            if quarter > 0 { haptics.tick(.scrubTick) }
            scrubQuarter = quarter
        }

        if isReadingAloud {
            if target != readAloudScrubStartIndex { readAloudScrubMoved = true }
            guard readAloudPreviewIndex != target else { return }
            readAloudFollowState = .previewing(target)
            readAloudSeekError = nil
            bumpRecenter()
            return
        }

        guard target != currentIndex else { return }
        currentIndex = target
        pausedRepositioned = true
        bumpRecenter()
        refreshPDFSourceContext()
    }

    /// The finger lifted off the scrubber. We've already landed on the selected
    /// token; resume reading only if it was On before the scrub, otherwise stay at
    /// rest. The end of the text counts as completed so a scrub-to-the-end finishes
    /// cleanly into the review screen rather than playing one trailing word.
    /// Preview the word at `index` during a scrub — `scrub(toProgress:)` addressed
    /// by word instead of fraction, for the surface's word-rate horizontal scrub.
    func scrub(toIndex index: Int) {
        guard tokens.count > 1 else { return }
        let clamped = min(max(0, index), tokens.count - 1)
        scrub(toProgress: Double(clamped) / Double(tokens.count - 1))
    }

    /// `resume: false` lands paused even if playback was running when the scrub
    /// began — a surface scrub that started from a hold ends with the finger lifted,
    /// and lifting always pauses. The progress scrubber keeps the default.
    func endScrub(resume: Bool = true) {
        guard isScrubbing else { return }
        isScrubbing = false
        scrubQuarter = -1
        if isReadingAloud {
            let preview = readAloudPreviewIndex
            let audio = readAloudAudioCursorIndex ?? currentIndex
            let moved = readAloudScrubMoved
            readAloudScrubStartIndex = nil
            readAloudScrubMoved = false
            // A tap or a landing effectively on the live word is not a decision:
            // collapse straight back into follow mode without touching audio.
            if !moved || preview.map({ abs($0 - audio) <= 1 }) != false {
                readAloudFollowState = .following
                readAloudSeekError = nil
                bumpRecenter()
            }
            return
        }
        // A scrub lands on a word; open its display unit from the top so phrase
        // mode never resumes mid-phrase.
        alignToPhraseStart()
        // The cursor moved — persist the new spot whether or not we resume.
        saveProgress()
        guard resume, scrubWasPlaying else { return }
        if currentIndex >= tokens.count - 1 {
            finish()
        } else {
            // A scrub is a reposition, so this keeps only the pacing ease (and
            // only if the whole time paused crossed the glide threshold).
            planResumeGlide(resumingFromPause: true)
            mode = .cruise
            state = .cruisePlaying
            startPlayback()
        }
    }

    // MARK: Overlay pause/resume (Ideas panel)

    /// A covering panel (Ideas) is opening over the reader. If we were cruising,
    /// pause — reading shouldn't advance behind a sheet — and remember to resume on
    /// dismiss. A held thumb has already lifted to tap, so only cruise needs this.
    /// Silent (no pause haptic): opening a scratchpad isn't a reading gesture.
    func overlayPresented() {
        resumeCruiseAfterOverlay = (state == .cruisePlaying)
        if isReadingAloud {
            cancelReadAloudPlayback()
            notePaused()
            saveProgress()
        }
        if state == .cruisePlaying {
            cancelPlayback()
            mode = .precisionHeld
            state = .paused
            notePaused()
            saveProgress()
        }
    }

    /// The panel closed. Resume hands-free reading only if it was On when the panel
    /// opened; otherwise stay at rest exactly where it was — opening Ideas never
    /// loses your place or starts playback on its own.
    func overlayDismissed() {
        let shouldResume = resumeCruiseAfterOverlay
        resumeCruiseAfterOverlay = false
        if shouldResume { enterCruise() }
    }

    // MARK: Auto-start ramp (gentle acceleration)

    /// The one fresh-start policy. Imports, Start in Cruise, a fresh double-tap,
    /// Read Again, and completed-item replay all enter through this helper so the
    /// opening floor and duration cannot drift between call sites.
    private func startFreshCruise() {
        guard state == .ready else { return }
        startReadingWithRamp(targetWpm: defaultCruisingWpm,
                             fromWpm: SpeedRamp.gentleStartWPM,
                             duration: SpeedRamp.gentleStartDuration)
    }

    /// Shared ramp engine for a fresh hands-free start. Opens at `fromWpm`, begins
    /// playback immediately, and accelerates toward `targetWpm` over `duration`.
    ///
    /// Requires text armed at `.ready` (a no-op otherwise). Any manual speed change,
    /// pause, or scrub cancels a running ramp and leaves the user in control at
    /// whatever speed they chose; a rewind/forward flick keeps ramping underneath.
    private func startReadingWithRamp(targetWpm: Int,
                                      fromWpm: Int,
                                      duration: Double) {
        guard state == .ready else { return }
        cancelRamp()

        // Resolve both ends onto real, in-range detents. `nearest` clamps a target
        // that's somehow out of range (preference too high/low) safely to the
        // max/floor, so no call site can push the ramp off the speed grid. The floor
        // is never above the target, so a floor-level target is correctly a no-op.
        let target = SpeedBand.nearest(to: targetWpm)
        let from = SpeedBand.nearest(to: min(fromWpm, target.wpm))
        let ramp = SpeedRamp(fromWPM: from.wpm, toWPM: target.wpm, duration: duration)

        // Remember the destination so a save banks the cruising speed. Open at
        // `from`, then hand off to the normal Cruise engine.
        rampTargetWpm = target.wpm
        band = from
        // Bank the intended speed onto the record up front (persistedWpm == target),
        // so even an immediate pause resumes at the cruising speed, not the floor.
        saveProgress()
        beginCruise()

        // Nothing to climb (already at/above target, or zero duration): land exactly
        // on target and skip the animation.
        guard ramp.isClimbing else {
            band = target
            cancelRamp()
            return
        }

        // Sample the smoothstep curve on a fine cadence; `band(at:)` snaps each
        // sample to a real detent, so we only actually move the band a handful of
        // times — exactly when the gauge should tick up — without robotic stepping.
        rampTask = Task { @MainActor [weak self] in
            let dt = 0.04
            var elapsed = 0.0
            while !Task.isCancelled, elapsed < duration {
                try? await Task.sleep(for: .seconds(dt))
                if Task.isCancelled { return }
                guard let self else { return }
                elapsed += dt
                let next = ramp.band(at: elapsed)
                if next != self.band { self.band = next }
            }
            guard let self, !Task.isCancelled else { return }
            // Settle exactly on the target band and clear the ramp.
            self.band = target
            self.cancelRamp()
        }
    }

    /// Cancel any in-flight auto-start ramp and clear its target. Idempotent — safe
    /// to call from the playback-stop and manual-speed paths whether or not a ramp
    /// is actually running.
    private func cancelRamp() {
        rampTask?.cancel()
        rampTask = nil
        rampTargetWpm = nil
    }

    // MARK: Cruise (hands-free autoplay)

    /// Double-tap the canvas to hand off: playback continues from the current
    /// word without a held thumb. Enterable from `ready` (start fresh) or
    /// `paused` (resume where you stopped).
    func enterCruise() {
        guard state == .paused || state == .ready else { return }
        if state == .ready, gentleStartEligible {
            startFreshCruise()
            return
        }
        beginCruise()
    }

    /// Immediate Cruise activation used for paused resumes and by the ramp after
    /// it has installed the opening band. Keeping this separate avoids recursively
    /// treating the ramp's own handoff as another fresh start.
    private func beginCruise() {
        guard state == .paused || state == .ready else { return }
        if isReadingAloud { cancelReadAloudPlayback() }
        gentleStartEligible = false
        reactivateIfCompleted()
        planResumeGlide(resumingFromPause: state == .paused)
        mode = .cruise
        state = .cruisePlaying
        haptics.tick(.cruiseOn)
        startPlayback()
    }

    /// Single-tap (canvas or rail) to take the wheel back: stop autoplay and
    /// settle into the paused context view.
    func pauseCruise() {
        guard state == .cruisePlaying else { return }
        cancelPlayback()
        mode = .precisionHeld
        state = .paused
        notePaused()
        bumpRecenter()
        saveProgress()
        haptics.tick(.pause)
    }

    /// One double-tap, the same gesture both ways: hand off to cruise from a
    /// resting state, or take the wheel back while cruising. The view fires this
    /// from anywhere on the surface — canvas *or* thumb rail — so cruise is never
    /// hidden behind which patch of screen you happened to tap. A no-op mid-hold
    /// or when finished, where there's nothing to hand off.
    func toggleCruise() {
        switch state {
        case .ready, .paused: enterCruise()
        case .cruisePlaying: pauseCruise()
        default: break
        }
    }

    // MARK: Hold-to-read (precision mode)

    /// Idempotent: the drag gesture fires `onChanged` repeatedly; only the first
    /// call from a resumable state actually starts the engine.
    func startHolding() {
        guard state == .ready || state == .paused else { return }
        if isReadingAloud { cancelReadAloudPlayback() }
        if state == .ready { gentleStartEligible = false }
        reactivateIfCompleted()
        planResumeGlide(resumingFromPause: state == .paused)
        mode = .precisionHeld
        state = .precisionHeld
        haptics.prepare()
        haptics.tick(.start)
        startPlayback()
    }

    func stopHolding() {
        guard state == .precisionHeld else { return }
        cancelPlayback()
        state = .paused
        notePaused()
        bumpRecenter()
        saveProgress()
        haptics.tick(.pause)
    }

    /// Halt visual RSVP playback when the app leaves the foreground (call,
    /// notification, app switch) so it never advances through text the user can't
    /// see. Narration is different: it is an audio session and deliberately keeps
    /// playing under screen lock and across app switches, while still banking the
    /// current word as a safe resume point.
    func pauseForBackground() {
        if isReadingAloud {
            discardReadAloudPreview(recenter: true)
            saveProgress()
            return
        }
        guard state == .precisionHeld || state == .cruisePlaying else { return }
        cancelPlayback()
        mode = .precisionHeld
        state = .paused
        notePaused()
        // Leaving the foreground is a natural save point — bank the position now.
        saveProgress()
    }

    // MARK: Persistence & resume

    /// The current reading hand as the stored string ("left" / "right").
    private var handString: String { isLeftHanded ? "left" : "right" }

    /// The speed to persist as the read's resume cursor. While an auto-start ramp is
    /// climbing this is the ramp's *target* (the intended cruising speed), not the
    /// transient ramping band — so a pause or checkpoint mid-ramp never banks the
    /// slow opening WPM as the session's resume speed. Otherwise it's the live band.
    private var persistedWpm: Int { rampTargetWpm ?? wpm }

    /// Persist the resume cursor (position, speed, hand) for the current read. The
    /// hot path — called on every pause, scrub-release, background, and periodic
    /// checkpoint. A cheap single-row UPDATE; a no-op without a record or store.
    private func saveProgress() {
        guard let store, let id = currentReadId, !tokens.isEmpty else { return }
        let charOffset = currentIndex < anchors.count ? anchors[currentIndex] : -1
        try? store.updatePosition(id: id, tokenIndex: currentIndex, wpm: persistedWpm,
                                  readingHand: handString, charOffset: charOffset,
                                  tokenizerVersion: Ledger.segmentationVersion, updatedAt: Date())
    }

    /// The "no fresh clipboard" entry decision: offer the most recent resumable
    /// read if there is one, otherwise drop to the calm paste screen.
    private func offerResumeOrIdle() {
        refreshPendingResume()
        refreshRecents()
        isLibraryPresented = pendingResume != nil || !documentSummaries.isEmpty
        if pendingResume == nil && documentSummaries.isEmpty { state = .idle }
    }

    /// Re-read the resume candidate from the store. Sets `pendingResume` to the most
    /// recent active read, or `nil` if there's nothing to resume.
    private func refreshPendingResume() {
        pendingResume = (try? store?.mostRecentActive()) ?? nil
    }

    /// Reload both library tabs from the store. Recent stays intentionally bounded;
    /// Pinned is complete so a kept read never disappears merely because it aged.
    func refreshRecents() {
        recents = (try? store?.recentReads(limit: 20)) ?? []
        pinnedReads = (try? store?.pinnedReads()) ?? []
        documentSummaries = (try? store?.documentSummaries()) ?? []
        documentReadItems = Dictionary(uniqueKeysWithValues: documentSummaries.map { summary in
            let reads = (try? store?.readItems(documentId: summary.document.id)) ?? []
            return (summary.document.id, reads)
        })
    }

    /// Open a stored read: restore its body, speed, and reading hand, and arm the
    /// reader. Where it opens depends on whether the read is *finished*:
    ///
    /// - **Unfinished** → resume from the saved token (existing behavior). The touch
    ///   is banked so the read floats to the top of recents.
    /// - **Finished** → reopen at the *beginning* ("read again"), not the end screen
    ///   — tapping a completed item almost always means "read this again," not "show
    ///   me the finish line." The completed record is left untouched on open (so the
    ///   history isn't erased just by peeking); it reactivates from 0 only once the
    ///   user actually starts reading again (see `reactivateIfCompleted`).
    ///
    /// Normally a deliberate resume waits for the thumb or a double-tap, but the
    /// global "start in cruise" preference applies to every entry into reading, so
    /// when it's on a resume streams hands-free too. Reuses the existing record (no
    /// duplicates). A no-op if the body has gone empty.
    func resume(_ item: ReadItem) {
        cancelPlayback()
        let result = Ledger.tokenize(item.body)
        let toks = result.readingTokens
        guard !toks.isEmpty else { return }
        pendingResume = nil
        isLibraryPresented = false
        canReturnToReads = false
        loadedText = item.body
        tokens = toks
        anchors = result.anchors
        rebuildPhrases()
        currentReadId = item.id
        adoptPDFReadingContext(for: item)
        // A position saved by a different segmentation version resumes by its
        // character offset (the durable anchor), not by its stale token index.
        let savedIndex: Int
        if item.tokenizerVersion != Ledger.segmentationVersion, item.lastCharOffset >= 0 {
            savedIndex = PositionReconciler.tokenIndex(nearestTo: item.lastCharOffset, anchors: result.anchors)
        } else {
            savedIndex = item.lastTokenIndex
        }
        let finished = item.status == .completed || item.completedAt != nil
            || savedIndex >= toks.count - 1
        // Finished reads reopen at the top. Unfinished ones land at the start of
        // the saved *sentence*, not the raw cursor — re-entry begins where the
        // mind was, not mid-thought — and glide in on the soft landing ease.
        if finished {
            currentIndex = 0
        } else {
            let cursor = min(max(0, savedIndex), toks.count - 1)
            currentIndex = SentenceNavigation.replayTarget(tokens: toks, from: cursor)
            beginGlide(ResumeGlide.landing())
        }
        gentleStartEligible = finished
        band = SpeedBand(wpm: item.lastWpm)
        isLeftHanded = (item.readingHand == "left")
        state = .ready
        // Unfinished: bank the touch so the read floats to the top of recents.
        // Finished: leave the completed record exactly as-is until the user actually
        // starts reading again, so merely reopening never rewrites its position or
        // erases the completion.
        if !finished { saveProgress() }
        if startInCruise { enterCruise() }
    }

    /// Dismiss the resume/library screen to read something new — drops to the New
    /// Text (paste) surface (and its clipboard pickup), leaving stored reads
    /// untouched on disk. We came *from* Reads, so New Text can offer a way back.
    func dismissResume() {
        pendingResume = nil
        isLibraryPresented = false
        state = .idle
        canReturnToReads = true
    }

    /// Back out of the New Text create screen to the Reads home. The route needs a
    /// lead item, but it need not be active: an all-finished or pinned-only library
    /// is still a real shelf the back button must return to.
    func returnToReads() {
        refreshRecents()
        pendingResume = (try? store?.recentReads(limit: 1))?.first ?? nil
        isLibraryPresented = pendingResume != nil || !documentSummaries.isEmpty
        canReturnToReads = false
    }

    /// Open the saved-reads shelf from a *standalone* New Text state (no back
    /// stack). Leads with the most-recent read regardless of status, so the shelf
    /// opens even when every saved read is finished — distinct from
    /// `returnToReads()`, which is true back navigation to the shelf we came from.
    /// Setting a non-nil `pendingResume` while idle routes `ContentView` to
    /// `ResumeView` (the shelf), which renders finished items correctly and reopens
    /// them at the top via the existing `resume(_:)` path. A no-op when the library
    /// is empty. Creates no records.
    func openRecents() {
        refreshRecents()
        let recent = (try? store?.recentReads(limit: 1))?.first
        guard recent != nil || !documentSummaries.isEmpty else { return }
        pendingResume = recent
        isLibraryPresented = true
        canReturnToReads = false
        state = .idle
    }

    /// Rename a stored read from the library. Empty/whitespace falls back to a
    /// title derived from the body, so a read never ends up blank. Refloats nothing
    /// on its own beyond the `updated_at` bump the rename writes.
    func renameRead(_ item: ReadItem, title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let newTitle = trimmed.isEmpty ? ReadItem.deriveTitle(from: item.body) : trimmed
        try? store?.updateReadTitle(id: item.id, title: newTitle, updatedAt: Date())
        refreshRecents()
        // Keep the resume candidate's title in sync if it was the one renamed.
        if pendingResume?.id == item.id, let store {
            pendingResume = (try? store.readItem(id: item.id)) ?? nil
        }
    }

    /// Toggle a note's durable membership in the Pinned tab. This does not bump
    /// `updated_at`, so organizing the shelf never changes Recent ordering.
    func togglePinned(_ item: ReadItem) {
        guard let store else { return }
        try? store.setReadPinned(id: item.id, isPinned: !item.isPinned)
        refreshRecents()
        // The hero card is backed by its own snapshot rather than `recents`.
        // Refresh that snapshot in place so its pin button changes immediately,
        // including when the shelf was opened from a completed read.
        if pendingResume?.id == item.id {
            pendingResume = (try? store.readItem(id: item.id)) ?? nil
        }
    }

    /// Forget a read entirely from the library. If it was the resume candidate,
    /// the next-most-recent takes its place (or the paste screen, if none remain).
    func deleteRead(_ item: ReadItem) {
        try? store?.deleteReadItem(id: item.id)
        refreshRecents()
        if pendingResume?.id == item.id {
            // A library opened from an all-finished history still needs a route
            // anchor. Lead with the next newest item regardless of status; only
            // leave the shelf when the library is genuinely empty.
            pendingResume = recents.first
            isLibraryPresented = pendingResume != nil || !documentSummaries.isEmpty
            if !isLibraryPresented { state = .idle }
        }
    }

    // MARK: Imported-document library

    var pinnedDocuments: [ImportedDocumentSummary] {
        documentSummaries.filter(\.document.isPinned)
    }

    func documentAudioMetadata(for summary: ImportedDocumentSummary) -> DocumentAudioMetadata? {
        documentAudio.metadata(for: summary.document)
    }

    func generateDocumentAudio(_ summary: ImportedDocumentSummary) {
        documentAudio.generate(documentID: summary.document.id)
    }

    func cancelDocumentAudioGeneration(_ summary: ImportedDocumentSummary) {
        documentAudio.cancel(documentID: summary.document.id)
    }

    func listenToDocumentAudio(_ summary: ImportedDocumentSummary) {
        if documentAudioPlayer.documentID == summary.document.id,
           documentAudioPlayer.isLoaded {
            documentAudioPlayer.isPresented = true
            return
        }
        if isReadingAloud { stopReadAloud() }
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let track = try await self.documentAudio.offlineTrack(
                    documentID: summary.document.id)
                try self.documentAudioPlayer.load(
                    documentID: summary.document.id,
                    title: summary.document.title,
                    track: track)
            } catch let error as DocumentAudioAssetError {
                self.documentAudioPlayer.fail(
                    title: summary.document.title,
                    message: error.userMessage)
            } catch {
                self.documentAudioPlayer.fail(
                    title: summary.document.title,
                    message: "The saved audio could not be opened.")
            }
        }
    }

    func removeDocumentAudio(_ summary: ImportedDocumentSummary) {
        if documentAudioPlayer.documentID == summary.document.id {
            documentAudioPlayer.stop()
        }
        documentAudio.removeAudio(documentID: summary.document.id)
    }

    func readItem(for section: DocumentSection) -> ReadItem? {
        guard let readID = section.readItemId else { return nil }
        return documentReadItems[section.documentId]?.first(where: { $0.id == readID })
            ?? ((try? store?.readItem(id: readID)) ?? nil)
    }

    /// The importer calls this only after its document + sections + child reads
    /// have committed atomically. A read already on screen wins; otherwise the
    /// new document opens at its active (normally first incomplete) section.
    func pdfImportFinished(documentID: String) {
        let shouldPreserveCurrentRead = hasText
        refreshRecents()
        guard !shouldPreserveCurrentRead,
              let summary = documentSummaries.first(where: { $0.document.id == documentID })
        else { return }
        resumeDocument(summary)
    }

    func resumeDocument(_ summary: ImportedDocumentSummary) {
        let section = (try? store?.activeSection(documentId: summary.document.id)) ?? nil
        guard let section else { return }
        resumeSection(section)
    }

    func resumeSection(_ section: DocumentSection) {
        guard let item = readItem(for: section) else { return }
        try? store?.setActiveSection(
            documentId: section.documentId,
            sectionId: section.id,
            updatedAt: Date())
        resume(item)
    }

    var canContinueToNextDocumentSection: Bool { nextDocumentSection != nil }

    func continueToNextDocumentSection() {
        guard let nextDocumentSection else { return }
        resumeSection(nextDocumentSection)
    }

    func renameDocument(_ summary: ImportedDocumentSummary, title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let newTitle = trimmed.isEmpty ? summary.document.title : trimmed
        do {
            guard let store else {
                throw PDFImportError.fileAccess("The PDF library is unavailable.")
            }
            try store.updateDocumentTitle(
                id: summary.document.id,
                title: newTitle,
                updatedAt: Date())
            documentLibraryMessage = "Renamed PDF"
            refreshRecents()
            refreshCurrentDocumentSnapshot()
        } catch {
            documentLibraryMessage = "The PDF name couldn’t be saved. Check available storage and try again."
        }
    }

    func toggleDocumentPinned(_ summary: ImportedDocumentSummary) {
        do {
            guard let store else {
                throw PDFImportError.fileAccess("The PDF library is unavailable.")
            }
            let willPin = !summary.document.isPinned
            try store.setDocumentPinned(id: summary.document.id, isPinned: willPin)
            documentLibraryMessage = willPin ? "Pinned PDF" : "Unpinned PDF"
            refreshRecents()
            refreshCurrentDocumentSnapshot()
        } catch {
            documentLibraryMessage = "The pin change couldn’t be saved. Check available storage and try again."
        }
    }

    /// Remove only the retained `source.pdf` inside Skim's exact UUID document
    /// directory. Parsed text, sections, flags, and reading progress remain.
    func deleteDocumentSource(_ summary: ImportedDocumentSummary) {
        guard let url = validatedSourceURL(for: summary.document) else {
            documentLibraryMessage = "The retained PDF could not be safely located."
            return
        }
        guard let store else {
            documentLibraryMessage = "The PDF library is unavailable; nothing was removed."
            return
        }
        let quarantine = url.deletingLastPathComponent().appendingPathComponent(
            ".source-quarantine-\(UUID().uuidString)")
        var movedToQuarantine = false
        do {
            if FileManager.default.fileExists(atPath: url.path) {
                // Same-directory rename is atomic and keeps the source available
                // for rollback until SQLite confirms the logical deletion.
                try FileManager.default.moveItem(at: url, to: quarantine)
                movedToQuarantine = true
            }
            do {
                try store.markDocumentSourceDeleted(
                    id: summary.document.id,
                    updatedAt: Date())
            } catch {
                if movedToQuarantine {
                    try FileManager.default.moveItem(at: quarantine, to: url)
                }
                throw error
            }
            if movedToQuarantine { removeQuarantineEventually(quarantine) }
            documentLibraryMessage = "PDF source removed; parsed text is still available."
            refreshRecents()
            refreshCurrentDocumentSnapshot()
            refreshPDFSourceContext()
        } catch {
            documentLibraryMessage = FileManager.default.fileExists(atPath: quarantine.path)
                ? "The update failed; the PDF is preserved in Skim’s safety quarantine."
                : "Couldn’t remove the retained PDF; the original was restored."
        }
    }

    /// Forget a whole imported document. Cascading SQLite constraints remove its
    /// sections, child reads, source mappings, and flags. Filesystem deletion is
    /// still constrained to the app-owned UUID directory.
    func deleteDocument(_ summary: ImportedDocumentSummary) {
        guard let store else {
            documentLibraryMessage = "The PDF library is unavailable; nothing was removed."
            return
        }
        var quarantinedDirectory: URL?
        var originalDirectory: URL?
        do {
            documentAudio.cancel(documentID: summary.document.id)
            if documentAudioPlayer.documentID == summary.document.id {
                documentAudioPlayer.stop()
            }
            if let directory = validatedDocumentDirectory(id: summary.document.id),
               FileManager.default.fileExists(atPath: directory.path) {
                let quarantine = directory.deletingLastPathComponent().appendingPathComponent(
                    ".quarantine-\(summary.document.id)-\(UUID().uuidString)",
                    isDirectory: true)
                try FileManager.default.moveItem(at: directory, to: quarantine)
                originalDirectory = directory
                quarantinedDirectory = quarantine
            }
            do {
                try store.deleteDocument(id: summary.document.id)
            } catch {
                if let quarantinedDirectory, let originalDirectory {
                    try FileManager.default.moveItem(
                        at: quarantinedDirectory,
                        to: originalDirectory)
                }
                throw error
            }
            if let quarantinedDirectory { removeQuarantineEventually(quarantinedDirectory) }
            documentLibraryMessage = "PDF removed"
            if currentDocument?.id == summary.document.id {
                clearPDFReadingContext()
            }
            refreshRecents()
            isLibraryPresented = pendingResume != nil || !documentSummaries.isEmpty
        } catch {
            documentLibraryMessage = quarantinedDirectory.map {
                FileManager.default.fileExists(atPath: $0.path)
            } == true
                ? "The update failed; this PDF is preserved in Skim’s safety quarantine."
                : "Couldn’t remove this PDF; its files were restored."
        }
    }

    func clearDocumentLibraryMessage() {
        documentLibraryMessage = nil
    }

    /// Store an unresolved provenance flag without changing the source PDF.
    func flagCurrentPDFSource() {
        guard let context = pdfSourceContext else { return }
        flagPDFSource(context)
    }

    /// Store a flag for the passage that opened Source Lens. The captured
    /// context matters when the user browses to another PDF page: the action
    /// remains pinned to the highlighted reading passage, never the viewport.
    @discardableResult
    func flagPDFSource(_ context: ReaderPDFSourceContext) -> PDFSourceFlagResult {
        guard let store else {
            documentLibraryMessage = "Couldn’t flag this source passage."
            return .failed
        }
        let existing: [DocumentFlag]
        do {
            existing = try store.flags(documentId: context.documentID, status: .unresolved)
        } catch {
            documentLibraryMessage = "Couldn’t check this source passage’s flags."
            return .failed
        }
        if existing.contains(where: { $0.blockId == context.blockID }) {
            documentLibraryMessage = "This source passage is already flagged."
            return .alreadyFlagged
        }
        let now = Date()
        let flag = DocumentFlag(
            documentId: context.documentID,
            blockId: context.blockID,
            kind: context.confidence < 0.72 ? .lowConfidenceOCR : .other,
            note: "Flagged from Source Lens while reading.",
            sourceRegion: context.sourceRegion,
            createdAt: now,
            updatedAt: now)
        do {
            try store.upsertFlag(flag)
            documentLibraryMessage = "Source issue flagged for Proof."
            return .inserted
        } catch {
            documentLibraryMessage = "Couldn’t flag this source passage."
            return .failed
        }
    }

    /// Move the reader to the beginning of the currently matched source block.
    /// Mapping uses the final assembled UTF-16 range, never a guessed token count.
    func readFromCurrentSourceBlock() {
        guard let context = pdfSourceContext else { return }
        readFromPDFSource(context)
    }

    /// Reposition from the passage that opened Source Lens, even if its PDF
    /// viewport has since moved elsewhere. A stale lens from another section is
    /// ignored instead of applying that block's offset to the wrong reading.
    func readFromPDFSource(_ context: ReaderPDFSourceContext) {
        guard currentDocument?.id == context.documentID,
              currentDocumentSection?.id == context.sectionID,
              let store,
              let block = try? store.block(id: context.blockID),
              let range = block.canonicalRange,
              !anchors.isEmpty else { return }
        currentIndex = PositionReconciler.tokenIndex(
            nearestTo: range.location,
            anchors: anchors)
        alignToPhraseStart()
        if state == .ready { state = .paused }
        pausedRepositioned = true
        bumpRecenter()
        saveProgress()
        refreshPDFSourceContext()
    }

    // MARK: Reader ↔ PDF source mapping

    private func adoptPDFReadingContext(for item: ReadItem) {
        clearPDFReadingContext()
        guard let documentID = item.documentId,
              let sectionID = item.sectionId,
              let store,
              let document = try? store.document(id: documentID),
              let section = try? store.section(id: sectionID) else { return }
        currentDocument = document
        currentDocumentSection = section
        try? store.setActiveSection(
            documentId: documentID,
            sectionId: sectionID,
            updatedAt: Date())
        refreshDocumentContinuation()
    }

    private func clearPDFReadingContext() {
        pdfSourceContext = nil
        currentDocument = nil
        currentDocumentSection = nil
        nextDocumentSection = nil
    }

    private func refreshCurrentDocumentSnapshot() {
        guard let id = currentDocument?.id else { return }
        currentDocument = (try? store?.document(id: id)) ?? nil
    }

    private func refreshDocumentContinuation() {
        guard let document = currentDocument,
              let current = currentDocumentSection else {
            nextDocumentSection = nil
            return
        }
        let sections = (try? store?.sections(documentId: document.id)) ?? []
        let reads = (try? store?.readItems(documentId: document.id)) ?? []
        let readsBySection = SkimStore.newestReadBySection(reads)
        nextDocumentSection = sections
            .filter { $0.ordinal > current.ordinal }
            .first { readsBySection[$0.id]?.status != .completed }
    }

    private func refreshPDFSourceContext() {
        guard !isReadingAloud,
              let store,
              let document = currentDocument,
              let section = currentDocumentSection,
              document.sourceAvailability == .retained,
              let sourceURL = validatedSourceURL(for: document),
              anchors.indices.contains(currentIndex)
        else {
            pdfSourceContext = nil
            return
        }

        let charOffset = anchors[currentIndex]
        guard let block = try? store.sourceBlock(sectionId: section.id, charOffset: charOffset),
              let canonicalRange = block.canonicalRange,
              !block.sourceRegions.isEmpty else {
            pdfSourceContext = nil
            return
        }

        let blockOffset = max(0, charOffset - canonicalRange.location)
        let wordMatch = block.sourceRegions.lazy.compactMap { region -> (SourceRegion, SourceWordAlignment)? in
            guard region.granularity == .word else { return nil }
            return region.wordAlignments.first(where: { alignment in
                alignment.readingRange.location <= blockOffset
                    && alignment.readingRange.upperBound > blockOffset
                    && alignment.confidence >= 0.55
                    && alignment.rect.isValid
            }).map { (region, $0) }
        }.first

        let selectedRegion: SourceRegion
        let focusRect: NormalizedRect
        let highlights: [NormalizedRect]
        let granularity: SourceAlignmentGranularity
        let confidence: Double
        if let (region, alignment) = wordMatch {
            var exactRegion = region
            exactRegion.rects = [alignment.rect]
            exactRegion.granularity = .word
            exactRegion.confidence = alignment.confidence
            exactRegion.wordAlignments = [alignment]
            selectedRegion = exactRegion
            focusRect = alignment.rect
            highlights = [alignment.rect]
            granularity = .word
            confidence = alignment.confidence
        } else if let region = block.sourceRegions
            .filter({ region in
                guard !region.rects.isEmpty else { return false }
                if let range = region.readingRange {
                    return range.location <= blockOffset && range.upperBound > blockOffset
                }
                // A single legacy/source region is unambiguous at block level.
                // Multiple regions without spans could point to different pages,
                // so Source Lens declines to guess below.
                return block.sourceRegions.count == 1
            })
            .max(by: { $0.confidence < $1.confidence }),
                  let union = Self.union(region.rects) {
            selectedRegion = region
            focusRect = union
            highlights = region.rects.filter(\.isValid)
            granularity = region.granularity == .unmapped ? .unmapped : .block
            confidence = region.confidence
        } else {
            pdfSourceContext = nil
            return
        }

        pdfSourceContext = ReaderPDFSourceContext(
            documentID: document.id,
            sectionID: section.id,
            blockID: block.id,
            sourceURL: sourceURL,
            pageIndex: selectedRegion.pageIndex,
            region: Self.pdfRect(focusRect),
            highlights: highlights.map(Self.pdfRect),
            granularity: granularity,
            confidence: confidence,
            sourceRegion: selectedRegion)
    }

    private static func pdfRect(_ rect: NormalizedRect) -> PDFNormalizedRect {
        PDFNormalizedRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
            .clampedToPage
    }

    private static func union(_ rects: [NormalizedRect]) -> NormalizedRect? {
        let valid = rects.filter(\.isValid)
        guard let first = valid.first else { return nil }
        var minX = first.x
        var minY = first.y
        var maxX = first.x + first.width
        var maxY = first.y + first.height
        for rect in valid.dropFirst() {
            minX = min(minX, rect.x)
            minY = min(minY, rect.y)
            maxX = max(maxX, rect.x + rect.width)
            maxY = max(maxY, rect.y + rect.height)
        }
        return NormalizedRect(
            x: minX,
            y: minY,
            width: maxX - minX,
            height: maxY - minY)
    }

    private func validatedDocumentDirectory(id: String) -> URL? {
        guard UUID(uuidString: id) != nil,
              let root = try? AppStore.documentsDirectory().standardizedFileURL else { return nil }
        let directory = root.appendingPathComponent(id, isDirectory: true).standardizedFileURL
        guard directory.deletingLastPathComponent() == root else { return nil }
        return directory
    }

    private func validatedSourceURL(for document: ImportedDocument) -> URL? {
        guard document.sourceAvailability == .retained,
              let directory = validatedDocumentDirectory(id: document.id) else { return nil }
        let expected = directory.appendingPathComponent("source.pdf").standardizedFileURL
        guard let values = try? expected.resourceValues(
            forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
              values.isRegularFile == true,
              values.isSymbolicLink != true else { return nil }
        return expected
    }

    private func removeQuarantineEventually(_ url: URL) {
        // The logical delete has already committed. Reaping may involve a large
        // PDF or directory, so keep it off the reader's main-actor interaction;
        // startup reconciliation will finish the job after a crash.
        Task.detached(priority: .utility) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    // MARK: Resume glide (soft re-entry after a pause)

    /// Mark the moment the reader settles into `.paused`, for the resume glide's
    /// clock. Idempotent while paused: a scrub that begins on an already-paused
    /// read keeps the original pause time (and any reposition), so the glide
    /// measures the whole time away, not the last touch.
    private func notePaused() {
        guard pausedAt == nil else { return }
        pausedAt = Date()
        pausedRepositioned = false
    }

    /// Consume the pause clock at every playback (re)start. Resuming from a real
    /// pause (≥ the core threshold) earns the glide: step back a few words onto
    /// prose already read — unless the user repositioned while paused, in which
    /// case their chosen spot stands — and ease the first tokens back to pace.
    /// A quick brake, or a fresh start from `.ready`, resumes instantly.
    private func planResumeGlide(resumingFromPause: Bool) {
        let since = pausedAt
        let repositioned = pausedRepositioned
        pausedAt = nil
        pausedRepositioned = false
        guard resumingFromPause, let since,
              let glide = ResumeGlide.plan(pauseDuration: Date().timeIntervalSince(since))
        else { return }
        if !repositioned, !tokens.isEmpty {
            currentIndex = ReadingNavigation.jumpTarget(
                from: currentIndex, by: -glide.backStep, count: tokens.count)
            alignToPhraseStart()
        }
        beginGlide(glide)
    }

    private func beginGlide(_ glide: ResumeGlide) {
        activeGlide = glide
        glideTokenCount = 0
    }

    /// The glide's extra delay factor for the token about to be shown — 1.0 when
    /// no ease is in flight. Each call consumes one step; the glide retires
    /// itself the moment its span is spent.
    private func nextGlideMultiplier() -> Double {
        guard let glide = activeGlide else { return 1 }
        let m = glide.multiplier(atToken: glideTokenCount)
        glideTokenCount += 1
        if glideTokenCount >= glide.span { activeGlide = nil }
        return m
    }

    // MARK: Phrase display grouping

    /// Regroup the current token stream into phrases (or clear the grouping when
    /// the option is off). Cheap enough to run on every load/resume/toggle.
    private func rebuildPhrases() {
        phrasePacingCache = nil
        latexSpans = LatexMarkup.spans(in: tokens)
        latexSpanOfWord = LatexMarkup.wordToSpanMap(latexSpans, wordCount: tokens.count)
        guard phraseReading, !tokens.isEmpty else {
            phrases = []
            phraseOfWord = []
            return
        }
        phrases = PhraseChunker.chunk(tokens)
        phraseOfWord = PhraseChunker.wordToPhraseMap(phrases, wordCount: tokens.count)
    }

    /// Index of the phrase containing the cursor, when phrase reading is on.
    private var currentPhraseIndex: Int? {
        guard phraseReading, phraseOfWord.indices.contains(currentIndex), !phrases.isEmpty else { return nil }
        return phraseOfWord[currentIndex]
    }

    /// The phrase containing the cursor, when phrase reading is on.
    private var currentPhrase: PhraseToken? {
        currentPhraseIndex.map { phrases[$0] }
    }

    /// The typeset expression containing the canonical cursor, if any. Math wins
    /// over phrase grouping so an equation is always shown as one semantic unit.
    var currentLatexSpan: LatexSpan? {
        guard latexSpanOfWord.indices.contains(currentIndex) else { return nil }
        let spanIndex = latexSpanOfWord[currentIndex]
        guard latexSpans.indices.contains(spanIndex) else { return nil }
        return latexSpans[spanIndex]
    }

    /// Pull the cursor back to the start of its containing phrase, so a word-level
    /// seek (scrub, glide back-step, mode toggle) begins a display unit cleanly.
    /// Sentence starts are always phrase starts, so flicks are inherently aligned.
    private func alignToPhraseStart() {
        if let latex = currentLatexSpan {
            currentIndex = latex.tokenRange.lowerBound
            return
        }
        guard let phrase = currentPhrase else { return }
        currentIndex = phrase.wordRange.lowerBound
    }

    /// What the reading surface shows right now: the containing phrase in phrase
    /// mode, otherwise the word itself.
    var currentDisplayText: String? {
        currentLatexSpan?.latex ?? currentPhrase?.text ?? currentToken?.text
    }

    /// Stable identity of the visible unit. During timestamp narration several
    /// canonical cues may point into one equation; the formula should not flicker
    /// or re-transition on every internal cue.
    var currentDisplayIdentity: Int {
        currentLatexSpan?.tokenRange.lowerBound
            ?? currentPhrase?.wordRange.lowerBound
            ?? currentIndex
    }

    /// Character count of the display unit's content word (its last member), when
    /// the unit is a multi-word phrase — the view mutes the leaders and gives the
    /// content word full ink. `nil` for single words, which render as word mode.
    var currentDisplayContentLength: Int? {
        guard currentLatexSpan == nil else { return nil }
        guard let phrase = currentPhrase, phrase.wordRange.count > 1 else { return nil }
        return tokens[phrase.wordRange.upperBound - 1].text.count
    }

    /// Cached sentence-honest phrase durations for one sentence at one speed —
    /// invalidated when the cursor enters a new sentence or the band moves.
    private var phrasePacingCache: (range: Range<Int>, wpm: Double, durations: [Double])?

    /// Display seconds for a phrase: `PhrasePacing`'s sentence-honest rhythm —
    /// lone words rise to a minimum hold funded by the sentence's longer phrases,
    /// and every sentence still takes exactly its word-mode time, so progress and
    /// the WPM label stay truthful.
    private func phraseDisplaySeconds(_ phraseIndex: Int) -> Double {
        let wpm = band.rawValue
        let sentence = phrases[phraseIndex].sentenceIndex
        var lo = phraseIndex
        while lo > 0, phrases[lo - 1].sentenceIndex == sentence { lo -= 1 }
        var hi = phraseIndex + 1
        while hi < phrases.count, phrases[hi].sentenceIndex == sentence { hi += 1 }
        let range = lo..<hi

        if phrasePacingCache?.range != range || phrasePacingCache?.wpm != wpm {
            phrasePacingCache = (range, wpm,
                                 PhrasePacing.sentenceDurations(phrases[range], tokens: tokens, wpm: wpm))
        }
        return phrasePacingCache?.durations[phraseIndex - range.lowerBound]
            ?? PhrasePacing.sentenceDurations(phrases[phraseIndex..<(phraseIndex + 1)],
                                              tokens: tokens, wpm: wpm).first ?? 0
    }

    // MARK: Playback loop

    private func startPlayback() {
        playbackTask?.cancel()
        playbackTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled {
                guard let token = self.currentToken else { self.finish(); return }
                // The display unit is one word, or the containing phrase when
                // phrase reading is on — every sentence takes the same total
                // time either way.
                let latex = self.currentLatexSpan
                let phraseIdx = latex == nil ? self.currentPhraseIndex : nil
                let unitEnd = latex.map { $0.tokenRange.upperBound - 1 }
                    ?? phraseIdx.map { self.phrases[$0].wordRange.upperBound - 1 }
                    ?? self.currentIndex
                let unitSeconds = latex.map { span in
                    span.tokenRange.reduce(0) { total, index in
                        let part = self.tokens[index]
                        return total + Pacing.secondsPerToken(
                            band: self.band,
                            multiplier: part.delayMultiplier,
                            boundary: part.boundary)
                    }
                } ?? phraseIdx.map { self.phraseDisplaySeconds($0) }
                    ?? Pacing.secondsPerToken(band: self.band, multiplier: token.delayMultiplier,
                                              boundary: token.boundary)
                let seconds = unitSeconds * self.nextGlideMultiplier()
                try? await Task.sleep(for: .seconds(seconds))
                if Task.isCancelled { return }
                // The breath: when the next word opens a new paragraph, hold the
                // canvas clear for a beat so the break is felt, not just timed
                // (the paragraph delay multiplier alone reads as a long word).
                let nextIndex = unitEnd + 1
                if self.tokens.indices.contains(nextIndex),
                   self.tokens[nextIndex].paragraphIndex != token.paragraphIndex {
                    self.paragraphBreath = true
                    try? await Task.sleep(for: .seconds(Self.paragraphBreathSeconds))
                    self.paragraphBreath = false
                    if Task.isCancelled { return }
                }
                self.advance(past: unitEnd)
            }
        }
    }

    // MARK: OpenAI read aloud (paused Threadline)

    /// Toggle narration from the overflow menu. A second tap while OpenAI is
    /// preparing audio or while audio is playing is an immediate stop.
    func toggleReadAloud() {
        if isReadingAloud { stopReadAloud() }
        else { startReadAloud() }
    }

    func stopReadAloud() {
        guard isReadingAloud else { return }
        cancelReadAloudPlayback()
        notePaused()
        bumpRecenter()
        saveProgress()
        haptics.tick(.pause)
    }

    /// The reader moved the full-text viewport with a native prose scroll. Audio
    /// keeps running, but automatic follow yields until they explicitly return.
    func detachReadAloudView() {
        guard isReadingAloud, !isScrubbing,
              readAloudFollowState == .following else { return }
        readAloudFollowState = .browsing
    }

    /// Abandon a browse or seek preview and put the prose back on the actual media
    /// clock. This never touches playback time or play/pause state.
    func returnToReadAloudCursor() {
        guard isReadingAloud else { return }
        discardReadAloudPreview(recenter: true)
        haptics.tick(.recenter)
    }

    private func discardReadAloudPreview(recenter: Bool) {
        readAloudSeekID = nil
        readAloudSeekTask?.cancel()
        readAloudSeekTask = nil
        readAloudFollowState = .following
        readAloudSeekError = nil
        readAloudScrubStartIndex = nil
        readAloudScrubMoved = false
        if recenter { bumpRecenter() }
    }

    /// The large center transport control. Preparing audio can be cancelled;
    /// once a player exists, pause/resume happens in place without discarding the
    /// chunk or its measured word timeline.
    func toggleReadAloudPlayback() {
        switch readAloudStatus {
        case .preparing:
            stopReadAloud()
        case .speaking:
            guard let player = readAloudPlayer else { return }
            player.pause()
            readAloudStatus = .paused
            saveProgress()
            haptics.tick(.pause)
            try? AVAudioSession.sharedInstance().setActive(
                false, options: [.notifyOthersOnDeactivation])
        case .paused:
            guard let player = readAloudPlayer else { return }
            let session = AVAudioSession.sharedInstance()
            try? session.setActive(true)
            player.enableRate = true
            player.rate = Float(readAloudRate)
            guard player.play() else { return }
            readAloudStatus = .speaking
            haptics.tick(.start)
        case .idle, .failed:
            break
        }
    }

    /// Podcast-style replay over the current generated chunk. Audio and the
    /// canonical token cursor seek together, so Threadline never waits for the
    /// old forward cursor to catch up after a rewind.
    func rewindReadAloud10Seconds() {
        guard canRewindReadAloud, let player = readAloudPlayer else { return }
        discardReadAloudPreview(recenter: false)
        let target = max(0, player.currentTime - 10)
        player.currentTime = target
        if let cueIndex = SpeechTiming.cueIndex(at: target, in: readAloudCues) {
            setReadAloudAudioCursor(readAloudCues[cueIndex].tokenIndex)
        }
        bumpRecenter()
        saveProgress()
        updateSystemPlaybackPresentation()
        haptics.tick(.rewindAudio)
    }

    /// Commit the progress-preview token to the media clock. Loaded chunks seek
    /// instantly; distant targets prepare in parallel while the old audio keeps
    /// its current transport state, then swap only after the new chunk is ready.
    func jumpReadAloudToPreview() {
        guard isReadingAloud, let target = readAloudPreviewIndex,
              tokens.indices.contains(target) else { return }
        readAloudSeekError = nil

        if let player = readAloudPlayer,
           readAloudLoadedRange?.contains(target) == true,
           let cueIndex = SpeechTiming.cueIndex(atOrAfter: target, in: readAloudCues),
           readAloudCues.indices.contains(cueIndex) {
            let cue = readAloudCues[cueIndex]
            player.currentTime = cue.start
            setReadAloudAudioCursor(cue.tokenIndex)
            discardReadAloudPreview(recenter: true)
            saveProgress()
            updateSystemPlaybackPresentation()
            haptics.tick(.seekAudio)
            return
        }

        guard let provider = readAloudProvider,
              let key = comprehension?.configuredAPIKey(), !key.isEmpty else { return }

        readAloudSeekTask?.cancel()
        let seekID = UUID()
        readAloudSeekID = seekID
        readAloudFollowState = .seeking(target)
        let sourceTokens = tokens
        readAloudSeekTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let chunk = try await provider.prepare(
                    tokens: sourceTokens, from: target, apiKey: key)
                try Task.checkCancellation()
                guard self.readAloudSeekID == seekID,
                      self.isReadingAloud,
                      self.tokens.first?.id == sourceTokens.first?.id,
                      self.tokens.count == sourceTokens.count else { return }
                // Honor a pause/resume change made while the target prepared.
                let shouldPlay = self.readAloudStatus != .paused
                self.readAloudSeekTask = nil
                self.readAloudSeekID = nil
                self.replaceReadAloudSession(
                    with: chunk, sourceTokens: sourceTokens,
                    startingAt: target, shouldPlay: shouldPlay)
            } catch is CancellationError {
                return
            } catch {
                guard self.readAloudSeekID == seekID else { return }
                self.readAloudSeekTask = nil
                self.readAloudSeekID = nil
                if let player = self.readAloudPlayer {
                    player.pause()
                    self.readAloudStatus = .paused
                    try? AVAudioSession.sharedInstance().setActive(
                        false, options: [.notifyOthersOnDeactivation])
                }
                self.readAloudFollowState = .previewing(target)
                self.readAloudSeekError = (error as? ReadAloudError)?.userMessage
                    ?? ReadAloudError.apiError.userMessage
                self.updateSystemPlaybackPresentation()
            }
        }
    }

    func slowerReadAloud() { stepReadAloudRate(by: -1) }
    func fasterReadAloud() { stepReadAloudRate(by: 1) }

    /// The rate readout in the compact transport is also a calm "home" control:
    /// one tap returns narration to its natural cadence without making the user
    /// walk back through several detents.
    func resetReadAloudRate() {
        guard isReadingAloud, readAloudRate != 1 else { return }
        setReadAloudRate(1)
    }

    private func stepReadAloudRate(by delta: Int) {
        guard isReadingAloud,
              let current = Self.readAloudRates.firstIndex(of: readAloudRate) else { return }
        let target = min(max(0, current + delta), Self.readAloudRates.count - 1)
        guard target != current else { return }
        setReadAloudRate(Self.readAloudRates[target])
    }

    private func setReadAloudRate(_ rate: Double) {
        discardReadAloudPreview(recenter: true)
        readAloudRate = rate
        UserDefaults.standard.set(readAloudRate, forKey: "skim.readAloudRate")
        readAloudPlayer?.enableRate = true
        readAloudPlayer?.rate = Float(readAloudRate)
        updateSystemPlaybackPresentation()
        haptics.tick(.bandChange)
    }

    private func startReadAloud() {
        guard readAloudProvider != nil,
              let key = comprehension?.configuredAPIKey(),
              !key.isEmpty, hasText, state == .ready || state == .paused else { return }

        documentAudioPlayer.stop()
        cancelPlayback()
        gentleStartEligible = false
        reactivateIfCompleted()
        mode = .precisionHeld
        state = .paused
        notePaused()
        bumpRecenter()
        readAloudAudioCursorIndex = currentIndex
        readAloudFollowState = .following
        readAloudSeekError = nil
        launchReadAloudSession(
            sourceTokens: tokens, startingAt: currentIndex,
            apiKey: key, initialChunk: nil, shouldPlay: true)
    }

    /// Replace a playing/preparing chunk only after its seek target is ready. The
    /// prior engine is stopped at the swap boundary, not when preview begins.
    private func replaceReadAloudSession(
        with chunk: PreparedReadAloudChunk,
        sourceTokens: [ReadingToken],
        startingAt startIndex: Int,
        shouldPlay: Bool
    ) {
        readAloudSessionID = nil
        readAloudTask?.cancel()
        readAloudTask = nil
        readAloudPrefetchTask?.cancel()
        readAloudPrefetchTask = nil
        readAloudPlayer?.stop()
        readAloudPlayer = nil
        readAloudCues = []
        readAloudLoadedRange = nil
        canRewindReadAloud = false
        setReadAloudAudioCursor(startIndex)
        readAloudStatus = .preparing
        guard let key = comprehension?.configuredAPIKey(), !key.isEmpty else {
            readAloudFollowState = .previewing(startIndex)
            readAloudSeekError = ReadAloudError.invalidKey.userMessage
            return
        }
        launchReadAloudSession(
            sourceTokens: sourceTokens, startingAt: startIndex,
            apiKey: key, initialChunk: chunk, shouldPlay: shouldPlay)
    }

    private func launchReadAloudSession(
        sourceTokens: [ReadingToken],
        startingAt startIndex: Int,
        apiKey: String,
        initialChunk: PreparedReadAloudChunk?,
        shouldPlay: Bool
    ) {
        guard let provider = readAloudProvider else { return }
        let sessionID = UUID()
        readAloudSessionID = sessionID
        readAloudStatus = .preparing

        readAloudTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                var playbackStart = startIndex
                var chunk: PreparedReadAloudChunk
                if let initialChunk {
                    chunk = initialChunk
                } else {
                    chunk = try await provider.prepare(
                        tokens: sourceTokens, from: startIndex, apiKey: apiKey)
                }
                var playOnMount = shouldPlay

                while !Task.isCancelled, self.readAloudSessionID == sessionID {
                    let nextStart = chunk.tokenRange.upperBound
                    if nextStart < sourceTokens.count {
                        self.readAloudPrefetchTask = Task {
                            try await provider.prepare(
                                tokens: sourceTokens, from: nextStart, apiKey: apiKey)
                        }
                    } else {
                        self.readAloudPrefetchTask = nil
                    }

                    try await self.playReadAloudChunk(
                        chunk, sourceTokens: sourceTokens,
                        startingAt: playbackStart, sessionID: sessionID,
                        shouldPlay: playOnMount)
                    playOnMount = true
                    guard !Task.isCancelled, self.readAloudSessionID == sessionID else { return }
                    self.saveProgress()

                    guard nextStart < sourceTokens.count else {
                        self.finish()
                        return
                    }
                    self.readAloudStatus = .preparing
                    guard let prefetched = self.readAloudPrefetchTask else {
                        throw ReadAloudError.apiError
                    }
                    chunk = try await prefetched.value
                    self.readAloudPrefetchTask = nil
                    playbackStart = nextStart
                }
            } catch is CancellationError {
                return
            } catch let error as ReadAloudError {
                self.failReadAloud(error.userMessage, sessionID: sessionID)
            } catch {
                self.failReadAloud(ReadAloudError.apiError.userMessage, sessionID: sessionID)
            }
        }
    }

    private func playReadAloudChunk(
        _ chunk: PreparedReadAloudChunk,
        sourceTokens: [ReadingToken],
        startingAt startIndex: Int,
        sessionID: UUID,
        shouldPlay: Bool
    ) async throws {
        let audioSession = AVAudioSession.sharedInstance()
        // Own the system playback route while narration is engaged. A non-mixing
        // playback session is what lets Skim become the active Now Playing app;
        // `.spokenAudio` gives interruption and route policy the right semantics.
        try audioSession.setCategory(.playback, mode: .spokenAudio)
        try audioSession.setActive(true)

        let player = try AVAudioPlayer(data: chunk.audio)
        player.enableRate = true
        player.rate = Float(readAloudRate)
        player.prepareToPlay()
        readAloudPlayer = player
        let cues = SpeechTiming.cues(
            tokens: sourceTokens[chunk.tokenRange],
            transcript: chunk.transcript,
            duration: player.duration)
        readAloudCues = cues
        readAloudLoadedRange = chunk.tokenRange
        guard let initialCueCursor = SpeechTiming.cueIndex(
            atOrAfter: startIndex, in: cues) else {
            throw ReadAloudError.emptyAudio
        }
        player.currentTime = cues[initialCueCursor].start
        setReadAloudAudioCursor(cues[initialCueCursor].tokenIndex)
        canRewindReadAloud = true
        let committedSeek = isReadAloudSeeking
        if committedSeek {
            readAloudFollowState = .following
            readAloudSeekError = nil
            bumpRecenter()
            haptics.tick(.seekAudio)
        }
        if shouldPlay {
            guard player.play() else { throw ReadAloudError.emptyAudio }
            readAloudStatus = .speaking
        } else {
            readAloudStatus = .paused
        }
        updateSystemPlaybackPresentation()

        var cueCursor = initialCueCursor
        var lastObservedTime = player.currentTime
        while true {
            try Task.checkCancellation()
            guard readAloudSessionID == sessionID else { throw CancellationError() }

            if readAloudStatus == .paused {
                try await Task.sleep(for: .milliseconds(30))
                continue
            }
            guard player.isPlaying else {
                if SpeechTiming.playbackReachedEnd(
                    currentTime: player.currentTime,
                    lastObservedTime: lastObservedTime,
                    duration: player.duration) {
                    break
                }
                throw ReadAloudError.playback
            }
            let time = player.currentTime
            // A user replay deliberately moves AVAudioPlayer's clock backwards;
            // reset the completion watermark with it instead of retaining a stale
            // near-end value that could misclassify a later route stop as success.
            if time + 0.5 < lastObservedTime {
                lastObservedTime = time
            } else {
                lastObservedTime = max(lastObservedTime, time)
            }
            if let activeCue = SpeechTiming.cueIndex(at: time, in: cues) {
                cueCursor = activeCue
            }
            if cues[cueCursor].start <= time,
               readAloudAudioCursorIndex != cues[cueCursor].tokenIndex {
                setReadAloudAudioCursor(cues[cueCursor].tokenIndex)
            }
            try await Task.sleep(for: .milliseconds(30))
        }

        try Task.checkCancellation()
        if let last = cues.last { setReadAloudAudioCursor(last.tokenIndex) }
        readAloudPlayer = nil
        readAloudCues = []
        readAloudLoadedRange = nil
        canRewindReadAloud = false
        updateSystemPlaybackPresentation()
    }

    /// Move the real narration cursor and its canonical reader mirror together.
    /// Preview code never calls this helper, which makes accidental persistence of
    /// a browse target structurally difficult.
    private func setReadAloudAudioCursor(_ index: Int) {
        guard !tokens.isEmpty else { return }
        let clamped = min(max(0, index), tokens.count - 1)
        readAloudAudioCursorIndex = clamped
        currentIndex = clamped
    }

    private func failReadAloud(_ message: String, sessionID: UUID) {
        guard readAloudSessionID == sessionID else { return }
        cancelReadAloudPlayback()
        readAloudStatus = .failed(message)
        bumpRecenter()
        saveProgress()
        readAloudFailureTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self, self.readAloudStatus == .failed(message) else { return }
            self.readAloudStatus = .idle
            self.readAloudFailureTask = nil
        }
    }

    private func cancelReadAloudPlayback() {
        readAloudSessionID = nil
        readAloudSeekID = nil
        readAloudTask?.cancel()
        readAloudTask = nil
        readAloudPrefetchTask?.cancel()
        readAloudPrefetchTask = nil
        readAloudSeekTask?.cancel()
        readAloudSeekTask = nil
        readAloudFailureTask?.cancel()
        readAloudFailureTask = nil
        readAloudPlayer?.stop()
        readAloudPlayer = nil
        readAloudCues = []
        readAloudLoadedRange = nil
        readAloudAudioCursorIndex = nil
        readAloudFollowState = .following
        readAloudSeekError = nil
        readAloudScrubStartIndex = nil
        readAloudScrubMoved = false
        isScrubbing = false
        canRewindReadAloud = false
        resumeReadAloudAfterInterruption = false
        readAloudStatus = .idle
        try? AVAudioSession.sharedInstance().setActive(
            false, options: [.notifyOthersOnDeactivation])
    }

    // MARK: System Now Playing

    /// Register only the commands Skim actually supports. iOS surfaces these on
    /// the Lock Screen, in Control Center, and on connected headphones; unsupported
    /// seek/track controls stay disabled so narration still feels like one focused
    /// reading instrument rather than a generic music player.
    private func configureSystemPlayback() {
        let commands = MPRemoteCommandCenter.shared()

        let playTarget = commands.playCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.readAloudStatus == .paused else { return }
                self.toggleReadAloudPlayback()
            }
            return .success
        }
        remoteCommandTargets.append((commands.playCommand, playTarget))

        let pauseTarget = commands.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.readAloudStatus == .speaking else { return }
                self.toggleReadAloudPlayback()
            }
            return .success
        }
        remoteCommandTargets.append((commands.pauseCommand, pauseTarget))

        let toggleTarget = commands.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self,
                      self.readAloudStatus == .speaking || self.readAloudStatus == .paused
                else { return }
                self.toggleReadAloudPlayback()
            }
            return .success
        }
        remoteCommandTargets.append((commands.togglePlayPauseCommand, toggleTarget))

        let stopTarget = commands.stopCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.stopReadAloud() }
            return .success
        }
        remoteCommandTargets.append((commands.stopCommand, stopTarget))

        commands.skipBackwardCommand.preferredIntervals = [10]
        let rewindTarget = commands.skipBackwardCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.rewindReadAloud10Seconds() }
            return .success
        }
        remoteCommandTargets.append((commands.skipBackwardCommand, rewindTarget))

        commands.nextTrackCommand.isEnabled = false
        commands.previousTrackCommand.isEnabled = false
        commands.skipForwardCommand.isEnabled = false
        commands.skipBackwardCommand.isEnabled = false
        commands.seekForwardCommand.isEnabled = false
        commands.seekBackwardCommand.isEnabled = false
        commands.changePlaybackPositionCommand.isEnabled = false
        commands.changePlaybackRateCommand.isEnabled = false
        updateSystemPlaybackPresentation()
    }

    /// Keep both command availability and Lock Screen metadata aligned with the
    /// same state that drives the in-app transport. No duration is published: the
    /// provider streams narration in prefetched chunks, and a fake per-chunk
    /// scrubber would imply seeking Skim cannot honor.
    private func updateSystemPlaybackPresentation() {
        let commands = MPRemoteCommandCenter.shared()
        commands.playCommand.isEnabled = readAloudStatus == .paused
        commands.pauseCommand.isEnabled = readAloudStatus == .speaking
        commands.togglePlayPauseCommand.isEnabled = readAloudStatus == .speaking
            || readAloudStatus == .paused
        commands.stopCommand.isEnabled = isReadingAloud
        commands.skipBackwardCommand.isEnabled = canRewindReadAloud

        guard isReadingAloud else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }

        let storedTitle = currentTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = storedTitle.flatMap { $0.isEmpty ? nil : $0 } ?? "Reading in Skim"
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: "Skim",
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyPlaybackRate:
                readAloudStatus == .speaking ? readAloudRate : 0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
        ]
        // Pasted text can be private; never donate it as a system suggestion.
        if #available(iOS 18.0, *) {
            info[MPNowPlayingInfoPropertyExcludeFromSuggestions] = true
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    // MARK: Audio interruptions and routes

    /// Calls/Siri pause and conditionally resume spoken audio; unplugging the
    /// active output pauses and stays paused. These are system events, so they do
    /// not fire user-action haptics or dismiss the narration instrument.
    private func configureAudioSessionEvents() {
        let center = NotificationCenter.default
        let interruption = center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            let rawType = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let rawOptions = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt
            Task { @MainActor [weak self] in
                self?.handleAudioInterruption(typeRaw: rawType, optionsRaw: rawOptions)
            }
        }
        audioSessionObservers.append(interruption)

        let route = center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            let rawReason = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            Task { @MainActor [weak self] in
                self?.handleAudioRouteChange(reasonRaw: rawReason)
            }
        }
        audioSessionObservers.append(route)
    }

    private func handleAudioInterruption(typeRaw: UInt?, optionsRaw: UInt?) {
        guard let typeRaw, let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else {
            return
        }
        switch type {
        case .began:
            if isReadingAloud { discardReadAloudPreview(recenter: true) }
            resumeReadAloudAfterInterruption = readAloudStatus == .speaking
            guard resumeReadAloudAfterInterruption else { return }
            readAloudPlayer?.pause()
            readAloudStatus = .paused
            saveProgress()
        case .ended:
            defer { resumeReadAloudAfterInterruption = false }
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsRaw ?? 0)
            guard resumeReadAloudAfterInterruption, options.contains(.shouldResume),
                  readAloudStatus == .paused, let player = readAloudPlayer else { return }
            try? AVAudioSession.sharedInstance().setActive(true)
            player.enableRate = true
            player.rate = Float(readAloudRate)
            if player.play() { readAloudStatus = .speaking }
        @unknown default:
            resumeReadAloudAfterInterruption = false
        }
    }

    private func handleAudioRouteChange(reasonRaw: UInt?) {
        guard let reasonRaw,
              AVAudioSession.RouteChangeReason(rawValue: reasonRaw) == .oldDeviceUnavailable,
              readAloudStatus == .speaking else { return }
        discardReadAloudPreview(recenter: true)
        resumeReadAloudAfterInterruption = false
        readAloudPlayer?.pause()
        readAloudStatus = .paused
        saveProgress()
    }

    private func advance() { advance(past: currentIndex) }

    /// Step to the word after `unitEnd` (the last word of the display unit just
    /// shown), or finish when the unit closed the text.
    private func advance(past unitEnd: Int) {
        if unitEnd < tokens.count - 1 {
            let next = unitEnd + 1
            // Periodic checkpoint (~every 50 words ≈ 5–8s while cruising) so a crash
            // or force-quit mid-read never loses more than a few seconds of position.
            let checkpoint = next / 50 != currentIndex / 50
            currentIndex = next
            if checkpoint { saveProgress() }
        } else {
            finish()
        }
    }

    private func finish() {
        cancelPlayback()
        state = .completed
        haptics.tick(.finish)
        if let store, let id = currentReadId, !tokens.isEmpty {
            try? store.markCompleted(id: id, tokenIndex: tokens.count - 1, completedAt: Date())
        }
        refreshDocumentContinuation()
        refreshRecents()
    }

    /// The review screen's completion thread finished drawing. The finish moment
    /// is two-stage: the heavy tick fires on arrival (`finish()`), and this soft
    /// echo lands with the thread — the haptic and the visual close together.
    func completionThreadLanded() {
        haptics.tick(.finishEcho)
    }

    private func cancelPlayback() {
        playbackTask?.cancel()
        playbackTask = nil
        cancelReadAloudPlayback()
        // Stopping the engine (pause, scrub, background, finish, new load) always
        // ends any auto-start ramp too — it only makes sense while reading forward.
        // Restart-in-place after a flick uses `startPlayback` directly, not this, so
        // a flick leaves the ramp climbing.
        cancelRamp()
        // Same for a re-entry ease: it belongs to the run it started in. The next
        // resume plans its own.
        activeGlide = nil
        glideTokenCount = 0
        // Never leave the canvas stuck mid-breath if the engine stops during one.
        paragraphBreath = false
    }
}
