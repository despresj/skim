import PDFKit
import SwiftUI
import UIKit

/// Native PDFKit surface used by the full-page source viewer and Proof pane.
///
/// `pageIndex` is zero-based. Changing it navigates the PDF; user scrolling
/// writes the visible page back to the binding. A programmatic destination is
/// acknowledged rather than echoed, preventing the two panes in Proof from
/// entering a scroll feedback loop.
///
/// This bridge intentionally publishes the visible page, not an inferred
/// within-page viewport center. PDFKit's private scroll hierarchy changes with
/// rotation and display mode; publishing a guessed coordinate would make
/// semantic block matching less trustworthy than the explicit page/tap signals.
struct PDFSourceViewer: UIViewRepresentable {
    let url: URL
    @Binding var pageIndex: Int
    var password: String?
    var highlights: [PDFSourceHighlight]
    var focusedHighlightID: PDFSourceHighlight.ID?
    var accessibilityIdentifier: String
    var onDocumentLoaded: ((Int) -> Void)?
    var onDocumentLoadFailed: ((URL) -> Void)?
    var onPageTap: ((PDFSourcePoint) -> Void)?

    init(
        url: URL,
        pageIndex: Binding<Int>,
        password: String? = nil,
        highlights: [PDFSourceHighlight] = [],
        focusedHighlightID: PDFSourceHighlight.ID? = nil,
        accessibilityIdentifier: String = "pdf.source.viewer",
        onDocumentLoaded: ((Int) -> Void)? = nil,
        onDocumentLoadFailed: ((URL) -> Void)? = nil,
        onPageTap: ((PDFSourcePoint) -> Void)? = nil
    ) {
        self.url = url
        _pageIndex = pageIndex
        self.password = password
        self.highlights = highlights
        self.focusedHighlightID = focusedHighlightID
        self.accessibilityIdentifier = accessibilityIdentifier
        self.onDocumentLoaded = onDocumentLoaded
        self.onDocumentLoadFailed = onDocumentLoadFailed
        self.onPageTap = onPageTap
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> PDFView {
        let pdfView = PDFView(frame: .zero)
        pdfView.backgroundColor = UIColor(Color.readingBackground)
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.displaysPageBreaks = true
        pdfView.pageBreakMargins = UIEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        pdfView.pageShadowsEnabled = true
        pdfView.autoScales = true
        pdfView.accessibilityLabel = "PDF source"
        pdfView.accessibilityIdentifier = accessibilityIdentifier

        context.coordinator.attach(to: pdfView)
        return pdfView
    }

    func updateUIView(_ pdfView: PDFView, context: Context) {
        context.coordinator.update(parent: self, pdfView: pdfView)
    }

    static func dismantleUIView(_ pdfView: PDFView, coordinator: Coordinator) {
        coordinator.detach()
        pdfView.document = nil
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        private var parent: PDFSourceViewer
        private weak var pdfView: PDFView?
        private weak var documentScrollView: UIScrollView?
        private var loadedURL: URL?
        private var installedAnnotations: [PDFSourceAnnotationRenderer.InstalledAnnotation] = []
        private var renderedHighlights: [PDFSourceHighlight] = []
        private var renderedInterfaceStyle: UIUserInterfaceStyle?
        private var renderedFocusedHighlight: PDFSourceHighlight?
        private var programmaticDestinationIndex: Int?
        private var programmaticReleaseWorkItem: DispatchWorkItem?
        private var pageObserver: NSObjectProtocol?
        private var lastFailedPasswordHash: String?

        init(parent: PDFSourceViewer) {
            self.parent = parent
        }

        func attach(to pdfView: PDFView) {
            self.pdfView = pdfView
            documentScrollView = descendantScrollView(in: pdfView)

            let tap = UITapGestureRecognizer(target: self, action: #selector(didTapPDF(_:)))
            tap.cancelsTouchesInView = false
            tap.delegate = self
            pdfView.addGestureRecognizer(tap)

            pageObserver = NotificationCenter.default.addObserver(
                forName: .PDFViewPageChanged,
                object: pdfView,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.visiblePageDidChange()
                }
            }
        }

        func detach() {
            programmaticReleaseWorkItem?.cancel()
            programmaticReleaseWorkItem = nil
            if let pageObserver {
                NotificationCenter.default.removeObserver(pageObserver)
                self.pageObserver = nil
            }
            PDFSourceAnnotationRenderer.remove(installedAnnotations)
            installedAnnotations.removeAll()
            documentScrollView = nil
            pdfView = nil
        }

        func update(parent: PDFSourceViewer, pdfView: PDFView) {
            self.parent = parent
            self.pdfView = pdfView
            documentScrollView = documentScrollView ?? descendantScrollView(in: pdfView)
            pdfView.accessibilityIdentifier = parent.accessibilityIdentifier
            pdfView.backgroundColor = UIColor(Color.readingBackground)

            let didLoadDocument = loadDocumentIfNeeded(
                from: parent.url,
                password: parent.password,
                into: pdfView)
            guard let document = pdfView.document, document.pageCount > 0 else { return }

            refreshHighlightsIfNeeded(in: document, traits: pdfView.traitCollection)

            let focusedHighlight = parent.focusedHighlightID.flatMap { focusID in
                parent.highlights.first(where: { $0.id == focusID })
            }
            if didLoadDocument || renderedFocusedHighlight != focusedHighlight {
                renderedFocusedHighlight = focusedHighlight
                if revealFocusedHighlight(in: document, pdfView: pdfView) {
                    return
                }
            }

            navigateIfNeeded(to: parent.pageIndex, in: document, pdfView: pdfView)
        }

        private func loadDocumentIfNeeded(
            from url: URL,
            password: String?,
            into pdfView: PDFView
        ) -> Bool {
            let canonicalURL = url.standardizedFileURL
            if canonicalURL == loadedURL {
                if pdfView.document != nil { return false }
                guard let password else { return false }
                let hash = TextHash.of(password)
                guard hash != lastFailedPasswordHash else { return false }
            }

            PDFSourceAnnotationRenderer.remove(installedAnnotations)
            installedAnnotations.removeAll()
            renderedHighlights.removeAll()
            renderedFocusedHighlight = nil
            programmaticReleaseWorkItem?.cancel()
            programmaticReleaseWorkItem = nil
            programmaticDestinationIndex = nil
            loadedURL = canonicalURL

            guard let document = PDFDocument(url: url) else {
                pdfView.document = nil
                let callback = parent.onDocumentLoadFailed
                Task { @MainActor in callback?(url) }
                return false
            }

            if document.isLocked {
                guard let password,
                      document.unlock(withPassword: password),
                      !document.isLocked else {
                    lastFailedPasswordHash = password.map(TextHash.of)
                    pdfView.document = nil
                    let callback = parent.onDocumentLoadFailed
                    Task { @MainActor in callback?(url) }
                    return false
                }
            }
            guard document.pageCount > 0 else {
                pdfView.document = nil
                let callback = parent.onDocumentLoadFailed
                Task { @MainActor in callback?(url) }
                return false
            }

            lastFailedPasswordHash = nil
            // Assigning a document makes PDFKit publish its default first page
            // synchronously. Mark the retained destination before that happens so
            // a remount or rotation cannot overwrite the workspace page with 0.
            let retainedPageIndex = min(max(0, parent.pageIndex), document.pageCount - 1)
            beginProgrammaticNavigation(to: retainedPageIndex)
            pdfView.document = document
            pdfView.autoScales = true
            let pageCount = document.pageCount
            let callback = parent.onDocumentLoaded
            Task { @MainActor in callback?(pageCount) }
            return true
        }

        private func refreshHighlightsIfNeeded(
            in document: PDFDocument,
            traits: UITraitCollection
        ) {
            let interfaceStyle = traits.userInterfaceStyle
            guard
                renderedHighlights != parent.highlights ||
                renderedInterfaceStyle != interfaceStyle
            else { return }

            PDFSourceAnnotationRenderer.remove(installedAnnotations)
            installedAnnotations = PDFSourceAnnotationRenderer.install(
                parent.highlights,
                in: document,
                traits: traits
            )
            renderedHighlights = parent.highlights
            renderedInterfaceStyle = interfaceStyle
        }

        @discardableResult
        private func revealFocusedHighlight(
            in document: PDFDocument,
            pdfView: PDFView
        ) -> Bool {
            guard
                let focusID = parent.focusedHighlightID,
                let highlight = parent.highlights.first(where: { $0.id == focusID }),
                let page = document.page(at: highlight.pageIndex)
            else { return false }

            beginProgrammaticNavigation(to: highlight.pageIndex)
            pdfView.go(to: highlight.bounds.pdfRect(in: page), on: page)
            publishPageIfNeeded(highlight.pageIndex)
            return true
        }

        private func navigateIfNeeded(
            to proposedIndex: Int,
            in document: PDFDocument,
            pdfView: PDFView
        ) {
            let destinationIndex = min(max(0, proposedIndex), document.pageCount - 1)
            if destinationIndex != proposedIndex {
                publishPageIfNeeded(destinationIndex)
            }

            let currentIndex = pdfView.currentPage.map(document.index(for:))
            guard currentIndex != destinationIndex else { return }
            guard let page = document.page(at: destinationIndex) else { return }

            beginProgrammaticNavigation(to: destinationIndex)
            pdfView.go(to: page)
        }

        private func visiblePageDidChange() {
            guard
                let pdfView,
                let document = pdfView.document,
                let page = pdfView.currentPage
            else { return }

            let visibleIndex = document.index(for: page)
            if let destinationIndex = programmaticDestinationIndex {
                // PDFKit may announce intermediate pages while resolving a
                // destination. Suppress the whole transaction, not only the
                // final page, so Proof never mistakes animation for user input.
                if destinationIndex == visibleIndex {
                    scheduleProgrammaticRelease(after: 0.06)
                }
                return
            }

            let scrollView = documentScrollView ?? descendantScrollView(in: pdfView)
            documentScrollView = scrollView
            let isUserNavigation = scrollView?.isTracking == true
                || scrollView?.isDragging == true
                || scrollView?.isDecelerating == true
            guard isUserNavigation else {
                // PDFKit may reset its current page while relaying out after an
                // iPad rotation. The SwiftUI binding is authoritative unless a
                // person is actively scrolling; restore it on the next run loop.
                let retainedPageIndex = parent.pageIndex
                Task { @MainActor [weak self] in
                    guard let self,
                          let pdfView = self.pdfView,
                          let document = pdfView.document
                    else { return }
                    self.navigateIfNeeded(
                        to: retainedPageIndex,
                        in: document,
                        pdfView: pdfView)
                }
                return
            }

            publishPageIfNeeded(visibleIndex)
        }

        private func descendantScrollView(in view: UIView) -> UIScrollView? {
            if let scrollView = view as? UIScrollView { return scrollView }
            for subview in view.subviews {
                if let scrollView = descendantScrollView(in: subview) { return scrollView }
            }
            return nil
        }

        private func beginProgrammaticNavigation(to pageIndex: Int) {
            programmaticDestinationIndex = pageIndex
            // Safety release for a malformed document that never announces its
            // destination. Normal navigation releases much sooner on arrival.
            scheduleProgrammaticRelease(after: 0.35)
        }

        private func scheduleProgrammaticRelease(after delay: TimeInterval) {
            programmaticReleaseWorkItem?.cancel()
            let workItem = DispatchWorkItem { [weak self] in
                self?.programmaticDestinationIndex = nil
                self?.programmaticReleaseWorkItem = nil
            }
            programmaticReleaseWorkItem = workItem
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
        }

        private func publishPageIfNeeded(_ pageIndex: Int) {
            guard parent.pageIndex != pageIndex else { return }
            Task { @MainActor [weak self] in
                guard let self, self.parent.pageIndex != pageIndex else { return }
                self.parent.pageIndex = pageIndex
            }
        }

        @objc private func didTapPDF(_ recognizer: UITapGestureRecognizer) {
            guard
                recognizer.state == .ended,
                let pdfView,
                let document = pdfView.document
            else { return }

            let viewPoint = recognizer.location(in: pdfView)
            guard let page = pdfView.page(for: viewPoint, nearest: true) else { return }

            let pageIndex = document.index(for: page)
            let pagePoint = pdfView.convert(viewPoint, to: page)
            let pageBounds = page.bounds(for: .cropBox)
            guard pageBounds.width > 0, pageBounds.height > 0 else { return }

            let sourcePoint = PDFSourcePoint(
                pageIndex: pageIndex,
                x: Double((pagePoint.x - pageBounds.minX) / pageBounds.width),
                y: Double((pagePoint.y - pageBounds.minY) / pageBounds.height)
            )
            publishPageIfNeeded(pageIndex)
            parent.onPageTap?(sourcePoint)
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }
}

/// Quiet page controls shared by Proof and the expanded Source Lens.
struct PDFPageNavigator: View {
    @Binding var pageIndex: Int
    let pageCount: Int
    var showsScrubber: Bool

    init(
        pageIndex: Binding<Int>,
        pageCount: Int,
        showsScrubber: Bool = true
    ) {
        _pageIndex = pageIndex
        self.pageCount = max(0, pageCount)
        self.showsScrubber = showsScrubber
    }

    private var clampedIndex: Int {
        guard pageCount > 0 else { return 0 }
        return min(max(0, pageIndex), pageCount - 1)
    }

    var body: some View {
        HStack(spacing: 6) {
            pageButton(
                systemName: "chevron.left",
                label: "Previous page",
                identifier: "pdf.source.page.previous",
                disabled: pageCount == 0 || clampedIndex == 0
            ) {
                pageIndex = max(0, clampedIndex - 1)
            }

            Text(pageCount == 0 ? "- / -" : "\(clampedIndex + 1) / \(pageCount)")
                .font(.system(.caption, design: .monospaced, weight: .medium))
                .foregroundStyle(Color.readingMuted)
                .frame(minWidth: 58)
                .contentTransition(.numericText())
                .accessibilityLabel(
                    pageCount == 0
                        ? "No PDF pages"
                        : "Page \(clampedIndex + 1) of \(pageCount)"
                )
                .accessibilityIdentifier("pdf.source.page.indicator")

            if showsScrubber, pageCount > 1 {
                Slider(
                    value: Binding(
                        get: { Double(clampedIndex) },
                        set: { pageIndex = Int($0.rounded()) }
                    ),
                    in: 0...Double(pageCount - 1),
                    step: 1
                )
                .tint(Color.readingAccent)
                .frame(minWidth: 80, idealWidth: 132, maxWidth: 180)
                .accessibilityLabel("PDF page")
                .accessibilityValue("Page \(clampedIndex + 1) of \(pageCount)")
                .accessibilityIdentifier("pdf.source.page.scrubber")
            }

            pageButton(
                systemName: "chevron.right",
                label: "Next page",
                identifier: "pdf.source.page.next",
                disabled: pageCount == 0 || clampedIndex >= pageCount - 1
            ) {
                pageIndex = min(pageCount - 1, clampedIndex + 1)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(Color.readingSurface.opacity(0.94), in: Capsule())
        .overlay(Capsule().stroke(Color.readingBorder, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pdf.source.page.navigator")
    }

    private func pageButton(
        systemName: String,
        label: String,
        identifier: String,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.readingForeground.opacity(disabled ? 0.24 : 0.72))
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }
}
