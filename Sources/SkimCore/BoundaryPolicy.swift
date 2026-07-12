import Foundation

/// Boundary policy v1: the tokenizer spec's 12-rule decision table
/// (docs/tokenizer-spec.md), expressed over recorded word facts instead of raw
/// strings. Evaluated in order; the first match wins. Outputs are identical to
/// the shipped v1 `Tokenizer` — CoreChecks proves it against a frozen reference.
public enum BoundaryPolicyV1 {
    public struct Resolution: Sendable, Equatable {
        public let boundary: Boundary
        /// The ellipsis rule produced this boundary, which pauses at sentence
        /// weight even when the boundary itself is clause-level.
        public let firedEllipsisRule: Bool
    }

    /// `next` is the following word in the same paragraph (nil at paragraph end;
    /// rule 1 short-circuits before it would be read).
    public static func resolve(
        _ facts: WordFacts,
        next: WordFacts?,
        isParagraphEnd: Bool
    ) -> Resolution {
        // 1. Paragraph-final always wins, even over a title abbreviation.
        if isParagraphEnd { return .init(boundary: .paragraph, firedEllipsisRule: false) }
        // 2. Closer-skipped `!` or `?`.
        if facts.terminal == .bangOrQuestion { return .init(boundary: .sentence, firedEllipsisRule: false) }
        // 3. Initial or acronym (`J.`, `U.S.A.`) — never a sentence boundary.
        if facts.isInitialism { return .init(boundary: .none, firedEllipsisRule: false) }
        // 4. Title abbreviation — never a sentence boundary.
        if facts.isTitleAbbreviation { return .init(boundary: .none, firedEllipsisRule: false) }
        // 5/6. Context abbreviation — sentence only before uppercase prose.
        if facts.isContextAbbreviation {
            let breaks = next?.startsUppercaseAfterOpeners ?? false
            return .init(boundary: breaks ? .sentence : .none, firedEllipsisRule: false)
        }
        // 7/8. Ellipsis — sentence before uppercase, otherwise clause; always
        // paused at sentence weight (the pace policy reads `firedEllipsisRule`).
        if facts.terminal == .ellipsis {
            let breaks = next?.startsUppercaseAfterOpeners ?? false
            return .init(boundary: breaks ? .sentence : .clause, firedEllipsisRule: true)
        }
        // 9. Any other closer-skipped period (ordinary period, terminal decimal).
        if facts.terminal == .period { return .init(boundary: .sentence, firedEllipsisRule: false) }
        // 10. Closer-skipped clause ender.
        if facts.terminal == .clauseMark { return .init(boundary: .clause, firedEllipsisRule: false) }
        // 11. Internal em/en dash.
        if facts.hasInternalDash { return .init(boundary: .clause, firedEllipsisRule: false) }
        // 12. Otherwise.
        return .init(boundary: .none, firedEllipsisRule: false)
    }
}
