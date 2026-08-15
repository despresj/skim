import Foundation

/// A LaTeX expression projected over one or more durable reading tokens.
///
/// The ledger remains whitespace-tokenized and its ordinals never change. This
/// display-only span lets the app present `$x + y$` as one typeset expression
/// while progress, resume anchors, narration cues, and exports keep using the
/// exact same canonical word stream.
public struct LatexSpan: Equatable, Sendable {
    public let tokenRange: Range<Int>
    public let latex: String
    /// Non-math punctuation attached to the opening/closing token.
    public let prefix: String
    public let suffix: String
    public let isDisplay: Bool

    public init(
        tokenRange: Range<Int>,
        latex: String,
        prefix: String = "",
        suffix: String = "",
        isDisplay: Bool = false
    ) {
        self.tokenRange = tokenRange
        self.latex = latex
        self.prefix = prefix
        self.suffix = suffix
        self.isDisplay = isDisplay
    }
}

/// Recognizes the LaTeX people commonly paste from papers and notes:
/// `$…$`, `$$…$$`, `\(…\)`, `\[…\]`, plus standalone commands such as
/// `\epsilon` and `\frac{a}{b}`. Delimiter spans may cross whitespace tokens.
public enum LatexMarkup {
    private struct Delimiter {
        let open: String
        let close: String
        let isDisplay: Bool
    }

    // Longest dollar delimiter first so `$$x$$` is never parsed as empty `$…$`.
    private static let delimiters = [
        Delimiter(open: "$$", close: "$$", isDisplay: true),
        Delimiter(open: #"\["#, close: #"\]"#, isDisplay: true),
        Delimiter(open: #"\("#, close: #"\)"#, isDisplay: false),
        Delimiter(open: "$", close: "$", isDisplay: false),
    ]

    private static let leadingPunctuation: Set<Character> = [
        "(", "[", "{", "\"", "'", "“", "‘",
    ]
    private static let trailingPunctuation: Set<Character> = [
        ".", ",", ";", ":", "!", "?", ")", "]", "\"", "'", "”", "’",
    ]

    public static func spans(in tokens: [ReadingToken]) -> [LatexSpan] {
        var result: [LatexSpan] = []
        var index = 0

        while index < tokens.count {
            if let delimited = delimitedSpan(in: tokens, startingAt: index) {
                result.append(delimited)
                index = delimited.tokenRange.upperBound
                continue
            }
            if let command = standaloneCommand(in: tokens[index], at: index) {
                result.append(command)
            }
            index += 1
        }
        return result
    }

    /// O(1) token → span lookup for a document. `nil` is represented by `-1`.
    public static func wordToSpanMap(_ spans: [LatexSpan], wordCount: Int) -> [Int] {
        guard wordCount > 0 else { return [] }
        var map = Array(repeating: -1, count: wordCount)
        for (spanIndex, span) in spans.enumerated() {
            for word in span.tokenRange where map.indices.contains(word) {
                map[word] = spanIndex
            }
        }
        return map
    }

    private static func delimitedSpan(
        in tokens: [ReadingToken],
        startingAt start: Int
    ) -> LatexSpan? {
        let first = tokens[start].text
        for delimiter in delimiters {
            guard let opening = openingRange(of: delimiter.open, in: first) else { continue }
            let prefix = String(first[..<opening.lowerBound])
            let afterOpening = first[opening.upperBound...]

            // Opening and closing delimiters can share one token (`$x^2$`).
            if let close = validClosingRange(of: delimiter.close, in: afterOpening) {
                let latex = String(afterOpening[..<close.lowerBound])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard !latex.isEmpty else { continue }
                return LatexSpan(
                    tokenRange: start..<(start + 1),
                    latex: latex,
                    prefix: prefix,
                    suffix: String(afterOpening[close.upperBound...]),
                    isDisplay: delimiter.isDisplay)
            }

            var pieces: [String] = [String(afterOpening)]
            for end in (start + 1)..<tokens.count {
                let text = tokens[end].text
                if let close = validClosingRange(of: delimiter.close, in: text[...]) {
                    pieces.append(String(text[..<close.lowerBound]))
                    let latex = pieces.joined(separator: " ")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !latex.isEmpty else { break }
                    return LatexSpan(
                        tokenRange: start..<(end + 1),
                        latex: latex,
                        prefix: prefix,
                        suffix: String(text[close.upperBound...]),
                        isDisplay: delimiter.isDisplay)
                }
                pieces.append(text)
            }
        }
        return nil
    }

    /// Only treat a delimiter as an opener at the token's visual beginning. This
    /// accepts attached opening punctuation (`($x$`) without turning `cost$5`
    /// into math.
    private static func openingRange(of delimiter: String, in token: String) -> Range<String.Index>? {
        var cursor = token.startIndex
        while cursor < token.endIndex, leadingPunctuation.contains(token[cursor]) {
            cursor = token.index(after: cursor)
        }
        guard token[cursor...].hasPrefix(delimiter) else { return nil }
        // A single `$` must not steal the prefix of `$$`.
        if delimiter == "$", token[cursor...].hasPrefix("$$") { return nil }
        return cursor..<token.index(cursor, offsetBy: delimiter.count)
    }

    /// Find the first closing delimiter whose remainder is only attached prose
    /// punctuation. A `$` in the middle of the expression is therefore not
    /// mistaken for the end unless it really closes the token.
    private static func validClosingRange(
        of delimiter: String,
        in text: Substring
    ) -> Range<String.Index>? {
        var search = text.startIndex
        while search < text.endIndex,
              let range = text[search...].range(of: delimiter) {
            let suffix = text[range.upperBound...]
            if suffix.allSatisfy({ trailingPunctuation.contains($0) }) {
                return range
            }
            search = range.upperBound
        }
        return nil
    }

    private static func standaloneCommand(
        in token: ReadingToken,
        at index: Int
    ) -> LatexSpan? {
        let text = token.text
        var start = text.startIndex
        while start < text.endIndex, leadingPunctuation.contains(text[start]) {
            start = text.index(after: start)
        }
        guard start < text.endIndex, text[start] == "\\" else { return nil }
        let commandStart = text.index(after: start)
        var commandEnd = commandStart
        while commandEnd < text.endIndex, text[commandEnd].isLetter {
            commandEnd = text.index(after: commandEnd)
        }
        guard commandEnd > commandStart else { return nil }

        var end = text.endIndex
        while end > commandEnd {
            let previous = text.index(before: end)
            guard trailingPunctuation.contains(text[previous]) else { break }
            end = previous
        }
        let latex = String(text[start..<end])
        guard !latex.isEmpty else { return nil }
        return LatexSpan(
            tokenRange: index..<(index + 1),
            latex: latex,
            prefix: String(text[..<start]),
            suffix: String(text[end...]))
    }
}
