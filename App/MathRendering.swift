import SwiftUI
import UIKit
import SwiftMath

/// Shared native LaTeX rasterization for the active expression and inline
/// Threadline attachments. SwiftMath draws with TeX math fonts (no web view),
/// while this cache keeps timestamp-driven cursor updates inexpensive.
@MainActor
enum LatexImageFactory {
    private static let cache = NSCache<NSString, UIImage>()

    static func image(
        latex: String,
        fontSize: CGFloat,
        color: UIColor,
        display: Bool
    ) -> UIImage? {
        let key = "\(latex)#\(fontSize)#\(color.description)#\(display)" as NSString
        if let cached = cache.object(forKey: key) { return cached }

        let renderer = MTMathImage(
            latex: latex,
            fontSize: fontSize,
            textColor: color,
            labelMode: display ? .display : .text,
            textAlignment: .center)
        guard let image = renderer.asImage().1, image.size.width > 0, image.size.height > 0 else {
            return nil
        }
        cache.setObject(image, forKey: key)
        return image
    }
}

/// The focal LaTeX expression. It preserves the renderer's natural proportions,
/// shrinking only when a long equation would cross the reader's safe margins.
/// A parser failure falls back to the literal source instead of hiding content.
struct LatexHero: View {
    let span: LatexSpan
    let containerWidth: CGFloat
    var sizeScale: CGFloat = 1

    private var fontSize: CGFloat {
        SkimLayout.readerHeroFontSize(for: containerWidth) * sizeScale
    }
    private var maxHeight: CGFloat { containerWidth >= 700 ? 106 : 92 }
    private let sideMargin: CGFloat = 20

    var body: some View {
        let color = ThemePalette.uiColor(SkimTheme.current.palette.foreground)
        if let image = LatexImageFactory.image(
            latex: span.latex,
            fontSize: fontSize,
            color: color,
            display: span.isDisplay
        ) {
            let availableWidth = max(1, containerWidth - sideMargin * 2)
            let scale = min(1, availableWidth / image.size.width, maxHeight / image.size.height)
            Image(uiImage: image)
                .resizable()
                .interpolation(.high)
                .frame(width: image.size.width * scale, height: image.size.height * scale)
                .frame(maxWidth: .infinity, alignment: .center)
                .frame(height: maxHeight)
        } else {
            Text(verbatim: span.latex)
                .font(.system(size: 38, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.readingForeground)
                .lineLimit(1)
                .minimumScaleFactor(0.45)
                .padding(.horizontal, sideMargin)
                .frame(maxWidth: .infinity)
                .frame(height: maxHeight)
        }
    }
}
