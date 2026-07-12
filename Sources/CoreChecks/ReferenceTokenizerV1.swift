import Foundation
import SkimCore

/// A frozen, verbatim copy of `Tokenizer` as shipped before the ledger refactor
/// (docs/tokenizer-v2-proposal.md). This is the golden oracle: the live
/// `Tokenizer`/`Ledger` must reproduce its output field-for-field over the
/// equivalence corpus below. Deliberately self-contained — it shares no sets or
/// helpers with SkimCore, so a change on either side surfaces as a mismatch.
/// Test-only; never ship changes here without a deliberate policy-version bump.
enum ReferenceTokenizerV1 {
    private static let sentenceEnders: Set<Character> = [".", "!", "?", "…"]
    private static let clauseEnders: Set<Character> = [",", ";", ":"]
    static let closers: Set<Character> = ["\"", "'", "”", "’", "»", ")", "]", "}"]
    static let openers: Set<Character> = ["\"", "'", "“", "‘", "«", "(", "[", "{"]
    private static let dashes: Set<Character> = ["—", "–"]

    private static let titles: Set<String> = [
        "mr.", "mrs.", "ms.", "dr.", "prof.", "st.", "sr.", "jr.", "gen.", "sen.",
        "rep.", "gov.", "capt.", "sgt.", "lt.", "col.", "rev.", "hon.", "mt.", "vs.",
        "fig.", "no.", "vol.", "ch.", "sec.", "pp.", "ed.", "cf.",
    ]

    private static let contextAbbreviations: Set<String> = [
        "etc.", "e.g.", "i.e.", "approx.", "est.", "incl.", "dept.", "inc.", "ltd.",
        "co.", "corp.", "misc.", "al.", "a.m.", "p.m.", "jan.", "feb.", "mar.",
        "apr.", "jun.", "jul.", "aug.", "sep.", "sept.", "oct.", "nov.", "dec.",
    ]

    private static let longWord = 1.15
    private static let clausePause = 1.4
    private static let sentencePause = 2.0
    private static let paragraphPause = 2.8
    private static let longWordThreshold = 8

    static func tokenize(_ text: String) -> [ReadingToken] {
        let paragraphs = paragraphize(Markdown.strip(text))

        var tokens: [ReadingToken] = []
        var tokenIndex = 0
        var sentenceIndex = 0

        for (paragraphIndex, words) in paragraphs.enumerated() {
            var lastEndedSentence = false

            for (wordIndex, word) in words.enumerated() {
                let isParagraphEnd = wordIndex == words.count - 1
                let next: String? = isParagraphEnd ? nil : words[wordIndex + 1]
                let (boundary, multiplier) = classify(word, next: next, isParagraphEnd: isParagraphEnd)

                tokens.append(
                    ReadingToken(
                        text: word,
                        delayMultiplier: multiplier,
                        sentenceIndex: sentenceIndex,
                        paragraphIndex: paragraphIndex,
                        tokenIndex: tokenIndex,
                        boundary: boundary
                    )
                )
                tokenIndex += 1

                if boundary == .sentence {
                    sentenceIndex += 1
                    lastEndedSentence = true
                } else {
                    lastEndedSentence = false
                }
            }

            if !lastEndedSentence && !words.isEmpty { sentenceIndex += 1 }
        }

        return tokens
    }

    private static func paragraphize(_ text: String) -> [[String]] {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        var paragraphs: [[String]] = []
        var current: [String] = []

        for line in normalized.components(separatedBy: "\n") {
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                if !current.isEmpty { paragraphs.append(current); current = [] }
            } else {
                let words = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
                current.append(contentsOf: words)
            }
        }
        if !current.isEmpty { paragraphs.append(current) }

        return paragraphs
    }

    private static func classify(_ word: String, next: String?, isParagraphEnd: Bool) -> (Boundary, Double) {
        var base = 1.0
        if coreLength(of: word) > longWordThreshold { base = max(base, longWord) }
        if isComplexNumber(word) { base = max(base, longWord) }

        let (boundary, boundaryPause) = classifyBoundary(word, next: next, isParagraphEnd: isParagraphEnd)
        return (boundary, max(base, boundaryPause))
    }

    private static func classifyBoundary(_ word: String, next: String?, isParagraphEnd: Bool) -> (Boundary, Double) {
        let chars = Array(word)
        let core = coreToken(chars)
        let trailing = trailingSignificant(chars)

        if isParagraphEnd { return (.paragraph, paragraphPause) }
        if let c = trailing, c == "!" || c == "?" { return (.sentence, sentencePause) }
        if isInitialOrAcronym(core) { return (.none, 1.0) }
        if titles.contains(String(core).lowercased()) { return (.none, 1.0) }
        if contextAbbreviations.contains(String(core).lowercased()) {
            return nextStartsUppercase(next) ? (.sentence, sentencePause) : (.none, 1.0)
        }
        if isEllipsis(chars) {
            return nextStartsUppercase(next) ? (.sentence, sentencePause) : (.clause, sentencePause)
        }
        if trailing == "." { return (.sentence, sentencePause) }
        if let c = trailing, clauseEnders.contains(c) { return (.clause, clausePause) }
        if hasInternalDash(word) { return (.clause, clausePause) }
        return (.none, 1.0)
    }

    private static func coreToken(_ chars: [Character]) -> [Character] {
        var c = chars
        while let first = c.first, openers.contains(first) || closers.contains(first) { c.removeFirst() }
        while let last = c.last, openers.contains(last) || closers.contains(last) { c.removeLast() }
        return c
    }

    private static func trailingSignificant(_ chars: [Character]) -> Character? {
        var i = chars.count - 1
        while i >= 0, closers.contains(chars[i]) { i -= 1 }
        return i >= 0 ? chars[i] : nil
    }

    private static func isEllipsis(_ chars: [Character]) -> Bool {
        var i = chars.count - 1
        while i >= 0, closers.contains(chars[i]) { i -= 1 }
        guard i >= 0 else { return false }
        if chars[i] == "…" { return true }
        var run = 0
        var j = i
        while j >= 0, chars[j] == "." { run += 1; j -= 1 }
        return run >= 2
    }

    private static func isInitialOrAcronym(_ core: [Character]) -> Bool {
        guard !core.isEmpty, core.count % 2 == 0 else { return false }
        var i = 0
        while i < core.count {
            let letter = core[i]
            guard letter.isLetter, letter.isUppercase else { return false }
            guard core[i + 1] == "." else { return false }
            i += 2
        }
        return true
    }

    private static func nextStartsUppercase(_ next: String?) -> Bool {
        guard let next = next else { return false }
        var chars = Array(next)
        while let first = chars.first, openers.contains(first) { chars.removeFirst() }
        guard let first = chars.first else { return false }
        return first.isLetter && first.isUppercase
    }

    private static func coreLength(of word: String) -> Int {
        word.reduce(0) { $0 + (($1.isLetter || $1.isNumber) ? 1 : 0) }
    }

    private static func hasInternalDash(_ word: String) -> Bool {
        let chars = Array(word)
        for i in chars.indices where dashes.contains(chars[i]) {
            let hasLeft = i > 0 && (chars[i - 1].isLetter || chars[i - 1].isNumber)
            let hasRight = i < chars.count - 1 && (chars[i + 1].isLetter || chars[i + 1].isNumber)
            if hasLeft && hasRight { return true }
        }
        return false
    }

    private static func isComplexNumber(_ word: String) -> Bool {
        var digits = 0
        var separators = 0
        for c in word {
            if c.isNumber { digits += 1 }
            else if c == "," || c == "." { separators += 1 }
        }
        guard digits > 0 else { return false }
        if separators > 0 { return true }
        return (digits + separators) >= 6
    }
}
