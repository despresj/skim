import CoreGraphics
import CoreText
import Foundation
#if SWIFT_PACKAGE
import SkimCore
#endif

/// Platform-neutral export renderer. It draws into a standard Quartz context
/// whose origin is bottom-left, while preserving Skim's 1080-wide reference
/// layout, ORP pivot lock, cards, progress, and fixed export palette.
public struct FrameRenderer {
    public let width: CGFloat
    public let height: CGFloat
    public let title: String
    public let sourceCredit: String
    public let endCardText: String
    public let showProgressBar: Bool
    public let showWatermark: Bool

    public init(
        width: Int,
        height: Int,
        title: String = "",
        sourceCredit: String = "",
        endCardText: String = "",
        showProgressBar: Bool = true,
        showWatermark: Bool = true
    ) {
        self.width = CGFloat(width)
        self.height = CGFloat(height)
        self.title = title
        self.sourceCredit = sourceCredit
        self.endCardText = endCardText
        self.showProgressBar = showProgressBar
        self.showWatermark = showWatermark
    }

    private var scale: CGFloat { width / 1080 }

    private var background: CGColor { color(0.051, 0.055, 0.067) }
    private var backgroundGlow: CGColor { color(0.078, 0.084, 0.104) }
    private var foreground: CGColor { color(0.949, 0.949, 0.957) }
    private var muted: CGColor { color(0.557, 0.561, 0.596) }
    private var accent: CGColor { color(1.000, 0.420, 0.290) }

    private var wordBaseSize: CGFloat { 150 * scale }
    private var wordMinSize: CGFloat { 88 * scale }
    private var sideMargin: CGFloat { 80 * scale }
    private var anchorX: CGFloat { width / 2 }
    private var wordCenterY: CGFloat { height * 0.42 }

    public func draw(
        in context: CGContext,
        phase: ExportPhase,
        word: String,
        progress: Double
    ) {
        context.saveGState()
        defer { context.restoreGState() }
        context.textMatrix = .identity

        drawBackground(in: context)
        switch phase {
        case .title:
            drawTitleCard(in: context)
        case .reading:
            drawWord(word, in: context)
            if showProgressBar { drawProgressBar(progress, in: context) }
            if showWatermark { drawWatermark(alpha: 0.16, topY: 130 * scale, in: context) }
        case .end:
            drawEndCard(in: context)
        }
    }

    private func drawBackground(in context: CGContext) {
        context.setFillColor(background)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))

        guard let gradient = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: [backgroundGlow, background] as CFArray,
            locations: [0, 1]
        ) else { return }
        context.drawLinearGradient(
            gradient,
            start: CGPoint(x: width / 2, y: height),
            end: CGPoint(x: width / 2, y: height * (1 - 0.62)),
            options: []
        )
    }

    private func drawWord(_ word: String, in context: CGContext) {
        guard !word.isEmpty else { return }
        let parts = ORP.split(word)

        let fit = PivotFitSolver.solve(
            beforeWidth: Double(measure(parts.before, size: wordBaseSize, weight: .emphasized)),
            pivotWidth: Double(measure(parts.pivot, size: wordBaseSize, weight: .emphasized)),
            afterWidth: Double(measure(parts.after, size: wordBaseSize, weight: .emphasized)),
            anchorX: Double(anchorX),
            totalWidth: Double(width),
            leftMargin: Double(sideMargin),
            rightMargin: Double(sideMargin),
            baseFontSize: Double(wordBaseSize),
            minFontSize: Double(wordMinSize)
        )
        let size = CGFloat(fit.fontSize)
        let font = makeFont(size: size, weight: .emphasized)
        let beforeW = measure(parts.before, font: font)
        let pivotW = measure(parts.pivot, font: font)
        let pivotCenterX = anchorX + CGFloat(fit.shift)
        let pivotLeftX = pivotCenterX - pivotW / 2
        let beforeX = pivotLeftX - beforeW
        let afterX = pivotLeftX + pivotW
        let lineHeight = CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font)
        let topY = wordCenterY - lineHeight / 2

        drawRun(parts.before, x: beforeX, topY: topY, font: font, color: foreground, in: context)
        drawRun(parts.pivot, x: pivotLeftX, topY: topY, font: font, color: accent, in: context)
        drawRun(parts.after, x: afterX, topY: topY, font: font, color: foreground, in: context)
    }

    private func drawProgressBar(_ progress: Double, in context: CGContext) {
        let barWidth = width - sideMargin * 2
        let barHeight = 10 * scale
        let topY = height - 150 * scale
        let y = height - topY - barHeight
        let track = CGRect(x: sideMargin, y: y, width: barWidth, height: barHeight)
        context.setFillColor(color(1, 1, 1, alpha: 0.09))
        context.addPath(CGPath(
            roundedRect: track,
            cornerWidth: barHeight / 2,
            cornerHeight: barHeight / 2,
            transform: nil
        ))
        context.fillPath()

        let fillWidth = max(0, min(1, CGFloat(progress))) * barWidth
        guard fillWidth > 0 else { return }
        let fill = CGRect(x: sideMargin, y: y, width: fillWidth, height: barHeight)
        context.setFillColor(color(1.000, 0.420, 0.290, alpha: 0.85))
        context.addPath(CGPath(
            roundedRect: fill,
            cornerWidth: barHeight / 2,
            cornerHeight: barHeight / 2,
            transform: nil
        ))
        context.fillPath()
    }

    private func drawTitleCard(in context: CGContext) {
        let hasCredit = !sourceCredit.isEmpty
        let titleCenterY = hasCredit ? height * 0.38 : height * 0.40
        drawCentered(
            title,
            size: 92 * scale,
            weight: .emphasized,
            color: foreground,
            centerTopY: titleCenterY,
            maxWidth: width - sideMargin * 2,
            lineSpacing: 8 * scale,
            in: context
        )
        if hasCredit {
            drawCentered(
                sourceCredit,
                size: 34 * scale,
                weight: .system,
                color: muted,
                centerTopY: titleCenterY + 150 * scale,
                maxWidth: width - sideMargin * 2,
                lineSpacing: 4 * scale,
                in: context
            )
        }
        if showWatermark { drawWatermark(alpha: 0.6, topY: height - 220 * scale, in: context) }
    }

    private func drawEndCard(in context: CGContext) {
        let text = endCardText.isEmpty ? VideoExportOptions.defaultEndCardText : endCardText
        drawCentered(
            text,
            size: 78 * scale,
            weight: .emphasized,
            color: foreground,
            centerTopY: height * 0.42,
            maxWidth: width - sideMargin * 2,
            lineSpacing: 12 * scale,
            in: context
        )
        if showWatermark {
            drawWatermark(alpha: 0.75, topY: height * 0.42 + 210 * scale, in: context)
        }
    }

    private func drawWatermark(alpha: CGFloat, topY: CGFloat, in context: CGContext) {
        let font = makeFont(size: 34 * scale, weight: .emphasized)
        let attributed = attributedString(
            "SKIM",
            font: font,
            color: color(1.000, 0.420, 0.290, alpha: alpha),
            kern: 10 * scale
        )
        let line = CTLineCreateWithAttributedString(attributed)
        let lineWidth = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        drawLine(line, x: (width - lineWidth) / 2, topY: topY, font: font, in: context)
    }

    private func drawCentered(
        _ string: String,
        size: CGFloat,
        weight: FontWeight,
        color: CGColor,
        centerTopY: CGFloat,
        maxWidth: CGFloat,
        lineSpacing: CGFloat,
        in context: CGContext
    ) {
        guard !string.isEmpty else { return }
        let font = makeFont(size: size, weight: weight)
        let paragraph = centeredParagraphStyle(lineSpacing: lineSpacing)
        let attrs: [NSAttributedString.Key: Any] = [
            .ctFont: font,
            .ctForegroundColor: color,
            .ctParagraphStyle: paragraph,
        ]
        let attributed = NSAttributedString(string: string, attributes: attrs)
        let framesetter = CTFramesetterCreateWithAttributedString(attributed)
        let suggested = CTFramesetterSuggestFrameSizeWithConstraints(
            framesetter,
            CFRange(location: 0, length: attributed.length),
            nil,
            CGSize(width: maxWidth, height: .greatestFiniteMagnitude),
            nil
        )
        let textHeight = ceil(suggested.height)
        let topY = centerTopY - textHeight / 2
        let rect = CGRect(
            x: (width - maxWidth) / 2,
            y: height - topY - textHeight,
            width: maxWidth,
            height: textHeight
        )
        let frame = CTFramesetterCreateFrame(
            framesetter,
            CFRange(location: 0, length: attributed.length),
            CGPath(rect: rect, transform: nil),
            nil
        )
        CTFrameDraw(frame, context)
    }

    private func drawRun(
        _ string: String,
        x: CGFloat,
        topY: CGFloat,
        font: CTFont,
        color: CGColor,
        in context: CGContext
    ) {
        guard !string.isEmpty else { return }
        let line = CTLineCreateWithAttributedString(attributedString(string, font: font, color: color))
        drawLine(line, x: x, topY: topY, font: font, in: context)
    }

    private func drawLine(
        _ line: CTLine,
        x: CGFloat,
        topY: CGFloat,
        font: CTFont,
        in context: CGContext
    ) {
        let baselineFromTop = topY + CTFontGetAscent(font)
        context.textPosition = CGPoint(x: x, y: height - baselineFromTop)
        CTLineDraw(line, context)
    }

    private func measure(_ string: String, size: CGFloat, weight: FontWeight) -> CGFloat {
        measure(string, font: makeFont(size: size, weight: weight))
    }

    private func measure(_ string: String, font: CTFont) -> CGFloat {
        guard !string.isEmpty else { return 0 }
        let line = CTLineCreateWithAttributedString(attributedString(string, font: font, color: foreground))
        return ceil(CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)))
    }

    private enum FontWeight {
        case system
        case emphasized
    }

    private func makeFont(size: CGFloat, weight: FontWeight) -> CTFont {
        let type: CTFontUIFontType = weight == .emphasized ? .emphasizedSystem : .system
        return CTFontCreateUIFontForLanguage(type, size, nil)
            ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
    }

    private func attributedString(
        _ string: String,
        font: CTFont,
        color: CGColor,
        kern: CGFloat? = nil
    ) -> CFAttributedString {
        var attrs: [NSAttributedString.Key: Any] = [
            .ctFont: font,
            .ctForegroundColor: color,
        ]
        if let kern { attrs[.ctKern] = kern }
        return NSAttributedString(string: string, attributes: attrs)
    }

    private func centeredParagraphStyle(lineSpacing: CGFloat) -> CTParagraphStyle {
        var alignment = CTTextAlignment.center
        var spacing = lineSpacing
        return withUnsafePointer(to: &alignment) { alignmentPointer in
            withUnsafePointer(to: &spacing) { spacingPointer in
                let settings = [
                    CTParagraphStyleSetting(
                        spec: .alignment,
                        valueSize: MemoryLayout<CTTextAlignment>.size,
                        value: UnsafeRawPointer(alignmentPointer)
                    ),
                    CTParagraphStyleSetting(
                        spec: .lineSpacingAdjustment,
                        valueSize: MemoryLayout<CGFloat>.size,
                        value: UnsafeRawPointer(spacingPointer)
                    ),
                ]
                return CTParagraphStyleCreate(settings, settings.count)
            }
        }
    }

    private func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, alpha: CGFloat = 1) -> CGColor {
        CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [red, green, blue, alpha])!
    }
}

private extension NSAttributedString.Key {
    static let ctFont = NSAttributedString.Key(kCTFontAttributeName as String)
    static let ctForegroundColor = NSAttributedString.Key(kCTForegroundColorAttributeName as String)
    static let ctParagraphStyle = NSAttributedString.Key(kCTParagraphStyleAttributeName as String)
    static let ctKern = NSAttributedString.Key(kCTKernAttributeName as String)
}
