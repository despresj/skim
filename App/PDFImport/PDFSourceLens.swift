import PDFKit
import SwiftUI
import UIKit

/// A clipped, non-interactive PDFKit view focused on one source region. Because
/// it remains vector-backed, text and equations stay crisp when Source Lens is
/// shown in an iPad popover or enlarged for accessibility.
struct PDFSourceRegionPreview: UIViewRepresentable {
    let url: URL
    let pageIndex: Int
    let region: PDFNormalizedRect
    var password: String?
    var highlights: [PDFNormalizedRect]
    var accessibilityIdentifier: String

    init(
        url: URL,
        pageIndex: Int,
        region: PDFNormalizedRect,
        password: String? = nil,
        highlights: [PDFNormalizedRect] = [],
        accessibilityIdentifier: String = "pdf.source-lens.preview"
    ) {
        self.url = url
        self.pageIndex = pageIndex
        self.region = region
        self.password = password
        self.highlights = highlights
        self.accessibilityIdentifier = accessibilityIdentifier
    }

    func makeUIView(context: Context) -> PDFRegionView {
        let view = PDFRegionView(frame: .zero)
        view.accessibilityLabel = "Matching PDF passage"
        view.accessibilityIdentifier = accessibilityIdentifier
        return view
    }

    func updateUIView(_ view: PDFRegionView, context: Context) {
        view.accessibilityIdentifier = accessibilityIdentifier
        view.configure(
            url: url,
            pageIndex: pageIndex,
            region: region,
            password: password,
            highlights: highlights
        )
    }
}

@MainActor
final class PDFRegionView: PDFView {
    private var loadedURL: URL?
    private var focusedPageIndex: Int?
    private var renderedHighlightPageIndex: Int?
    private var focusedRegion: PDFNormalizedRect = .page
    private var renderedHighlights: [PDFNormalizedRect] = []
    private var renderedInterfaceStyle: UIUserInterfaceStyle?
    private var installedAnnotations: [PDFSourceAnnotationRenderer.InstalledAnnotation] = []
    private var positionedBounds: CGRect = .zero
    private var needsRegionPosition = true
    private var lastFailedPasswordHash: String?

    override init(frame: CGRect) {
        super.init(frame: frame)
        configureSurface()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configureSurface()
    }

    private func configureSurface() {
        backgroundColor = .clear
        displayMode = .singlePage
        displayDirection = .vertical
        displaysPageBreaks = false
        pageShadowsEnabled = false
        autoScales = false
        minScaleFactor = 0.1
        maxScaleFactor = 16
        isUserInteractionEnabled = false
        clipsToBounds = true
    }

    func configure(
        url: URL,
        pageIndex: Int,
        region: PDFNormalizedRect,
        password: String?,
        highlights: [PDFNormalizedRect]
    ) {
        let canonicalURL = url.standardizedFileURL
        let passwordHash = password.map(TextHash.of)
        let shouldRetryUnlock = document == nil
            && password != nil
            && passwordHash != lastFailedPasswordHash
        if loadedURL != canonicalURL || shouldRetryUnlock {
            PDFSourceAnnotationRenderer.remove(installedAnnotations)
            installedAnnotations.removeAll()
            let candidate = PDFDocument(url: url)
            if let candidate, candidate.isLocked {
                if let password,
                   candidate.unlock(withPassword: password),
                   !candidate.isLocked {
                    document = candidate
                    lastFailedPasswordHash = nil
                } else {
                    document = nil
                    lastFailedPasswordHash = passwordHash
                }
            } else {
                document = candidate
                lastFailedPasswordHash = nil
            }
            loadedURL = canonicalURL
            renderedHighlights.removeAll()
            renderedHighlightPageIndex = nil
            renderedInterfaceStyle = nil
            focusedPageIndex = nil
            needsRegionPosition = true
        }

        guard let document, document.pageCount > 0 else { return }
        let safePageIndex = min(max(0, pageIndex), document.pageCount - 1)
        let safeRegion = region.isEmpty ? PDFNormalizedRect.page : region.clampedToPage

        if focusedPageIndex != safePageIndex || focusedRegion != safeRegion {
            focusedPageIndex = safePageIndex
            focusedRegion = safeRegion
            needsRegionPosition = true
        }

        let effectiveHighlights = highlights.isEmpty ? [safeRegion] : highlights
        if renderedHighlightPageIndex != safePageIndex ||
            renderedHighlights != effectiveHighlights ||
            renderedInterfaceStyle != traitCollection.userInterfaceStyle {
            PDFSourceAnnotationRenderer.remove(installedAnnotations)
            installedAnnotations = PDFSourceAnnotationRenderer.install(
                effectiveHighlights.map {
                    PDFSourceHighlight(pageIndex: safePageIndex, bounds: $0)
                },
                in: document,
                traits: traitCollection
            )
            renderedHighlightPageIndex = safePageIndex
            renderedHighlights = effectiveHighlights
            renderedInterfaceStyle = traitCollection.userInterfaceStyle
        }

        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard needsRegionPosition || positionedBounds.size != bounds.size else { return }
        positionFocusedRegion()
    }

    private func positionFocusedRegion() {
        guard
            bounds.width > 0,
            bounds.height > 0,
            let document,
            let pageIndex = focusedPageIndex,
            let page = document.page(at: pageIndex)
        else { return }

        var pdfRegion = focusedRegion.pdfRect(in: page)
        guard !pdfRegion.isNull, !pdfRegion.isEmpty else { return }

        // A little paper around the match preserves context without allowing a
        // one-line selection to become an illegibly thin strip.
        let pageBounds = page.bounds(for: .cropBox)
        let horizontalPadding = max(10, pdfRegion.width * 0.05)
        let verticalPadding = max(14, pdfRegion.height * 0.9)
        pdfRegion = pdfRegion
            .insetBy(dx: -horizontalPadding, dy: -verticalPadding)
            .intersection(pageBounds)

        guard pdfRegion.width > 0, pdfRegion.height > 0 else { return }
        // PDFView rotates the page for presentation. Keep the crop's fit math in
        // that displayed space while leaving stored geometry in PDF space.
        let quarterTurn = abs(page.rotation % 180) == 90
        let displayedWidth = quarterTurn ? pdfRegion.height : pdfRegion.width
        let displayedHeight = quarterTurn ? pdfRegion.width : pdfRegion.height
        let widthScale = bounds.width / displayedWidth
        let heightScale = bounds.height / displayedHeight
        scaleFactor = min(maxScaleFactor, max(minScaleFactor, min(widthScale, heightScale)))
        go(to: pdfRegion, on: page)

        positionedBounds = bounds
        needsRegionPosition = false
    }
}

/// Compact Source Lens card shown while reading is paused. The preview itself is
/// tappable, while the explicit expand affordance remains clear for VoiceOver
/// and pointer users.
struct PDFSourceLensCard: View {
    let url: URL
    let pageIndex: Int
    let region: PDFNormalizedRect
    var password: String?
    var highlights: [PDFNormalizedRect]
    var matchLabel: String
    var isFlagged: Bool
    var onExpand: () -> Void
    var onFlag: (() -> Void)?

    init(
        url: URL,
        pageIndex: Int,
        region: PDFNormalizedRect,
        password: String? = nil,
        highlights: [PDFNormalizedRect] = [],
        matchLabel: String = "Matched passage",
        isFlagged: Bool = false,
        onExpand: @escaping () -> Void,
        onFlag: (() -> Void)? = nil
    ) {
        self.url = url
        self.pageIndex = pageIndex
        self.region = region
        self.password = password
        self.highlights = highlights
        self.matchLabel = matchLabel
        self.isFlagged = isFlagged
        self.onExpand = onExpand
        self.onFlag = onFlag
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("SOURCE · PAGE \(pageIndex + 1)")
                        .font(.caption2.weight(.semibold))
                        .tracking(1.1)
                        .foregroundStyle(Color.readingMuted)

                    Text(matchLabel)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.readingForeground)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                if let onFlag {
                    Button(action: onFlag) {
                        Image(systemName: isFlagged ? "flag.fill" : "flag")
                            .font(.callout.weight(.medium))
                            .frame(width: 44, height: 44)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.readingMuted)
                    .disabled(isFlagged)
                    .accessibilityLabel(isFlagged ? "Matched passage flagged" : "Flag matched passage")
                    .accessibilityIdentifier("pdf.source-lens.flag")
                }

                Button(action: onExpand) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.callout.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.readingForeground.opacity(0.74))
                .accessibilityLabel("Open full PDF page")
                .accessibilityIdentifier("pdf.source-lens.expand")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Rectangle()
                .fill(Color.readingBorder)
                .frame(height: 1)

            Button(action: onExpand) {
                PDFSourceRegionPreview(
                    url: url,
                    pageIndex: pageIndex,
                    region: region,
                    password: password,
                    highlights: highlights
                )
                .frame(height: 176)
                .background(Color.white)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open page \(pageIndex + 1) in PDF")
            .accessibilityIdentifier("pdf.source-lens.preview-button")
        }
        .background(Color.readingSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.readingBorder, lineWidth: 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pdf.source-lens.card")
    }
}
