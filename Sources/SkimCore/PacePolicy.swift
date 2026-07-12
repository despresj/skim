import Foundation

/// The timing-relevant facts for one token. Cues travel with the token; the
/// conversion to seconds happens at read time under a named policy, so pacing
/// can evolve without re-tokenizing or touching persistence. Never infer
/// boundary kind from any derived multiplier — read `boundary`.
public struct PaceCues: Sendable, Equatable {
    public let boundary: Boundary
    /// Letters+digits above the long-word threshold.
    public let longWord: Bool
    /// Digit-bearing token with separators or 6+ numeric characters.
    public let complexNumber: Bool
    /// The boundary was produced by the ellipsis rule, which pauses at sentence
    /// weight even when the boundary itself is clause-level.
    public let ellipsis: Bool

    public init(boundary: Boundary, longWord: Bool, complexNumber: Bool, ellipsis: Bool) {
        self.boundary = boundary
        self.longWord = longWord
        self.complexNumber = complexNumber
        self.ellipsis = ellipsis
    }
}

/// Pace policy v1: reproduces the shipped `Tokenizer` multiplier table exactly —
/// max-composition of the word effect (1.15) and the boundary pause
/// (1.4 / 2.0 / 2.8; ellipsis always 2.0). Future policies (absolute-time pause
/// floors at high WPM, lexical tiers) are new versions, not edits.
public enum PacePolicyV1 {
    public static let longWord = 1.15
    public static let clausePause = 1.4
    public static let sentencePause = 2.0
    public static let paragraphPause = 2.8

    public static func multiplier(_ cues: PaceCues) -> Double {
        let base = (cues.longWord || cues.complexNumber) ? longWord : 1.0
        let pause: Double
        switch cues.boundary {
        case .paragraph: pause = paragraphPause
        case .sentence: pause = sentencePause
        case .clause: pause = cues.ellipsis ? sentencePause : clausePause
        case .none: pause = 1.0
        }
        return max(base, pause)
    }
}
