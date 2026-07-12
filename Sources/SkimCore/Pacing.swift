import Foundation

/// Timing math for the playback loop. Pure and side-effect free so it can be
/// unit-tested without an app.
public enum Pacing {
    /// Seconds a token should remain on screen, given the current speed band's
    /// words-per-minute and the token's own delay multiplier.
    public static func secondsPerToken(wpm: Double, multiplier: Double) -> Double {
        guard wpm > 0 else { return 0 }
        return (60.0 / wpm) * multiplier
    }

    public static func secondsPerToken(band: SpeedBand, multiplier: Double) -> Double {
        secondsPerToken(wpm: band.rawValue, multiplier: multiplier)
    }

    /// Boundary-aware pacing: the multiplier math, but a boundary token's dwell
    /// never shrinks below its absolute floor (`BoundaryPauseFloor`). At and
    /// below 400 WPM the floors are inert and this equals the plain overload.
    public static func secondsPerToken(wpm: Double, multiplier: Double, boundary: Boundary) -> Double {
        guard wpm > 0 else { return 0 }
        return max(secondsPerToken(wpm: wpm, multiplier: multiplier),
                   BoundaryPauseFloor.seconds(for: boundary))
    }

    public static func secondsPerToken(band: SpeedBand, multiplier: Double, boundary: Boundary) -> Double {
        secondsPerToken(wpm: band.rawValue, multiplier: multiplier, boundary: boundary)
    }
}

/// Absolute dwell floors for boundary tokens. Multiplicative pauses shrink with
/// WPM until they stop doing their cognitive job — at 1000 WPM a 2.0× sentence
/// pause is 120ms total, under the ~90ms+ the attentional-blink literature says
/// the mind needs to close out the previous unit (rsvp-literature-review.md §2E).
/// Floors are tuned to be no-ops at ≤400 WPM so the everyday feel is untouched.
public enum BoundaryPauseFloor {
    public static let sentence = 0.28
    public static let paragraph = 0.40
    public static let clause = 0.18

    public static func seconds(for boundary: Boundary) -> Double {
        switch boundary {
        case .none: return 0
        case .clause: return clause
        case .sentence: return sentence
        case .paragraph: return paragraph
        }
    }
}
