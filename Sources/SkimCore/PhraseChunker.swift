import Foundation

/// A single display unit built from one or more consecutive word tokens. The
/// phrase holds the screen exactly as long as its members would have in
/// sequence (`delayMultiplier` is their exact sum), and `wordRange` keeps
/// counts, progress, persistence, and exports word-based. See
/// `docs/phrase-chunking-spec.md`.
public struct PhraseToken: Identifiable, Equatable, Sendable {
    public let id: UUID
    /// Member words joined by one space; characters are never altered.
    public let text: String
    /// Exact sum of the member word multipliers, preserving total paced
    /// duration. Routinely exceeds the sentence pause for ordinary prose —
    /// never infer boundary kind from this value; read `boundary`.
    public let delayMultiplier: Double
    public let sentenceIndex: Int
    public let paragraphIndex: Int
    public let phraseIndex: Int
    /// Half-open range of member `tokenIndex` values in the word stream.
    public let wordRange: Range<Int>
    /// The final member's boundary. Non-final members are always `.none`.
    public let boundary: Boundary

    public init(
        id: UUID = UUID(),
        text: String,
        delayMultiplier: Double,
        sentenceIndex: Int,
        paragraphIndex: Int,
        phraseIndex: Int,
        wordRange: Range<Int>,
        boundary: Boundary
    ) {
        self.id = id
        self.text = text
        self.delayMultiplier = delayMultiplier
        self.sentenceIndex = sentenceIndex
        self.paragraphIndex = paragraphIndex
        self.phraseIndex = phraseIndex
        self.wordRange = wordRange
        self.boundary = boundary
    }
}

/// Groups the tokenizer's word tokens into phrase units for the reading
/// surface: a leader (function word) pulls the following word into its
/// phrase, chains cap at three words / sixteen characters, and a boundary or
/// hostile word always ends the group. Deterministic, Foundation-only, and
/// syntax-blind beyond the frozen leader list — a missed merge is word-mode
/// behavior, never an error. See `docs/phrase-chunking-spec.md`.
public enum PhraseChunker {
    public static let maxWordsPerPhrase = 3
    public static let maxPhraseCharacters = 16

    // The frozen leader vocabulary: unstressed closed-class words that lead
    // into the content word they modify. Matched against the token's core
    // (openers/closers stripped, lowercased). Every entry is purely
    // alphabetic, so every leader is also phrase-eligible. Lives in
    // `EnglishProfile` so the tokenizer's annotations and the chunker can
    // never disagree about the vocabulary.
    static let leaders: Set<String> = EnglishProfile.leaders

    // Code/URL symbols that mark a word as hostile to grouping; dense or
    // code-like input degrades locally to word units.
    private static let hostileSymbols: Set<Character> = EnglishProfile.hostileSymbols

    /// Groups `tokens` (as produced by `Tokenizer.tokenize`) into phrases.
    /// The output partitions the input contiguously and in order.
    public static func chunk(_ tokens: [ReadingToken]) -> [PhraseToken] {
        var phrases: [PhraseToken] = []
        var start = 0

        while start < tokens.count {
            var end = start + 1
            var characters = tokens[start].text.count

            // Extend while the last word is a boundary-free leader and the
            // next word joins within the word and character budgets.
            while end < tokens.count,
                  end - start < maxWordsPerPhrase,
                  tokens[end - 1].boundary == .none,
                  isLeader(tokens[end - 1].text),
                  isEligible(tokens[end].text),
                  characters + 1 + tokens[end].text.count <= maxPhraseCharacters {
                characters += 1 + tokens[end].text.count
                end += 1
            }

            let members = tokens[start..<end]
            phrases.append(
                PhraseToken(
                    text: members.map(\.text).joined(separator: " "),
                    delayMultiplier: members.reduce(0) { $0 + $1.delayMultiplier },
                    sentenceIndex: members.first!.sentenceIndex,
                    paragraphIndex: members.first!.paragraphIndex,
                    phraseIndex: phrases.count,
                    wordRange: members.first!.tokenIndex ..< members.first!.tokenIndex + members.count,
                    boundary: members.last!.boundary
                )
            )
            start = end
        }

        return phrases
    }

    /// Inverse of `wordRange` bookkeeping: for each word index, the index of the
    /// phrase that contains it — so word-based seeks (scrub, flick, resume) can
    /// align onto their display unit. Empty for an empty stream.
    public static func wordToPhraseMap(_ phrases: [PhraseToken], wordCount: Int) -> [Int] {
        guard wordCount > 0 else { return [] }
        var map = [Int](repeating: 0, count: wordCount)
        for (p, phrase) in phrases.enumerated() {
            for w in phrase.wordRange where w < wordCount { map[w] = p }
        }
        return map
    }

    /// Whether the word's core — surrounding openers/closers stripped, then
    /// lowercased — is a leader. Any other remaining punctuation (a trailing
    /// comma, an internal apostrophe) defeats the match.
    static func isLeader(_ word: String) -> Bool {
        var chars = Array(word)
        while let first = chars.first, EnglishProfile.openers.contains(first) || EnglishProfile.closers.contains(first) {
            chars.removeFirst()
        }
        while let last = chars.last, EnglishProfile.openers.contains(last) || EnglishProfile.closers.contains(last) {
            chars.removeLast()
        }
        return leaders.contains(String(chars).lowercased())
    }

    /// Whether a word may join a phrase: it has at least one letter and no
    /// digits or code/URL symbols. Ineligible words always stand alone with
    /// their word-mode pacing.
    static func isEligible(_ word: String) -> Bool {
        var hasLetter = false
        for c in word {
            if c.isNumber || hostileSymbols.contains(c) { return false }
            if c.isLetter { hasLetter = true }
        }
        return hasLetter
    }
}
