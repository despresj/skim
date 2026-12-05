#if DEBUG
import CoreGraphics
import UIKit

/// A tiny, deterministic embedded-text PDF for the UI-test launch path.
///
/// Keeping this fixture in the app avoids depending on Files, a network URL, or
/// OCR timing while still exercising the real staging, PDFKit extraction, and
/// side-by-side Proof presentation used by a customer import.
@MainActor
enum DebugPDFFixture {
    static func make() throws -> URL {
        let pageBounds = CGRect(x: 0, y: 0, width: 612, height: 792)
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextTitle as String: "Proof at a Glance",
            kCGPDFContextAuthor as String: "Skim UI Fixture",
        ]

        let renderer = UIGraphicsPDFRenderer(bounds: pageBounds, format: format)
        let data = renderer.pdfData { context in
            context.beginPage()
            drawPageOne(in: pageBounds)

            context.beginPage()
            drawPageTwo(in: pageBounds)
        }

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("Skim-PDF-Proof-Sample.pdf", isDirectory: false)
        try data.write(to: url, options: .atomic)
        return url
    }

    private static func drawPageOne(in bounds: CGRect) {
        drawRunningHeader("SKIM FIELD NOTES  /  01", in: bounds)
        draw(
            "Proof at a Glance",
            in: CGRect(x: 54, y: 86, width: 504, height: 42),
            font: .systemFont(ofSize: 27, weight: .bold),
            color: UIColor(red: 0.10, green: 0.12, blue: 0.14, alpha: 1))
        draw(
            "A calm reading surface begins with trust.",
            in: CGRect(x: 54, y: 137, width: 504, height: 28),
            font: .systemFont(ofSize: 15, weight: .semibold),
            color: UIColor(red: 0.27, green: 0.31, blue: 0.34, alpha: 1))
        draw(
            "Skim keeps the original PDF beside the parsed reading text. Move through either side and the corresponding source stays close, so headings, paragraphs, and page boundaries can be checked before the document becomes a read.\n\nThe source remains local. Embedded text is preferred, and pages that truly need help can be recognized on the device.",
            in: CGRect(x: 54, y: 190, width: 504, height: 250),
            font: .systemFont(ofSize: 14),
            color: UIColor(red: 0.15, green: 0.17, blue: 0.19, alpha: 1),
            lineSpacing: 6)
        drawPageNumber(1, in: bounds)
    }

    private static func drawPageTwo(in bounds: CGRect) {
        drawRunningHeader("SKIM FIELD NOTES  /  02", in: bounds)
        draw(
            "Two columns, one reading thread",
            in: CGRect(x: 54, y: 86, width: 504, height: 40),
            font: .systemFont(ofSize: 24, weight: .bold),
            color: UIColor(red: 0.10, green: 0.12, blue: 0.14, alpha: 1))

        let left = CGRect(x: 54, y: 154, width: 238, height: 410)
        let right = CGRect(x: 320, y: 154, width: 238, height: 410)
        draw(
            "SOURCE ORDER\n\nThe first column establishes the idea. Reading order should finish this column before moving across the gutter.\n\nProof makes that decision visible instead of hiding it inside an import pipeline.",
            in: left,
            font: .systemFont(ofSize: 13),
            color: UIColor(red: 0.15, green: 0.17, blue: 0.19, alpha: 1),
            lineSpacing: 5)
        draw(
            "HUMAN CHECK\n\nThe second column closes the loop. A reader can compare the PDF with clean text, flag a doubtful spot, and continue with confidence.\n\nThe source never disappears when the layout gets complicated.",
            in: right,
            font: .systemFont(ofSize: 13),
            color: UIColor(red: 0.15, green: 0.17, blue: 0.19, alpha: 1),
            lineSpacing: 5)

        let rule = UIBezierPath()
        rule.move(to: CGPoint(x: 306, y: 151))
        rule.addLine(to: CGPoint(x: 306, y: 582))
        UIColor(white: 0.82, alpha: 1).setStroke()
        rule.lineWidth = 0.75
        rule.stroke()
        drawPageNumber(2, in: bounds)
    }

    private static func drawRunningHeader(_ text: String, in bounds: CGRect) {
        draw(
            text,
            in: CGRect(x: 54, y: 38, width: bounds.width - 108, height: 18),
            font: .monospacedSystemFont(ofSize: 9, weight: .medium),
            color: UIColor(red: 0.39, green: 0.42, blue: 0.44, alpha: 1),
            characterSpacing: 1.2)
    }

    private static func drawPageNumber(_ number: Int, in bounds: CGRect) {
        draw(
            "\(number)",
            in: CGRect(x: bounds.width - 80, y: bounds.height - 46, width: 26, height: 16),
            font: .monospacedDigitSystemFont(ofSize: 9, weight: .medium),
            color: UIColor(white: 0.45, alpha: 1),
            alignment: .right)
    }

    private static func draw(
        _ text: String,
        in rect: CGRect,
        font: UIFont,
        color: UIColor,
        lineSpacing: CGFloat = 0,
        characterSpacing: CGFloat = 0,
        alignment: NSTextAlignment = .left
    ) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = lineSpacing
        paragraph.alignment = alignment
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraph,
            .kern: characterSpacing,
        ]
        (text as NSString).draw(
            with: rect,
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: attributes,
            context: nil)
    }
}
#endif
