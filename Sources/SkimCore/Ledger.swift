import Foundation

// The ledger tokenizer: record facts at tokenize time, render verdicts at read
// time. Layer 0 pins the canonical text; layer 1 segments it into source-anchored
// words (byte-identical word list to v1 — word ordinals are the red line); layer 2
// annotates each word with mechanical observations; layer 3 resolves boundaries
// and pace cues through versioned policies (`BoundaryPolicyV1`, `PacePolicyV1`).
// `Tokenizer.tokenize` remains the compatibility projection. See
// docs/tokenizer-v2-proposal.md.

/// Version stamp for the deterministic transforms a saved reading position
/// depends on. Bump `segmentation` for any change that could renumber words.
public struct PipelineVersion: Sendable, Equatable {
    public let markdown: Int
    public let segmentation: Int
}

/// The exact string tokens index into: `Markdown.strip` applied to the reader's
/// input (which the app has already sanitized/cleaned). Hashed so persisted
/// positions can detect content changes.
public struct CanonicalText: Sendable, Equatable {
    public let text: String
    public let hash: String
}

/// One segmented word: its ordinal (== v1 `tokenIndex`), its UTF-16 range in the
/// canonical text, and its punctuation decomposition, computed once for every
/// consumer (boundary rules, phrase grouping, pivot layout).
public struct Word: Sendable, Equatable {
    public let ordinal: Int
    public let paragraphIndex: Int
    public let text: String
    /// UTF-16 offsets into `CanonicalText.text` — matches `NSRange`/UITextView.
    public let sourceRange: Range<Int>
    /// Characters in the leading run of openers/closers.
    public let leadingCount: Int
    /// Characters in the trailing run of openers/closers.
    public let trailingCount: Int

    /// The word with surrounding openers/closers stripped from both ends — the
    /// unit abbreviation, initialism, and leader matching operate on.
    public var core: Substring {
        let chars = Array(text)
        let end = max(leadingCount, chars.count - trailingCount)
        let start = text.index(text.startIndex, offsetBy: min(leadingCount, chars.count))
        let stop = text.index(text.startIndex, offsetBy: min(end, chars.count))
        return text[start..<stop]
    }
}

/// Mechanical observations about one word. No decisions — the boundary and pace
/// policies read these; nothing here encodes a verdict.
public struct WordFacts: Sendable, Equatable {
    /// Classification of the core's final character (closers already peeled into
    /// `Word.trailingCount`).
    public enum Terminal: Sendable, Equatable {
        case none
        case period
        case bangOrQuestion
        case clauseMark
        case ellipsis
    }

    public let terminal: Terminal
    /// Letters + digits anywhere in the word (v1 `coreLength`).
    public let letterDigitCount: Int
    public let digitCount: Int
    /// `,` and `.` occurrences anywhere in the word.
    public let separatorCount: Int
    public let hasLetter: Bool
    public let hasInternalDash: Bool
    public let hasHostileSymbol: Bool
    /// Core is one or more uppercase-letter+period pairs (`J.`, `U.S.A.`).
    public let isInitialism: Bool
    /// Core, lowercased, is a title abbreviation (`dr.`, `no.`).
    public let isTitleAbbreviation: Bool
    /// Core, lowercased, is a context abbreviation (`etc.`, `jan.`).
    public let isContextAbbreviation: Bool
    /// Core, lowercased, is a phrase-chunking leader (`the`, `of`, `and`).
    public let isLeader: Bool
    /// First character after skipping leading openers is an uppercase letter —
    /// the lookahead fact the context-abbreviation and ellipsis rules read from
    /// the *next* word.
    public let startsUppercaseAfterOpeners: Bool
}

/// One ledger token: the word, its facts, and the layer-3 verdicts under the
/// current policy versions. Identity is the ordinal, so equal tokenizations are
/// equal values.
public struct LedgerToken: Identifiable, Sendable, Equatable {
    public let word: Word
    public let facts: WordFacts
    public let boundary: Boundary
    public let sentenceIndex: Int
    public let cues: PaceCues

    public var id: Int { word.ordinal }
}

/// Everything one tokenization produces: the canonical text, the ledger tokens,
/// the legacy `ReadingToken` projection, and the word-start anchors used for
/// durable positions.
public struct LedgerResult: Sendable {
    public let canonical: CanonicalText
    public let tokens: [LedgerToken]
    /// Field-identical to v1 `Tokenizer.tokenize` output (modulo random `id`).
    public let readingTokens: [ReadingToken]
    /// UTF-16 start offset of each word in the canonical text, by ordinal.
    public let anchors: [Int]
}

public enum Ledger {
    /// Bump for any change to `Markdown.strip` that could alter canonical text.
    public static let markdownVersion = 2
    /// Bump for any change that could renumber word ordinals.
    public static let segmentationVersion = 1

    public static var version: PipelineVersion {
        PipelineVersion(markdown: markdownVersion, segmentation: segmentationVersion)
    }

    public static func canonicalize(_ text: String) -> CanonicalText {
        let stripped = Markdown.strip(text)
        return CanonicalText(text: stripped, hash: TextHash.of(stripped))
    }

    public static func tokenize(_ text: String) -> LedgerResult {
        let canonical = canonicalize(text)
        let words = segment(canonical.text)
        let facts = words.map(annotate)

        var tokens: [LedgerToken] = []
        tokens.reserveCapacity(words.count)
        var readingTokens: [ReadingToken] = []
        readingTokens.reserveCapacity(words.count)
        var sentenceIndex = 0
        var lastEndedSentence = false

        for (i, word) in words.enumerated() {
            let isParagraphEnd = i + 1 == words.count || words[i + 1].paragraphIndex != word.paragraphIndex
            let next: WordFacts? = isParagraphEnd ? nil : facts[i + 1]
            let resolved = BoundaryPolicyV1.resolve(facts[i], next: next, isParagraphEnd: isParagraphEnd)

            let cues = PaceCues(
                boundary: resolved.boundary,
                longWord: facts[i].letterDigitCount > longWordThreshold,
                complexNumber: facts[i].digitCount > 0
                    && (facts[i].separatorCount > 0 || facts[i].digitCount + facts[i].separatorCount >= 6),
                ellipsis: resolved.firedEllipsisRule
            )

            tokens.append(LedgerToken(
                word: word,
                facts: facts[i],
                boundary: resolved.boundary,
                sentenceIndex: sentenceIndex,
                cues: cues
            ))
            readingTokens.append(ReadingToken(
                text: word.text,
                delayMultiplier: PacePolicyV1.multiplier(cues),
                sentenceIndex: sentenceIndex,
                paragraphIndex: word.paragraphIndex,
                tokenIndex: word.ordinal,
                boundary: resolved.boundary
            ))

            // Only a sentence boundary advances inside the paragraph. A paragraph
            // transition without terminal punctuation advances once at the break,
            // so paragraph-final sentence punctuation is not double-advanced.
            if resolved.boundary == .sentence {
                sentenceIndex += 1
                lastEndedSentence = true
            } else {
                lastEndedSentence = false
            }
            if isParagraphEnd && !lastEndedSentence {
                sentenceIndex += 1
                lastEndedSentence = false
            }
        }

        return LedgerResult(
            canonical: canonical,
            tokens: tokens,
            readingTokens: readingTokens,
            anchors: tokens.map { $0.word.sourceRange.lowerBound }
        )
    }

    // MARK: Layer 1 — segmentation

    /// Extra separator chars that `isWhitespace` may miss for older Foundation
    /// builds and unusual Unicode inputs.
    private static let tokenSeparators: CharacterSet = {
        var set = CharacterSet.whitespacesAndNewlines
        set.insert(charactersIn: "\u{00A0}\u{2000}\u{2001}\u{2002}\u{2003}\u{2004}\u{2005}\u{2006}\u{2007}\u{2008}\u{2009}\u{200A}\u{202F}\u{205F}\u{3000}\u{1680}")
        return set
    }()

    private static func isSeparator(_ character: Character) -> Bool {
        character.unicodeScalars.allSatisfy { tokenSeparators.contains($0) }
    }

    static let longWordThreshold = 8

    /// Whitespace word segmentation with UTF-16 source anchoring: blank lines
    /// separate paragraphs, all other whitespace separates words — byte-identical
    /// word lists to the v1 tokenizer, which is the persistence red line.
    static func segment(_ canonical: String) -> [Word] {
        var words: [Word] = []
        var paragraphIndex = 0
        var paragraphHasWords = false

        var lineStart = canonical.startIndex
        var lineStartOffset = 0

        while lineStart < canonical.endIndex {
            let lineEnd = canonical[lineStart...].firstIndex(of: "\n") ?? canonical.endIndex
            let line = canonical[lineStart..<lineEnd]

            if line.unicodeScalars.allSatisfy({ tokenSeparators.contains($0) }) {
                // Blank line: close the open paragraph, if it gathered words.
                if paragraphHasWords {
                    paragraphIndex += 1
                    paragraphHasWords = false
                }
            } else {
                var idx = line.startIndex
                var offset = lineStartOffset
                while idx < line.endIndex {
                    let ch = line[idx]
                    if isSeparator(ch) {
                        offset += ch.utf16.count
                        idx = line.index(after: idx)
                        continue
                    }
                    let wordStart = idx
                    let startOffset = offset
                    while idx < line.endIndex, !isSeparator(line[idx]) {
                        offset += line[idx].utf16.count
                        idx = line.index(after: idx)
                    }
                    let text = String(line[wordStart..<idx])
                    let (leading, trailing) = decompose(text)
                    words.append(Word(
                        ordinal: words.count,
                        paragraphIndex: paragraphIndex,
                        text: text,
                        sourceRange: startOffset..<offset,
                        leadingCount: leading,
                        trailingCount: trailing
                    ))
                    paragraphHasWords = true
                }
            }

            if lineEnd < canonical.endIndex {
                lineStartOffset += line.utf16.count + 1 // the "\n"
                lineStart = canonical.index(after: lineEnd)
            } else {
                break
            }
        }

        return words
    }

    /// Prefix and suffix runs of openers/closers — the decomposition abbreviation,
    /// initialism, and leader matching strip before comparing.
    private static func decompose(_ text: String) -> (leading: Int, trailing: Int) {
        let chars = Array(text)
        let punctuation = EnglishProfile.openers.union(EnglishProfile.closers)
        var leading = 0
        while leading < chars.count, punctuation.contains(chars[leading]) { leading += 1 }
        var trailing = 0
        while trailing < chars.count - leading, punctuation.contains(chars[chars.count - 1 - trailing]) {
            trailing += 1
        }
        return (leading, trailing)
    }

    // MARK: Layer 2 — annotation

    /// Mechanical observations only; every rule that *interprets* these lives in
    /// `BoundaryPolicyV1` / `PacePolicyV1`.
    static func annotate(_ word: Word) -> WordFacts {
        let chars = Array(word.text)
        let core = Array(word.core)
        let coreLowered = String(core).lowercased()

        // Terminal punctuation: the last character after skipping trailing
        // *closers* only (openers do not hide a terminal mark).
        var terminal = WordFacts.Terminal.none
        var i = chars.count - 1
        while i >= 0, EnglishProfile.closers.contains(chars[i]) { i -= 1 }
        if i >= 0 {
            let c = chars[i]
            if c == "…" {
                terminal = .ellipsis
            } else if c == "." {
                var run = 0
                var j = i
                while j >= 0, chars[j] == "." { run += 1; j -= 1 }
                terminal = run >= 2 ? .ellipsis : .period
            } else if c == "!" || c == "?" {
                terminal = .bangOrQuestion
            } else if EnglishProfile.clauseEnders.contains(c) {
                terminal = .clauseMark
            }
        }

        var letterDigit = 0
        var digits = 0
        var separators = 0
        var hasLetter = false
        var hasHostile = false
        for c in chars {
            if c.isLetter { letterDigit += 1; hasLetter = true }
            else if c.isNumber { letterDigit += 1; digits += 1 }
            else if c == "," || c == "." { separators += 1 }
            if EnglishProfile.hostileSymbols.contains(c) { hasHostile = true }
        }

        var hasInternalDash = false
        for k in chars.indices where EnglishProfile.dashes.contains(chars[k]) {
            let left = k > 0 && (chars[k - 1].isLetter || chars[k - 1].isNumber)
            let right = k < chars.count - 1 && (chars[k + 1].isLetter || chars[k + 1].isNumber)
            if left && right { hasInternalDash = true; break }
        }

        var isInitialism = false
        if !core.isEmpty, core.count % 2 == 0 {
            isInitialism = true
            var k = 0
            while k < core.count {
                guard core[k].isLetter, core[k].isUppercase, core[k + 1] == "." else {
                    isInitialism = false
                    break
                }
                k += 2
            }
        }

        var startsUppercase = false
        var lead = 0
        while lead < chars.count, EnglishProfile.openers.contains(chars[lead]) { lead += 1 }
        if lead < chars.count {
            startsUppercase = chars[lead].isLetter && chars[lead].isUppercase
        }

        return WordFacts(
            terminal: terminal,
            letterDigitCount: letterDigit,
            digitCount: digits,
            separatorCount: separators,
            hasLetter: hasLetter,
            hasInternalDash: hasInternalDash,
            hasHostileSymbol: hasHostile,
            isInitialism: isInitialism,
            isTitleAbbreviation: EnglishProfile.titleAbbreviations.contains(coreLowered),
            isContextAbbreviation: EnglishProfile.contextAbbreviations.contains(coreLowered),
            isLeader: EnglishProfile.leaders.contains(coreLowered),
            startsUppercaseAfterOpeners: startsUppercase
        )
    }
}
