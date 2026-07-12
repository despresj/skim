import AppKit
import SwiftUI

/// A short-lived confirmation on the reading surface — a speed change, a theme
/// name, a capture tick. Temporary feedback, never permanent chrome.
struct TransientNote: Equatable {
    let id: UUID
    let text: String

    init(_ text: String) {
        self.id = UUID()
        self.text = text
    }
}

/// The Mac reader's state and playback engine. Owns the hold-space state
/// machine over the shared core (`Tokenizer`, `Pacing`, `SpeedBand`,
/// `SpeedRamp`, `ResumeGlide`, `SentenceNavigation`), clipboard import with
/// smart resume, `SkimStore` persistence, and the capture/copy actions.
/// Keyboard events arrive pre-routed from `SummonPanelController`.
@MainActor
final class MacReaderViewModel: ObservableObject {
    @Published private(set) var state: ReaderState = .idle
    @Published private(set) var tokens: [ReadingToken] = []
    /// UTF-16 word-start offsets into the canonical text, by token index — the
    /// durable half of the resume position (survives re-segmentation).
    private var anchors: [Int] = []
    @Published private(set) var index = 0
    /// The user's chosen speed — the ramp may briefly run below it.
    @Published private(set) var band: SpeedBand
    /// What the surface reflects right now: the ramp's live value while
    /// climbing, otherwise `band`. Drives warmth and the speed label.
    @Published private(set) var liveBand: SpeedBand
    @Published private(set) var theme: MacTheme
    @Published private(set) var recents: [ReadItem] = []
    @Published var recentsSelection = 0
    @Published private(set) var note: TransientNote?

    private var store: SkimStore?
    private var currentItem: ReadItem?
    private var playbackTask: Task<Void, Never>?
    private var noteTask: Task<Void, Never>?

    private var pauseBegan: Date?
    private var glide: ResumeGlide?
    private var glideStep = 0
    private var ramp: SpeedRamp?
    private var rampStart: Date?
    private var tokensSincePersist = 0

    /// The exact string the copy-sentence action last placed on the pasteboard,
    /// so the next summon never mistakes Skim's own output for new reading.
    private var lastSelfCopy: String?

    private static let wpmKey = "skim.mac.wpm"

    init() {
        let savedWPM = UserDefaults.standard.integer(forKey: Self.wpmKey)
        let opening = savedWPM > 0 ? SpeedBand.nearest(to: savedWPM) : SpeedBand.cruise
        band = opening
        liveBand = opening
        theme = MacTheme.load()

        do {
            let dir = FileManager.default
                .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Skim", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            store = try SkimStore(path: dir.appendingPathComponent("skim.sqlite").path)
        } catch {
            store = nil // Reading still works; recents and resume just won't persist.
        }
        refreshRecents()
    }

    // MARK: - Derived display values

    var title: String {
        currentItem?.title ?? "Untitled"
    }

    var progress: Double {
        guard tokens.count > 1 else { return 0 }
        return Double(index) / Double(tokens.count - 1)
    }

    var remainingLabel: String {
        guard !tokens.isEmpty else { return "" }
        let secs = ReadTimeEstimate.remainingSeconds(tokens: tokens, from: index, wpm: band.wpm)
        return ReadTimeEstimate.compact(secs)
    }

    var currentWord: String {
        tokens.indices.contains(index) ? tokens[index].text : ""
    }

    var contextWindow: ReadingContext.Window {
        ReadingContext.window(tokens: tokens, index: index, before: 28, after: 14)
    }

    // MARK: - Summon / import

    /// The hotkey ritual: look at the clipboard and do the calm, obvious thing —
    /// resume what's mid-flight, open what's new, or rest idle over recents.
    func summon() {
        if state == .precisionHeld { pause() }
        refreshRecents()

        guard let raw = NSPasteboard.general.string(forType: .string),
              raw != lastSelfCopy,
              let sanitized = ImportedText.sanitize(raw)
        else {
            if currentItem == nil { state = .idle; recentsSelection = 0 }
            return
        }

        importSanitized(sanitized)
    }

    /// Text arriving from the Services menu — the same cleanup/tokenize/resume
    /// pipeline as the clipboard, but never touching the pasteboard: a Service
    /// must not clobber what the user has copied.
    func importServiceText(_ raw: String) {
        if state == .precisionHeld { pause() }
        refreshRecents()
        guard let sanitized = ImportedText.sanitize(raw) else { return }
        importSanitized(sanitized)
    }

    private func importSanitized(_ sanitized: String) {
        // Markdown stripping precedes cleanup (docs/text-cleanup-spec.md): cleanup
        // first would rewrite a markdown link's URL and orphan its label.
        let cleaned = TextCleanup.clean(Markdown.strip(sanitized)).text
        let hash = TextHash.of(cleaned)

        // Same text as the loaded session: leave everything exactly where it is.
        if hash == currentItem?.textHash { return }

        // Seen before: resume an active read where it stopped; a finished one
        // reopens fresh from the top.
        if let known = recents.first(where: { $0.textHash == hash }) {
            load(item: known)
            return
        }

        let now = Date()
        let item = ReadItem(
            title: ReadItem.deriveTitle(from: cleaned),
            body: cleaned,
            source: .manual,
            textHash: hash,
            wordCount: Tokenizer.tokenize(cleaned).count,
            createdAt: now,
            updatedAt: now
        )
        try? store?.upsertReadItem(item)
        load(item: item)
        refreshRecents()
    }

    /// Load a stored read: active ones land paused on their word (context
    /// visible, glide armed), finished or fresh ones park ready at the top.
    func load(item: ReadItem) {
        stopPlayback()
        let result = Ledger.tokenize(item.body)
        let toks = result.readingTokens
        guard !toks.isEmpty else { return }

        currentItem = item
        tokens = toks
        anchors = result.anchors
        band = SpeedBand.nearest(to: item.lastWpm)
        liveBand = band

        // A position saved by a different segmentation version resumes by its
        // character offset (the durable anchor), not by its stale token index.
        let savedIndex: Int
        if item.tokenizerVersion != Ledger.segmentationVersion, item.lastCharOffset >= 0 {
            savedIndex = PositionReconciler.tokenIndex(nearestTo: item.lastCharOffset, anchors: result.anchors)
        } else {
            savedIndex = item.lastTokenIndex
        }
        let resumable = item.status == .active && savedIndex > 0
        // A resume across summons lands at the start of the saved *sentence* —
        // re-entry begins where the mind was, not mid-thought — with the soft
        // landing ease pre-armed for the first hold. The sentence landing already
        // rewinds, so the pause-driven 3-word back-step is not applied on top.
        index = resumable
            ? SentenceNavigation.replayTarget(tokens: toks, from: min(savedIndex, toks.count - 1))
            : 0
        state = resumable ? .paused : .ready
        pauseBegan = nil
        glide = resumable ? ResumeGlide.landing() : nil
        glideStep = 0
        ramp = nil
    }

    // MARK: - Hold-space playback

    func holdBegan() {
        switch state {
        case .ready:
            if index == 0 {
                ramp = SpeedRamp(
                    fromWPM: SpeedRamp.gentleStartWPM,
                    toWPM: band.wpm,
                    duration: SpeedRamp.gentleStartDuration
                )
                rampStart = Date()
            }
            glide = nil
            beginAdvancing()
        case .paused:
            let pauseDuration = pauseBegan.map { Date().timeIntervalSince($0) } ?? 0
            if let plan = ResumeGlide.plan(pauseDuration: pauseDuration) {
                index = max(0, index - plan.backStep)
                glide = plan
                glideStep = 0
            }
            beginAdvancing()
        case .completed:
            restart()
            beginAdvancing()
        case .idle, .precisionHeld, .cruisePlaying:
            break
        }
    }

    func holdEnded() {
        guard state == .precisionHeld else { return }
        pause()
    }

    private func beginAdvancing() {
        state = .precisionHeld
        playbackTask?.cancel()
        playbackTask = Task { [weak self] in
            while let self, !Task.isCancelled, self.state == .precisionHeld {
                let seconds = self.currentTokenSeconds()
                try? await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
                guard !Task.isCancelled, self.state == .precisionHeld else { return }
                self.advance()
            }
        }
    }

    private func currentTokenSeconds() -> Double {
        guard tokens.indices.contains(index) else { return 0.05 }
        let effective = effectiveBand()
        if liveBand != effective { liveBand = effective }
        var seconds = Pacing.secondsPerToken(band: effective, multiplier: tokens[index].delayMultiplier,
                                             boundary: tokens[index].boundary)
        if let glide { seconds *= glide.multiplier(atToken: glideStep) }
        return seconds
    }

    private func effectiveBand() -> SpeedBand {
        guard let ramp, let rampStart, ramp.isClimbing else { return band }
        let elapsed = Date().timeIntervalSince(rampStart)
        if elapsed >= ramp.duration {
            self.ramp = nil
            return band
        }
        return ramp.band(at: elapsed)
    }

    private func advance() {
        glideStep += 1
        guard index < tokens.count - 1 else {
            complete()
            return
        }
        index += 1
        tokensSincePersist += 1
        if tokensSincePersist >= 8 {
            persistPosition()
            tokensSincePersist = 0
        }
    }

    private func pause() {
        stopPlayback()
        state = .paused
        pauseBegan = Date()
        liveBand = band
        persistPosition()
    }

    private func complete() {
        stopPlayback()
        state = .completed
        liveBand = band
        if let item = currentItem {
            try? store?.markCompleted(id: item.id, tokenIndex: index, completedAt: Date())
            currentItem?.status = .completed
            refreshRecents()
        }
    }

    private func restart() {
        index = 0
        glide = nil
        ramp = SpeedRamp(
            fromWPM: SpeedRamp.gentleStartWPM,
            toWPM: band.wpm,
            duration: SpeedRamp.gentleStartDuration
        )
        rampStart = Date()
        if var item = currentItem {
            item.status = .active
            item.completedAt = nil
            item.updatedAt = Date()
            currentItem = item
            try? store?.upsertReadItem(item)
        }
    }

    private func stopPlayback() {
        playbackTask?.cancel()
        playbackTask = nil
    }

    // MARK: - Navigation

    func flickBack() {
        guard !tokens.isEmpty else { return }
        index = SentenceNavigation.replayTarget(tokens: tokens, from: index)
        if state == .precisionHeld {
            glide = ResumeGlide.landing()
            glideStep = 0
        } else if state == .completed {
            state = .paused
            pauseBegan = Date()
        }
        haptic()
    }

    func flickForward() {
        guard !tokens.isEmpty, state != .completed else { return }
        index = SentenceNavigation.skipTarget(tokens: tokens, from: index)
        if state == .precisionHeld {
            glide = ResumeGlide.landing()
            glideStep = 0
        }
        haptic()
    }

    func arrowUp() {
        if state == .idle {
            guard !recents.isEmpty else { return }
            recentsSelection = max(0, recentsSelection - 1)
            return
        }
        changeBand(band.faster())
    }

    func arrowDown() {
        if state == .idle {
            guard !recents.isEmpty else { return }
            recentsSelection = min(recents.count - 1, recentsSelection + 1)
            return
        }
        changeBand(band.slower())
    }

    private func changeBand(_ new: SpeedBand) {
        guard new != band else {
            show(note: "\(band.label) · \(band.wpm)")
            return
        }
        band = new
        liveBand = new
        ramp = nil // The hand on the throttle overrides the opening ramp.
        UserDefaults.standard.set(new.wpm, forKey: Self.wpmKey)
        show(note: "\(new.label) · \(new.wpm)")
        haptic()
    }

    // MARK: - Actions

    func enterPressed() {
        switch state {
        case .idle:
            guard recents.indices.contains(recentsSelection) else { return }
            load(item: recents[recentsSelection])
        case .paused, .completed:
            capture()
        case .ready, .precisionHeld, .cruisePlaying:
            break
        }
    }

    /// The signature Mac goodie: flick the current sentence into the captures
    /// file. Reading that leaves a plain-text artifact.
    func capture() {
        let sentence = ReadingContext.sentence(tokens: tokens, at: index)
        guard !sentence.isEmpty else { return }
        do {
            try CaptureFile.append(sentence: sentence, sourceTitle: title)
            show(note: "captured ✓")
            haptic()
        } catch {
            show(note: "capture failed")
        }
    }

    func copyCurrentSentence() {
        guard state == .paused || state == .completed else { return }
        let sentence = ReadingContext.sentence(tokens: tokens, at: index)
        guard !sentence.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(sentence, forType: .string)
        lastSelfCopy = sentence
        show(note: "copied")
        haptic()
    }

    func cycleTheme() {
        theme = theme.next()
        theme.save()
        show(note: theme.displayName)
    }

    // MARK: - Panel lifecycle

    func panelWillHide() {
        if state == .precisionHeld { pause() }
        persistPosition()
    }

    func persistPosition() {
        guard let item = currentItem, !tokens.isEmpty else { return }
        try? store?.updatePosition(
            id: item.id,
            tokenIndex: index,
            wpm: band.wpm,
            readingHand: "right",
            charOffset: index < anchors.count ? anchors[index] : -1,
            tokenizerVersion: Ledger.segmentationVersion,
            updatedAt: Date()
        )
    }

    // MARK: - Helpers

    private func refreshRecents() {
        recents = (try? store?.recentReads(limit: 5)) ?? []
        recentsSelection = min(recentsSelection, max(0, recents.count - 1))
    }

    private func show(note text: String) {
        note = TransientNote(text)
        noteTask?.cancel()
        noteTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 950_000_000)
            guard !Task.isCancelled else { return }
            self?.note = nil
        }
    }

    /// Trackpad tap — the Mac cousin of the iPhone's haptic confirmations.
    /// Silent no-op on Macs without a Force Touch trackpad.
    private func haptic() {
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
    }
}
