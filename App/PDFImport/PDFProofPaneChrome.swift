import SwiftUI

enum PDFProofPaneRole: String, Sendable {
    case source
    case parsed

    var eyebrow: String {
        switch self {
        case .source: "SOURCE PDF"
        case .parsed: "SKIM TEXT"
        }
    }

    var systemImage: String {
        switch self {
        case .source: "doc.richtext"
        case .parsed: "text.alignleft"
        }
    }
}

/// Reusable editorial frame for either half of the Proof workspace. It owns no
/// import state, so source and parsed panes can evolve independently.
struct PDFProofPaneChrome<Content: View, Actions: View>: View {
    let role: PDFProofPaneRole
    let title: String
    let detail: String?
    private let actions: Actions
    private let content: Content

    init(
        role: PDFProofPaneRole,
        title: String,
        detail: String? = nil,
        @ViewBuilder actions: () -> Actions,
        @ViewBuilder content: () -> Content
    ) {
        self.role = role
        self.title = title
        self.detail = detail
        self.actions = actions()
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: role.systemImage)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.readingMuted)
                    .frame(width: 44, height: 44)
                    .background(
                        Circle()
                            .fill(Color.readingForeground.opacity(0.045))
                            .frame(width: 28, height: 28)
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(role.eyebrow)
                        .font(.system(size: 9, weight: .semibold))
                        .tracking(1.15)
                        .foregroundStyle(Color.readingMuted)

                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.readingForeground)
                        .lineLimit(1)

                    if let detail, !detail.isEmpty {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(Color.readingMuted)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)
                actions
                    .frame(minHeight: 44)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .frame(minHeight: 58)

            Rectangle()
                .fill(Color.readingBorder)
                .frame(height: 1)

            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color.readingSurface.opacity(0.72))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.readingBorder, lineWidth: 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pdf.proof.pane.\(role.rawValue)")
    }
}

extension PDFProofPaneChrome where Actions == EmptyView {
    init(
        role: PDFProofPaneRole,
        title: String,
        detail: String? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.init(
            role: role,
            title: title,
            detail: detail,
            actions: { EmptyView() },
            content: content
        )
    }
}

/// Draggable 45/55-style split used by iPad Proof. The 44-point invisible hit
/// area keeps the one-pixel editorial rule easy to grab with touch or pointer.
struct PDFProofSplitView<Source: View, Parsed: View>: View {
    @Binding private var sourceFraction: CGFloat
    private let allowedSourceFraction: ClosedRange<CGFloat>
    private let minimumSourceWidth: CGFloat
    private let minimumParsedWidth: CGFloat
    private let source: Source
    private let parsed: Parsed

    @GestureState private var isDragging = false
    @State private var dragStartFraction: CGFloat?

    init(
        sourceFraction: Binding<CGFloat>,
        allowedSourceFraction: ClosedRange<CGFloat> = 0.32...0.68,
        minimumSourceWidth: CGFloat = 316,
        minimumParsedWidth: CGFloat = 316,
        @ViewBuilder source: () -> Source,
        @ViewBuilder parsed: () -> Parsed
    ) {
        _sourceFraction = sourceFraction
        self.allowedSourceFraction = allowedSourceFraction
        self.minimumSourceWidth = minimumSourceWidth
        self.minimumParsedWidth = minimumParsedWidth
        self.source = source()
        self.parsed = parsed()
    }

    var body: some View {
        GeometryReader { geometry in
            let dividerWidth: CGFloat = 44
            let availableWidth = max(1, geometry.size.width - dividerWidth)
            let fraction = clamped(sourceFraction, availableWidth: availableWidth)

            HStack(spacing: 0) {
                source
                    .frame(width: availableWidth * fraction)

                divider(availableWidth: availableWidth)
                    .frame(width: dividerWidth)

                parsed
                    .frame(width: availableWidth * (1 - fraction))
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .accessibilityIdentifier("pdf.proof.split")
    }

    private func divider(availableWidth: CGFloat) -> some View {
        ZStack {
            Rectangle()
                .fill(Color.clear)

            Rectangle()
                .fill(isDragging ? Color.readingAccent.opacity(0.62) : Color.readingBorder)
                .frame(width: isDragging ? 2 : 1)

            Capsule()
                .fill(Color.readingMuted.opacity(isDragging ? 0.58 : 0.32))
                .frame(width: 3, height: 28)
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .updating($isDragging) { _, state, _ in state = true }
                .onChanged { value in
                    if dragStartFraction == nil {
                        dragStartFraction = clamped(
                            sourceFraction,
                            availableWidth: availableWidth
                        )
                    }
                    sourceFraction = clamped(
                        (dragStartFraction ?? sourceFraction) +
                        value.translation.width / availableWidth,
                        availableWidth: availableWidth
                    )
                }
                .onEnded { _ in
                    dragStartFraction = nil
                }
        )
        .accessibilityElement()
        .accessibilityLabel("Resize PDF and parsed text")
        .accessibilityValue(
            "PDF pane \(Int(clamped(sourceFraction, availableWidth: availableWidth) * 100)) percent"
        )
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                sourceFraction = clamped(
                    sourceFraction + 0.05,
                    availableWidth: availableWidth
                )
            case .decrement:
                sourceFraction = clamped(
                    sourceFraction - 0.05,
                    availableWidth: availableWidth
                )
            @unknown default:
                break
            }
        }
        .accessibilityIdentifier("pdf.proof.split.divider")
    }

    private func clamped(_ value: CGFloat, availableWidth: CGFloat) -> CGFloat {
        let minimumFraction = max(
            allowedSourceFraction.lowerBound,
            minimumSourceWidth / availableWidth
        )
        let maximumFraction = min(
            allowedSourceFraction.upperBound,
            1 - (minimumParsedWidth / availableWidth)
        )

        guard minimumFraction <= maximumFraction else {
            // This is only reachable during a transient layout narrower than
            // Proof's split-layout threshold. Divide the available space in
            // proportion to the two minimums until compact layout takes over.
            let totalMinimumWidth = max(1, minimumSourceWidth + minimumParsedWidth)
            let proportionalFraction = minimumSourceWidth / totalMinimumWidth
            return min(
                allowedSourceFraction.upperBound,
                max(allowedSourceFraction.lowerBound, proportionalFraction)
            )
        }

        return min(maximumFraction, max(minimumFraction, value))
    }
}
