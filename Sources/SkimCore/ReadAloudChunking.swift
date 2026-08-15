import Foundation

/// Stable document-relative narration chunks. Partitioning always begins at the
/// first token, so resuming from the middle of a chunk reuses the same generated
/// audio instead of creating a one-off suffix with a different cache identity.
public enum ReadAloudChunking {
    public static let defaultMaxCharacters = 3_200

    public static func ranges(
        tokens: [ReadingToken],
        maxCharacters: Int = defaultMaxCharacters
    ) -> [Range<Int>] {
        guard !tokens.isEmpty else { return [] }
        let limit = max(1, maxCharacters)
        var result: [Range<Int>] = []
        var start = 0
        while start < tokens.count {
            let range = rangeStarting(at: start, tokens: tokens, maxCharacters: limit)
            result.append(range)
            start = range.upperBound
        }
        return result
    }

    public static func range(
        containing tokenIndex: Int,
        tokens: [ReadingToken],
        maxCharacters: Int = defaultMaxCharacters
    ) -> Range<Int>? {
        guard tokens.indices.contains(tokenIndex) else { return nil }
        let limit = max(1, maxCharacters)
        var start = 0
        while start < tokens.count {
            let candidate = rangeStarting(
                at: start, tokens: tokens, maxCharacters: limit)
            if candidate.contains(tokenIndex) { return candidate }
            start = candidate.upperBound
        }
        return nil
    }

    private static func rangeStarting(
        at start: Int,
        tokens: [ReadingToken],
        maxCharacters: Int
    ) -> Range<Int> {
        var end = start
        var characters = 0
        var lastSentenceEnd: Int?
        let initialParagraph = tokens[start].paragraphIndex

        while end < tokens.count {
            let separatorCount = end == start ? 0
                : (tokens[end].paragraphIndex == tokens[end - 1].paragraphIndex ? 1 : 2)
            let addition = separatorCount + tokens[end].text.count
            if end > start, characters + addition > maxCharacters { break }
            characters += addition
            end += 1

            if tokens[end - 1].boundary == .sentence ||
                tokens[end - 1].boundary == .paragraph {
                lastSentenceEnd = end
            }

            // Keep first-play latency bounded and give prefetch a natural handoff.
            if tokens[end - 1].paragraphIndex >= initialParagraph + 2,
               let sentenceEnd = lastSentenceEnd {
                end = sentenceEnd
                break
            }
        }

        if end < tokens.count, let sentenceEnd = lastSentenceEnd, sentenceEnd > start {
            end = sentenceEnd
        }
        return start..<max(start + 1, end)
    }
}
