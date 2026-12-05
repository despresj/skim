import CoreGraphics
import Foundation
import PDFKit
import SwiftUI
import UIKit

/// A rectangle normalized to a PDF page's crop box.
///
/// Coordinates use PDF space: `(0, 0)` is the crop box's lower-left corner and
/// `(1, 1)` is its upper-right corner. Keeping the primitive independent of the
/// import persistence model makes it useful in Proof, Source Lens, and previews.
struct PDFNormalizedRect: Hashable, Codable, Sendable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    init(_ rect: CGRect) {
        self.init(
            x: Double(rect.origin.x),
            y: Double(rect.origin.y),
            width: Double(rect.size.width),
            height: Double(rect.size.height)
        )
    }

    static let page = PDFNormalizedRect(x: 0, y: 0, width: 1, height: 1)

    var isEmpty: Bool { width <= 0 || height <= 0 }

    /// Clamps the rectangle to the normalized page without changing its origin
    /// convention. OCR can occasionally return values a hair outside `0...1`.
    var clampedToPage: PDFNormalizedRect {
        let minX = min(1, max(0, x))
        let minY = min(1, max(0, y))
        let maxX = min(1, max(minX, x + max(0, width)))
        let maxY = min(1, max(minY, y + max(0, height)))
        return PDFNormalizedRect(
            x: minX,
            y: minY,
            width: maxX - minX,
            height: maxY - minY
        )
    }

    func pdfRect(in page: PDFPage, box: PDFDisplayBox = .cropBox) -> CGRect {
        let normalized = clampedToPage
        let pageBounds = page.bounds(for: box)
        return CGRect(
            x: pageBounds.minX + CGFloat(normalized.x) * pageBounds.width,
            y: pageBounds.minY + CGFloat(normalized.y) * pageBounds.height,
            width: CGFloat(normalized.width) * pageBounds.width,
            height: CGFloat(normalized.height) * pageBounds.height
        ).intersection(pageBounds)
    }

    static func fromPDFRect(
        _ rect: CGRect,
        on page: PDFPage,
        box: PDFDisplayBox = .cropBox
    ) -> PDFNormalizedRect {
        let pageBounds = page.bounds(for: box)
        guard pageBounds.width > 0, pageBounds.height > 0 else {
            return PDFNormalizedRect(x: 0, y: 0, width: 0, height: 0)
        }
        return PDFNormalizedRect(
            x: Double((rect.minX - pageBounds.minX) / pageBounds.width),
            y: Double((rect.minY - pageBounds.minY) / pageBounds.height),
            width: Double(rect.width / pageBounds.width),
            height: Double(rect.height / pageBounds.height)
        ).clampedToPage
    }
}

/// A tapped point in normalized PDF crop-box coordinates.
struct PDFSourcePoint: Hashable, Codable, Sendable {
    var pageIndex: Int
    var x: Double
    var y: Double

    init(pageIndex: Int, x: Double, y: Double) {
        self.pageIndex = pageIndex
        self.x = min(1, max(0, x))
        self.y = min(1, max(0, y))
    }
}

/// An ephemeral visual highlight. These are rendered into the in-memory
/// `PDFDocument`; the source file is never modified or saved.
struct PDFSourceHighlight: Identifiable, Hashable, Sendable {
    enum Style: Hashable, Sendable {
        case primary
        case secondary
        case issue
    }

    var id: UUID
    var pageIndex: Int
    var bounds: PDFNormalizedRect
    var style: Style

    init(
        id: UUID = UUID(),
        pageIndex: Int,
        bounds: PDFNormalizedRect,
        style: Style = .primary
    ) {
        self.id = id
        self.pageIndex = pageIndex
        self.bounds = bounds
        self.style = style
    }
}

@MainActor
enum PDFSourceAnnotationRenderer {
    struct InstalledAnnotation {
        let page: PDFPage
        let annotation: PDFAnnotation
    }

    static func install(
        _ highlights: [PDFSourceHighlight],
        in document: PDFDocument,
        traits: UITraitCollection
    ) -> [InstalledAnnotation] {
        highlights.compactMap { highlight in
            guard
                highlight.pageIndex >= 0,
                let page = document.page(at: highlight.pageIndex),
                !highlight.bounds.isEmpty
            else { return nil }

            let bounds = highlight.bounds.pdfRect(in: page)
            guard !bounds.isNull, !bounds.isEmpty else { return nil }

            let annotation = PDFAnnotation(
                bounds: bounds,
                forType: .highlight,
                withProperties: nil
            )
            annotation.color = color(for: highlight.style, traits: traits)
            annotation.shouldDisplay = true
            annotation.shouldPrint = false
            annotation.isReadOnly = true
            page.addAnnotation(annotation)
            return InstalledAnnotation(page: page, annotation: annotation)
        }
    }

    static func remove(_ annotations: [InstalledAnnotation]) {
        for installed in annotations {
            installed.page.removeAnnotation(installed.annotation)
        }
    }

    private static func color(
        for style: PDFSourceHighlight.Style,
        traits: UITraitCollection
    ) -> UIColor {
        switch style {
        case .primary:
            return UIColor(Color.readingAccent)
                .resolvedColor(with: traits)
                .withAlphaComponent(0.36)
        case .secondary:
            return UIColor.systemYellow.resolvedColor(with: traits)
                .withAlphaComponent(0.25)
        case .issue:
            return UIColor.systemRed.resolvedColor(with: traits)
                .withAlphaComponent(0.28)
        }
    }
}
