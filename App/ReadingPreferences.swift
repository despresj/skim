import CoreGraphics
import Foundation

/// Deliberately small, legible typography choices. Skim remains an instrument
/// with a few trustworthy calibrations rather than a page of arbitrary sliders.
enum FocusSizePreference: String, CaseIterable, Identifiable {
    case quiet
    case balanced
    case immersive

    var id: String { rawValue }

    var label: String {
        switch self {
        case .quiet: return "Quiet"
        case .balanced: return "Balanced"
        case .immersive: return "Immersive"
        }
    }

    var scale: CGFloat {
        switch self {
        case .quiet: return 0.90
        case .balanced: return 1.0
        case .immersive: return 1.15
        }
    }
}

enum ProseSizePreference: String, CaseIterable, Identifiable {
    case compact
    case comfortable
    case large

    var id: String { rawValue }

    var label: String {
        switch self {
        case .compact: return "Compact"
        case .comfortable: return "Comfortable"
        case .large: return "Large"
        }
    }

    var pointSize: CGFloat {
        switch self {
        case .compact: return 17
        case .comfortable: return 20
        case .large: return 23
        }
    }
}

enum ProseSpacingPreference: String, CaseIterable, Identifiable {
    case close
    case open
    case airy

    var id: String { rawValue }

    var label: String {
        switch self {
        case .close: return "Close"
        case .open: return "Open"
        case .airy: return "Airy"
        }
    }

    var lineSpacing: CGFloat {
        switch self {
        case .close: return 4
        case .open: return 9
        case .airy: return 14
        }
    }

    var paragraphSpacing: CGFloat { lineSpacing + 5 }
}
