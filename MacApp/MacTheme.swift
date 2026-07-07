import SwiftUI

/// The five Skim palettes on macOS — the same hand-tuned values as the iPhone's
/// `SkimTheme`, expressed as scheme-resolving SwiftUI colors. The one color rule
/// carries over: the accent is *the thread* (pivot letter, progress, active
/// word), never chrome. Selection persists under the same `skim.theme` defaults
/// key; the system appearance still decides dark vs light.
enum MacTheme: String, CaseIterable, Identifiable {
    case vermillion, tide, moss, iris, amber

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .vermillion: "Vermillion"
        case .tide:       "Tide"
        case .moss:       "Moss"
        case .iris:       "Iris"
        case .amber:      "Amber"
        }
    }

    static let defaultsKey = "skim.theme"

    static func load() -> MacTheme {
        MacTheme(rawValue: UserDefaults.standard.string(forKey: defaultsKey) ?? "") ?? .vermillion
    }

    func save() { UserDefaults.standard.set(rawValue, forKey: Self.defaultsKey) }

    /// The next theme in the cycle (`t` on the panel).
    func next() -> MacTheme {
        let all = Self.allCases
        let i = all.firstIndex(of: self) ?? 0
        return all[(i + 1) % all.count]
    }

    var palette: MacPalette {
        switch self {
        case .vermillion:
            MacPalette(
                background: pair(0.051, 0.055, 0.067, 0.980, 0.980, 0.973),
                canvasTop:  pair(0.078, 0.084, 0.104, 1.000, 1.000, 0.996),
                surface:    pair(0.090, 0.094, 0.114, 1.000, 1.000, 1.000),
                foreground: pair(0.949, 0.949, 0.957, 0.086, 0.086, 0.102),
                muted:      pair(0.557, 0.561, 0.596, 0.431, 0.431, 0.463),
                accent:     pair(1.000, 0.420, 0.290, 0.769, 0.235, 0.141),
                accentHot:  pair(1.000, 0.541, 0.239, 0.820, 0.290, 0.070))
        case .tide:
            MacPalette(
                background: pair(0.039, 0.059, 0.086, 0.969, 0.980, 0.988),
                canvasTop:  pair(0.059, 0.086, 0.125, 1.000, 1.000, 1.000),
                surface:    pair(0.067, 0.098, 0.145, 1.000, 1.000, 1.000),
                foreground: pair(0.937, 0.949, 0.965, 0.075, 0.098, 0.129),
                muted:      pair(0.520, 0.570, 0.640, 0.400, 0.450, 0.520),
                accent:     pair(0.298, 0.788, 0.941, 0.012, 0.412, 0.631),
                accentHot:  pair(0.350, 0.870, 1.000, 0.000, 0.455, 0.702))
        case .moss:
            MacPalette(
                background: pair(0.047, 0.063, 0.051, 0.969, 0.980, 0.961),
                canvasTop:  pair(0.071, 0.094, 0.078, 1.000, 1.000, 0.996),
                surface:    pair(0.082, 0.110, 0.090, 1.000, 1.000, 1.000),
                foreground: pair(0.941, 0.953, 0.941, 0.078, 0.098, 0.082),
                muted:      pair(0.530, 0.590, 0.540, 0.400, 0.460, 0.410),
                accent:     pair(0.435, 0.812, 0.592, 0.106, 0.478, 0.275),
                accentHot:  pair(0.620, 0.880, 0.420, 0.290, 0.550, 0.100))
        case .iris:
            MacPalette(
                background: pair(0.059, 0.051, 0.086, 0.980, 0.976, 0.988),
                canvasTop:  pair(0.086, 0.075, 0.125, 1.000, 0.996, 1.000),
                surface:    pair(0.098, 0.086, 0.145, 1.000, 1.000, 1.000),
                foreground: pair(0.949, 0.945, 0.965, 0.094, 0.082, 0.118),
                muted:      pair(0.570, 0.550, 0.630, 0.440, 0.420, 0.490),
                accent:     pair(0.655, 0.545, 0.980, 0.427, 0.157, 0.851),
                accentHot:  pair(0.831, 0.545, 0.969, 0.580, 0.150, 0.750))
        case .amber:
            MacPalette(
                background: pair(0.071, 0.063, 0.043, 0.980, 0.965, 0.925),
                canvasTop:  pair(0.098, 0.088, 0.063, 0.996, 0.988, 0.965),
                surface:    pair(0.110, 0.098, 0.071, 1.000, 0.992, 0.969),
                foreground: pair(0.965, 0.949, 0.925, 0.114, 0.098, 0.071),
                muted:      pair(0.620, 0.580, 0.510, 0.470, 0.430, 0.370),
                accent:     pair(0.961, 0.647, 0.141, 0.706, 0.325, 0.035),
                accentHot:  pair(0.980, 0.520, 0.180, 0.780, 0.250, 0.060))
        }
    }
}

/// One theme's role → color mapping, each role carrying its dark and light
/// variant. Views resolve through the environment color scheme.
struct MacPalette {
    typealias Pair = (dark: Color, light: Color)

    let background: Pair
    let canvasTop: Pair
    let surface: Pair
    let foreground: Pair
    let muted: Pair
    let accent: Pair
    let accentHot: Pair

    static func resolve(_ p: Pair, _ scheme: ColorScheme) -> Color {
        scheme == .dark ? p.dark : p.light
    }

    /// The accent warmed toward `accentHot` by the speed band's normalized
    /// `warmth` — the surface energizes as pace rises, never alarms.
    func thread(_ scheme: ColorScheme, warmth: Double) -> Color {
        let a = Self.resolve(accent, scheme)
        let b = Self.resolve(accentHot, scheme)
        let t = min(1, max(0, warmth))
        guard t > 0 else { return a }
        return a.mix(with: b, by: t * 0.6)
    }
}

private func pair(
    _ dr: Double, _ dg: Double, _ db: Double,
    _ lr: Double, _ lg: Double, _ lb: Double
) -> MacPalette.Pair {
    (Color(red: dr, green: dg, blue: db), Color(red: lr, green: lg, blue: lb))
}
