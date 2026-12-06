import SwiftUI
import UIKit

/// The paused "where am I" surface. When the reader rests, the foot of the screen
/// shows a calm, natively scrollable window of the surrounding prose — the active
/// word in vermillion, the current sentence in full ink, the rest dimmer — so you can
/// inspect where you are without leaving the reading surface.
///
/// Native momentum is the whole point: the `UITextView` owns its own pan, so the
/// window glides, decelerates, and rubber-bands like any iOS scroll surface. The
/// reader's other actions (hold-to-read, double-tap Cruise) are owned here too, by
/// UIKit gesture recognizers, so the band is a self-contained instrument.
///
///   • **Correct occurrence.** The active word is highlighted by token *index* →
///     character range (`ReadingContext.proseMap`), never by string search, so the
///     third "the" in "the the the" lights up — not the first one a search finds.
///   • **Highlight ≠ scroll.** The highlight follows the active token every render;
///     the viewport only re-centers on a discrete `recenterKey` bump (pause, scrub,
///     flick, locator tap), so free manual scrolling never snaps back.
struct Threadline: View {
    let viewModel: ReaderViewModel
    /// Fixed viewport height — sized by the caller so the block never collides with
    /// the pivot word up top or the progress cluster below.
    let height: CGFloat
    /// Ready-state context is decorative, so it hides the native scroll bar;
    /// paused inspection keeps it as a useful affordance.
    let showsScrollIndicator: Bool
    let centersText: Bool
    /// A still press-and-hold crossed the read gate: start reading.
    let onHoldRead: () -> Void
    /// The read-initiating hold lifted: pause.
    let onRelease: () -> Void
    /// A clean double tap: toggle Cruise.
    let onCruiseToggle: () -> Void
    /// Reports whether the active word has scrolled out of the comfort band, so the
    /// parent can show/hide the return-to-word control in the edge lane. The button
    /// itself now lives outside this view, beside the prose — never over the text.
    let onOffCenterChange: (Bool) -> Void

    init(
        viewModel: ReaderViewModel,
        height: CGFloat,
        showsScrollIndicator: Bool = true,
        centersText: Bool = false,
        onHoldRead: @escaping () -> Void,
        onRelease: @escaping () -> Void,
        onCruiseToggle: @escaping () -> Void,
        onOffCenterChange: @escaping (Bool) -> Void
    ) {
        self.viewModel = viewModel
        self.height = height
        self.showsScrollIndicator = showsScrollIndicator
        self.centersText = centersText
        self.onHoldRead = onHoldRead
        self.onRelease = onRelease
        self.onCruiseToggle = onCruiseToggle
        self.onOffCenterChange = onOffCenterChange
    }

    var body: some View {
        GeometryReader { geo in
            ThreadlineTextView(
                tokens: viewModel.tokens,
                latexSpans: viewModel.latexSpans,
                activeIndex: viewModel.threadlineHighlightedIndex,
                scrollTargetIndex: viewModel.threadlineScrollTargetIndex,
                previewIndex: viewModel.readAloudPreviewIndex,
                recenterKey: viewModel.contextRecenterTick,
                followsActiveIndex: viewModel.isReadAloudFollowingAudio,
                allowsReadingGestures: !viewModel.isReadingAloud,
                showsScrollIndicator: showsScrollIndicator,
                centersText: centersText,
                prosePointSize: viewModel.proseSize.pointSize,
                lineSpacing: viewModel.proseSpacing.lineSpacing,
                paragraphSpacing: viewModel.proseSpacing.paragraphSpacing,
                containerWidth: geo.size.width,
                onHoldRead: onHoldRead,
                onRelease: onRelease,
                onCruiseToggle: onCruiseToggle,
                onManualScroll: viewModel.detachReadAloudView,
                onOffCenterChange: onOffCenterChange
            )
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        // Soft top/bottom dissolve so the outer lines melt into the reading space
        // and the eye settles on the centered active word.
        .mask(
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.0),
                    .init(color: .black, location: 0.14),
                    .init(color: .black, location: 0.86),
                    .init(color: .clear, location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }
}

/// A natively scrollable `UITextView` bridge. Renders the full clean prose as one
/// attributed string, highlights the active token's range, scrolls that range to
/// slightly-above-center on a `recenterKey` bump, and owns the band's gesture
/// recognizers (long-press → read, double-tap → Cruise). TextKit handles long
/// single paragraphs (500+ words) cheaply and gives the exact glyph rect needed to
/// center precisely.
private struct ThreadlineTextView: UIViewRepresentable {
    let tokens: [ReadingToken]
    let latexSpans: [LatexSpan]
    let activeIndex: Int
    /// Token the viewport should center on after a discrete recenter request. A
    /// narration scrub uses its preview here while `activeIndex` stays on audio.
    let scrollTargetIndex: Int
    /// Optional non-authoritative narration preview, drawn as a quiet underline
    /// rather than the vermillion spoken-word highlight.
    let previewIndex: Int?
    /// Bumped by the view model on each pause/scrub/flick/locator-tap; the window
    /// re-centers on the active word only when this changes.
    let recenterKey: Int
    /// Narration owns the cursor while it is speaking, so the viewport follows an
    /// active word that reaches the comfort-band edge. Normal paused inspection
    /// remains free-scrolling and still recenters only on `recenterKey` bumps.
    let followsActiveIndex: Bool
    let allowsReadingGestures: Bool
    let showsScrollIndicator: Bool
    let centersText: Bool
    let prosePointSize: CGFloat
    let lineSpacing: CGFloat
    let paragraphSpacing: CGFloat
    let containerWidth: CGFloat
    let onHoldRead: () -> Void
    let onRelease: () -> Void
    let onCruiseToggle: () -> Void
    let onManualScroll: () -> Void
    let onOffCenterChange: (Bool) -> Void

    // Tunables (see plan Global Constraints).
    private static let minHoldToRead: TimeInterval = ReaderGestures.holdToReadDelay
    private static let holdAllowableMovement: CGFloat = 10
    private static let recenterBias: CGFloat = 0.40       // active word 40% down
    private static let comfortLow: CGFloat = 0.20         // off-center below this…
    private static let comfortHigh: CGFloat = 0.60        // …or above this

    // Calm, rounded body type matching the reading surface. Scaled for Dynamic Type.
    private func font(bold: Bool) -> UIFont {
        // Keep identical font metrics for every emphasis tier. Swapping the
        // active word to semibold changes glyph advances and can re-wrap the
        // paragraph as narration moves. A negative stroke below supplies the
        // visual weight without changing layout.
        let base = UIFont.systemFont(ofSize: prosePointSize, weight: .regular)
        let rounded = base.fontDescriptor.withDesign(.rounded).map {
            UIFont(descriptor: $0, size: prosePointSize)
        } ?? base
        return UIFontMetrics(forTextStyle: .body).scaledFont(for: rounded)
    }

    // Three legibility tiers: surrounding text dim but readable, the current
    // sentence full ink as the "you are here" line, the active word in the theme's
    // accent on top. Computed so each mount picks up the live theme's palette
    // (a theme change remounts the band via ContentView's identity swap).
    private static var surroundColor: UIColor {
        ThemePalette.uiColor(SkimTheme.current.palette.foreground, alpha: 0.55)
    }
    private static var sentenceColor: UIColor {
        ThemePalette.uiColor(SkimTheme.current.palette.foreground)
    }
    private static var activeColor: UIColor {
        ThemePalette.uiColor(SkimTheme.current.palette.accent)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    /// Owns recognizer targets + scroll delegate, and caches what is needed to
    /// recompute the active range's on-screen position as the user scrolls.
    final class Coordinator: NSObject, UITextViewDelegate, UIScrollViewDelegate, UIGestureRecognizerDelegate {
        var signature = ""
        var latexAppearance = ""
        var map = ReadingContext.ProseMap(text: "", ranges: [])
        var previousSentence: NSRange?
        var previousActive: NSRange?
        var previousPreview: NSRange?
        var lastRecenterKey = Int.min
        var lastActiveIndex = Int.min
        /// Range currently highlighted active — its rect drives off-center detection.
        var activeRange = NSRange(location: NSNotFound, length: 0)
        /// True between long-press `.began` and its end: a read started from the band.
        var didHoldRead = false
        /// Latched off-center value, so the SwiftUI binding only fires on a change.
        var reportedOffCenter = false
        /// `systemUptime` of the last instant the band was scrolling under a finger
        /// drag or its momentum. A hold landing within `scrollSettleGrace` of this is
        /// read as "catch the glide", not "start reading" — so resting a thumb on a
        /// coasting band stops it (the native feel) instead of tripping a read.
        var lastScrollActivity: TimeInterval = -.greatestFiniteMagnitude
        /// Window after the band last moved during which holds are swallowed. Spans
        /// the long-press gate so a press that *halts* momentum can't then read.
        static let scrollSettleGrace: TimeInterval = 0.25

        /// True while the band is still under a finger or coasting, or settled only a
        /// moment ago — the press is catching the glide, not asking to read.
        private var isSettling: Bool {
            guard let tv = textView else { return false }
            if tv.isDragging || tv.isDecelerating { return true }
            return ProcessInfo.processInfo.systemUptime - lastScrollActivity < Self.scrollSettleGrace
        }

        // Closures refreshed every `updateUIView` so they never go stale.
        var onHoldRead: () -> Void = {}
        var onRelease: () -> Void = {}
        var onCruiseToggle: () -> Void = {}
        var onManualScroll: () -> Void = {}
        var onOffCenterChange: (Bool) -> Void = { _ in }
        var recenterBias: CGFloat = 0.40
        var comfortLow: CGFloat = 0.20
        var comfortHigh: CGFloat = 0.60
        weak var textView: UITextView?
        weak var longPress: UILongPressGestureRecognizer?
        weak var doubleTap: UITapGestureRecognizer?
        weak var singleTap: UITapGestureRecognizer?

        @objc func handleLongPress(_ gr: UILongPressGestureRecognizer) {
            switch gr.state {
            case .began:
                // Ignore a hold that lands on a coasting (or just-settled) band: that
                // press is there to arrest the momentum, not to start a read.
                if isSettling {
                    didHoldRead = false
                    return
                }
                didHoldRead = true
                onHoldRead()
            case .ended, .cancelled, .failed:
                if didHoldRead { onRelease() }
                didHoldRead = false
            default:
                break
            }
        }

        @objc func handleDoubleTap(_ gr: UITapGestureRecognizer) {
            // The recognizers run simultaneously, so an unhurried second tap can
            // outlast the hold gate and start a read before this fires. A
            // recognized double tap is not a hold: end that read first so the
            // toggle sees the resting state it interrupted. (Before, toggleCruise
            // saw `.precisionHeld`, did nothing, and the release then paused.)
            if didHoldRead {
                didHoldRead = false
                onRelease()
            }
            onCruiseToggle()
        }

        /// A single tap toggles Cruise, same as on the open surface. It waits for
        /// the double tap and the hold to fail, so a double tap or a hold-release
        /// never also counts. A tap that lands on a coasting band is catching the
        /// glide, not asking to read.
        @objc func handleSingleTap(_ gr: UITapGestureRecognizer) {
            guard !isSettling else { return }
            onCruiseToggle()
        }

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            lastScrollActivity = ProcessInfo.processInfo.systemUptime
            let detach = onManualScroll
            DispatchQueue.main.async { detach() }
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            // Only user-driven motion arms the settle grace; a programmatic recenter
            // animation (isDragging/isDecelerating both false) must not block a read.
            if scrollView.isDragging || scrollView.isDecelerating {
                lastScrollActivity = ProcessInfo.processInfo.systemUptime
            }
            updateOffCenter()
        }

        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            lastScrollActivity = ProcessInfo.processInfo.systemUptime
        }

        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
            lastScrollActivity = ProcessInfo.processInfo.systemUptime
        }

        /// Where the active word's vertical mid-point sits in the viewport (0 = top,
        /// 1 = bottom); off-center when it leaves the comfort band or scrolls away.
        func updateOffCenter() {
            guard let off = activeIsOutsideComfort() else { return }
            if off != reportedOffCenter {
                reportedOffCenter = off
                // UITextView can report a scroll synchronously while SwiftUI is
                // updating this representable (for example, after a text-storage
                // highlight edit). Defer the binding write to the next main turn
                // so narration never mutates SwiftUI state inside view rendering.
                let report = onOffCenterChange
                DispatchQueue.main.async { report(off) }
            }
        }

        func activeIsOutsideComfort() -> Bool? {
            guard let tv = textView, tv.bounds.height > 0,
                  activeRange.location != NSNotFound else { return nil }
            let layout = tv.layoutManager
            let glyphRange = layout.glyphRange(forCharacterRange: activeRange, actualCharacterRange: nil)
            var rect = layout.boundingRect(forGlyphRange: glyphRange, in: tv.textContainer)
            rect.origin.y += tv.textContainerInset.top
            let frac = (rect.midY - tv.contentOffset.y) / tv.bounds.height
            return frac < comfortLow || frac > comfortHigh
        }

        // Let the scroll view's pan run alongside our recognizers.
        func gestureRecognizer(_ g: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }
    }

    func makeUIView(context: Context) -> UITextView {
        // Explicit TextKit 1 stack so `layoutManager` glyph metrics are available.
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: .zero)
        container.widthTracksTextView = true
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)

        let textView = UITextView(frame: .zero, textContainer: container)
        textView.isEditable = false
        textView.isSelectable = false
        textView.accessibilityIdentifier = "reader.threadline"
        // Interactive + natively scrollable: this is what buys momentum/bounce.
        textView.isUserInteractionEnabled = true
        textView.isScrollEnabled = true
        textView.alwaysBounceVertical = true
        textView.showsVerticalScrollIndicator = showsScrollIndicator
        textView.indicatorStyle = .white
        textView.delaysContentTouches = false
        textView.backgroundColor = .clear
        textView.contentInsetAdjustmentBehavior = .never
        // Prose uses the full Threadline width now; keep a slim right gutter so the
        // scroll indicator never sits on the last glyphs.
        textView.textContainerInset = UIEdgeInsets(top: 10, left: 0, bottom: 10, right: 6)

        let coord = context.coordinator
        coord.textView = textView
        textView.delegate = coord

        // Hold-to-read: a still press past the gate starts reading; moving past the
        // small allowance fails this and the scroll pan wins.
        let longPress = UILongPressGestureRecognizer(target: coord, action: #selector(Coordinator.handleLongPress(_:)))
        longPress.minimumPressDuration = Self.minHoldToRead
        longPress.allowableMovement = Self.holdAllowableMovement
        longPress.delegate = coord
        coord.longPress = longPress
        textView.addGestureRecognizer(longPress)

        // Double-tap → Cruise. A clean quick double tap won't trip the longer press.
        let doubleTap = UITapGestureRecognizer(target: coord, action: #selector(Coordinator.handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.delegate = coord
        coord.doubleTap = doubleTap
        textView.addGestureRecognizer(doubleTap)

        // Single tap → Cruise too; never when the press was a hold or a double tap.
        let singleTap = UITapGestureRecognizer(target: coord, action: #selector(Coordinator.handleSingleTap(_:)))
        singleTap.numberOfTapsRequired = 1
        singleTap.require(toFail: doubleTap)
        singleTap.require(toFail: longPress)
        singleTap.delegate = coord
        coord.singleTap = singleTap
        textView.addGestureRecognizer(singleTap)

        return textView
    }

    func updateUIView(_ textView: UITextView, context: Context) {
        let coord = context.coordinator
        coord.textView = textView
        coord.onHoldRead = onHoldRead
        coord.onRelease = onRelease
        coord.onCruiseToggle = onCruiseToggle
        coord.onManualScroll = onManualScroll
        coord.onOffCenterChange = onOffCenterChange
        coord.recenterBias = Self.recenterBias
        coord.comfortLow = Self.comfortLow
        coord.comfortHigh = Self.comfortHigh
        textView.showsVerticalScrollIndicator = showsScrollIndicator
        coord.longPress?.isEnabled = allowsReadingGestures
        coord.doubleTap?.isEnabled = allowsReadingGestures
        coord.singleTap?.isEnabled = allowsReadingGestures
        let activeLatex = latexSpans.first { $0.tokenRange.contains(activeIndex) }
        textView.accessibilityValue = activeLatex?.latex
            ?? (tokens.indices.contains(activeIndex) ? tokens[activeIndex].text : nil)
        textView.accessibilityHint = activeLatex == nil ? nil : "Typeset math"

        // Rebuild prose/ranges when the token set changes. When math is present,
        // also redraw only as its sentence/active span changes: text attributes
        // recolor live, while a typeset attachment's ink is baked into its image.
        let signature = "\(tokens.first?.id.uuidString ?? "")#\(tokens.count)#\(prosePointSize)#\(lineSpacing)"
        let activeSentence = tokens.indices.contains(activeIndex)
            ? tokens[activeIndex].sentenceIndex : -1
        let activeSpan = latexSpans.firstIndex { $0.tokenRange.contains(activeIndex) } ?? -1
        let attachmentWidth = max(120, containerWidth - 6)
        let latexAppearance = latexSpans.isEmpty
            ? "none"
            : "\(activeSentence)#\(activeSpan)#\(Int(attachmentWidth.rounded()))"
        let documentChanged = signature != coord.signature
        if documentChanged || latexAppearance != coord.latexAppearance {
            coord.signature = signature
            coord.latexAppearance = latexAppearance
            let rendered = baseAttributed(
                tokens: tokens,
                latexSpans: latexSpans,
                activeIndex: activeIndex,
                maxAttachmentWidth: attachmentWidth)
            coord.map = rendered.map
            coord.previousSentence = nil
            coord.previousActive = nil
            coord.previousPreview = nil
            coord.lastActiveIndex = Int.min
            if documentChanged { coord.lastRecenterKey = Int.min }
            textView.textStorage.setAttributedString(rendered.text)
        }

        guard coord.map.ranges.indices.contains(activeIndex) else { return }
        let active = coord.map.ranges[activeIndex]
        coord.activeRange = active

        let indexChanged = activeIndex != coord.lastActiveIndex
        let keyChanged = recenterKey != coord.lastRecenterKey

        // Highlight follows the active token every time it changes — independent of
        // scrolling, so the vermillion word is always correct even mid-scroll.
        if indexChanged {
            let sentence = sentenceRange(activeIndex: activeIndex, map: coord.map)
            let storage = textView.textStorage
            storage.beginEditing()
            if let previousActive = coord.previousActive,
               previousActive.location != NSNotFound {
                storage.removeAttribute(.strokeWidth, range: previousActive)
            }
            if let previous = coord.previousSentence, previous.location != NSNotFound {
                storage.addAttribute(.foregroundColor, value: Self.surroundColor, range: previous)
                storage.addAttribute(.font, value: font(bold: false), range: previous)
            }
            storage.addAttribute(.foregroundColor, value: Self.sentenceColor, range: sentence)
            storage.addAttribute(.font, value: font(bold: false), range: sentence)
            storage.addAttribute(.foregroundColor, value: Self.activeColor, range: active)
            storage.addAttribute(.font, value: font(bold: true), range: active)
            storage.addAttribute(.strokeWidth, value: -1.25, range: active)
            storage.endEditing()
            coord.previousSentence = sentence
            coord.previousActive = active
            coord.lastActiveIndex = activeIndex
        }

        let preview = previewIndex.flatMap { index in
            coord.map.ranges.indices.contains(index) && index != activeIndex
                ? coord.map.ranges[index] : nil
        }
        if preview != coord.previousPreview {
            let storage = textView.textStorage
            storage.beginEditing()
            if let previous = coord.previousPreview,
               previous.location != NSNotFound {
                storage.removeAttribute(.underlineStyle, range: previous)
                storage.removeAttribute(.underlineColor, range: previous)
            }
            if let preview, preview.location != NSNotFound {
                storage.addAttribute(
                    .underlineStyle,
                    value: NSUnderlineStyle.single.rawValue,
                    range: preview)
                storage.addAttribute(
                    .underlineColor,
                    value: Self.activeColor.withAlphaComponent(0.62),
                    range: preview)
            }
            storage.endEditing()
            coord.previousPreview = preview
        }

        // Re-center ONLY on a discrete recenter bump — never just because the active
        // index moved — so free manual scrolling is never yanked back.
        if keyChanged {
            // The very first centering after a (re)mount or a text swap must be
            // *instant*: the band arrives already in place under its opacity
            // transition, instead of animating a fast scroll from the top of the
            // prose — the "scroll rush" this kills.
            let firstCenter = coord.lastRecenterKey == Int.min
            coord.lastRecenterKey = recenterKey
            let target = coord.map.ranges.indices.contains(scrollTargetIndex)
                ? coord.map.ranges[scrollTargetIndex] : active
            DispatchQueue.main.async {
                center(textView, on: target, bias: Self.recenterBias,
                       instant: firstCenter)
                coord.updateOffCenter()
            }
        } else if indexChanged, followsActiveIndex {
            // Read aloud advances on measured voice timestamps. Let the active
            // word travel naturally through the comfort band, then glide the prose
            // just enough to keep it visible; do not recenter on every syllable.
            DispatchQueue.main.async {
                if coord.activeIsOutsideComfort() == true {
                    center(textView, on: active, bias: Self.recenterBias)
                }
                coord.updateOffCenter()
            }
        }
    }

    /// The whole prose, dim and calm — with native TeX attachments replacing
    /// recognized formulas. Every canonical token inside one formula maps to the
    /// same attachment range, so narration and resume positions remain exact.
    private func baseAttributed(
        tokens: [ReadingToken],
        latexSpans: [LatexSpan],
        activeIndex: Int,
        maxAttachmentWidth: CGFloat
    ) -> (text: NSAttributedString, map: ReadingContext.ProseMap) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = lineSpacing
        paragraph.paragraphSpacing = paragraphSpacing
        paragraph.alignment = centersText ? .center : .natural
        let baseFont = font(bold: false)
        let baseAttributes: [NSAttributedString.Key: Any] = [
            .font: baseFont,
            .foregroundColor: Self.surroundColor,
            .paragraphStyle: paragraph,
        ]
        let output = NSMutableAttributedString()
        var ranges = Array(
            repeating: NSRange(location: NSNotFound, length: 0),
            count: tokens.count)
        let spanByStart = Dictionary(uniqueKeysWithValues: latexSpans.map {
            ($0.tokenRange.lowerBound, $0)
        })
        let activeSentence = tokens.indices.contains(activeIndex)
            ? tokens[activeIndex].sentenceIndex : -1
        var index = 0

        while index < tokens.count {
            if index > 0 {
                let separator = tokens[index].paragraphIndex != tokens[index - 1].paragraphIndex
                    ? "\n\n" : " "
                output.append(NSAttributedString(string: separator, attributes: baseAttributes))
            }

            if let span = spanByStart[index] {
                let start = output.length
                if !span.prefix.isEmpty {
                    output.append(NSAttributedString(string: span.prefix, attributes: baseAttributes))
                }
                let isActive = span.tokenRange.contains(activeIndex)
                let color = isActive ? Self.activeColor
                    : (tokens[index].sentenceIndex == activeSentence
                       ? Self.sentenceColor : Self.surroundColor)
                if let image = LatexImageFactory.image(
                    latex: span.latex,
                    fontSize: baseFont.pointSize,
                    color: color,
                    display: span.isDisplay
                ) {
                    let maxHeight = baseFont.lineHeight * (span.isDisplay ? 1.8 : 1.35)
                    let scale = min(1, maxAttachmentWidth / image.size.width,
                                    maxHeight / image.size.height)
                    let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                    let attachment = NSTextAttachment()
                    attachment.image = image
                    attachment.bounds = CGRect(
                        x: 0,
                        y: (baseFont.capHeight - size.height) / 2,
                        width: size.width,
                        height: size.height)
                    output.append(NSAttributedString(attachment: attachment))
                } else {
                    output.append(NSAttributedString(string: span.latex, attributes: baseAttributes))
                }
                if !span.suffix.isEmpty {
                    output.append(NSAttributedString(string: span.suffix, attributes: baseAttributes))
                }
                let range = NSRange(location: start, length: max(1, output.length - start))
                for tokenIndex in span.tokenRange where ranges.indices.contains(tokenIndex) {
                    ranges[tokenIndex] = range
                }
                index = span.tokenRange.upperBound
            } else {
                let start = output.length
                output.append(NSAttributedString(string: tokens[index].text, attributes: baseAttributes))
                ranges[index] = NSRange(
                    location: start,
                    length: tokens[index].text.utf16.count)
                index += 1
            }
        }

        return (output, ReadingContext.ProseMap(text: output.string, ranges: ranges))
    }

    /// The character span of the sentence the active token belongs to. Tokens carry
    /// a monotonic `sentenceIndex` (and a sentence never crosses a paragraph break),
    /// so the sentence's tokens are contiguous — widen out from the active token
    /// while the index holds, then union the end ranges.
    private func sentenceRange(activeIndex: Int, map: ReadingContext.ProseMap) -> NSRange {
        let sentence = tokens[activeIndex].sentenceIndex
        var lo = activeIndex, hi = activeIndex
        while lo - 1 >= 0, tokens[lo - 1].sentenceIndex == sentence { lo -= 1 }
        while hi + 1 < tokens.count, tokens[hi + 1].sentenceIndex == sentence { hi += 1 }
        let start = map.ranges[lo].location
        let end = map.ranges[hi].location + map.ranges[hi].length
        return NSRange(location: start, length: end - start)
    }

    /// Scroll so the active range sits `bias` of the way down the viewport (0.40 =
    /// slightly above center), clamped to the scrollable bounds. The clamp alone
    /// handles begin (pins near top), end (pins at bottom), and text shorter than
    /// the viewport (nothing to scroll).
    ///
    /// Motion policy — the band must never *race* through prose:
    ///   • `instant` (the first centering after a mount/text swap) jumps with no
    ///     animation at all; the band's own fade is the only motion.
    ///   • A **near** target (≤ 1.5 viewport heights away) glides with the native
    ///     animated scroll — a locator tap after a small drift stays smooth.
    ///   • A **far** target jumps under a short cross-dissolve instead of a
    ///     high-velocity scroll blur.
    private func center(_ textView: UITextView, on range: NSRange, bias: CGFloat,
                        instant: Bool = false) {
        guard textView.bounds.height > 0, range.location != NSNotFound else { return }
        let layout = textView.layoutManager
        layout.ensureLayout(for: textView.textContainer)

        let glyphRange = layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        var rect = layout.boundingRect(forGlyphRange: glyphRange, in: textView.textContainer)
        rect.origin.y += textView.textContainerInset.top

        let target = rect.midY - textView.bounds.height * bias
        let maxOffset = max(0, textView.contentSize.height - textView.bounds.height)
        let y = min(max(0, target), maxOffset)

        if instant {
            textView.setContentOffset(CGPoint(x: 0, y: y), animated: false)
            return
        }
        let distance = abs(y - textView.contentOffset.y)
        if distance <= textView.bounds.height * 1.5 {
            textView.setContentOffset(CGPoint(x: 0, y: y), animated: true)
        } else {
            UIView.transition(with: textView, duration: 0.18,
                              options: [.transitionCrossDissolve, .allowUserInteraction]) {
                textView.setContentOffset(CGPoint(x: 0, y: y), animated: false)
            }
        }
    }
}
