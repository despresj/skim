import Foundation

/// The compatibility façade over the ledger pipeline: turns raw text into the
/// stream of `ReadingToken`s every consumer reads today. Output is proven
/// field-identical to the pre-ledger tokenizer by the frozen-reference
/// equivalence checks in CoreChecks. Segmentation, annotation, boundary rules,
/// and pacing live in `Ledger`, `BoundaryPolicyV1`, and `PacePolicyV1`; the
/// shared punctuation and abbreviation vocabulary lives in `EnglishProfile`.
/// See `docs/tokenizer-spec.md` (behavior) and `docs/tokenizer-v2-proposal.md`
/// (architecture).
public enum Tokenizer {
    public static func tokenize(_ text: String) -> [ReadingToken] {
        Ledger.tokenize(text).readingTokens
    }
}
