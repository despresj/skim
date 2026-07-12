import Foundation

/// The frozen English interpretation vocabulary, extracted to one place so the
/// tokenizer's boundary rules and the phrase chunker's grouping rules can never
/// drift apart. This is a declared UAX #29-style *tailoring*: Skim's pipeline is
/// English-only by design, and that scope decision lives here rather than being
/// implied by lists scattered across stages. See docs/tokenizer-v2-proposal.md.
public enum EnglishProfile {
    /// Opening quotes and brackets. A word's leading run of openers/closers is
    /// punctuation, not core content.
    public static let openers: Set<Character> = ["\"", "'", "“", "‘", "«", "(", "[", "{"]

    /// Closing quotes and brackets, skipped when looking for a word's terminal
    /// punctuation (`pipeline.")` → `.`).
    public static let closers: Set<Character> = ["\"", "'", "”", "’", "»", ")", "]", "}"]

    /// Clause-pause punctuation.
    public static let clauseEnders: Set<Character> = [",", ";", ":"]

    /// Em and en dash; internal occurrences read as clause-level breath.
    public static let dashes: Set<Character> = ["—", "–"]

    /// Title abbreviations: their trailing period never ends a sentence, even
    /// before an uppercase word (`Dr. Smith`, `No. 5`). Lowercased, with period.
    public static let titleAbbreviations: Set<String> = [
        "mr.", "mrs.", "ms.", "dr.", "prof.", "st.", "sr.", "jr.", "gen.", "sen.",
        "rep.", "gov.", "capt.", "sgt.", "lt.", "col.", "rev.", "hon.", "mt.", "vs.",
        "fig.", "no.", "vol.", "ch.", "sec.", "pp.", "ed.", "cf.",
    ]

    /// Context abbreviations: a sentence boundary only when the next word starts
    /// with an uppercase letter (`etc. The` breaks; `etc. this` does not).
    public static let contextAbbreviations: Set<String> = [
        "etc.", "e.g.", "i.e.", "approx.", "est.", "incl.", "dept.", "inc.", "ltd.",
        "co.", "corp.", "misc.", "al.", "a.m.", "p.m.", "jan.", "feb.", "mar.",
        "apr.", "jun.", "jul.", "aug.", "sep.", "sept.", "oct.", "nov.", "dec.",
    ]

    /// Unstressed closed-class words that lead into the content word they modify —
    /// the phrase chunker's merge vocabulary.
    public static let leaders: Set<String> = [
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

    /// Code/URL symbols that mark a word as hostile to phrase grouping.
    public static let hostileSymbols: Set<Character> = [
        "/", "\\", "_", "=", "+", "*", "#", "@", "&", "%", "$", "^", "~",
        "|", "<", ">", "`",
    ]
}
