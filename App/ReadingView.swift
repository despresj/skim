import SwiftUI
import UIKit

/// The sacred reading surface. Almost nothing on screen: the current word riding
/// high on its pivot, a tiny progress line, and a thumb rail you hold to read and
/// steer like a joystick — slide up/down for speed, ←/→ to scrub your place.
struct ReadingView: View {
    let viewModel: ReaderViewModel
    let ideas: IdeasViewModel

    /// Whether the Ideas scratchpad sheet is up.
    @State private var showingIdeas = false

    /// Briefly true after a copy from the overflow menu — drives the "Copied" pill.
    @State private var showCopied = false

    /// True once the active word has scrolled out of the Threadline comfort band —
    /// fed up from `Threadline`, drives the "Current word" recenter pill.
    @State private var offCenter = false

    /// Whether the recenter pill shows its "Current word" label — true when it first
    /// appears, then collapses to icon-only after a beat to stay calm.
    @State private var recenterExpanded = false

    /// The Export Questions sheet for the current read, built lazily so it captures
    /// the read's text, title, and current WPM at the moment it opens.
    @State private var exportVM: ExportViewModel?

    /// The PDF source is deliberately opt-in chrome: a quiet page chip appears
    /// only while parked, then opens the native Source Lens without crowding the
    /// RSVP instrument while words are advancing.
    @State private var showingSourceLens = false

    /// Defaults key for the one-time gesture coaching flag.
    private static let hintsSeenKey = "skim.hasSeenGestureHints"

    /// First-run gesture coaching. Read once from defaults so it appears on the
    /// very first reader entry, then is dismissed for good. It teaches, it doesn't
    /// gate: a deep-link/file import keeps streaming underneath while it's up.
    @State private var showGestureHints = !UserDefaults.standard.bool(forKey: ReadingView.hintsSeenKey)

    /// Honor Reduce Motion: warmth still *changes* color with speed, but the
    /// crossfade is dropped so nothing animates or pulses. Color never carries the
    /// speed alone — the dial's label and WPM always state it.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Width (points) of the **Gauge Control Zone** — the reserved vertical strip on
    /// the reading-hand edge that owns the gauge, its halo, and all speed steering
    /// (slide/flick). One source of truth so the three things that must agree do:
    /// the text never enters it, steering only fires inside it, and threadline
    /// scrolling only fires outside it. Covers the ~80pt dial + halo + touch +
    /// breathing room. Mirrors to the leading edge in left-hand mode.
    private let gaugeZoneWidth: CGFloat = 118


    /// Vertical travel (points) that spans the entire speed range, so the full
    /// slow→fast sweep is reachable in one comfortable thumb slide no matter how
    /// many bands there are (the per-band step is derived from this and the band
    /// count, rather than a fixed step that gets unreachable as bands multiply).
    private let slideSpan: CGFloat = 240

    /// Movement (points) from the gesture origin before any axis commits. Inside
    /// it the thumb is "neutral" — just holding/reading — which keeps a steady
    /// press from drifting the speed or scrubbing.
    private let deadzone: CGFloat = 18

    /// Horizontal travel (points) per word while a press scrubs the reading
    /// position. Relative to where the scrub committed, so a sideways slide nudges
    /// the place word by word (~50 words across a phone-width sweep). Tune on device.
    private let scrubPointsPerWord: CGFloat = 6

    /// How long the thumb must rest on the surface before a precision read engages.
    /// This is the whole "tap ≠ hold" boundary: a tap lifts before this elapses
    /// and resolves as a tap (Cruise on/off), while a deliberate hold
    /// crosses it and starts reading. Unhurried taps on glass routinely last
    /// 150–200 ms, so the boundary sits above that: at the old 0.12 s an ordinary
    /// tap started a read (haptic tick, state flip to paused) and could swallow
    /// the second tap of a double tap (`TapGestureUITests`). Tune on device; the
    /// rail's *steering* (slide/scrub) is not gated — only the read-start is.
    private let minHoldToRead: Double = ReaderGestures.holdToReadDelay

    /// The longest press that can still resolve as a tap when its hold timer has
    /// already fired (see `dispatchSurfaceTap`). Longer presses are real holds.
    private static let maxTapDuration: TimeInterval = 0.5


    /// Opt-in gesture-zone debug instrumentation. Set the `SKIM_GESTURE_DEBUG`
    /// env var (Xcode scheme) to tint the rail/canvas hit zones and log which zone
    /// received each tap. Never on in a normal run — purely a development aid.
    private static let gestureDebug =
        ProcessInfo.processInfo.environment["SKIM_GESTURE_DEBUG"] != nil

    // Live gesture state for the axis-locked joystick.
    @State private var gestureActive = false
    @State private var speedBaseline = 0
    @State private var axis: DragAxis?
    /// True only while the thumb is actively turning the dial (a committed vertical
    /// rail steer). Drives the dial's live readout/glow so a speed change shows its
    /// numbers as feedback even mid-cruise, then quiets again on release.
    @State private var adjustingSpeed = false
    /// The reader's state when the current surface gesture began. Lets a hold
    /// behave differently mid-cruise (no precision read) than from a resting state
    /// (grab the wheel and read).
    @State private var gestureStartState: ReaderState = .ready

    /// Which zone the current surface gesture *started* in. Purely diagnostic now —
    /// hold, tap, and steering are all global — kept so the SKIM_GESTURE_DEBUG log
    /// still names where each press landed.
    @State private var gestureStartZone: GestureZone = .canvas

    // MARK: Paused-Threadline gesture arbitration (band owns its own touches)
    //
    // The paused Threadline is a front interactive layer whose UITextView owns its
    // pan (native momentum scroll), a long-press (hold-to-read), and a double-tap
    // (Cruise). So when a press *begins inside the band*, the global surface gesture
    // yields entirely — it never double-handles those touches.

    /// A press that began inside the paused Threadline band: the band's own UIKit
    /// recognizers own it, so the surface gesture yields (no hold, no steer).
    @State private var yieldToThreadline = false
    /// A read that was started by a hold *inside* the Threadline band. Keeps the
    /// band layer mounted through the hold so its long-press `.ended` can pause,
    /// even though the reader has left `.paused`.
    @State private var holdStartedInThreadline = false

    /// Fade level for the flick confirmation. Snapped to 1 on each jump, then
    /// eased back to 0 — so the label flashes and dissolves without lingering.
    @State private var navFlashOpacity: Double = 0

    /// The pending "begin precision read" timer for the current rail press. Armed
    /// on touch-down (from a resting state) and fired only once the thumb has
    /// rested past `minHoldToRead`; cancelled when a sideways scrub commits (the
    /// scrub re-arms it while the finger rests) or the press lifts early — so a
    /// tap never starts a read. `nil` when no read is pending.
    @State private var holdReadTask: Task<Void, Never>?

    /// Rolling tail of gesture-zone debug lines, shown in the corner overlay when
    /// `gestureDebug` is on. Empty (and unused) in a normal run.
    @State private var debugLog: [String] = []

    private enum DragAxis { case vertical, horizontal }

    private var isHolding: Bool { viewModel.state == .precisionHeld }
    private var leftHanded: Bool { viewModel.isLeftHanded }

    /// The reader's mode as the gauge presents it — the gauge is the single source of
    /// truth for speed *and* reading mode (there's no separate top-center indicator).
    /// `.paused` covers both rest states (ready/paused); idle/completed never show the
    /// gauge so they fold in harmlessly.
    private var gaugeState: GaugeState {
        switch viewModel.state {
        case .precisionHeld: return .manual
        case .cruisePlaying: return .cruise
        default:             return .paused
        }
    }

    /// The dial's lit (vermillion, engaged) look: on while actually reading — a precision
    /// hold or cruise — and while the thumb is turning the dial; dim and calm at rest.
    private var dialIsActive: Bool { gaugeState != .paused || adjustingSpeed }

    /// Gauge-halo energy (0…1) by mode — brightness only, never footprint (see
    /// `ReadingWarmth`). Cruise burns warmest (committed autopilot), a held thumb
    /// sits between, parked is a faint hint; turning the dial briefly lifts it so
    /// the instrument reads as "adjusting."
    private var auraIntensity: Double {
        if viewModel.isCruising { return 1.0 }
        // A held thumb clearly lights the gauge — this localized halo is now the
        // primary "you are holding to read" signal (the wide edge wash is gone).
        if viewModel.isHoldingToRead || adjustingSpeed { return 0.85 }
        return 0.4
    }

    // MARK: Gesture model
    //
    // One large reading surface, no hidden left/right zones. A single full-surface
    // `readingSurfaceGestureLayer` owns the basic actions everywhere; the thumb rail
    // only *adds* steering. Every explicit control is drawn *above* the surface
    // layer, so the front-most-wins hit test lets each consume its own touch first:
    //
    //   1. Reading surface — the whole open canvas (`readingSurfaceGestureLayer`).
    //      Press-and-hold anywhere → read; release → pause; double tap → toggle
    //      Cruise; single tap → brake *only while cruising*. All global and
    //      side-independent — left, center, right, the active word, the context
    //      strip all behave the same.
    //   2. Gauge Control Zone — the reading-hand `gaugeZoneWidth` strip (drawn by
    //      `controlZone`, but non-interactive). It owns the gauge + halo as a
    //      *display*; steering is global now — slide→speed and sideways→scrub fire
    //      from a press anywhere on the surface, same as hold/tap. The text column
    //      still ends where this strip begins so prose never runs under the dial,
    //      and threadline scrolling still never starts here (the paused band owns
    //      its own touches).
    //   3. Utility controls — settings/export/lightbulb, back chevron, scrubber,
    //      new-text chip. Each consumes only its own tap; none leak to the surface
    //      because each sits above the surface layer and intercepts first.
    //
    // Run with SKIM_GESTURE_DEBUG set to see these zones tinted and logged.
    var body: some View {
        GeometryReader { geo in
            ZStack {
                ReadingCanvas()

                if !viewModel.isReadingAloud {
                    ReadingWarmth(warmth: viewModel.speedWarmth, leftHanded: leftHanded,
                                  intensity: auraIntensity)

                    topContent(height: geo.size.height, width: geo.size.width)
                }

                bottomContent(height: geo.size.height)

                if !viewModel.isReadingAloud {
                    readingSurfaceGestureLayer(size: geo.size)
                }

                pausedThreadlineLayer(size: geo.size)

                if !viewModel.isReadingAloud {
                    navFlashLayer

                    controlZone(width: gaugeZoneWidth)

                    recenterButton
                }

                topBar

                copiedPill

                readAloudPill

                // Front-most so its drag strip wins over the thumb rail where they
                // overlap at the foot of the screen.
                scrubberLayer

                readAloudPreviewControls

                // Narration is operated from a thumb-friendly transport dock,
                // above the progress line and in front of surface gestures.
                readAloudControls

                // Dev-only zone visualizer. Never hit-testable, so it can sit on
                // top without ever changing which layer owns a touch.
                gestureDebugOverlay(railWidth: gaugeZoneWidth)

                // Topmost of all: one-time gesture coaching, above even the
                // scrubber so its dimmed backdrop covers the whole surface.
                if showGestureHints {
                    GestureHintsOverlay(onDismiss: dismissGestureHints)
                        .transition(.opacity)
                }
            }
            // One source of truth for the warmth crossfade: when the band changes,
            // every speed-driven color (glow, rail, dial, pivot, progress) eases
            // together over a beat. Keyed on `speedWarmth` so a stray word advance
            // never animates color — only an actual speed change does. Dropped
            // under Reduce Motion: the colors snap instead.
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25),
                       value: viewModel.speedWarmth)
            // The Ideas scratchpad. Opening pauses cruise; closing resumes it only
            // if it was On — the reading position is never lost either way.
            .sheet(isPresented: $showingIdeas, onDismiss: { viewModel.overlayDismissed() }) {
                IdeasView(ideas: ideas, capture: { viewModel.ideaCapture })
            }
            // Settings is presented at the app level (ContentView), outside the
            // theme identity boundary — `openSettings()` just asks the view model.
            // Export is an action on the current read. Opening it already paused any
            // cruise; it stays paused on dismiss (no auto-resume), so there's no
            // overlay resume hook here.
            .sheet(item: $exportVM) { vm in
                ExportView(viewModel: vm)
            }
            .sheet(isPresented: $showingSourceLens) {
                if let source = viewModel.pdfSourceContext {
                    ReaderSourceLensView(
                        context: source,
                        viewModel: viewModel,
                        onDismiss: { showingSourceLens = false })
                }
            }
        }
    }

    // MARK: Top navigation bar (‹ Reads · overflow menu)

    /// The Reader's top chrome: navigation at the top-left (`‹ Reads`), tools tucked
    /// into a top-right overflow menu. Fixed corners — not mirrored by reading hand,
    /// because this is app navigation and it rides above the Threadline band. Fades
    /// on the shared pause-chrome gate: present while parked, gone during hold-to-read
    /// and Cruise, so the active word is never crowded.
    private var topBar: some View {
        HStack(spacing: 0) {
            backToReads
            Spacer(minLength: 0)
            sourcePageChip
                .padding(.trailing, 8)
            overflowMenu
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .opacity(viewModel.shouldShowPauseChrome ? 1 : 0)
        .allowsHitTesting(viewModel.shouldShowPauseChrome)
        .animation(.easeOut(duration: 0.22), value: viewModel.shouldShowPauseChrome)
    }

    @ViewBuilder
    private var sourcePageChip: some View {
        if !viewModel.isReadingAloud, let source = viewModel.pdfSourceContext {
            Button { showingSourceLens = true } label: {
                HStack(spacing: 5) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.system(size: 12, weight: .semibold))
                    Text("p. \(source.pageIndex + 1)")
                        .font(.system(size: 13, weight: .semibold))
                        .monospacedDigit()
                }
                .foregroundStyle(Color.readingAccent)
                .padding(.horizontal, 12)
                .frame(height: 44)
                .background(Color.readingSurface.opacity(0.78), in: Capsule())
                .overlay(Capsule().stroke(Color.readingBorder, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Show PDF source, page \(source.pageIndex + 1)")
            .accessibilityIdentifier("reader.pdf-source-chip")
        }
    }

    /// App navigation back to the Reads/Recents shelf. `clearText()` saves progress
    /// (the read stays resumable) and re-offers the resume candidate, so this lands
    /// on the shelf — navigation, not a reading control.
    private var backToReads: some View {
        Button {
            dbg("nav tap: reads")
            viewModel.clearText()
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 15, weight: .semibold))
                Text("Reads")
                    .font(.system(size: 16, weight: .medium))
            }
            .foregroundStyle(Color.readingMuted)
            .padding(.leading, 11)
            .padding(.trailing, 15)
            .frame(height: 44)
            .background(Color.readingSurface.opacity(0.7), in: Capsule())
            .overlay(Capsule().stroke(Color.readingBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Back to Reads")
    }

    /// Tools, tucked behind a single `…` so they never sit on the reading surface.
    /// Native menu styling; each item carries its icon. Settings/Export/Ideas reuse
    /// the existing helpers (cruise pause-on-open etc. unchanged); Copy copies the
    /// full read with a haptic + the "Copied" pill; Gesture tips re-shows the hints.
    private var overflowMenu: some View {
        Menu {
            if viewModel.canReadAloud {
                Button { viewModel.toggleReadAloud() } label: {
                    Label(viewModel.isReadingAloud ? "Stop read aloud" : "Read aloud (AI voice)",
                          systemImage: viewModel.isReadingAloud ? "stop.fill" : "waveform")
                }
            }
            Button { openSettings() } label: { Label("Settings", systemImage: "gearshape") }
            Button { openExport() } label: { Label("Export video", systemImage: "film.fill") }
            Button { openIdeas() } label: { Label("Add idea", systemImage: "lightbulb") }
            Button { copyText() } label: { Label("Copy text", systemImage: "doc.on.doc") }
            Button { showGestureTips() } label: { Label("Gesture tips", systemImage: "questionmark.circle") }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color.readingMuted)
                .frame(width: 44, height: 44)
                .background(Color.readingSurface.opacity(0.7), in: Circle())
                .overlay(Circle().stroke(Color.readingBorder, lineWidth: 1))
        }
        .accessibilityLabel("More")
    }

    /// A brief, calm "Copied" confirmation — the same translucent pill family as the
    /// flick flash, centered so it clears the high active word. Never hit-testable.
    @ViewBuilder
    private var copiedPill: some View {
        if showCopied {
            HStack(spacing: 6) {
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .bold))
                Text("Copied")
                    .font(.system(size: 14, weight: .semibold))
            }
            .foregroundStyle(Color.readingForeground)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color.readingSurface.opacity(0.92), in: Capsule())
            .overlay(Capsule().stroke(Color.readingBorder, lineWidth: 1))
            .transition(.opacity)
            .allowsHitTesting(false)
        }
    }

    /// Network preparation and failures need a small acknowledgement; once audio
    /// starts, the moving word + Threadline tracker are the status indicator.
    @ViewBuilder
    private var readAloudPill: some View {
        switch viewModel.readAloudStatus {
        case .preparing:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small).tint(Color.readingAccent)
                Text("Preparing AI voice…")
                    .font(.system(size: 14, weight: .semibold))
            }
            .foregroundStyle(Color.readingForeground)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Color.readingSurface.opacity(0.94), in: Capsule())
            .overlay(Capsule().stroke(Color.readingBorder, lineWidth: 1))
            .allowsHitTesting(false)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.circle")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.readingForeground)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(Color.readingSurface.opacity(0.94), in: Capsule())
                .overlay(Capsule().stroke(Color.readingBorder, lineWidth: 1))
                .padding(.horizontal, 24)
                .allowsHitTesting(false)
        case .idle, .speaking, .paused:
            EmptyView()
        }
    }

    /// A temporary voice instrument, present only while narration is engaged. It
    /// keeps the sacred surface quiet: one low capsule, a terse rate rocker, and
    /// one unmistakable transport target. The transport sits nearest the selected
    /// reading hand; preparing swaps its glyph to cancel.
    @ViewBuilder
    private var readAloudControls: some View {
        if viewModel.isReadingAloud {
            HStack(spacing: 0) {
                if leftHanded {
                    readAloudTransportButton
                    readAloudDivider
                    readAloudRewindButton
                }

                readAloudRateRocker

                if !leftHanded {
                    readAloudRewindButton
                    readAloudDivider
                    readAloudTransportButton
                }
            }
            .padding(4)
            .background(Color.readingSurface.opacity(0.94), in: Capsule())
            .overlay(Capsule().stroke(Color.readingBorder, lineWidth: 1))
            .shadow(color: Color.black.opacity(0.1), radius: 12, y: 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .padding(.bottom, 58)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .animation(.easeOut(duration: 0.2), value: viewModel.isReadingAloud)
        }
    }

    /// Forgiving narration seek: the progress thumb previews prose first, then the
    /// reader chooses which position moves. A manual prose scroll needs only the
    /// one-tap route back to the media clock.
    @ViewBuilder
    private var readAloudPreviewControls: some View {
        if viewModel.isReadingAloud, readAloudPreviewBarIsVisible {
            Group {
                if viewModel.isReadAloudSeeking {
                    HStack(spacing: 10) {
                        ProgressView()
                            .controlSize(.small)
                            .tint(Color.readingAccent)
                        Text("Jumping to audio…")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color.readingForeground)
                        Spacer(minLength: 8)
                        backToCurrentAudioButton
                    }
                    .padding(.leading, 14)
                    .padding(.trailing, 4)
                    .padding(.vertical, 4)
                    .accessibilityIdentifier("reader.read-aloud-seeking")
                } else if viewModel.showsReadAloudPreviewActions {
                    VStack(spacing: 5) {
                        if let error = viewModel.readAloudSeekError {
                            Text(error)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Color.readingAccent)
                                .lineLimit(1)
                                .padding(.horizontal, 10)
                        }
                        HStack(spacing: 4) {
                            Button { viewModel.jumpReadAloudToPreview() } label: {
                                Text(viewModel.readAloudSeekError == nil
                                     ? "Jump audio here" : "Retry jump")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(Color.readingBackground)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .background(Color.readingAccent, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("reader.read-aloud-jump")
                            .accessibilityHint("Moves narration to the previewed text")

                            backToCurrentAudioButton
                        }
                        .padding(4)
                    }
                } else {
                    backToCurrentAudioButton
                        .padding(4)
                }
            }
            .background(Color.readingSurface.opacity(0.96), in: RoundedRectangle(
                cornerRadius: 25, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 25, style: .continuous)
                .stroke(Color.readingBorder, lineWidth: 1))
            .shadow(color: Color.black.opacity(0.08), radius: 10, y: 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .padding(.horizontal, 24)
            .padding(.bottom, 118)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private var backToCurrentAudioButton: some View {
        Button { viewModel.returnToReadAloudCursor() } label: {
            Label("Back to current", systemImage: "scope")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.readingForeground)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("reader.read-aloud-back-current")
        .accessibilityHint("Returns the text to the word currently playing")
    }

    private var readAloudRateRocker: some View {
        HStack(spacing: 0) {
            readAloudRateButton(
                title: "Slower",
                systemImage: "minus",
                enabled: viewModel.canSlowReadAloud,
                action: viewModel.slowerReadAloud)

            Button { viewModel.resetReadAloudRate() } label: {
                Text(viewModel.readAloudRateLabel)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color.readingForeground)
                    .contentTransition(.numericText())
                    .frame(width: 54, height: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("reader.read-aloud-rate")
            .accessibilityLabel("Reset narration speed")
            .accessibilityValue(viewModel.readAloudRateLabel)
            .accessibilityHint("Returns narration to one times speed")

            readAloudRateButton(
                title: "Faster",
                systemImage: "plus",
                enabled: viewModel.canSpeedReadAloud,
                action: viewModel.fasterReadAloud)
        }
        .frame(height: 48)
    }

    private var readAloudDivider: some View {
        Rectangle()
            .fill(Color.readingBorder)
            .frame(width: 1, height: 24)
            .padding(.horizontal, 5)
            .allowsHitTesting(false)
    }

    private var readAloudTransportButton: some View {
        Button { viewModel.toggleReadAloudPlayback() } label: {
            Image(systemName: readAloudTransportIcon)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Color.readingBackground)
                .frame(width: 48, height: 48)
                .background(Color.readingForeground, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("reader.read-aloud-toggle")
        .accessibilityLabel(readAloudTransportLabel)
        .accessibilityValue(viewModel.readAloudRateLabel)
    }

    private var readAloudRewindButton: some View {
        Button { viewModel.rewindReadAloud10Seconds() } label: {
            Image(systemName: "gobackward.10")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color.readingForeground.opacity(
                    viewModel.canRewindReadAloud ? 0.78 : 0.22))
                .frame(width: 46, height: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!viewModel.canRewindReadAloud)
        .accessibilityIdentifier("reader.read-aloud-back-10")
        .accessibilityLabel("Back 10 seconds")
        .accessibilityHint("Replays the previous ten seconds of narration")
    }

    private func readAloudRateButton(
        title: String,
        systemImage: String,
        enabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.readingForeground.opacity(enabled ? 0.72 : 0.22))
            .frame(width: 44, height: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityIdentifier("reader.read-aloud-\(title.lowercased())")
        .accessibilityLabel(title + " narration")
        .accessibilityValue(viewModel.readAloudRateLabel)
    }

    private var readAloudTransportIcon: String {
        switch viewModel.readAloudStatus {
        case .preparing: "xmark"
        case .speaking: "pause.fill"
        case .paused: "play.fill"
        case .idle, .failed: "play.fill"
        }
    }

    private var readAloudTransportLabel: String {
        switch viewModel.readAloudStatus {
        case .preparing: "Cancel narration"
        case .speaking: "Pause narration"
        case .paused: "Resume narration"
        case .idle, .failed: "Play narration"
        }
    }

    /// Pause a running cruise (the read shouldn't advance behind the sheet), then
    /// open Export for the current read — its prose, saved title, and current speed.
    /// We deliberately don't auto-resume on dismiss: the safe default is to stay put.
    private func openExport() {
        dbg("control tap: export")
        if viewModel.state == .cruisePlaying { viewModel.pauseCruise() }
        if viewModel.isReadingAloud { viewModel.stopReadAloud() }
        exportVM = ExportViewModel(
            text: viewModel.reviewText,
            title: viewModel.currentTitle ?? "",
            wpm: viewModel.wpm)
    }

    private func openIdeas() {
        dbg("control tap: ideas")
        viewModel.overlayPresented()
        showingIdeas = true
    }

    /// Copy the full read text from the overflow menu: the haptic fires in the view
    /// model; this flashes the brief centered "Copied" pill (the menu has already
    /// closed, so confirmation lives on the surface, not a button).
    private func copyText() {
        dbg("menu tap: copy")
        viewModel.copyCurrentText()
        withAnimation(.easeOut(duration: 0.2)) { showCopied = true }
        Task {
            try? await Task.sleep(for: .seconds(1))
            withAnimation(.easeOut(duration: 0.35)) { showCopied = false }
        }
    }

    /// Re-show the one-time gesture coaching on demand from the menu.
    private func showGestureTips() {
        dbg("menu tap: gesture tips")
        withAnimation(.easeOut(duration: 0.22)) { showGestureHints = true }
    }

    private func openSettings() {
        dbg("control tap: settings")
        viewModel.presentSettings()
    }

    /// Bank the "seen" flag so the coaching never returns, and fade it out.
    private func dismissGestureHints() {
        UserDefaults.standard.set(true, forKey: Self.hintsSeenKey)
        withAnimation(.easeOut(duration: 0.22)) { showGestureHints = false }
    }

    // MARK: Word (rides high, anchored on the reading-hand side)

    private func topContent(height: CGFloat, width: CGFloat) -> some View {
        VStack(spacing: 0) {
            Group {
                if let latex = viewModel.currentLatexSpan {
                    LatexHero(
                        span: latex,
                        containerWidth: width,
                        sizeScale: viewModel.focusSize.scale)
                } else {
                    PivotWord(word: viewModel.currentDisplayText ?? "",
                              anchorX: SkimLayout.readerPivotAnchor(for: width),
                              containerWidth: width,
                              warmth: viewModel.speedWarmth,
                              contentWordLength: viewModel.currentDisplayContentLength,
                              sizeScale: viewModel.focusSize.scale)
                }
            }
                .accessibilityElement(children: .ignore)
                .accessibilityIdentifier("reader.active-word")
                .accessibilityLabel(viewModel.currentDisplayText ?? "")
                .accessibilityValue(viewModel.currentLatexSpan == nil ? "" : "Typeset math")
                // Unit changes: word mode keeps its hard cut (at word cadence a
                // fade would smear), but phrase units hold long enough that the
                // cut reads as a flash — so they arrive on a breath-short
                // crossfade instead. Reduce Motion keeps the hard cut everywhere.
                .id(viewModel.currentDisplayIdentity)
                .transition(.opacity)
                .animation(viewModel.phraseReading && !reduceMotion
                           ? .easeOut(duration: 0.08) : nil,
                           value: viewModel.currentIndex)
                // The paragraph breath: the word clears for a beat at a paragraph
                // break, so the new paragraph opens on a fresh inhale.
                .opacity(viewModel.paragraphBreath ? 0 : 1)
                .animation(.easeOut(duration: 0.12), value: viewModel.paragraphBreath)
                // Drop into a deliberate upper focal zone — clearly off the
                // status bar / Dynamic Island, so the hero word reads as placed,
                // not stranded in the corner, and holds a repeatable spot.
                .padding(.top, height * 0.25)
            Spacer(minLength: 0)
        }
    }

    // MARK: Context strip + progress (foot of the screen)

    /// The context strip belongs to the *resting* surface — shown at the ready and
    /// when paused (a scrub holds the reader paused, so it stays up and re-anchors
    /// as you drag). It is deliberately gone during an active hold or cruise: while
    /// words actually stream, the focal pivot word is the whole surface, and a
    /// paragraph re-flowing at the foot would only add motion and compete. Hidden on
    /// the completion screen and when nothing's loaded.
    private var showsContext: Bool { viewModel.shouldShowContext }

    /// Any live reading session (not idle/completed). Keeps the progress scrubber
    /// present and seekable even while cruising — where the context strip itself is
    /// hidden, the scrubber shouldn't disappear with it.
    private var inSession: Bool {
        viewModel.hasText &&
        (viewModel.state == .ready || viewModel.state == .precisionHeld ||
         viewModel.state == .paused || viewModel.state == .cruisePlaying)
    }

    private func bottomContent(height: CGFloat) -> some View {
        VStack(spacing: 0) {
            Spacer()
            // The context lives *behind* the gesture surface and never takes touches
            // (`.allowsHitTesting(false)` below), so the reader owns every tap/hold —
            // no dead zones. At rest (`.ready`) it's the calm static band; when paused
            // it's the taller auto-centered Threadline. Both sit in a simple reserved
            // column (no text wrapping around controls): a normal margin on the open
            // side, a wider reserve on the side the gauge / back button occupies.
            // The paused Threadline now lives in its own front interactive layer
            // (`pausedThreadlineLayer`) so it can own its native scroll/hold/cruise
            // touches; only the calm `.ready` strip remains here, behind the gesture
            // surface and non-interactive.
            if showsContext && viewModel.state != .paused {
                ContextStrip(viewModel: viewModel)
                    .padding(.horizontal, 28)
                    .frame(maxWidth: SkimLayout.readerColumnMaxWidth)
                    .transition(.opacity)
            }
            // Lift the context block well clear of the home indicator: a fixed gap
            // below it, with the progress line pinned beneath — so the prose stops
            // fighting the safe area and reads as part of a settled lower cluster.
            Spacer(minLength: 0).frame(height: height * 0.13)
            // "Can I finish this?" — a faint time-left over the progress line's
            // trailing end. It belongs to the *resting* surface: present with the
            // pause chrome, gone the moment words stream, and never a live countdown
            // (it re-renders on pause/scrub, not per token).
            Text(viewModel.remainingTimeLabel.isEmpty ? "" : "\(viewModel.remainingTimeLabel) left")
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Color.readingMuted)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.horizontal, 28)
                .frame(maxWidth: SkimLayout.readerColumnMaxWidth)
                .padding(.bottom, 8)
                .opacity(viewModel.shouldShowPauseChrome ? 1 : 0)
                .animation(.easeOut(duration: 0.22), value: viewModel.shouldShowPauseChrome)
            ProgressLine(progress: viewModel.displayedProgress, warmth: viewModel.speedWarmth)
                .padding(.horizontal, 28)
                .frame(maxWidth: SkimLayout.readerColumnMaxWidth)
                // Raised off the bottom safe area for clean breathing room above
                // the home indicator.
                .padding(.bottom, 26)
        }
        // Context is decorative orientation only — it must not intercept reader
        // gestures. The interactive controls (back, utility rail, scrubber) are
        // separate front siblings in the root ZStack and keep their own touches.
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.25), value: showsContext)
        .animation(.easeOut(duration: 0.25), value: viewModel.state)
    }

    /// Text reserve on the reading-hand side. Paused has no control in the text band
    /// (the recenter button sits in the bottom-right corner, below it), so the column
    /// gets a plain margin and the full width; only active-reading's dial needs the
    /// wide gauge zone. Consumed only by the paused Threadline layout + hit-rect.
    private var gaugeReserve: CGFloat {
        viewModel.state == .paused ? backReserve : gaugeZoneWidth
    }
    /// Margin on the edge opposite the speed control. The back chevron that used to
    /// sit here has moved to the top bar, so this is now just a calm text margin
    /// (matching `ContextStrip`'s 28) and the paused Threadline reclaims the strip.
    private var backReserve: CGFloat { 28 }

    /// Normal pause leaves room for the RSVP hero. Narration has no hero, so its
    /// full-text tracker reclaims the upper canvas and begins just below navigation.
    private func threadlineHeight(_ screenHeight: CGFloat) -> CGFloat {
        let bottom = threadlineBottom(screenHeight)
        let top = viewModel.isReadingAloud
            ? max(88, screenHeight * 0.12)
            : screenHeight * 0.41
        return max(200, bottom - top)
    }

    /// Voice controls occupy the clear strip above progress. While their slim
    /// capsule is present, shorten the Threadline just enough that prose never
    /// runs underneath it.
    private func threadlineBottom(_ screenHeight: CGFloat) -> CGFloat {
        let narrationDock: CGFloat = viewModel.isReadingAloud ? 62 : 0
        let previewBar: CGFloat = readAloudPreviewBarIsVisible
            ? (viewModel.readAloudSeekError == nil ? 54 : 76)
            : 0
        return screenHeight - screenHeight * 0.13 - 30 - narrationDock - previewBar
    }

    private var readAloudPreviewBarIsVisible: Bool {
        viewModel.isReadAloudBrowsing || viewModel.showsReadAloudPreviewActions
    }

    /// The paused context's vertical span on screen (matching `bottomContent`'s
    /// layout), padded a touch for forgiving touch arbitration. A press starting in
    /// this band is eligible to scroll the context instead of holding to read.
    private func contextBand(_ size: CGSize) -> ClosedRange<CGFloat> {
        let bottom = threadlineBottom(size.height)
        let top = bottom - threadlineHeight(size.height)
        return (top - 12)...(bottom + 12)
    }

    /// Is the paused context band currently interactive on screen? Visible when
    /// paused, and kept up through a band-initiated hold so its release can pause.
    private var showsPausedThreadline: Bool {
        // A hold that began in the band leaves `.paused` (so `shouldShowContext`
        // goes false), but the band must stay mounted until that finger lifts:
        // unmounting it mid-press dropped the long-press `.ended`, so release
        // never paused and words streamed on with no finger down.
        holdStartedInThreadline ? viewModel.hasText
            : (viewModel.shouldShowContext && viewModel.state == .paused)
    }

    /// The paused Threadline as a front sibling that owns its touches (native
    /// scroll + hold/cruise). Positioned absolutely over the same band/column the
    /// `.ready` strip would occupy, so nothing reflows. Faded while a hold reads.
    @ViewBuilder
    private func pausedThreadlineLayer(size: CGSize) -> some View {
        if showsPausedThreadline {
            let rect = threadlineRect(size)
            Threadline(
                viewModel: viewModel,
                height: threadlineHeight(size.height),
                onHoldRead: {
                    dbg("threadline hold → read")
                    holdStartedInThreadline = true
                    viewModel.startHolding()
                },
                onRelease: {
                    dbg("threadline release → pause")
                    viewModel.stopHolding()
                    holdStartedInThreadline = false
                },
                onCruiseToggle: {
                    dbg("threadline double tap → cruise")
                    viewModel.toggleCruise()
                },
                onOffCenterChange: { offCenter = $0 }
            )
            .frame(width: rect.width, height: rect.height)
            .position(x: rect.midX, y: rect.midY)
            // Fade the map while a hold streams words, so the pivot word stays hero.
            .opacity(viewModel.state == .paused ? 1 : 0.18)
            .animation(.easeOut(duration: 0.2), value: viewModel.state)
            .transition(.opacity)
        }
    }

    /// The "Current word" locator — a soft pill in the bottom-right corner (in the
    /// clear gap below the Threadline band and above the progress cluster, so it
    /// never sits over prose). A `scope` crosshair reads as "center on this," not a
    /// send/jump arrow. Shown only while paused and the active word has scrolled out
    /// of the comfort band; tapping smooth-scrolls the band back to the active token
    /// (with a soft haptic). Appears as the full labeled pill, then collapses to
    /// icon-only after a beat to stay calm.
    @ViewBuilder
    private var recenterButton: some View {
        if viewModel.state == .paused && viewModel.shouldShowContext
            && !viewModel.isReadingAloud && offCenter {
            Button { viewModel.recenterContext() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "scope")
                        .font(.system(size: 15, weight: .semibold))
                    if recenterExpanded {
                        Text("Current word")
                            .font(.system(size: 14, weight: .medium))
                            .fixedSize()
                            .transition(.opacity.combined(with: .move(edge: .trailing)))
                    }
                }
                .foregroundStyle(Color.readingAccent)
                .padding(.horizontal, recenterExpanded ? 14 : 0)
                .frame(minWidth: 44, minHeight: 44)
                .background(Color.readingSurface.opacity(0.85), in: Capsule())
                .overlay(Capsule().stroke(Color.readingBorder, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back to current word")
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .padding(.trailing, 16)
            .padding(.bottom, 64)
            .transition(.opacity)
            .animation(.easeOut(duration: 0.2), value: offCenter)
            .animation(.easeInOut(duration: 0.25), value: recenterExpanded)
            // Appear labeled, then collapse to icon-only after a beat. The task is
            // bound to the pill's presence (offCenter), so each fresh scroll-away
            // re-expands it, and recentering cancels it cleanly.
            .task(id: offCenter) {
                recenterExpanded = true
                try? await Task.sleep(for: .seconds(1.5))
                if !Task.isCancelled { recenterExpanded = false }
            }
        }
    }

    /// On-screen rect of the interactive paused band — used to yield the surface
    /// gesture for presses that start inside it.
    private func threadlineHitRect(_ size: CGSize) -> CGRect {
        threadlineRect(size).insetBy(dx: 0, dy: -12)
    }

    /// One geometry source for the visible paused prose and its touch arbitration.
    /// The column stays inside the hand-control reserves, then centers and caps on
    /// wider iPad windows so prose never becomes an unreadably long line.
    private func threadlineRect(_ size: CGSize) -> CGRect {
        let band = contextBand(size)
        let availableLeading = leftHanded ? gaugeReserve : backReserve
        let availableWidth = max(0, size.width - gaugeReserve - backReserve)
        let width = min(SkimLayout.threadlineMaxWidth, availableWidth)
        let leading = availableLeading + max(0, (availableWidth - width) / 2)
        return CGRect(
            x: leading,
            y: (band.lowerBound + band.upperBound - threadlineHeight(size.height)) / 2,
            width: width,
            height: threadlineHeight(size.height)
        )
    }

    // MARK: Scrubber (drag the progress line to seek)

    /// The interactive layer riding directly over the visible `ProgressLine`: a
    /// transparent drag strip with a thumb handle and, while scrubbing, a quiet
    /// position readout. The fill itself is still drawn by `ProgressLine` beneath
    /// (it tracks `progress`, which the scrub updates live), so this layer only
    /// adds the grip. Pinned to the foot, inset to match the line, and only live
    /// during an active session.
    private var scrubberLayer: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            ProgressScrubber(viewModel: viewModel)
                .accessibilityIdentifier("reader.progress-scrubber")
                .padding(.horizontal, 28)
                .frame(maxWidth: SkimLayout.readerColumnMaxWidth)
                // Center the 40pt touch strip on the line sitting at bottom 26.
                .padding(.bottom, 7.5)
        }
        .opacity(inSession ? 1 : 0)
        .allowsHitTesting(inSession)
    }

    // MARK: Full-surface gesture layer (hold·tap·double-tap everywhere; rail steers)

    /// The one full-surface layer that makes the reader feel like a single large
    /// reading surface. It owns *every* basic action — press-and-hold to read,
    /// release to pause, double-tap to toggle Cruise, single-tap to brake — anywhere
    /// on the open canvas, with no left/right zone semantics. It sits *behind* every
    /// explicit control (utility rail, back chevron, scrubber, pickup chip), so each
    /// of those intercepts its own touch first and the surface gestures only ever
    /// fire on genuinely open space.
    ///
    /// A single `DragGesture(minimumDistance: 0)` drives the hold (and, for a press
    /// that *began* on the rail, the slide/flick steering); a simultaneous
    /// double/single `TapGesture` pair drives Cruise/brake. Live across the whole
    /// session — ready/paused (to start), `precisionHeld` (the hold continues and
    /// releases here), and cruising (taps brake/exit) — and inert on idle/completed,
    /// so the surface stays sacred outside a read.
    @ViewBuilder
    private func readingSurfaceGestureLayer(size: CGSize) -> some View {
        if inSession {
            Color.clear
                .contentShape(Rectangle())
                .gesture(surfaceDragGesture(size: size))
                .simultaneousGesture(surfaceTapGesture)
        } else {
            Color.clear
                .contentShape(Rectangle())
                .allowsHitTesting(false)
        }
    }

    /// The global tap controls. A double-tap hands off to Cruise from rest (and
    /// toggles it off while cruising); a *single* tap is the brake — while cruising
    /// it pauses immediately, the easy panic/stop gesture. The two compose
    /// *exclusively* so a genuine double-tap is never misread as two singles: the
    /// double wins, and the single only resolves once no second tap follows. From a
    /// resting state the single tap is a guarded no-op, so an accidental brush never
    /// starts or stops anything. Runs *simultaneously* with the hold drag, so a quick
    /// tap (a zero-distance drag whose hold timer never fired) still resolves here.
    private var surfaceTapGesture: some Gesture {
        ExclusiveGesture(
            TapGesture(count: 2).onEnded { dispatchSurfaceTap(.double) },
            TapGesture(count: 1).onEnded { dispatchSurfaceTap(.single) }
        )
    }

    /// Resolve a surface tap through the pure model and apply it. Keeping the
    /// decision in `ReaderGestures.tapIntent` (not inline here) is what lets the core
    /// suite verify the semantics on both hand modes without a device.
    private func dispatchSurfaceTap(_ tap: SurfaceTap) {
        // Taps are global, gauge included: with steering now surface-wide there is
        // no "rail whose taps are fumbled steers" carve-out anymore — a genuine
        // slide commits an axis and never resolves as a tap, so the brake and the
        // Cruise toggle are reachable from any patch of the screen.
        //
        // A touch that is resolving as a tap is, by definition, not a hold. If a
        // slow tap outlasted `minHoldToRead` and its own hold timer already began
        // a precision read, end that read first and resolve the tap against the
        // resting state it interrupted. Otherwise the outcome depends on whether
        // SwiftUI delivers the drag's `onEnded` or this tap first: tap-first saw
        // `.precisionHeld`, mapped a double tap to `.none`, and Cruise never began.
        // Bounded to tap-length presses so "tap, then a real hold" stays a hold.
        //
        // A single tap now starts Cruise, so a press that became a hold or a steer
        // must never also resolve as one: SwiftUI's single tap still fires when a
        // long, still press lifts, and releasing a hold would start Cruise.
        if tap == .single, viewModel.surfacePressBecameHold {
            dbg("reading surface single tap ignored (press was a hold)")
            return
        }
        let pressDuration = viewModel.surfacePressBeganAt.map { Date().timeIntervalSince($0) } ?? .infinity
        if tap == .double, viewModel.state == .precisionHeld, gestureStartState != .cruisePlaying,
           pressDuration < Self.maxTapDuration {
            cancelHoldRead()
            viewModel.stopHolding()
        }
        let intent = ReaderGestures.tapIntent(tap, state: viewModel.state)
        dbg(tap == .double ? "reading surface double tap → cruise (\(intent))"
                           : "reading surface single tap → cruise (\(intent))")
        apply(intent)
    }

    /// Apply a resolved gesture intent to the view model — the single place a
    /// gesture becomes a reader action, so `ReaderGestures` fully describes the
    /// on-device behavior. `changeSpeed` carries a target index, so the slide
    /// applies it at its call site rather than through here.
    private func apply(_ intent: ReaderIntent) {
        switch intent {
        case .none:               break
        case .toggleCruise:       viewModel.toggleCruise()
        case .pauseCruise:        viewModel.pauseCruise()
        case .beginPrecisionRead: viewModel.startHolding()
        case .changeSpeed:        break
        case .scrubPosition:      break
        }
    }

    // MARK: Flick navigation indicator (transient sentence-flick flash)

    /// A soft, centered confirmation of the last rail flick — `‹ Replay sentence`
    /// back (`‹ Previous sentence` from the grace window), `Skip sentence ›`
    /// ahead. It snaps in on each flick and dissolves over ~0.5s, so you get a
    /// glance of what happened without a control settling on the surface. Never
    /// hit-testable; a flick already pinned at an edge emits nothing.
    @ViewBuilder
    private var navFlashLayer: some View {
        if let flash = viewModel.navFlash {
            NavFlashLabel(flash: flash)
                .opacity(navFlashOpacity)
                .allowsHitTesting(false)
                // Key the fade off `seq`, not the value, so two identical jumps in
                // a row still re-flash: snap to full, then ease away. `initial: true`
                // also fires on the layer's first insertion (the session's first
                // jump), which a plain `onChange` would miss.
                .onChange(of: flash.seq, initial: true) {
                    navFlashOpacity = 1
                    withAnimation(.easeOut(duration: 0.5)) { navFlashOpacity = 0 }
                }
        }
    }

    // MARK: Thumb control rail

    @ViewBuilder
    private func controlZone(width: CGFloat) -> some View {
        if viewModel.state != .completed {
            HStack(spacing: 0) {
                if !leftHanded { Spacer(minLength: 0) }
                ZStack {
                    // No side-spanning edge wash: touching to read must light the
                    // *gauge*, not half the screen. The "you are holding" feedback is
                    // the gauge's own localized halo (`ReadingWarmth`, which brightens
                    // on hold) plus the lit dial — both tight on the instrument.

                    HStack {
                        if !leftHanded { Spacer() }
                        SpeedDial(
                            count: viewModel.bands.count,
                            index: viewModel.bandIndex,
                            isActive: dialIsActive,
                            state: gaugeState,
                            label: viewModel.band.label,
                            wpm: viewModel.wpm,
                            // Cruise: briefly surface the WPM while the thumb retunes
                            // the band, then fade back to the quiet engaged gauge.
                            revealReadout: adjustingSpeed,
                            warmth: viewModel.speedWarmth,
                            leftHanded: leftHanded
                        )
                        // Sit the half-dial's flat edge flush against the screen
                        // edge — a built-in instrument tucked into the reading-hand
                        // corner, not a gauge floating in from the side.
                        .padding(leftHanded ? .leading : .trailing, 2)
                        // While parked, the gauge steps back to a quiet readout —
                        // still legible, no longer competing with the context. It
                        // brightens to full only while actively reading (hold/cruise).
                        .opacity(viewModel.isParked ? 0.6 : 1)
                        .animation(.easeOut(duration: 0.25), value: viewModel.isParked)
                        if leftHanded { Spacer() }
                    }
                    .allowsHitTesting(false)
                }
                .frame(width: width)
                if leftHanded { Spacer(minLength: 0) }
            }
            .animation(.easeOut(duration: 0.2), value: isHolding)
            // While paused the Threadline is the focus, so the gauge steps aside —
            // but *fade* it out rather than unmounting it. Structurally dropping the
            // dial on every release (and remounting on the next hold) blinked the
            // whole instrument in and out — the start/stop jank. Kept mounted and
            // driven by opacity, a hold→release→hold cycle now cross-fades smoothly.
            .opacity(viewModel.state == .paused ? 0 : 1)
            .animation(.easeOut(duration: 0.2), value: viewModel.state)
            // Purely a visual rail now: the SpeedDial + tint. All touches fall
            // through to `readingSurfaceGestureLayer` beneath, which decides whether
            // a rail-started gesture steers. Never intercepts, so it can't shadow the
            // global hold/tap.
            .allowsHitTesting(false)
        }
    }

    /// The whole-surface press gesture. Press-and-hold *anywhere* reads only while
    /// the finger is down; release pauses. And *any* press steers like a joystick:
    /// up/down throttles speed while words keep streaming, sideways scrubs the
    /// reading position word by word — the whole screen is the instrument.
    ///
    /// The read is *hold-gated*: a touch arms a timer (`minHoldToRead`) instead of
    /// reading on contact, so a tap lifts before it fires and resolves through
    /// `surfaceTapGesture` (a tap toggles Cruise). A deliberate hold crosses the
    /// threshold and reads; a vertical slide keeps the timer armed, so press-and-
    /// slide reads too. A sideways scrub pauses streaming while the finger moves
    /// and reads again once it rests. A press that read or steered is marked so
    /// it never also resolves as a tap. Mid-cruise a hold never grabs the wheel:
    /// words already stream, so it only steers — braking is a tap.
    private func surfaceDragGesture(size: CGSize) -> some Gesture {
        let width = size.width
        return DragGesture(minimumDistance: 0)
            .onChanged { value in
                if !gestureActive {
                    gestureActive = true
                    viewModel.surfacePressBeganAt = Date()
                    viewModel.surfacePressBecameHold = false
                    viewModel.surfaceScrubAnchor = nil
                    gestureStartState = viewModel.state
                    gestureStartZone = ReaderGestures.zone(
                        touchX: Double(value.startLocation.x),
                        width: Double(width),
                        controlFraction: Double(gaugeZoneWidth / max(1, width)),
                        leftHanded: leftHanded)
                    speedBaseline = viewModel.bandIndex
                    axis = nil
                    adjustingSpeed = false
                    // A press that begins inside the paused Threadline band belongs
                    // to the band's own native scroll / hold / cruise recognizers —
                    // the surface gesture yields entirely so it never double-handles.
                    yieldToThreadline = gestureStartState == .paused
                        && threadlineHitRect(size).contains(value.startLocation)
                    // The band resolves its own taps (UIKit). SwiftUI's surface tap
                    // still fires when a band hold lifts, so a band press is never
                    // a surface single tap — else releasing a band hold would cruise.
                    if yieldToThreadline { viewModel.surfacePressBecameHold = true }
                    dbg("reading surface hold start (\(gestureStartZone), \(gestureStartState))")
                    // Arm the hold-to-read timer from a resting state; in cruise the
                    // thumb only steers, so no read is ever scheduled.
                    if gestureStartState != .cruisePlaying {
                        scheduleHoldRead()
                    }
                }

                // The band owns its own touches; the surface gesture stays out.
                if yieldToThreadline {
                    cancelHoldRead()
                    return
                }

                // The whole surface is the joystick: any press can steer. The
                // deadzone + axis-dominance commit below is what keeps a steady
                // reading hold from drifting the speed or leaking a flick.
                let dx = value.translation.width
                let dy = value.translation.height
                let magnitude = (dx * dx + dy * dy).squareRoot()

                // Neutral zone: re-baseline the throttle. A scrub in flight keeps
                // its axis — sliding back toward the origin is still scrubbing.
                if magnitude < deadzone, axis != .horizontal {
                    axis = nil
                    adjustingSpeed = false
                    speedBaseline = viewModel.bandIndex
                    return
                }

                if axis == nil {
                    // Commit an axis only once one direction *clearly* dominates,
                    // and re-evaluate every frame until then. A still-diagonal move
                    // stays uncommitted rather than defaulting to vertical — which
                    // matters for the forward (→) flick: on a right-edge rail a
                    // rightward thumb *extends* toward the bezel and naturally arcs
                    // diagonally, so its first travel past the deadzone is rarely
                    // 1.4× horizontal. Defaulting that to vertical froze it into a
                    // speed change forever (the axis never re-evaluated), so skip
                    // could never fire while replay — a clean leftward curl — did.
                    // Now the flick resolves as soon as dx pulls clearly ahead.
                    if abs(dx) > abs(dy) * 1.4 {
                        axis = .horizontal
                    } else if abs(dy) > abs(dx) * 1.4 {
                        axis = .vertical
                    }
                    // A committed steer makes this press a hold, never a tap. A
                    // vertical slide keeps the pending read armed — hold-and-slide
                    // reads while the speed changes. A scrub owns its own timer.
                    if axis != nil { viewModel.surfacePressBecameHold = true }
                }

                switch axis {
                case .vertical:
                    // Map the whole band range across `slideSpan`, so every speed
                    // is reachable in one stroke. Up (negative height) = faster.
                    // The decision "a slide steers speed" is owned by the core
                    // model; the index it lands on is computed here.
                    if ReaderGestures.steerIntent(.slide,
                                                  startState: gestureStartState) == .changeSpeed {
                        // Turning the dial: light its live readout for as long as the
                        // vertical steer is held, even mid-cruise.
                        adjustingSpeed = true
                        let perBand = slideSpan / CGFloat(max(1, viewModel.bands.count - 1))
                        let steps = Int((-dy / perBand).rounded())
                        let before = viewModel.bandIndex
                        viewModel.setBandIndex(speedBaseline + steps)
                        if viewModel.bandIndex != before { dbg("surface slide → \(viewModel.wpm) wpm") }
                    }
                case .horizontal:
                    // Sideways = scrub the reading position word by word, relative
                    // to where the scrub anchored. Streaming pauses while the
                    // finger moves; resting still (while held) reads again.
                    guard ReaderGestures.steerIntent(.scrub, startState: gestureStartState) == .scrubPosition
                    else { break }
                    surfaceScrub(dx: Double(dx))
                case .none:
                    break
                }
            }
            .onEnded { _ in
                // A press that lifts before the hold timer fires (and never steered)
                // is a tap → cancel the pending read so it stays a true no-op (the tap
                // is resolved by `surfaceTapGesture`). A hold that did start a read
                // releases into a pause; mid-cruise a hold only steers, so a plain tap
                // leaves autoplay running.
                let wasReading = (viewModel.state == .precisionHeld)
                cancelHoldRead()
                if viewModel.isScrubbing {
                    // Lifting ends the scrub. A press that began in Cruise hands
                    // back to Cruise; any other lift pauses on the landed word.
                    viewModel.endScrub(resume: gestureStartState == .cruisePlaying)
                    dbg("surface scrub release → \(gestureStartState == .cruisePlaying ? "cruise" : "pause")")
                } else if gestureStartState != .cruisePlaying {
                    // No-op unless a hold actually started a read (guarded in the VM).
                    viewModel.stopHolding()
                    if wasReading { dbg("reading surface release → pause") }
                }
                gestureActive = false
                axis = nil
                adjustingSpeed = false
                viewModel.surfaceScrubAnchor = nil
                yieldToThreadline = false
            }
    }

    /// Arm the hold-to-read timer for the current press. After `minHoldToRead` of
    /// resting contact it engages the precision read; cancelled earlier by a rail
    /// steer or an early lift, so a tap never reaches it. Replaces any prior timer.
    private func scheduleHoldRead() {
        holdReadTask?.cancel()
        holdReadTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(minHoldToRead))
            guard !Task.isCancelled else { return }
            let intent = ReaderGestures.holdIntent(startState: gestureStartState)
            viewModel.surfacePressBecameHold = true
            dbg("reading surface hold → read (\(intent))")
            apply(intent)
        }
    }

    /// One frame of a horizontal surface scrub. The first frame (or the first
    /// after a resting read resumed) pauses streaming and anchors at the current
    /// word; later frames move `dx` / `scrubPointsPerWord` words from that anchor.
    /// While the press is a hold (it began at rest), resting still for the hold
    /// gate reads again from the landed word — the finger down means "on".
    private func surfaceScrub(dx: Double) {
        if !viewModel.isScrubbing {
            cancelHoldRead()
            viewModel.beginScrub()
            guard viewModel.isScrubbing else { return }   // e.g. Read Aloud playing
            viewModel.surfaceScrubAnchor = (viewModel.currentIndex, dx)
            dbg("surface scrub begin @\(viewModel.currentIndex)")
        }
        guard let anchor = viewModel.surfaceScrubAnchor else { return }
        let words = Int(((dx - anchor.dx) / Double(scrubPointsPerWord)).rounded())
        viewModel.scrub(toIndex: anchor.index + words)

        guard gestureStartState != .cruisePlaying else { return }
        holdReadTask?.cancel()
        holdReadTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(minHoldToRead))
            guard !Task.isCancelled, gestureActive, viewModel.isScrubbing else { return }
            viewModel.endScrub(resume: false)
            viewModel.surfaceScrubAnchor = nil
            dbg("surface scrub rest → read")
            viewModel.startHolding()
        }
    }

    /// Drop any pending hold-to-read timer (steer committed, or the press lifted).
    private func cancelHoldRead() {
        holdReadTask?.cancel()
        holdReadTask = nil
    }

    // MARK: Gesture-zone debug instrumentation (SKIM_GESTURE_DEBUG)

    /// Record one gesture-zone event: print it and push it onto the on-screen tail.
    /// A no-op (and zero cost beyond the flag check) in a normal run.
    private func dbg(_ event: String) {
        guard Self.gestureDebug else { return }
        print("🟣 gesture:", event)
        debugLog = (debugLog + [event]).suffix(7)
    }

    /// Dev-only visualizer: tints the *whole* reading-surface hit zone, overlays the
    /// rail's steer-only strip, marks the utility-control corner, and tails the most
    /// recent gesture events. `allowsHitTesting(false)` throughout, so it can never
    /// alter which layer owns a touch — it only reflects the real zones.
    @ViewBuilder
    private func gestureDebugOverlay(railWidth: CGFloat) -> some View {
        if Self.gestureDebug {
            ZStack {
                // 1. Full reading-surface hit zone — hold/tap/double-tap work here,
                //    edge to edge, no left/right split.
                Rectangle()
                    .fill(Color.cyan.opacity(0.08))
                    .overlay(Rectangle().strokeBorder(
                        Color.cyan, style: StrokeStyle(lineWidth: 1.5, dash: [4])))
                    .overlay(alignment: .center) {
                        Text("READING SURFACE\nhold→read · release→pause · slide ↕ speed · ↔ scrub\ntap / 2-tap = cruise on/off")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.cyan)
                            .multilineTextAlignment(.center)
                    }

                // 2. Gauge strip, on the reading-hand edge — display only now
                //    (steering is global); logged so touch-downs still name it.
                HStack(spacing: 0) {
                    if !leftHanded { Spacer(minLength: 0) }
                    Rectangle()
                        .fill(Color.purple.opacity(0.14))
                        .overlay(Rectangle().strokeBorder(
                            Color.purple, style: StrokeStyle(lineWidth: 1.5, dash: [6])))
                        .overlay(alignment: .top) {
                            Text("GAUGE ZONE (display only)\nsteering works everywhere")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.purple)
                                .multilineTextAlignment(.center)
                                .padding(.top, 120)
                        }
                        .frame(width: railWidth)
                    if leftHanded { Spacer(minLength: 0) }
                }

                // 3. Utility-control corner marker (top-left) + event tail (bottom).
                VStack(alignment: .leading, spacing: 2) {
                    Text("⌄ utility controls (own taps only)")
                        .foregroundStyle(.orange)
                        .padding(.leading, 70)
                    Spacer(minLength: 0)
                    ForEach(Array(debugLog.enumerated()), id: \.offset) { _, line in
                        Text(line).foregroundStyle(.white)
                    }
                }
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.top, 6)
                .padding(.bottom, 90)
                .padding(.leading, 8)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
        }
    }

}

/// One-time gesture coaching, shown on the first reader entry: a compact
/// translucent card over a dimmed surface that names the controls once, then gets
/// out of the way for good. Small and warm — the same surface/hairline family as
/// the other overlays, not full-screen onboarding theater. The backdrop swallows
/// touches so the lesson never leaks a stray cruise toggle to the surface beneath;
/// tapping it, or "Got it", dismisses (the parent persists the flag).
private struct GestureHintsOverlay: View {
    let onDismiss: () -> Void

    private let hints: [(icon: String, text: String)] = [
        ("hand.point.up.left.fill", "Hold anywhere to read"),
        ("infinity",                "Tap for Cruise"),
        ("pause.fill",              "Tap again to pause"),
        ("arrow.up.arrow.down",     "Hold and slide up or down for speed"),
        ("arrow.left.and.right",    "Hold and slide sideways to move your place"),
    ]

    var body: some View {
        ZStack {
            // Dimmed, tap-swallowing backdrop: focuses the card and stops any tap
            // from reaching the reading surface (cruise toggle, rail) underneath.
            Color.black.opacity(0.55)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { onDismiss() }

            VStack(spacing: 0) {
                Text("Gestures")
                    .font(.system(size: 13, weight: .semibold))
                    .tracking(3)
                    .foregroundStyle(Color.readingMuted)
                    .padding(.bottom, 20)

                VStack(alignment: .leading, spacing: 16) {
                    ForEach(hints, id: \.text) { hint in
                        HStack(spacing: 14) {
                            Image(systemName: hint.icon)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(Color.readingAccent)
                                .frame(width: 26)
                            Text(hint.text)
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(Color.readingForeground)
                        }
                    }
                }

                Button(action: onDismiss) {
                    Text("Got it")
                }
                .buttonStyle(PrimaryPillStyle())
                .padding(.top, 26)
            }
            .padding(28)
            .frame(maxWidth: 320)
            .background(Color.readingSurface,
                        in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.readingBorder, lineWidth: 1))
            .shadow(color: .black.opacity(0.35), radius: 26, y: 10)
            .padding(.horizontal, 32)
        }
    }
}

/// A compact, decorative Threadline at the ready. Reusing the full prose renderer
/// keeps native LaTeX attachments and occurrence-exact highlighting identical to
/// the taller paused view; hit testing remains disabled by `bottomContent`.
private struct ContextStrip: View {
    let viewModel: ReaderViewModel

    var body: some View {
        Threadline(
            viewModel: viewModel,
            height: 150,
            showsScrollIndicator: false,
            centersText: true,
            onHoldRead: {},
            onRelease: {},
            onCruiseToggle: {},
            onOffCenterChange: { _ in }
        )
        .frame(maxWidth: .infinity)
        .frame(height: 150)
        .clipped()
        .animation(nil, value: viewModel.currentIndex)
    }
}

/// A custom horizontal alignment that marks the pivot letter's optical center, so
/// a parent frame can pin that exact point — not the word's center — to a fixed x.
private extension HorizontalAlignment {
    enum PivotCenterID: AlignmentID {
        static func defaultValue(in d: ViewDimensions) -> CGFloat { d.width / 2 }
    }
    static let pivotCenter = HorizontalAlignment(PivotCenterID.self)
}

/// One RSVP word laid out around its Optimal Recognition Point. The pivot letter
/// (`ORP.split`) is painted in the vermillion accent and its *center* is locked to a
/// fixed x, so the eye holds one unmoving spot while `before`/`after` flow out to
/// the sides. For ordinary words the lock is geometric and total — a custom
/// alignment guide marks the pivot's center and a fixed-width frame pins it, so
/// word length, glyph width, punctuation, and numbers never shift the anchor.
///
/// Long words ("recommendation", URLs, long numbers) are the exception: at full
/// size they'd spill off the leading edge or past the trailing margin, and a
/// clipped word reads as broken. So before rendering we measure the word's three
/// runs and run a deterministic fit (`PivotFitSolver`): keep the pivot fixed and
/// the size full whenever it fits; otherwise shrink the font (pivot still fixed);
/// and only if it still won't fit at the readable floor, shift the whole word the
/// minimum needed to stay in-bounds. The correction is instant and jitter-free —
/// never animated — and the baseline is held constant across sizes.
///
/// The pivot sits in the left focal column for *both* hands. ORP puts the pivot in
/// a word's first third, so the longer `after` tail always trails to the right —
/// only a left anchor leaves it on-screen room. The word rides high, clear of the
/// mid-height speed dial, so it never fights the thumb whichever hand reads.
private struct PivotWord: View {
    let word: String
    /// Distance of the locked pivot center from the leading screen edge.
    let anchorX: CGFloat
    /// Full container (screen) width, so the fit can respect the trailing margin.
    let containerWidth: CGFloat
    /// Speed warmth (0…1): the focal ORP letter heats from calm vermillion toward a
    /// hotter orange as pace climbs — soft when slow, more energized when fast.
    var warmth: Double = 0
    /// Character count of a phrase's content word (its final member). When set,
    /// the unit renders with phrase ink: leaders recede slightly, the content
    /// word carries full ink, and no single letter is accented — the emphasis is
    /// the meaning word itself, so the thread doesn't hop between arbitrary
    /// letters. `nil` renders word mode exactly as before.
    var contentWordLength: Int? = nil
    /// User-selected calibration around the adaptive iPhone/iPad base size.
    var sizeScale: CGFloat = 1

    // Large, rounded, and solidly weighted for a crisp, high-contrast focal word
    // that never thins out or shimmers. `baseSize` is the everyday size; long words
    // shrink toward `minSize` before any shift is considered.
    private var baseSize: CGFloat {
        SkimLayout.readerHeroFontSize(for: containerWidth) * sizeScale
    }
    private var minSize: CGFloat { containerWidth >= 700 ? 34 : 30 }
    private let weight: UIFont.Weight = .semibold
    private let tracking: CGFloat = 0.5
    /// Horizontal breathing room kept between the active word and each screen edge.
    private let sideMargin: CGFloat = 16

    var body: some View {
        let parts = ORP.split(word)
        let fit = resolveFit(parts)
        let size = CGFloat(fit.fontSize)

        HStack(spacing: 0) {
            segmentText(parts.before, from: 0)
            segmentText(parts.pivot, from: parts.before.count, isPivot: true)
                // The pivot's own center is the alignment point everything pins to.
                .alignmentGuide(.pivotCenter) { $0[HorizontalAlignment.center] }
            segmentText(parts.after, from: parts.before.count + parts.pivot.count)
        }
        .font(.system(size: size, weight: .semibold))
        .tracking(tracking)
        .lineLimit(1)
        // Measured, not wrapped: the fit already guarantees it stays in bounds.
        .fixedSize()
        // A column exactly `2·anchorX` wide centers the pivot at `anchorX`; the word
        // overflows symmetrically without nudging that locked point.
        .frame(width: anchorX * 2,
               alignment: Alignment(horizontal: .pivotCenter, vertical: .center))
        .frame(maxWidth: .infinity, alignment: .leading)
        // Last-resort horizontal nudge for words too long to fit even when shrunk.
        // Zero for everything else, so the pivot stays put for normal words.
        .offset(x: CGFloat(fit.shift))
        // Hold the baseline steady across sizes: push a shrunk word down by the
        // ascent it lost, inside a fixed-height box, so smaller words don't ride up.
        .padding(.top, baselineDrop(for: size))
        .frame(height: lineHeight(baseSize), alignment: .top)
    }

    /// Ink for one run of the display unit. Word mode: foreground ink with the
    /// accent pivot letter, exactly as always. Phrase mode (`contentWordLength`
    /// set): characters before the content word recede to 70% ink and the content
    /// word carries full ink — emphasis by de-emphasis, the same legibility-tier
    /// idea the paused Threadline uses. `offset` is the run's starting character
    /// position within the whole unit, so a run that straddles the leader/content
    /// boundary splits its ink mid-run.
    private func segmentText(_ s: String, from offset: Int, isPivot: Bool = false) -> Text {
        guard let contentWordLength else {
            return Text(s).foregroundStyle(
                isPivot ? Color.readingPivot(warmth: warmth) : Color.readingForeground)
        }
        let contentStart = max(0, word.count - contentWordLength)
        let chars = Array(s)
        let splitLocal = max(0, min(chars.count, contentStart - offset))
        var t = Text(verbatim: "")
        if splitLocal > 0 {
            t = t + Text(String(chars[0..<splitLocal]))
                .foregroundStyle(Color.readingForeground.opacity(0.7))
        }
        if splitLocal < chars.count {
            t = t + Text(String(chars[splitLocal...]))
                .foregroundStyle(Color.readingForeground)
        }
        return t
    }

    /// Measure the three runs at base size and solve for the size + shift that keeps
    /// the word inside the horizontal safe margins with the pivot anchored.
    private func resolveFit(_ parts: ORP.Pivot) -> PivotFit {
        PivotFitSolver.solve(
            beforeWidth: Double(width(parts.before, baseSize)),
            pivotWidth: Double(width(parts.pivot, baseSize)),
            afterWidth: Double(width(parts.after, baseSize)),
            anchorX: Double(anchorX),
            totalWidth: Double(containerWidth),
            leftMargin: Double(sideMargin),
            rightMargin: Double(sideMargin),
            baseFontSize: Double(baseSize),
            minFontSize: Double(minSize)
        )
    }

    /// Width of a run rendered in the active word's actual font + tracking. Empty
    /// runs measure to zero. Tracking adds one inter-glyph gap per character.
    private func width(_ s: String, _ size: CGFloat) -> CGFloat {
        guard !s.isEmpty else { return 0 }
        let attrs: [NSAttributedString.Key: Any] = [.font: uiFont(size), .kern: tracking]
        return ceil((s as NSString).size(withAttributes: attrs).width)
    }

    /// The rounded system font matching the SwiftUI `.rounded` design, for measuring.
    private func uiFont(_ size: CGFloat) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        guard let d = base.fontDescriptor.withDesign(.rounded) else { return base }
        return UIFont(descriptor: d, size: size)
    }

    private func lineHeight(_ size: CGFloat) -> CGFloat { uiFont(size).lineHeight }

    /// How far to drop a shrunk word so its baseline matches the full-size baseline.
    /// Ascent scales with point size, so the lost ascent is the drop. Zero at base.
    private func baselineDrop(for size: CGFloat) -> CGFloat {
        max(0, uiFont(baseSize).ascender - uiFont(size).ascender)
    }
}

/// How the gauge presents the reader's mode. The gauge is the single source of
/// truth for both speed and reading mode — there is no separate top-center symbol.
enum GaugeState {
    /// At rest (ready/paused): inspecting. Full, readable band + WPM; dim dial.
    case paused
    /// Actively reading by holding: the *same* readable band + WPM grid as paused —
    /// identical fonts, slots, and baselines — over a warmed (lit) dial. Hold is the
    /// clutch, not a named mode, so it is never labelled.
    case manual
    /// Hands-free cruise: a quiet, engaged gauge — needle + lit arc + a thin vermillion
    /// ring carry "locked, hands-free"; the text readout steps away (no "Cruise"
    /// word) and only re-reveals the WPM briefly while the speed is being adjusted.
    case cruise
}

/// Speed control *and* mode indicator as a *mechanical half-dial*: a 180° gauge
/// with its flat edge against the screen edge and a tapered needle that pivots from
/// the hub, rising from the low end as speed climbs — Calm sits at the bottom of the
/// arc, Blast at the top, like a speedometer sweeping up. Etched tick notches light
/// up through the swept arc; the needle snaps band to band with a spring tuned to
/// the haptic click. It reads three states (`GaugeState`): *paused* — dim dial with
/// the full band + WPM spelled out; *manual* (hold-to-read) — the same band + WPM
/// grid in the same slots, warmed by a lit dial (no reflow, no "Hold" word); and
/// *cruise* — a quiet engaged gauge (lit needle/arc + a thin vermillion ring) with the
/// text readout hidden, surfacing the WPM only while the speed is being adjusted.
/// Mirrors to the opposite edge for a left-hand grip.
///
/// The *gesture* is unchanged — the joystick in `ReadingView` still drives
/// `setBandIndex` from a vertical slide; this purely renders `index / count`.
private struct SpeedDial: View {
    let count: Int
    let index: Int
    let isActive: Bool
    /// Which of the three reader modes the gauge should present (see `GaugeState`).
    let state: GaugeState
    let label: String
    let wpm: Int
    /// Cruise only: while the thumb is actively retuning the band, briefly surface the
    /// WPM in the locked readout grid, then let it fade back to the quiet engaged
    /// gauge. Ignored in paused/manual, which always show the readout.
    var revealReadout: Bool = false
    /// Speed warmth (0…1): the lit arc, needle, hub, and ticks warm from calm
    /// vermillion toward hot orange, and the needle's glow swells — calm at Study, alive
    /// at Blast, never an alarm.
    var warmth: Double = 0
    let leftHanded: Bool

    /// The accent warmed for the current speed — the dial's one hot color.
    private var accent: Color { Color.readingAccent(warmth: warmth) }

    /// How energized the active glow is: none while parked, medium under a held
    /// thumb, full in cruise. A hold should read as temporary pressure, not as the
    /// committed autopilot of cruise, so its dial is lit but deliberately calmer.
    private var glowScale: Double {
        switch state {
        case .paused: return 0.0
        case .manual: return 0.8   // touch lights the dial clearly (no edge wash now)
        case .cruise: return 1.0
        }
    }

    /// The low end sits at straight-down (the 6-o'clock end); the needle sweeps up
    /// through the inward horizontal to straight-up as speed climbs, so slow reads at
    /// the bottom of the arc and fast at the top — a rising speedometer, not an
    /// inverted one. Right grip bulges left, left grip bulges right. Degrees are
    /// clockwise from 3 o'clock with the screen's y-down, so +90° points down (slow)
    /// and 270°/−90° points up (fast).
    private let startDeg: Double = 90
    private var sweepDeg: Double { leftHanded ? -180 : 180 }

    private var frac: Double { count > 1 ? Double(index) / Double(count - 1) : 0 }

    private let snap = Animation.spring(response: 0.24, dampingFraction: 0.62)

    var body: some View {
        GeometryReader { geo in
            let lw: CGFloat = isActive ? 4 : 3
            let pad: CGFloat = lw + 8
            let radius = min(geo.size.height / 2, geo.size.width) - pad
            // The hub rides the rail edge; the arc bulges into the screen.
            let hub = CGPoint(x: leftHanded ? pad : geo.size.width - pad,
                              y: geo.size.height / 2)

            ZStack {
                // Cruise "engaged" ring: a thin vermillion arc hugging the *outside* of
                // the gauge, shown only in cruise, with a soft glow — a quiet "locked,
                // hands-free" mark that belongs to the instrument, never an alarm.
                if state == .cruise {
                    GaugeArc(center: hub, radius: radius + 6,
                             startDeg: startDeg, endDeg: startDeg + sweepDeg)
                        .stroke(accent.opacity(0.85),
                                style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                        .shadow(color: accent.opacity(0.5), radius: 3)
                        .transition(.opacity)
                }

                // Dim background track across the full half-sweep.
                GaugeArc(center: hub, radius: radius,
                         startDeg: startDeg, endDeg: startDeg + sweepDeg)
                    .stroke(isActive ? accent.opacity(0.16)
                                     : Color.readingForeground.opacity(0.10),
                            style: StrokeStyle(lineWidth: lw, lineCap: .round))

                // Lit arc slow → current — fills as you throttle up.
                GaugeArc(center: hub, radius: radius,
                         startDeg: startDeg, endDeg: startDeg + frac * sweepDeg)
                    .stroke(isActive ? accent
                                     : Color.readingForeground.opacity(0.32),
                            style: StrokeStyle(lineWidth: lw, lineCap: .round))
                    .animation(snap, value: index)

                // Etched tick notches, one per band, lit through the swept arc.
                ForEach(0..<count, id: \.self) { i in
                    let f = count > 1 ? Double(i) / Double(count - 1) : 0
                    let major = (i == 0 || i == count - 1)
                    TickMark(hub: hub, radius: radius,
                             length: major ? 8 : 5, deg: startDeg + f * sweepDeg)
                        .stroke(tickColor(lit: f <= frac + 0.0001),
                                style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .animation(.easeOut(duration: 0.15), value: index)
                }

                // The needle, springing between detents. Its glow swells with
                // warmth so the dial looks more alive at speed without ever flaring.
                Needle(hub: hub, length: radius - 3,
                       startDeg: startDeg, sweepDeg: sweepDeg, frac: frac)
                    .fill(isActive ? accent
                                   : Color.readingForeground.opacity(0.5))
                    // Glow energy scales with the mode: muted parked, medium hold,
                    // full cruise (see `glowScale`).
                    .shadow(color: accent.opacity((0.4 + warmth * 0.35) * glowScale),
                            radius: 5 + warmth * 4 * glowScale)
                    .animation(snap, value: index)

                // Hub cap — the mechanical pivot.
                Circle()
                    .fill(isActive ? accent : Color.readingForeground.opacity(0.5))
                    .frame(width: isActive ? 11 : 8, height: isActive ? 11 : 8)
                    .overlay(Circle().fill(Color.readingBackground).frame(width: 3, height: 3))
                    .position(hub)
                    .animation(.easeOut(duration: 0.18), value: isActive)

                readout(hub: hub, radius: radius)
            }
            // Ease the lit↔dim swap (arc + needle color, stroke weight, glow) when a
            // hold engages or releases. The hub cap already animated on `isActive`,
            // but the arc/needle/glow only animated on `index` — so starting and
            // stopping a read snapped the gauge's color and glow on and off out of
            // step with the hub. Warming the whole instrument up and back down on the
            // same curve removes that pop.
            .animation(.easeOut(duration: 0.2), value: isActive)
        }
        // A compact instrument — roughly 40% smaller than before — so it reads as
        // a supporting speed gauge near the thumb, not the app's headline feature.
        .frame(width: 74, height: 138)
    }

    private func tickColor(lit: Bool) -> Color {
        guard lit else { return Color.readingForeground.opacity(0.16) }
        return isActive ? accent : Color.readingForeground.opacity(0.4)
    }

    /// The speed readout nestled inside the arc on the screen side of the hub.
    /// *Paused* and *manual* (hold-to-read) render the **identical** grid — same band
    /// + WPM + "wpm", same fonts, same slots, same baselines — so warming from rest to
    /// an active hold never shifts a digit or reflows a line; only the *dial* warms
    /// (lit arc, brighter needle, hotter orange via `isActive`/`glowScale`). Hold is a
    /// clutch, never a named mode, so it carries no state word. *Cruise* hides the
    /// readout entirely — the needle, lit arc, and engaged ring say "locked,
    /// hands-free" — and only re-reveals the WPM, in that same locked grid, while the
    /// speed is being retuned. The WPM always rides the warm accent — the number is
    /// what the eye lands on.
    @ViewBuilder
    private func readout(hub: CGPoint, radius: CGFloat) -> some View {
        let cx = hub.x + (leftHanded ? radius * 0.5 : -radius * 0.5)
        Group {
            switch state {
            case .paused, .manual:
                labelledReadout(top: label)
            case .cruise:
                if revealReadout { labelledReadout(top: label) }
            }
        }
        .position(x: cx, y: hub.y)
        .animation(.easeOut(duration: 0.2), value: state)
        .animation(.easeOut(duration: 0.25), value: revealReadout)
    }

    /// The three-line readout — the band name, the live WPM in the warm accent, and a
    /// small "wpm" suffix. The WPM uses tabular (monospaced) digits so 300, 450, 725…
    /// all occupy the same width — the number never jitters as the band changes. This
    /// one grid is shared by paused, manual, and the brief cruise reveal, which is what
    /// keeps their geometry locked together.
    private func labelledReadout(top: String) -> some View {
        VStack(spacing: 0) {
            Text(top)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.readingForeground)
            Text("\(wpm)")
                .font(.system(size: 17, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(accent)
            Text("wpm")
                .font(.system(size: 8, weight: .medium))
                .foregroundStyle(Color.readingMuted)
        }
        .transition(.opacity)
        .fixedSize()
    }
}

/// A tapered gauge needle with a short counterweight tail, pivoting at `hub`.
/// `frac` is animatable, so the needle springs smoothly between detents.
private struct Needle: Shape {
    let hub: CGPoint
    let length: CGFloat
    let startDeg: Double
    let sweepDeg: Double
    var frac: Double

    var animatableData: Double {
        get { frac }
        set { frac = newValue }
    }

    func path(in _: CGRect) -> Path {
        let a = (startDeg + frac * sweepDeg) * .pi / 180
        let perp = a + .pi / 2
        let baseW: CGFloat = 4
        let tip = CGPoint(x: hub.x + length * cos(a), y: hub.y + length * sin(a))
        let tail = CGPoint(x: hub.x - 16 * cos(a), y: hub.y - 16 * sin(a))
        let b1 = CGPoint(x: hub.x + baseW * cos(perp), y: hub.y + baseW * sin(perp))
        let b2 = CGPoint(x: hub.x - baseW * cos(perp), y: hub.y - baseW * sin(perp))

        var p = Path()
        // Pointer: wide at the hub, tapering to the tip.
        p.move(to: b1); p.addLine(to: tip); p.addLine(to: b2); p.closeSubpath()
        // Counterweight stub behind the hub.
        p.move(to: b1); p.addLine(to: tail); p.addLine(to: b2); p.closeSubpath()
        return p
    }
}

/// A single radial tick notch running from `radius − length` out to `radius`.
private struct TickMark: Shape {
    let hub: CGPoint
    let radius: CGFloat
    let length: CGFloat
    let deg: Double

    func path(in _: CGRect) -> Path {
        let a = deg * .pi / 180
        let outer = CGPoint(x: hub.x + radius * cos(a), y: hub.y + radius * sin(a))
        let inner = CGPoint(x: hub.x + (radius - length) * cos(a),
                            y: hub.y + (radius - length) * sin(a))
        var p = Path()
        p.move(to: inner)
        p.addLine(to: outer)
        return p
    }
}

/// A circular arc sampled as a polyline, so the stroked arc, the ticks, and the
/// knob all share one angle convention (degrees clockwise from 3 o'clock) and
/// stay perfectly aligned. `endDeg` is animatable for a smooth sweep.
private struct GaugeArc: Shape {
    let center: CGPoint
    let radius: CGFloat
    let startDeg: Double
    var endDeg: Double

    var animatableData: Double {
        get { endDeg }
        set { endDeg = newValue }
    }

    func path(in _: CGRect) -> Path {
        var path = Path()
        let steps = 90
        for i in 0...steps {
            let t = Double(i) / Double(steps)
            let rad = (startDeg + (endDeg - startDeg) * t) * .pi / 180
            let pt = CGPoint(x: center.x + radius * cos(rad),
                             y: center.y + radius * sin(rad))
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        return path
    }
}

/// The transient flick-jump label: a chevron pointing the way you travelled and
/// the actual word count, in a calm translucent pill. The arrow leads on a
/// rewind and trails on a fast-forward, so the glance reads as motion. Styling
/// mirrors the back-chevron control (surface fill, hairline border, muted ink)
/// so it belongs to the same quiet family.
private struct NavFlashLabel: View {
    let flash: ReaderViewModel.NavFlash

    private var isBack: Bool { flash.kind != .skipSentence }
    private var labelText: String {
        switch flash.kind {
        case .replaySentence:         "Replay sentence"
        case .replayPreviousSentence: "Previous sentence"
        case .skipSentence:           "Skip sentence"
        }
    }

    var body: some View {
        HStack(spacing: 7) {
            if isBack { chevron }
            Text(labelText)
            if !isBack { chevron }
        }
        .font(.system(size: 17, weight: .semibold))
        .foregroundStyle(Color.readingMuted)
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .background(Color.readingSurface.opacity(0.82), in: Capsule())
        .overlay(Capsule().stroke(Color.readingBorder, lineWidth: 1))
    }

    private var chevron: some View {
        Image(systemName: isBack ? "chevron.left" : "chevron.right")
            .font(.system(size: 15, weight: .bold))
    }
}

/// Subtle bottom progress line.
private struct ProgressLine: View {
    let progress: Double
    /// Speed warmth (0…1): the fill warms toward hot orange and lifts slightly in
    /// presence as pace climbs, keeping the foot of the screen in step with the
    /// rest of the accent family.
    var warmth: Double = 0

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.readingForeground.opacity(0.09))
                // Brighter, slightly more present vermillion fill so progress reads
                // clearly without ever shouting — still tertiary to the word.
                Capsule()
                    .fill(Color.readingAccent(warmth: warmth).opacity(0.72 + warmth * 0.22))
                    .frame(width: max(0, min(1, progress)) * geo.size.width)
            }
        }
        .frame(height: 3)
    }
}

/// The drag grip layered over `ProgressLine`. A transparent full-width strip maps
/// horizontal touches to a token (`scrub(toProgress:)`), with a thumb handle that
/// brightens and grows while dragging and a centered "412 / 1,920 · 21%" readout
/// floating above the line. Reading pauses on touch-down and resumes on release
/// only if it was already On — all handled in the view model; this view is just
/// the gesture and its feedback. A tap is a zero-length drag, so it seeks too.
private struct ProgressScrubber: View {
    let viewModel: ReaderViewModel
    @State private var dragging = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let p = max(0, min(1, viewModel.displayedProgress))
            let cx = CGFloat(p) * w

            ZStack {
                // Full strip is the hit area, even where the line is transparent.
                Color.clear.contentShape(Rectangle())

                Circle()
                    .fill(Color.readingAccent(warmth: viewModel.speedWarmth))
                    .frame(width: dragging ? 17 : 11, height: dragging ? 17 : 11)
                    .overlay(Circle().stroke(Color.readingBackground.opacity(0.55), lineWidth: 1.5))
                    .shadow(color: .black.opacity(0.3), radius: dragging ? 6 : 3, y: 1)
                    .opacity(dragging ? 1 : 0.5)
                    .position(x: cx, y: geo.size.height / 2)
                    .animation(.easeOut(duration: 0.16), value: dragging)

                if dragging {
                    ScrubReadout(timeLeft: viewModel.remainingTimeLabel,
                                 progress: p)
                        // Floats above the line; not clipped by the strip bounds.
                        .position(x: w / 2, y: -14)
                        .transition(.opacity)
                }
            }
            .frame(width: w, height: geo.size.height)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !dragging {
                            viewModel.beginScrub()
                            dragging = true
                        }
                        viewModel.scrub(toProgress: Double(value.location.x / w))
                    }
                    .onEnded { _ in
                        viewModel.endScrub()
                        dragging = false
                    }
            )
        }
        .frame(height: 40)
    }
}

/// The transient scrub position readout — time left first (the human question:
/// "can I finish this?"), percent as the quiet secondary — in the same calm
/// translucent pill as the flick flash, so it reads as the same quiet family.
/// Subtle and non-modal; only ever up while a finger is on the scrubber.
private struct ScrubReadout: View {
    let timeLeft: String
    let progress: Double

    var body: some View {
        Text("\(timeLeft) left  ·  \(Int((progress * 100).rounded()))%")
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(Color.readingForeground)
            .monospacedDigit()
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Color.readingSurface.opacity(0.92), in: Capsule())
            .overlay(Capsule().stroke(Color.readingBorder, lineWidth: 1))
            .fixedSize()
    }
}
