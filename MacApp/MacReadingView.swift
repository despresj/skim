import SwiftUI

/// The summon panel's whole surface. One quiet card: idle rests over recents,
/// ready shows an honest time estimate, holding space runs the pivot-anchored
/// word stream, releasing reveals the local prose context. Controls stay
/// keyboard gestures plus temporary feedback — no permanent chrome.
struct MacReadingView: View {
    @ObservedObject var model: MacReaderViewModel
    @Environment(\.colorScheme) private var scheme

    private var palette: MacPalette { model.theme.palette }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            MacPalette.resolve(palette.canvasTop, scheme),
                            MacPalette.resolve(palette.background, scheme),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(borderColor, lineWidth: 1)
                )

            content
                .padding(.horizontal, 28)
                .padding(.top, 26)
                .padding(.bottom, 20)

            if model.state != .idle {
                progressHairline
            }

            if let note = model.note {
                notePill(note)
            }
        }
        .frame(width: 680, height: 400)
        .animation(.easeOut(duration: 0.16), value: model.state)
        .animation(.easeOut(duration: 0.16), value: model.note)
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle:
            idleView
        case .ready:
            readyView
        case .precisionHeld, .cruisePlaying:
            readingView(paused: false)
        case .paused:
            readingView(paused: true)
        case .completed:
            completedView
        }
    }

    // MARK: - Idle

    private var idleView: some View {
        VStack(spacing: 0) {
            wordmark
            Spacer()
            Text("Clipboard is empty — copy something to read.")
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(muted)
            Spacer()
            if !model.recents.isEmpty {
                recentsList
            }
            hintRow(model.recents.isEmpty
                    ? "esc close"
                    : "↑ ↓ choose · ⏎ resume · esc close")
        }
    }

    private var recentsList: some View {
        VStack(spacing: 4) {
            ForEach(Array(model.recents.enumerated()), id: \.element.id) { i, item in
                recentRow(item, selected: i == model.recentsSelection)
                    .onTapGesture {
                        model.recentsSelection = i
                        model.load(item: item)
                    }
            }
        }
        .padding(.bottom, 16)
    }

    private func recentRow(_ item: ReadItem, selected: Bool) -> some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 1)
                .fill(selected ? thread : .clear)
                .frame(width: 2.5, height: 16)
            Text(item.title ?? "Untitled")
                .font(.system(size: 13, weight: selected ? .semibold : .medium, design: .rounded))
                .foregroundStyle(selected ? foreground : muted)
                .lineLimit(1)
            Spacer()
            Text(recentTrailing(item))
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(muted.opacity(0.8))
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 10)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(selected ? MacPalette.resolve(palette.surface, scheme) : .clear)
        )
        .contentShape(Rectangle())
    }

    /// Word-count arithmetic, not a re-tokenize: five rows re-render on every
    /// arrow key, and tokenizing five article bodies for a list label would be
    /// felt. The label is a glance, the honest per-token estimate appears once
    /// the read is loaded.
    private func recentTrailing(_ item: ReadItem) -> String {
        if item.status == .completed { return "✓" }
        let remainingWords = max(0, item.wordCount - item.lastTokenIndex)
        let seconds = Double(remainingWords) * 60.0 / Double(max(1, item.lastWpm))
        return ReadTimeEstimate.compact(seconds) + " left"
    }

    // MARK: - Ready

    private var readyView: some View {
        VStack(spacing: 0) {
            title
            Spacer()
            VStack(spacing: 14) {
                Text(model.remainingLabel)
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                    .foregroundStyle(foreground)
                Text("hold space to read")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(muted)
            }
            Spacer()
            hintRow("↑ ↓ speed · t theme · esc close")
        }
    }

    // MARK: - Reading / paused

    private func readingView(paused: Bool) -> some View {
        VStack(spacing: 0) {
            if paused { title } else { Color.clear.frame(height: 16) }
            Spacer()
            PivotWordView(
                word: model.currentWord,
                thread: thread,
                foreground: foreground,
                notch: muted.opacity(0.45)
            )
            Spacer()
            if paused {
                contextStrip
                    .padding(.bottom, 14)
                hintRow("space resume · ← → sentence · ⏎ capture · c copy")
            } else {
                Color.clear.frame(height: 14)
                hintRow("")
            }
        }
    }

    private var contextStrip: some View {
        let w = model.contextWindow
        var text = AttributedString(w.before.isEmpty ? "" : w.before + " ")
        text.foregroundColor = muted.opacity(0.85)
        var current = AttributedString(w.current)
        current.foregroundColor = thread
        var after = AttributedString(w.after.isEmpty ? "" : " " + w.after)
        after.foregroundColor = muted.opacity(0.55)
        return Text(text + current + after)
            .font(.system(size: 13.5, weight: .medium, design: .rounded))
            .lineSpacing(4)
            .lineLimit(3)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 540)
    }

    // MARK: - Completed

    private var completedView: some View {
        VStack(spacing: 0) {
            title
            Spacer()
            VStack(spacing: 12) {
                Text("finished")
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .foregroundStyle(foreground)
                Rectangle()
                    .fill(thread)
                    .frame(width: 34, height: 2.5)
                    .clipShape(Capsule())
            }
            Spacer()
            hintRow("space read again · ⏎ capture last line · esc close")
        }
    }

    // MARK: - Shared pieces

    private var wordmark: some View {
        Text("SKIM")
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .tracking(5)
            .foregroundStyle(muted.opacity(0.7))
    }

    private var title: some View {
        Text(model.title)
            .font(.system(size: 12, weight: .medium, design: .rounded))
            .foregroundStyle(muted.opacity(0.8))
            .lineLimit(1)
            .frame(maxWidth: 480)
    }

    private func hintRow(_ hint: String) -> some View {
        Text(hint)
            .font(.system(size: 10.5, weight: .medium, design: .rounded))
            .foregroundStyle(muted.opacity(0.55))
            .frame(height: 14)
    }

    private var progressHairline: some View {
        VStack {
            Spacer()
            HStack {
                Spacer()
                Text(model.remainingLabel)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(muted.opacity(0.7))
                    .padding(.trailing, 24)
                    .padding(.bottom, 7)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(muted.opacity(0.16))
                    Capsule()
                        .fill(thread)
                        .frame(width: max(0, geo.size.width * model.progress))
                }
            }
            .frame(height: 2.5)
            .padding(.horizontal, 26)
            .padding(.bottom, 16)
        }
    }

    private func notePill(_ note: TransientNote) -> some View {
        VStack {
            Text(note.text)
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .foregroundStyle(foreground)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(
                    Capsule().fill(MacPalette.resolve(palette.surface, scheme))
                        .overlay(Capsule().strokeBorder(borderColor, lineWidth: 1))
                )
                .padding(.top, 18)
            Spacer()
        }
        .transition(.opacity)
    }

    // MARK: - Colors

    private var foreground: Color { MacPalette.resolve(palette.foreground, scheme) }
    private var muted: Color { MacPalette.resolve(palette.muted, scheme) }
    private var thread: Color { palette.thread(scheme, warmth: model.liveBand.warmth) }
    private var borderColor: Color {
        scheme == .dark ? .white.opacity(0.08) : .black.opacity(0.08)
    }
}

/// The sacred center: one word, its ORP pivot letter locked to a fixed anchor
/// so the eye never travels. Long words shrink before they shift, via the
/// shared `PivotFitSolver`. Notches above and below mark the anchor — the
/// invisible rail made barely visible.
private struct PivotWordView: View {
    let word: String
    let thread: Color
    let foreground: Color
    let notch: Color

    private let baseSize: CGFloat = 56
    private let minSize: CGFloat = 30
    private let kern: CGFloat = 0.5
    private let margin: CGFloat = 30
    /// Pivot anchor as a fraction of the surface width — slightly left of
    /// center, the classic RSVP recognition point.
    private let anchorFraction: CGFloat = 0.44

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let anchorX = width * anchorFraction
            let parts = ORP.split(word)
            let beforeW = measure(parts.before)
            let pivotW = measure(parts.pivot)
            let afterW = measure(parts.after)
            let fit = PivotFitSolver.solve(
                beforeWidth: beforeW,
                pivotWidth: pivotW,
                afterWidth: afterW,
                anchorX: anchorX,
                totalWidth: width,
                leftMargin: margin,
                rightMargin: margin,
                baseFontSize: baseSize,
                minFontSize: minSize
            )
            let scale = fit.fontSize / baseSize
            let leadingX = anchorX - (beforeW + pivotW / 2) * scale + fit.shift

            ZStack(alignment: .leading) {
                // Anchor notches — above and below the word line.
                notchMark.position(x: anchorX, y: 6)
                notchMark.position(x: anchorX, y: geo.size.height - 6)

                styledWord(parts)
                    .font(.system(size: fit.fontSize, weight: .semibold, design: .rounded))
                    .kerning(kern)
                    .fixedSize()
                    .frame(maxHeight: .infinity, alignment: .center)
                    .offset(x: leadingX)
            }
        }
        .frame(height: 96)
    }

    private var notchMark: some View {
        RoundedRectangle(cornerRadius: 1)
            .fill(notch)
            .frame(width: 2, height: 7)
    }

    private func styledWord(_ parts: ORP.Pivot) -> Text {
        var before = AttributedString(parts.before)
        before.foregroundColor = foreground
        var pivot = AttributedString(parts.pivot)
        pivot.foregroundColor = thread
        var after = AttributedString(parts.after)
        after.foregroundColor = foreground
        return Text(before + pivot + after)
    }

    /// Width of a run in the actual display font at base size (the solver
    /// scales linearly from there). Kerning is added per character to match
    /// the rendered `.kerning` modifier.
    private func measure(_ s: String) -> Double {
        guard !s.isEmpty else { return 0 }
        let font = roundedFont(baseSize)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .kern: kern]
        return Double(NSAttributedString(string: s, attributes: attrs).size().width)
    }

    private func roundedFont(_ size: CGFloat) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: .semibold)
        guard let descriptor = base.fontDescriptor.withDesign(.rounded),
              let rounded = NSFont(descriptor: descriptor, size: size)
        else { return base }
        return rounded
    }
}
