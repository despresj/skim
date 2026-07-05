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
    // alphabetic, so every leader is also phrase-eligible.
    static let leaders: Set<String> = [
        // articles and determiners
        "a", "an", "the", "this", "these", "those", "each", "every", "some",
        "any", "no", "all", "both",
        // conjunctions and subordinators
        "and", "or", "but", "nor", "so", "yet", "if", "as", "than", "that",
        "because", "while", "when", "where", "though", "once", "until", "unless",
        // prepositions
        "of", "in", "on", "at", "to", "by", "for", "with", "from", "into",
        "onto", "over", "under", "about", "above", "below", "across", "after",
        "before", "behind", "between", "beyond", "during", "through", "toward",
        "towards", "upon", "within", "without", "near", "off", "out", "up",
        "down", "per", "via",
        // pronouns and possessives
        "i", "you", "he", "she", "it", "we", "they", "me", "him", "her", "us",
        "them", "my", "your", "his", "its", "our", "their",
        // auxiliaries and negation
        "am", "is", "are", "was", "were", "be", "been", "being", "do", "does",
        "did", "has", "have", "had", "will", "would", "shall", "should", "can",
        "could", "may", "might", "must", "not",
        // interrogatives, locatives, and connectives
        "there", "here", "then", "who", "whom", "whose", "which", "what", "how", "why",
    ]

    // Code/URL symbols that mark a word as hostile to grouping; dense or
    // code-like input degrades locally to word units.
    private static let hostileSymbols: Set<Character> = [
        "/", "\\", "_", "=", "+", "*", "#", "@", "&", "%", "$", "^", "~",
        "|", "<", ">", "`",
    ]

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

    /// Whether the word's core — surrounding openers/closers stripped, then
    /// lowercased — is a leader. Any other remaining punctuation (a trailing
    /// comma, an internal apostrophe) defeats the match.
    static func isLeader(_ word: String) -> Bool {
        var chars = Array(word)
        while let first = chars.first, Tokenizer.openers.contains(first) || Tokenizer.closers.contains(first) {
            chars.removeFirst()
        }
        while let last = chars.last, Tokenizer.openers.contains(last) || Tokenizer.closers.contains(last) {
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
