import SwiftUI

/// Shared width rules for windows wider than an iPhone. Backgrounds and gestures
/// remain edge-to-edge; prose and controls stay within a comfortable reading span.
enum SkimLayout {
    static let compactColumnMaxWidth: CGFloat = 620
    static let shelfColumnMaxWidth: CGFloat = 720
    static let readerColumnMaxWidth: CGFloat = 760
    static let threadlineMaxWidth: CGFloat = 720

    /// Keep the familiar iPhone focal point, then move it into the left third as
    /// an iPad window grows. The cap prevents very wide Stage Manager windows from
    /// pushing the eye all the way toward the middle of the display.
    static func readerPivotAnchor(for width: CGFloat) -> CGFloat {
        guard width >= 600 else { return 110 }
        return min(320, width * 0.30)
    }

    static func readerHeroFontSize(for width: CGFloat) -> CGFloat {
        width >= 700 ? 60 : 52
    }
}
