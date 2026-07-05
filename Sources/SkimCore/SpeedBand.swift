import Foundation

/// A discrete reading speed in words-per-minute. Speeds step in fine 25-WPM
/// increments from a calm 300 up to a 1000 blast, so a vertical thumb slide
/// nudges pace smoothly. The user still feels "slower / faster" plus a soft
/// descriptive label; the exact number is secondary.
public struct SpeedBand: Equatable, Sendable {
    /// Words-per-minute for this speed.
    public let wpm: Int

    public init(wpm: Int) { self.wpm = wpm }

    /// WPM as a Double, for pacing math.
    public var rawValue: Double { Double(wpm) }

    /// Slowest / fastest speeds and the gap between steps.
    public static let minWPM = 300
    public static let maxWPM = 1000
    public static let step = 25

    /// All speeds, slowest → fastest.
    public static let allCases: [SpeedBand] =
        stride(from: minWPM, through: maxWPM, by: step).map(SpeedBand.init(wpm:))

    /// The default *cruising* speed used when nothing else is configured — the
    /// fallback for the user's "default cruising speed" preference and the band
    /// shown while a fresh read is parked. Sits squarely in the "Cruise" band so
    /// the destination is calm and inviting, never a scary Blast. Every explicit
    /// "read this now"
    /// import now ramps toward the *configured* default cruising speed (this when
    /// unset), so there's no separate hardcoded import speed — 400 is just today's
    /// default, not a law of physics.
    public static let cruise = SpeedBand(wpm: 400)

    /// The real, in-range detent nearest an arbitrary WPM. Resolves a stored
    /// preference or a computed ramp target onto the speed grid no matter how it
    /// was produced: clamps into `[minWPM, maxWPM]` first (so an absurdly high or
    /// sub-floor value lands safely), then snaps to the closest band so the gauge's
    /// detents stay valid.
    public static func nearest(to wpm: Int) -> SpeedBand {
        let clamped = min(max(wpm, minWPM), maxWPM)
        return allCases.min(by: { abs($0.wpm - clamped) < abs($1.wpm - clamped) })
            ?? SpeedBand(wpm: clamped)
    }

    /// Next faster speed, clamped at `maxWPM`.
    public func faster() -> SpeedBand { SpeedBand(wpm: min(Self.maxWPM, wpm + Self.step)) }

    /// Next slower speed, clamped at `minWPM`.
    public func slower() -> SpeedBand { SpeedBand(wpm: max(Self.minWPM, wpm - Self.step)) }

    /// Reading "temperature" of this speed, normalized 0…1 across the full band
    /// range: 0 at the slowest band, 1 at the fastest. The view layer maps this
    /// through the selected theme's accent ramp (background, dial, pivot,
    /// progress), so the surface feels calmer when slow and more energized when
    /// fast — an *energy* state, never an alarm. Pure number here; palette mapping
    /// stays in the views. Tracks the dial fill exactly, since both span
    /// `minWPM…maxWPM`.
    public var warmth: Double {
        let span = Double(Self.maxWPM - Self.minWPM)
        guard span > 0 else { return 0 }
        let clamped = min(max(wpm, Self.minWPM), Self.maxWPM)
        return Double(clamped - Self.minWPM) / span
    }

    /// Soft descriptive band for temporary overlays — kept coarse so reading
    /// stays a feel, not a dial. The precise WPM is shown alongside it.
    public var label: String {
        switch wpm {
        case ..<350: return "Calm"
        case ..<450: return "Cruise"
        case ..<550: return "Fast"
        case ..<650: return "Sprint"
        default:     return "Blast"
        }
    }
}
