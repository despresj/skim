import Foundation
import SkimCore

// A tiny dependency-free check harness. Verifies the pure reading core on
// machines that only have the Swift CLT (no XCTest). Run: `swift run CoreChecks`.

var failures: [String] = []

@MainActor
func expect(_ condition: Bool, _ message: String) {
    if condition {
        print("  ✓ \(message)")
    } else {
        print("  ✗ \(message)")
        failures.append(message)
    }
}

@MainActor
func expectEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String) {
    expect(actual == expected, "\(message)  (got \(actual), want \(expected))")
}

/// Float comparison with a small tolerance, for values built by accumulating sums
/// where exact `==` would trip over binary-float rounding.
@MainActor
func expectClose(_ actual: Double, _ expected: Double, _ message: String, tol: Double = 1e-9) {
    expect(abs(actual - expected) < tol, "\(message)  (got \(actual), want ~\(expected))")
}

@MainActor
func expectClose(_ actual: [Double], _ expected: [Double], _ message: String, tol: Double = 1e-9) {
    let ok = actual.count == expected.count && zip(actual, expected).allSatisfy { abs($0 - $1) < tol }
    expect(ok, "\(message)  (got \(actual), want ~\(expected))")
}

/// A deterministic SplitMix64 RNG so shuffle tests are reproducible without
/// touching the system entropy source. Test-only.
struct SeededRNG: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

print("Tokenizer")
do {
    let t = Tokenizer.tokenize("the quick brown fox")
    expectEqual(t.map(\.text), ["the", "quick", "brown", "fox"], "splits words")
    expectEqual(t.map(\.tokenIndex), [0, 1, 2, 3], "token indices run 0..n")
}
do {
    let t = Tokenizer.tokenize("  spaced\t\tout   words  ")
    expectEqual(t.map(\.text), ["spaced", "out", "words"], "collapses whitespace, no empties")
}
do {
    expect(Tokenizer.tokenize("").isEmpty, "empty string -> no tokens")
    expect(Tokenizer.tokenize("   \n  \n").isEmpty, "blank-only -> no tokens")
}
do {
    let t = Tokenizer.tokenize("first, second; third: fourth")
    expectEqual(t[0].delayMultiplier, 1.4, "comma pause")
    expectEqual(t[1].delayMultiplier, 1.4, "semicolon pause")
    expectEqual(t[2].delayMultiplier, 1.4, "colon pause")
}
do {
    // Trailing "now" keeps "go" off the end so it isn't given the paragraph breath.
    let t = Tokenizer.tokenize("Stop. Wait! Why? go now")
    expectEqual(t[0].delayMultiplier, 2.0, "period pause")
    expectEqual(t[1].delayMultiplier, 2.0, "exclamation pause")
    expectEqual(t[2].delayMultiplier, 2.0, "question pause")
    expectEqual(t[3].delayMultiplier, 1.0, "plain word")
}
do {
    let t = Tokenizer.tokenize(#"the pipeline.") next"#)
    expectEqual(t[1].delayMultiplier, 2.0, "punctuation behind closing quote/paren counts")
}
do {
    // Trailing "here" keeps "acquisition" off the end of the paragraph.
    let t = Tokenizer.tokenize("cat acquisition here")
    expectEqual(t[0].delayMultiplier, 1.0, "short word, no slow-down")
    expectEqual(t[1].delayMultiplier, 1.15, "long word slow-down")
}
do {
    let t = Tokenizer.tokenize("acquisition. here")
    expectEqual(t[0].delayMultiplier, 2.0, "sentence pause beats long-word pause")
}
do {
    let t = Tokenizer.tokenize("one two. three four. five")
    expectEqual(t.map(\.sentenceIndex), [0, 0, 1, 1, 2], "sentence index increments after terminal punctuation")
}
do {
    let t = Tokenizer.tokenize("alpha beta\n\ngamma delta")
    expectEqual(t.map(\.paragraphIndex), [0, 0, 1, 1], "blank line separates paragraphs")
    expectEqual(t.map(\.sentenceIndex), [0, 0, 1, 1], "paragraph break starts a new sentence")
}
do {
    let t = Tokenizer.tokenize("alpha beta\n\ngamma")
    expectEqual(t[1].delayMultiplier, 2.8, "last word of paragraph gets a breath")
}

print("Tokenizer (lock-in current behavior)")
do {
    // Whitespace tokenization: tabs/newlines within a paragraph all split words.
    let t = Tokenizer.tokenize("alpha\tbeta gamma here")
    expectEqual(t.map(\.text), ["alpha", "beta", "gamma", "here"], "tab and space both split words")
}
do {
    // Blank-line paragraph split (multiple blank lines collapse to one break).
    let t = Tokenizer.tokenize("a b\n\n\nc d")
    expectEqual(t.map(\.paragraphIndex), [0, 0, 1, 1], "any run of blank lines splits paragraphs")
}
do {
    // Punctuation stays attached to its token; never its own token.
    let t = Tokenizer.tokenize("hello, world. done here")
    expectEqual(t.map(\.text), ["hello,", "world.", "done", "here"], "punctuation stays attached to the word")
}
do {
    // Quotes/brackets wrapping sentence punctuation still count as a sentence end.
    let t = Tokenizer.tokenize(#"the pipeline." next here"#)
    expectEqual(t[1].delayMultiplier, 2.0, #"closing quote around period -> 2.0"#)
    let u = Tokenizer.tokenize(#"the pipeline.) next here"#)
    expectEqual(u[1].delayMultiplier, 2.0, "closing paren around period -> 2.0")
}
do {
    // Paragraph-final token always gets the 2.8 breath, even mid-multiplier.
    let t = Tokenizer.tokenize("short word\n\nnext")
    expectEqual(t[1].delayMultiplier, 2.8, "paragraph-final word gets 2.8 breath")
}
do {
    // Max-multiplier-wins: a long word that also ends a sentence gets 2.0, not 1.15.
    let t = Tokenizer.tokenize("acquisition. here")
    expectEqual(t[0].delayMultiplier, 2.0, "max multiplier wins (sentence 2.0 over long-word 1.15)")
}

print("Tokenizer (abbreviations)")
do {
    // "Mr." should not be a sentence end despite the trailing period.
    let t = Tokenizer.tokenize("Mr. Smith arrived here")
    expect(t[0].delayMultiplier < 2.0, "Mr. does not get the sentence pause")
    expectEqual(t.map(\.sentenceIndex), [0, 0, 0, 0], "Mr. does not bump sentenceIndex")
}
do {
    let t = Tokenizer.tokenize("e.g. this case here")
    expect(t[0].delayMultiplier < 2.0, "e.g. does not get the sentence pause")
    expectEqual(t[0].sentenceIndex, 0, "e.g. does not bump sentenceIndex")
}
do {
    // Four abbreviations in a row should count as one (still-open) sentence.
    let t = Tokenizer.tokenize("U.S.A. e.g. i.e. etc. done here")
    expectEqual(t.map(\.sentenceIndex), [0, 0, 0, 0, 0, 0], "abbreviation run is not four sentences")
}
do {
    // Abbreviation wrapped in quotes/brackets is still recognized.
    let t = Tokenizer.tokenize(#"("e.g." this) case here"#)
    expect(t[0].delayMultiplier < 2.0, "quoted/bracketed e.g. still recognized as abbreviation")
}
do {
    // A genuine sentence-ending word still works normally.
    let t = Tokenizer.tokenize("done. next here")
    expectEqual(t[0].delayMultiplier, 2.0, "normal sentence end still pauses 2.0")
    expectEqual(t[0].sentenceIndex, 0, "normal sentence end token sits in sentence 0")
    expectEqual(t[1].sentenceIndex, 1, "normal sentence end bumps sentenceIndex")
}

print("Tokenizer (em/en dash clause)")
do {
    let t = Tokenizer.tokenize("Wait—really here")
    expectEqual(t.count, 2, "em-dash does not split the token")
    expectEqual(t[0].text, "Wait—really", "em-dash token text preserved")
    expectEqual(t[0].delayMultiplier, 1.4, "internal em-dash -> clause pause")
}
do {
    let t = Tokenizer.tokenize("Wait–really here")  // en-dash
    expectEqual(t[0].delayMultiplier, 1.4, "internal en-dash -> clause pause")
}
do {
    let t = Tokenizer.tokenize("Wait—really?! here")
    expectEqual(t.count, 2, "em-dash + terminal punct stays one token")
    expectEqual(t[0].delayMultiplier, 2.0, "sentence pause beats em-dash clause pause")
}

print("Tokenizer (complex numbers)")
do {
    let t = Tokenizer.tokenize("1,000,000 dollars here")
    expect(t[0].delayMultiplier >= 1.15, "1,000,000 gets at least long-word pacing")
}
do {
    let t = Tokenizer.tokenize("worth $250,000 here")
    expect(t[1].delayMultiplier >= 1.15, "$250,000 gets at least long-word pacing")
}
do {
    let t = Tokenizer.tokenize("about 12.5% here")
    expect(t[1].delayMultiplier >= 1.15, "12.5% gets at least long-word pacing")
}
do {
    let t = Tokenizer.tokenize("100000 plain here")
    expect(t[0].delayMultiplier >= 1.15, "6+ digit number gets at least long-word pacing")
}
do {
    // 3.14 must not be treated as a sentence end (period is internal, not terminal).
    let t = Tokenizer.tokenize("3.14 pi here")
    expect(t[0].delayMultiplier < 2.0, "3.14 does not sentence-pause")
    expectEqual(t[0].sentenceIndex, 0, "3.14 does not bump sentenceIndex")
}
do {
    // 3.14. with an extra terminal period MUST sentence-pause.
    let t = Tokenizer.tokenize("3.14. Next here")
    expectEqual(t[0].delayMultiplier, 2.0, "3.14. with terminal period sentence-pauses (2.0)")
    expectEqual(t[1].sentenceIndex, 1, "3.14. bumps sentenceIndex")
}

print("Tokenizer (explicit boundaries)")
do {
    // Titles never end a sentence; the paragraph-final word gets the breath.
    let t = Tokenizer.tokenize("Mr. Smith arrived.")
    expectEqual(t[0].boundary, .none, "Mr. is a title -> .none")
    expectEqual(t[2].boundary, .paragraph, "paragraph-final arrived. -> .paragraph")
    expectEqual(t[2].delayMultiplier, 2.8, "paragraph-final gets 2.8")
}
do {
    // Context abbreviation before lowercase prose does not break.
    let t = Tokenizer.tokenize("etc. this continues")
    expectEqual(t[0].boundary, .none, "etc. before lowercase -> .none")
    expectEqual(t[1].sentenceIndex, 0, "no sentence advance after etc. this")
}
do {
    // Context abbreviation before uppercase prose does break.
    let t = Tokenizer.tokenize("etc. The next sentence")
    expectEqual(t[0].boundary, .sentence, "etc. before uppercase -> .sentence")
    expectEqual(t[0].delayMultiplier, 2.0, "context-abbrev sentence break pauses 2.0")
    expectEqual(t[1].sentenceIndex, 1, "sentence advances after etc. The")
}
do {
    // Initials/acronyms never split; the ordinary period does.
    let t = Tokenizer.tokenize("J. K. Rowling wrote. Then left.")
    expectEqual(t[0].boundary, .none, "initial J. -> .none")
    expectEqual(t[1].boundary, .none, "initial K. -> .none")
    expectEqual(t[3].boundary, .sentence, "wrote. -> .sentence")
    expectEqual(t[3].sentenceIndex, 0, "wrote. sits in sentence 0")
    expectEqual(t[4].sentenceIndex, 1, "Then starts sentence 1")
    expectEqual(t[5].boundary, .paragraph, "paragraph-final left. -> .paragraph")
}
do {
    let t = Tokenizer.tokenize("No. 5 arrived.")
    expectEqual(t[0].boundary, .none, "No. is a title -> .none")
    expectEqual(t[1].sentenceIndex, 0, "No. does not advance sentence")
}
do {
    let t = Tokenizer.tokenize("Jan. 3 arrived.")
    expectEqual(t[0].boundary, .none, "Jan. before a digit -> .none")
}
do {
    let t = Tokenizer.tokenize("Wait… this continues")
    expectEqual(t[0].boundary, .clause, "ellipsis before lowercase -> .clause")
    expectEqual(t[0].delayMultiplier, 2.0, "ellipsis always rests 2.0")
    expectEqual(t[1].sentenceIndex, 0, "clause ellipsis does not advance sentence")
}
do {
    let t = Tokenizer.tokenize("Wait… This restarts")
    expectEqual(t[0].boundary, .sentence, "ellipsis before uppercase -> .sentence")
    expectEqual(t[0].delayMultiplier, 2.0, "ellipsis sentence still rests 2.0")
    expectEqual(t[1].sentenceIndex, 1, "sentence ellipsis advances")
}
do {
    let t = Tokenizer.tokenize(#"end.") Next"#)
    expectEqual(t[0].boundary, .sentence, "closer-skipped period -> .sentence")
    expectEqual(t[0].delayMultiplier, 2.0, "closer-skipped sentence pauses 2.0")
    expectEqual(t[1].sentenceIndex, 1, "Next starts a new sentence")
}
do {
    // Ordinary period ends a sentence even before a digit.
    let t = Tokenizer.tokenize("He left. 40 remained.")
    expectEqual(t[1].boundary, .sentence, "left. -> .sentence before a digit")
    expectEqual(t[1].delayMultiplier, 2.0, "ordinary period pauses 2.0")
    expectEqual(t[2].sentenceIndex, 1, "40 starts sentence 1")
    expectEqual(t[3].boundary, .paragraph, "paragraph-final remained. -> .paragraph")
}
do {
    // Ordinary period ends a sentence even before lowercase.
    let t = Tokenizer.tokenize("done. next here")
    expectEqual(t[0].boundary, .sentence, "done. -> .sentence before lowercase")
}
do {
    let t = Tokenizer.tokenize("alpha beta\n\ngamma")
    expectEqual(t[1].boundary, .paragraph, "paragraph-final beta -> .paragraph")
    expectEqual(t[1].sentenceIndex, 0, "beta sits in sentence 0")
    expectEqual(t[2].sentenceIndex, 1, "gamma starts sentence 1")
}
do {
    // Closer-stripped title abbreviation.
    let t = Tokenizer.tokenize(#""Dr." Smith arrived."#)
    expectEqual(t[0].boundary, .none, "quoted \"Dr.\" -> .none")
}
do {
    // Closer-stripped context abbreviation before uppercase.
    let t = Tokenizer.tokenize(#""etc." The next sentence"#)
    expectEqual(t[0].boundary, .sentence, "quoted \"etc.\" before uppercase -> .sentence")
    expectEqual(t[1].sentenceIndex, 1, "sentence advances after quoted etc.")
}
do {
    // Ordinary hyphen is not a clause dash.
    let t = Tokenizer.tokenize("state-of-the-art model shipped.")
    expectEqual(t[0].boundary, .none, "hyphenated term -> .none")
}
do {
    // Internal em dash is a clause boundary.
    let t = Tokenizer.tokenize("alpha—beta shipped.")
    expectEqual(t[0].boundary, .clause, "internal em dash -> .clause")
    expectEqual(t[0].delayMultiplier, 1.4, "internal em dash pauses 1.4")
}
do {
    // A terminal decimal ends the sentence; a bare decimal does not.
    let t = Tokenizer.tokenize("The value was 3.14. Then left.")
    expectEqual(t[3].boundary, .sentence, "3.14. -> .sentence")
    expectEqual(t[3].delayMultiplier, 2.0, "3.14. pauses 2.0")
    expectEqual(t[4].sentenceIndex, 1, "Then starts a new sentence")
}
do {
    // A bare decimal carries no boundary.
    let t = Tokenizer.tokenize("3.14 is pi.")
    expectEqual(t[0].boundary, .none, "bare 3.14 -> .none")
}

print("PhraseChunker — leader grouping")
do {
    let p = PhraseChunker.chunk(Tokenizer.tokenize("The quick brown fox jumped over the lazy dog."))
    expectEqual(
        p.map(\.text),
        ["The quick", "brown", "fox", "jumped", "over the lazy", "dog."],
        "leaders pull in the next word; content words stand alone"
    )
    expectClose(p[0].delayMultiplier, 2.0, "phrase multiplier is the sum of its members")
    expectClose(p[4].delayMultiplier, 3.0, "leader chain sums three ordinary words")
    expectEqual(p[5].boundary, .paragraph, "paragraph-final word keeps its boundary")
    expectEqual(p.map(\.phraseIndex), [0, 1, 2, 3, 4, 5], "phrase indices run 0..n")
}
do {
    let p = PhraseChunker.chunk(Tokenizer.tokenize("He said, in time, we adapt."))
    expectEqual(p.map(\.text), ["He said,", "in time,", "we adapt."], "a phrase absorbs its final boundary word")
    expectEqual(p.map(\.boundary), [.clause, .clause, .paragraph], "phrase boundary is the last member's")
    expectClose(p.map(\.delayMultiplier), [2.4, 2.4, 3.8], "boundary pauses ride along in the sum")
}
do {
    // A phrase never crosses a clause, sentence, or paragraph boundary.
    let p = PhraseChunker.chunk(Tokenizer.tokenize("done. and then some"))
    expectEqual(p[0].text, "done.", "a sentence boundary ends the phrase before any leader can extend")
    expectEqual(p[1].text, "and then some", "grouping restarts cleanly after the boundary")
}

print("PhraseChunker — budgets and degradation")
do {
    let p = PhraseChunker.chunk(Tokenizer.tokenize("it to the sea today"))
    expectEqual(p.map(\.text), ["it to the", "sea", "today"], "leader chains cap at three words")
}
do {
    let p = PhraseChunker.chunk(Tokenizer.tokenize("with extraordinary care here"))
    expectEqual(p[0].text, "with", "the 16-character budget refuses an oversized join")
    expectEqual(p[1].text, "extraordinary", "the long word stands alone with word-mode pacing")
    expectClose(p[1].delayMultiplier, 1.15, "long-word pacing survives chunking")
}
do {
    let p = PhraseChunker.chunk(Tokenizer.tokenize("Pi is 3.14159 forever… almost."))
    expectEqual(
        p.map(\.text),
        ["Pi", "is", "3.14159", "forever…", "almost."],
        "digits are hostile: a stranded leader and a solo number, no merge"
    )
    expectClose(p[2].delayMultiplier, 1.15, "complex-number pacing survives chunking")
}
do {
    let p = PhraseChunker.chunk(Tokenizer.tokenize("the foo_bar here"))
    expectEqual(p.map(\.text), ["the", "foo_bar", "here"], "code symbols are hostile to grouping")
}
do {
    let p = PhraseChunker.chunk(Tokenizer.tokenize(#""the end." Next"#))
    expectEqual(p[0].text, #""the end.""#, "leader matching sees through surrounding quotes")
    expectEqual(p[0].boundary, .sentence, "the quoted phrase keeps its sentence boundary")
}
do {
    let p = PhraseChunker.chunk(Tokenizer.tokenize("so it goes\n\nagain"))
    expectEqual(p.map(\.text), ["so it goes", "again"], "a paragraph break is always a phrase break")
    expectEqual(p.map(\.paragraphIndex), [0, 1], "phrases carry their paragraph index")
    expectEqual(p.map(\.sentenceIndex), [0, 1], "phrases carry their sentence index")
}
do {
    expect(PhraseChunker.chunk([]).isEmpty, "no tokens -> no phrases")
    expect(PhraseChunker.chunk(Tokenizer.tokenize("")).isEmpty, "empty text -> no phrases")
}

print("PhraseChunker — invariants over realistic text")
do {
    let corpus = [
        "Dr. Rivera paused… Then left.\n\nNext part begins here, quietly, and ends.",
        #"The API returned {"ok": true} — check v2.1 of the docs at example.com/path now."#,
        #""No," she said. "We can't stop here. This is bat country!""#,
        "In 2024, revenue grew 12.5% to $1,300,000 — approx. the estimate.\n\nWe should have known better than to bet against it.",
    ]
    for (n, text) in corpus.enumerated() {
        let words = Tokenizer.tokenize(text)
        let phrases = PhraseChunker.chunk(words)

        var ok = true
        var cursor = 0
        for p in phrases {
            let members = Array(words[p.wordRange])
            if p.wordRange.lowerBound != cursor { ok = false }
            cursor = p.wordRange.upperBound
            if p.text != members.map(\.text).joined(separator: " ") { ok = false }
            if p.boundary != members.last?.boundary { ok = false }
            if members.dropLast().contains(where: { $0.boundary != .none }) { ok = false }
            if members.contains(where: { $0.sentenceIndex != p.sentenceIndex || $0.paragraphIndex != p.paragraphIndex }) { ok = false }
            if p.wordRange.count > PhraseChunker.maxWordsPerPhrase { ok = false }
            if p.wordRange.count > 1 && p.text.count > PhraseChunker.maxPhraseCharacters { ok = false }
        }
        if cursor != words.count { ok = false }
        expect(ok, "corpus \(n): partition, reconstruction, boundaries, indices, budgets all hold")
        expectClose(
            phrases.reduce(0) { $0 + $1.delayMultiplier },
            words.reduce(0) { $0 + $1.delayMultiplier },
            "corpus \(n): total paced duration identical to the word stream"
        )
    }
}

print("Markdown")
do {
    expectEqual(Markdown.strip("**bold** and *italic*"), "bold and italic", "unwraps bold and italic")
    expectEqual(Markdown.strip("***both***"), "both", "unwraps bold-italic")
    expectEqual(Markdown.strip("a ~~struck~~ word"), "a struck word", "unwraps strikethrough")
    expectEqual(Markdown.strip("call `render()` now"), "call render() now", "unwraps inline code")
    expectEqual(Markdown.strip("# Heading"), "Heading", "strips ATX heading marker")
    expectEqual(Markdown.strip("### Deep"), "Deep", "strips multi-hash heading")
    expectEqual(Markdown.strip("- a\n- b"), "a\nb", "strips unordered list markers")
    expectEqual(Markdown.strip("1. first\n2. second"), "first\nsecond", "strips ordered list markers")
    expectEqual(Markdown.strip("> quoted text"), "quoted text", "strips blockquote marker")
    expectEqual(Markdown.strip("see [the docs](https://x.io)"), "see the docs", "link -> label")
    expectEqual(Markdown.strip("![alt](img.png) caption"), "alt caption", "image -> alt text")
    expectEqual(Markdown.strip("keep snake_case intact"), "keep snake_case intact", "underscores in identifiers survive")
    expectEqual(Markdown.strip("an _emphasized_ word"), "an emphasized word", "underscore emphasis unwrapped")
    expectEqual(Markdown.strip("a\n\n---\n\nb"), "a\n\n\nb", "horizontal rule dropped")
    expectEqual(Markdown.strip(#"literal \*stars\*"#), "literal *stars*", "unescapes backslashed punctuation")
}
do {
    // End to end: markdown text tokenizes to clean words with structure intact.
    let t = Tokenizer.tokenize("# Title\n\nSome **bold** text.")
    expectEqual(t.map(\.text), ["Title", "Some", "bold", "text."], "markdown-aware tokenization")
    expectEqual(t.map(\.paragraphIndex), [0, 1, 1, 1], "heading and body are separate paragraphs")
}

print("ReadingContext")
do {
    let t = Tokenizer.tokenize("one two three four five six seven")
    let w = ReadingContext.window(tokens: t, index: 3, before: 2, after: 2)
    expectEqual(w.before, "two three", "before = up to N words behind")
    expectEqual(w.current, "four", "current = token at index")
    expectEqual(w.after, "five six", "after = up to N words ahead")
}
do {
    let t = Tokenizer.tokenize("alpha beta gamma")
    let w = ReadingContext.window(tokens: t, index: 0, before: 5, after: 5)
    expectEqual(w.before, "", "start of text -> empty before")
    expectEqual(w.current, "alpha", "first word is current")
    expectEqual(w.after, "beta gamma", "after clamps to end")
}
do {
    let t = Tokenizer.tokenize("alpha beta gamma")
    let w = ReadingContext.window(tokens: t, index: 2, before: 5, after: 5)
    expectEqual(w.after, "", "end of text -> empty after")
    expectEqual(w.before, "alpha beta", "before clamps to start")
}
do {
    let w = ReadingContext.window(tokens: [], index: 0, before: 3, after: 3)
    expectEqual(w.current, "", "out-of-range index -> empty window")
}

print("Pacing")
expectEqual(Pacing.secondsPerToken(wpm: 300, multiplier: 1.0), 0.2, "300 WPM -> 0.2s")
expectEqual(Pacing.secondsPerToken(wpm: 600, multiplier: 1.0), 0.1, "600 WPM -> 0.1s")
expectEqual(Pacing.secondsPerToken(wpm: 300, multiplier: 2.0), 0.4, "multiplier scales delay")
expectEqual(Pacing.secondsPerToken(wpm: 0, multiplier: 1.0), 0.0, "zero WPM guarded")
expectEqual(Pacing.secondsPerToken(band: SpeedBand(wpm: 300), multiplier: 1.0), 0.2, "band convenience matches raw WPM")

print("SpeedBand")
expectEqual(SpeedBand.allCases.first?.wpm, 300, "slowest band is 300 wpm")
expectEqual(SpeedBand.allCases.last?.wpm, 1000, "fastest band is 1000 wpm")
expectEqual(SpeedBand.allCases.count, 29, "300→1000 in 25-wpm steps = 29 bands")
expectEqual(SpeedBand.allCases[1].wpm, 325, "bands step by 25 wpm")
expectEqual(SpeedBand(wpm: 300).faster(), SpeedBand(wpm: 325), "faster steps up 25")
expectEqual(SpeedBand(wpm: 1000).faster(), SpeedBand(wpm: 1000), "faster clamps at 1000")
expectEqual(SpeedBand(wpm: 1000).slower(), SpeedBand(wpm: 975), "slower steps down 25")
expectEqual(SpeedBand(wpm: 300).slower(), SpeedBand(wpm: 300), "slower clamps at 300")
expectEqual(SpeedBand(wpm: 300).label, "Calm", "low end reads as Calm")
expectEqual(SpeedBand(wpm: 1000).label, "Blast", "top end reads as Blast")
expectEqual(SpeedBand.cruise.wpm, 400, "default cruise falls back to a calm 400 wpm")
expectEqual(SpeedBand.cruise.label, "Cruise", "default opens in the Cruise band, never Blast")
// `nearest` resolves any stored/computed speed onto a real, in-range detent — the
// clamp every auto-start ramp target flows through.
expectEqual(SpeedBand.nearest(to: 400).wpm, 400, "400 resolves to the 400 detent")
expectEqual(SpeedBand.nearest(to: 500).wpm, 500, "500 resolves to the 500 detent")
expectEqual(SpeedBand.nearest(to: 350).wpm, 350, "350 resolves to the 350 detent")
expectEqual(SpeedBand.nearest(to: 412).wpm, 400, "an off-grid value snaps to the nearest detent")
expectEqual(SpeedBand.nearest(to: 99_999).wpm, SpeedBand.maxWPM, "an absurdly high preference clamps to the max")
expectEqual(SpeedBand.nearest(to: 10).wpm, SpeedBand.minWPM, "a sub-floor preference clamps to the min")
expect(SpeedBand.allCases.contains(SpeedBand.nearest(to: 533)), "nearest always returns a real detent")
expectEqual(SpeedBand(wpm: 300).warmth, 0.0, "slowest band is coolest (warmth 0)")
expectEqual(SpeedBand(wpm: 1000).warmth, 1.0, "fastest band is warmest (warmth 1)")
expectEqual(SpeedBand(wpm: 650).warmth, 0.5, "midpoint band is half-warm")
expectEqual(SpeedBand(wpm: 100).warmth, 0.0, "below range clamps to 0")
expectEqual(SpeedBand(wpm: 2000).warmth, 1.0, "above range clamps to 1")

print("DeepLink")
do {
    let d = DeepLinkParser.parse(URL(string: "skim://read?text=Hello%20world")!)
    expectEqual(d, .text("Hello world"), "text param decodes to readable words")
}
do {
    let d = DeepLinkParser.parse(URL(string: "skim://read?text=a%20%20b")!)
    expectEqual(d, .text("a  b"), "internal spacing preserved")
}
do {
    let d = DeepLinkParser.parse(URL(string: "skim://read?text=")!)
    expectEqual(d, nil, "empty text -> nil")
}
do {
    let d = DeepLinkParser.parse(URL(string: "skim://read?text=%20%20%20")!)
    expectEqual(d, nil, "whitespace-only text -> nil")
}
do {
    let d = DeepLinkParser.parse(URL(string: "skim://read?url=https%3A%2F%2Fexample.com")!)
    expectEqual(d, .url("https://example.com"), "url param decodes")
}
do {
    let d = DeepLinkParser.parse(URL(string: "skim://read?text=hi&url=https%3A%2F%2Fx.com")!)
    expectEqual(d, .text("hi"), "text wins when both params present")
}
do {
    let d = DeepLinkParser.parse(URL(string: "http://read?text=hi")!)
    expectEqual(d, nil, "wrong scheme -> nil")
}
do {
    let d = DeepLinkParser.parse(URL(string: "skim://other?text=hi")!)
    expectEqual(d, nil, "wrong host -> nil")
}
do {
    let d = DeepLinkParser.parse(URL(string: "skim://read")!)
    expectEqual(d, nil, "no query items -> nil")
}
do {
    let big = String(repeating: "a", count: 120_000)
    let d = DeepLinkParser.parse(URL(string: "skim://read?text=" + big)!)
    if case let .text(s)? = d {
        expectEqual(s.count, 100_000, "over-cap text truncated to maxTextLength")
    } else {
        expect(false, "over-cap text should still parse to .text")
    }
}

print("ImportedText")
do {
    expectEqual(ImportedText.sanitize("  hello world  "), "hello world",
                "trims surrounding whitespace")
    expectEqual(ImportedText.sanitize("\n\nLine one.\nLine two.\n"),
                "Line one.\nLine two.",
                "keeps interior newlines/punctuation, trims edges")
    expectEqual(ImportedText.sanitize(""), nil, "empty -> nil")
    expectEqual(ImportedText.sanitize("   \n\t  "), nil, "whitespace-only -> nil")
    // Unlike the deep-link parser, file import is uncapped — long docs stay whole.
    let big = String(repeating: "word ", count: 50_000)
    expectEqual(ImportedText.sanitize(big)?.count,
                big.trimmingCharacters(in: .whitespacesAndNewlines).count,
                "long text is not truncated")
}

print("ORP")
// Pivot index: deterministic, leans left and settles around the first third.
expectEqual(ORP.pivotIndex(for: "a"), 0, "single letter pivots on itself")
expectEqual(ORP.pivotIndex(for: "to"), 1, "2-letter word pivots on the 2nd")
expectEqual(ORP.pivotIndex(for: "cat"), 1, "short word pivots just left of center")
expectEqual(ORP.pivotIndex(for: "reading"), 2, "7-letter word pivots on the 3rd (first third)")
expectEqual(ORP.pivotIndex(for: "wonderful"), 2, "9-letter word still pivots on the 3rd")
expectEqual(ORP.pivotIndex(for: "incredible"), 3, "10-letter word pivots on the 4th")
expectEqual(ORP.pivotIndex(for: "extraordinary"), 3, "13-letter word pivots on the 4th")
expectEqual(ORP.pivotIndex(for: "internationalization"), 4, "very long word caps at the 5th")
// Punctuation must not shove the recognition point around.
expectEqual(ORP.pivotIndex(for: "cat,"), 1, "trailing comma doesn't move the pivot")
expectEqual(ORP.pivotIndex(for: "\"hello"), 2, "leading quote is skipped before counting")
expectEqual(ORP.pivotIndex(for: "12.5%"), 1, "numbers pivot deterministically too")
do {
    let p = ORP.split("reading")
    expectEqual(p.before, "re", "split: lead-in before the pivot")
    expectEqual(p.pivot, "a", "split: the locked pivot letter")
    expectEqual(p.after, "ding", "split: the tail after the pivot")
}
do {
    let p = ORP.split("a")
    expectEqual(p.before, "", "single letter: nothing before")
    expectEqual(p.pivot, "a", "single letter: it is the pivot")
    expectEqual(p.after, "", "single letter: nothing after")
}
do {
    let p = ORP.split("")
    expectEqual(p, ORP.Pivot(before: "", pivot: "", after: ""), "empty word splits to empties")
}

print("ReadingContext.fullText")
do {
    let tokens = Tokenizer.tokenize("Hello world. New sentence.")
    expectEqual(ReadingContext.fullText(tokens), "Hello world. New sentence.",
                "single paragraph joins with spaces")
}
do {
    let tokens = Tokenizer.tokenize("First para here.\n\nSecond para there.")
    expectEqual(ReadingContext.fullText(tokens), "First para here.\n\nSecond para there.",
                "paragraph breaks come back as blank lines")
}
expectEqual(ReadingContext.fullText([]), "", "no tokens -> empty string")

print("ReadingContext.proseMap")
do {
    // Repeated words: each "the" must map to its OWN occurrence, not the first
    // match a string search would find. This is the load-bearing guarantee.
    let tokens = Tokenizer.tokenize("the the the")
    let map = ReadingContext.proseMap(tokens)
    expectEqual(map.text, "the the the", "repeated words join with spaces")
    expectEqual(map.ranges.count, tokens.count, "one range per token")
    expectEqual(map.ranges.map(\.location), [0, 4, 8], "repeated words get distinct offsets")
    let ns = map.text as NSString
    for (i, range) in map.ranges.enumerated() {
        expectEqual(ns.substring(with: range), tokens[i].text, "range \(i) reads back its token")
    }
}
do {
    // A paragraph break is "\n\n" (2 UTF-16 units), so the next token's offset
    // advances by 2, not 1.
    let tokens = Tokenizer.tokenize("alpha beta\n\ngamma delta")
    let map = ReadingContext.proseMap(tokens)
    expectEqual(map.text, "alpha beta\n\ngamma delta", "paragraph break preserved")
    expectEqual(map.ranges[2].location, 12, "\\n\\n advances the offset by 2")
    expectEqual((map.text as NSString).substring(with: map.ranges[2]), "gamma",
                "first word after the break maps correctly")
}
do {
    // Begin/end: first range at 0, last range ends exactly at the string length.
    let tokens = Tokenizer.tokenize("one two three")
    let map = ReadingContext.proseMap(tokens)
    expectEqual(map.ranges.first?.location, 0, "first token starts at 0")
    let last = map.ranges.last!
    expectEqual(last.location + last.length, (map.text as NSString).length,
                "last range ends at the string end")
}
do {
    let map = ReadingContext.proseMap(Tokenizer.tokenize("solo"))
    expectEqual(map.text, "solo", "single token text")
    expectEqual(map.ranges, [NSRange(location: 0, length: 4)], "single token range")
}
do {
    let map = ReadingContext.proseMap([])
    expectEqual(map.text, "", "empty -> empty string")
    expect(map.ranges.isEmpty, "empty -> no ranges")
}
do {
    // fullText is now literally proseMap.text — guard the refactor.
    let tokens = Tokenizer.tokenize("First para here.\n\nSecond para there.")
    expectEqual(ReadingContext.fullText(tokens), ReadingContext.proseMap(tokens).text,
                "fullText and proseMap return the identical string")
}

print("ReadingContext.sentence")
do {
    let t = Tokenizer.tokenize("First one here. Second sentence, with a clause. Third.")
    expectEqual(ReadingContext.sentence(tokens: t, at: 0), "First one here.",
                "start of first sentence")
    expectEqual(ReadingContext.sentence(tokens: t, at: 2), "First one here.",
                "last word of first sentence")
    expectEqual(ReadingContext.sentence(tokens: t, at: 5), "Second sentence, with a clause.",
                "mid-word lands on the whole second sentence")
    expectEqual(ReadingContext.sentence(tokens: t, at: t.count - 1), "Third.",
                "final one-word sentence")
}
do {
    let t = Tokenizer.tokenize("No terminal punctuation at all")
    expectEqual(ReadingContext.sentence(tokens: t, at: 2), "No terminal punctuation at all",
                "unterminated text is one sentence")
}
do {
    let t = Tokenizer.tokenize("Para one ends\n\nPara two starts fresh.")
    expectEqual(ReadingContext.sentence(tokens: t, at: 0), "Para one ends",
                "paragraph break closes a sentence without punctuation")
    expectEqual(ReadingContext.sentence(tokens: t, at: 3), "Para two starts fresh.",
                "sentence after the paragraph break stands alone")
}
expectEqual(ReadingContext.sentence(tokens: [], at: 0), "", "empty tokens -> empty string")
expectEqual(ReadingContext.sentence(tokens: Tokenizer.tokenize("word"), at: 9), "",
            "out-of-range index -> empty string")

print("TextHash")
expectEqual(TextHash.of("hello"), TextHash.of("hello"), "same text -> same hash (stable across calls)")
expect(TextHash.of("hello") != TextHash.of("Hello"), "different text -> different hash")
expectEqual(TextHash.of(""), TextHash.of(""), "empty hashes deterministically")

print("ReadItem.deriveTitle")
expectEqual(ReadItem.deriveTitle(from: "one two three"), "one two three", "short body is its own title")
expectEqual(ReadItem.deriveTitle(from: "  a  b   c  ", maxWords: 2), "a b…", "caps at maxWords with ellipsis, collapses spaces")
expectEqual(ReadItem.deriveTitle(from: "   \n  "), "Untitled", "blank body -> Untitled")

print("SkimStore — ideas")
do {
    let store = try SkimStore(path: ":memory:")
    let t0 = Date(timeIntervalSince1970: 1_000)
    let t1 = Date(timeIntervalSince1970: 2_000)
    try store.insertIdea(ImprovementIdea(id: "i1", text: "Scrubber thumb too small",
                                         createdAt: t0, updatedAt: t0))
    try store.insertIdea(ImprovementIdea(id: "i2", text: "Word jitters on long words",
                                         sourceReadId: "r1", tokenIndex: 42, wpm: 650,
                                         contextSnippet: "…the long word here…",
                                         createdAt: t1, updatedAt: t1))
    let open = try store.ideas(status: .open)
    expectEqual(open.map(\.id), ["i2", "i1"], "open ideas come back newest-first")
    expectEqual(open.first?.tokenIndex, 42, "captured token index round-trips")
    expectEqual(open.first?.wpm, 650, "captured wpm round-trips")
    expectEqual(open.first?.contextSnippet, "…the long word here…", "context snippet round-trips")
    expectEqual(open.last?.sourceReadId, nil, "absent source read id stays nil")

    try store.updateIdeaText(id: "i1", text: "Scrubber thumb is too small", updatedAt: t1)
    expectEqual(try store.ideas(status: .open).first(where: { $0.id == "i1" })?.text,
                "Scrubber thumb is too small", "editing an idea persists the new text")

    try store.updateIdeaStatus(id: "i1", status: .done, updatedAt: t1)
    expectEqual(try store.ideas(status: .open).map(\.id), ["i2"], "marking done removes it from the open list")
    expectEqual(try store.ideas(status: .done).map(\.id), ["i1"], "done idea is findable under done")
    expectEqual(try store.ideas(status: nil).count, 2, "nil status returns every idea")

    try store.deleteIdea(id: "i2")
    expectEqual(try store.ideas(status: .open).count, 0, "delete removes the idea")
} catch {
    expect(false, "ideas store threw: \(error)")
}

print("SkimStore — read items")
do {
    let store = try SkimStore(path: ":memory:")
    let t0 = Date(timeIntervalSince1970: 10_000)
    let t1 = Date(timeIntervalSince1970: 20_000)
    let t2 = Date(timeIntervalSince1970: 30_000)
    try store.upsertReadItem(ReadItem(id: "r1", title: "First read", body: "alpha beta gamma",
                                      source: .manual, wordCount: 3, createdAt: t0, updatedAt: t0))
    try store.upsertReadItem(ReadItem(id: "r2", title: "Second read", body: "delta epsilon",
                                      source: .file, sourcePath: "/tmp/x.txt", wordCount: 2,
                                      createdAt: t1, updatedAt: t1))

    expectEqual(try store.recentReads(limit: 10).map(\.id), ["r2", "r1"], "recents are newest-updated first")
    expectEqual(try store.mostRecentActive()?.id, "r2", "most-recent-active is the latest active read")
    expectEqual(try store.readItem(id: "r1")?.body, "alpha beta gamma", "body round-trips intact")
    expectEqual(try store.readItem(id: "r2")?.source, ReadSource.file, "source enum round-trips")
    expectEqual(try store.pinnedReads().count, 0, "new reads begin unpinned")

    // Advancing r1's position bumps updated_at, so it floats to the top of recents.
    try store.updatePosition(id: "r1", tokenIndex: 2, wpm: 500, readingHand: "left",
                             charOffset: -1, tokenizerVersion: 0, updatedAt: t2)
    let r1 = try store.readItem(id: "r1")
    expectEqual(r1?.lastTokenIndex, 2, "position update persists token index")
    expectEqual(r1?.lastWpm, 500, "position update persists wpm")
    expectEqual(r1?.readingHand, "left", "position update persists reading hand")
    expectEqual(try store.recentReads(limit: 10).map(\.id), ["r1", "r2"], "a position update refloats the read")

    // Pinning is durable shelf organization, not reading activity: it must not
    // rewrite recency, and the dedicated query returns only pinned rows.
    let r1UpdatedAt = r1?.updatedAt
    try store.setReadPinned(id: "r2", isPinned: true)
    try store.setReadPinned(id: "r1", isPinned: true)
    expectEqual(try store.pinnedReads().map(\.id), ["r1", "r2"],
                "pinned reads retain reading-recency order")
    expectEqual(try store.readItem(id: "r1")?.isPinned, true, "pin state round-trips")
    expectEqual(try store.readItem(id: "r1")?.updatedAt, r1UpdatedAt,
                "pinning does not change recent ordering timestamps")
    try store.setReadPinned(id: "r1", isPinned: false)
    expectEqual(try store.pinnedReads().map(\.id), ["r2"], "unpin removes only that read from Pinned")

    try store.updateReadTitle(id: "r1", title: "Renamed read", updatedAt: t2)
    expectEqual(try store.readItem(id: "r1")?.title, "Renamed read", "renaming a read persists the new title")

    try store.markCompleted(id: "r2", tokenIndex: 1, completedAt: t2)
    let r2 = try store.readItem(id: "r2")
    expectEqual(r2?.status, ReadStatus.completed, "finishing sets status completed")
    expect(r2?.completedAt != nil, "finishing stamps completed_at")
    expectEqual(try store.mostRecentActive()?.id, "r1", "a completed read drops out of resume candidates")

    try store.deleteReadItem(id: "r1")
    expectEqual(try store.recentReads(limit: 10).map(\.id), ["r2"], "delete removes the read from recents")
} catch {
    expect(false, "read-items store threw: \(error)")
}

print("SpeedRamp — auto-start acceleration")
do {  // plain scope — these checks don't throw
    expectEqual(SpeedRamp.gentleStartWPM, 300, "gentle start opens at the calm floor")
    expectClose(SpeedRamp.gentleStartDuration, 1.15, "gentle start lasts about one second")

    let ramp = SpeedRamp(fromWPM: 300, toWPM: 400,
                         duration: SpeedRamp.gentleStartDuration)
    expect(ramp.isClimbing, "a 300→400 ramp has speed to climb")
    expectEqual(ramp.easedFraction(at: 0), 0.0, "starts at zero progress")
    expectEqual(ramp.easedFraction(at: 1.15), 1.0, "reaches full progress at duration")
    expectEqual(ramp.easedFraction(at: -1), 0.0, "clamps before the start")
    expectEqual(ramp.easedFraction(at: 99), 1.0, "clamps after the end")
    expectEqual(ramp.easedFraction(at: 0.575), 0.5, "smoothstep midpoint is half progress")

    // Opens at the floor, lands exactly on target.
    expectEqual(ramp.band(at: 0).wpm, 300, "opens at the slow floor")
    expectEqual(ramp.band(at: 1.15).wpm, 400, "lands exactly on the target band")
    expectEqual(ramp.band(at: 0.26).wpm, 325, "default warm-up reaches 325 near 0.25 seconds")
    expectEqual(ramp.band(at: 0.48).wpm, 350, "default warm-up reaches 350 near 0.48 seconds")
    expectEqual(ramp.band(at: 0.68).wpm, 375, "default warm-up reaches 375 near 0.68 seconds")
    expectEqual(ramp.band(at: 0.90).wpm, 400, "default warm-up reaches cruise near 0.90 seconds")
    // Snapped samples never overshoot the target and never dip below the floor.
    let samples = stride(from: 0.0, through: 1.15, by: 0.05).map { ramp.band(at: $0).wpm }
    expect(samples.allSatisfy { $0 >= 300 && $0 <= 400 }, "every ramp band stays within [floor, target]")
    // Monotonic non-decreasing: eased acceleration never steps backward.
    expect(zip(samples, samples.dropFirst()).allSatisfy { $0 <= $1 }, "ramp bands climb monotonically")
    // Every snapped band is a real detent (so the gauge stays valid).
    expect(samples.allSatisfy { wpm in SpeedBand.allCases.contains { $0.wpm == wpm } },
           "every ramp band is a real SpeedBand detent")

    // Degenerate ramps are no-ops that land on target.
    let flat = SpeedRamp(fromWPM: 400, toWPM: 400, duration: 2.0)
    expect(!flat.isClimbing, "a same-speed ramp has nothing to climb")
    let instant = SpeedRamp(fromWPM: 300, toWPM: 400, duration: 0)
    expect(!instant.isClimbing, "a zero-duration ramp has nothing to climb")
    expectEqual(instant.band(at: 0).wpm, 400, "a zero-duration ramp is already at target")
}

print("SpeedRamp — targets the configured cruising speed, not a fixed 400")
do {  // plain scope — these checks don't throw
    // The ramp is not tied to 400: it lands wherever the default cruising speed
    // points. From the floor, every configured target is reached exactly.
    let floor = SpeedBand.minWPM
    for target in [350, 400, 500, 650] {
        let r = SpeedRamp(fromWPM: floor, toWPM: SpeedBand.nearest(to: target).wpm, duration: 2.0)
        expectEqual(r.band(at: 0).wpm, floor, "ramp toward \(target) opens at the floor")
        expectEqual(r.band(at: 2.0).wpm, target, "ramp toward \(target) lands on \(target)")
    }

    // An out-of-range preference resolves (via `nearest`) before the ramp, so the
    // target clamps safely to the speed range.
    let tooHigh = SpeedRamp(fromWPM: floor, toWPM: SpeedBand.nearest(to: 5_000).wpm, duration: 2.0)
    expectEqual(tooHigh.band(at: 2.0).wpm, SpeedBand.maxWPM, "an over-max preference ramps only to the max")
    let tooLow = SpeedRamp(fromWPM: floor, toWPM: SpeedBand.nearest(to: 50).wpm, duration: 2.0)
    expect(!tooLow.isClimbing, "a sub-floor preference resolves to the floor — a no-op ramp")
    expectEqual(tooLow.band(at: 0).wpm, floor, "a floor-level target starts (and stays) at the floor")
}

print("PivotFitSolver — long-word safe-area fit")
do {  // plain scope — these checks don't throw
    // Geometry shared by these cases: a 390pt-wide screen, pivot locked at 110,
    // 16pt margins, font 52 down to a 30pt floor. Glyph ~30pt wide at base.
    let W = 390.0, anchor = 110.0, mL = 16.0, mR = 16.0, base = 52.0, minF = 30.0
    func solve(before: Double, pivot: Double, after: Double) -> PivotFit {
        PivotFitSolver.solve(beforeWidth: before, pivotWidth: pivot, afterWidth: after,
                             anchorX: anchor, totalWidth: W,
                             leftMargin: mL, rightMargin: mR,
                             baseFontSize: base, minFontSize: minF)
    }

    // A short word fits with room to spare: full size, pivot fixed, no shift.
    let short = solve(before: 30, pivot: 30, after: 60)
    expectEqual(short.fontSize, base, "a short word renders at full size")
    expectEqual(short.shift, 0, "a short word never shifts")

    // A long word that overflows at full size shrinks to fit — pivot still fixed.
    let long = solve(before: 96, pivot: 32, after: 320)   // ~"recommendation"
    expect(long.fontSize < base, "a long word reduces font size to avoid clipping")
    expect(long.fontSize >= minF, "the reduction stays at or above the readable floor")
    expectEqual(long.shift, 0, "a long word that fits when shrunk does not shift")
    // Verify it actually fits within the margins at the chosen size.
    let scale = long.fontSize / base
    let leftEdge = anchor - (96 + 16) * scale
    let rightEdge = anchor + (16 + 320) * scale
    expect(leftEdge >= mL - 0.5, "shrunk long word's left edge clears the left margin")
    expect(rightEdge <= W - mR + 0.5, "shrunk long word's right edge clears the right margin")

    // A pathological token that can't fit even at the floor: clamps to the floor and
    // shifts right just enough to reveal its start, never below min size.
    let huge = solve(before: 240, pivot: 32, after: 480)
    expectEqual(huge.fontSize, minF, "an unfittable token clamps to the minimum size, not below")
    expect(huge.shift > 0, "an unfittable token shifts to reveal its start")
    let hugeLeft = anchor - (240 + 16) * (minF / base) + huge.shift
    expect(abs(hugeLeft - mL) < 0.5, "the shift lands the left edge exactly on the margin")
}

print("ExportSpec.formatted — m:ss labels")
expectEqual(ExportSpec.formatted(0), "0:00", "zero -> 0:00")
expectEqual(ExportSpec.formatted(9), "0:09", "single-digit seconds zero-pad")
expectEqual(ExportSpec.formatted(102), "1:42", "102s -> 1:42 (the spec's example)")
expectEqual(ExportSpec.formatted(60), "1:00", "exactly a minute")
expectEqual(ExportSpec.formatted(599.4), "9:59", "rounds to nearest second")
expectEqual(ExportSpec.formatted(-5), "0:00", "negative clamps to 0:00")

print("ExportTimeline — pacing-driven video layout")
do {
    // Four words at 600 wpm = 0.1s each (multiplier 1.0), except the last word,
    // which is the paragraph end: 2.8× would be 0.28s, but at this speed the
    // paragraph pause floor (0.40s) holds — the export breathes exactly like the
    // live reader.
    let tokens = Tokenizer.tokenize("alpha beta gamma delta")
    let tl = ExportTimeline(tokens: tokens, wpm: 600, titleDuration: 0, endDuration: 1.8)
    expectClose(tl.tokenDurations, [0.1, 0.1, 0.1, 0.4], "plain words hold 60/wpm; the paragraph-final word floors at 0.40s")
    expectClose(tl.tokenStarts, [0.0, 0.1, 0.2, 0.3], "token starts are the running sum")
    expectClose(tl.readingDuration, 0.7, "reading length is the sum of token durations")
    expectClose(tl.totalDuration, 0.7 + 1.8, "no title -> reading + end card only")
    // Frame math: 2.5s at 30fps = 75 frames.
    expectEqual(tl.totalFrames, 75, "totalFrames rounds totalDuration * fps")
    expectEqual(tl.visualChangeFrames, [0, 3, 6, 10, 22],
                "MP4 samples only the first frame of each word and the end card")
    expect(tl.visualChangeFrames.count < tl.totalFrames,
           "change-only sampling removes duplicate hold frames")
}
do {
    // Pacing honors the real tokenizer rhythm: a period doubles the breath, and
    // at 600 wpm the sentence floor (0.28s) outbids the raw 2.0× (0.2s).
    let tokens = Tokenizer.tokenize("alpha beta. gamma delta")
    let tl = ExportTimeline(tokens: tokens, wpm: 600, titleDuration: 1.8, endDuration: 1.8)
    expectClose(tl.tokenDurations[1], 0.28, "sentence-ending word floors at 0.28s")
    expectClose(tl.readingStart, 1.8, "reading section starts after the title card")
    // Absolute-time phase lookup across all three sections.
    expectEqual(tl.phase(atTime: 0.5), .title, "early time lands on the title card")
    expectEqual(tl.phase(atTime: 1.8), .reading(tokenIndex: 0), "reading begins exactly at titleDuration")
    // rt = 0.25s into reading: durations 0.1, 0.28, 0.1, 0.4 -> starts 0, 0.1, 0.38, 0.48.
    // 0.25 falls in token 1's window [0.1, 0.38).
    expectEqual(tl.phase(atTime: 1.8 + 0.25), .reading(tokenIndex: 1), "mid-reading resolves the active token")
    expectEqual(tl.phase(atTime: 999), .end, "past the end -> end card")
    expectEqual(tl.phase(atFrame: tl.visualChangeFrames[0]), .title,
                "the first sparse sample preserves the title card")
}
do {
    // No title card means reading starts at t=0 (title phase never returned).
    let tokens = Tokenizer.tokenize("one two three four five")
    let tl = ExportTimeline(tokens: tokens, wpm: 300, titleDuration: 0, endDuration: 1.8)
    expectEqual(tl.phase(atTime: 0), .reading(tokenIndex: 0), "no title -> first word at t=0")
    expectEqual(tl.phase(atTime: -1), .reading(tokenIndex: 0), "negative time clamps to the first word")
    // Last frame of the reading section still resolves to the final token, not end.
    let lastReading = tl.readingDuration - 0.001
    expectEqual(tl.phase(atTime: lastReading), .reading(tokenIndex: tokens.count - 1),
                "just before the reading end is still the last word")
}
do {
    let tokens = Tokenizer.tokenize("one two three four five")
    let tl = ExportTimeline(tokens: tokens, wpm: 300, fps: 30,
                            titleDuration: 0, endDuration: 0)
    expectEqual(tl.visualChangeFrames.first, 0,
                "a card-free sparse timeline starts with the first word")
    expectEqual(tl.visualChangeFrames.count, tokens.count,
                "a card-free export submits exactly one sample per visible word")
    expectEqual(tl.phase(atFrame: tl.visualChangeFrames.last!),
                .reading(tokenIndex: tokens.count - 1),
                "the final sparse sample is the final word when there is no end card")
}

print("ReadingNavigation — rail flick clamping")
do {
    // A normal flick moves the full step in either direction.
    expectEqual(ReadingNavigation.jumpTarget(from: 40, by: 12, count: 100), 52, "forward jump adds the step")
    expectEqual(ReadingNavigation.jumpTarget(from: 40, by: -12, count: 100), 28, "rewind jump subtracts the step")
    // Edges never overshoot: a rewind near the top pins at 0, a forward near the
    // end pins at the last token — the cursor is never negative or past the end.
    expectEqual(ReadingNavigation.jumpTarget(from: 5, by: -12, count: 100), 0, "rewind past the start clamps to 0")
    expectEqual(ReadingNavigation.jumpTarget(from: 95, by: 12, count: 100), 99, "forward past the end clamps to count-1")
    expectEqual(ReadingNavigation.jumpTarget(from: 0, by: -12, count: 100), 0, "rewind at the very start stays at 0")
    expectEqual(ReadingNavigation.jumpTarget(from: 99, by: 12, count: 100), 99, "forward at the very end stays put")
    // A single-token read can't move; an empty read pins at 0 (safe no-op).
    expectEqual(ReadingNavigation.jumpTarget(from: 0, by: 12, count: 1), 0, "single token can't move")
    expectEqual(ReadingNavigation.jumpTarget(from: 0, by: -12, count: 0), 0, "empty read stays at 0")
}

print("SentenceNavigation — semantic flick targets")
do {
    // Three sentences of known shape. Sentence 0 = tokens 0-3, sentence 1 =
    // tokens 4-8, sentence 2 = tokens 9-11.
    let t = Tokenizer.tokenize("Alpha bravo charlie delta. Echo foxtrot golf hotel india. Juliet kilo lima.")
    expectEqual(t.count, 12, "fixture tokenizes to 12 words")
    expectEqual(t[4].sentenceIndex, 1, "fixture sentence boundary where expected")

    // Mid-sentence replay lands on that sentence's first token.
    expectEqual(SentenceNavigation.replayTarget(tokens: t, from: 6), 4, "mid-sentence replay -> sentence start")
    expectEqual(SentenceNavigation.replayTarget(tokens: t, from: 8), 4, "sentence-end replay -> sentence start")
    // Inside the grace window (first 2 tokens of a sentence) replay reaches the
    // PREVIOUS sentence — right after a replay, "what did that say?" means the
    // one before, not the two words just shown.
    expectEqual(SentenceNavigation.replayTarget(tokens: t, from: 4), 0, "grace window at token 0 of a sentence -> previous sentence")
    expectEqual(SentenceNavigation.replayTarget(tokens: t, from: 5), 0, "grace window at token 1 of a sentence -> previous sentence")
    expectEqual(SentenceNavigation.replayTarget(tokens: t, from: 9), 4, "grace window in last sentence -> middle sentence start")
    // The first sentence has nothing before it: the grace window clamps to 0.
    expectEqual(SentenceNavigation.replayTarget(tokens: t, from: 1), 0, "grace window in first sentence clamps to 0")
    expectEqual(SentenceNavigation.replayTarget(tokens: t, from: 3), 0, "mid-first-sentence replay -> 0")

    // Skip lands on the next sentence's first token; in the last sentence it
    // lands on the final token so playback runs out and completes naturally.
    expectEqual(SentenceNavigation.skipTarget(tokens: t, from: 1), 4, "skip from first sentence -> second sentence start")
    expectEqual(SentenceNavigation.skipTarget(tokens: t, from: 6), 9, "skip from middle sentence -> last sentence start")
    expectEqual(SentenceNavigation.skipTarget(tokens: t, from: 10), 11, "skip in last sentence -> final token")
    expectEqual(SentenceNavigation.skipTarget(tokens: t, from: 11), 11, "skip on final token stays put")

    // Out-of-range and empty inputs are safe no-ops, never a crash or a bad index.
    expectEqual(SentenceNavigation.replayTarget(tokens: t, from: 500), 9, "overshot index clamps to last token's sentence")
    expectEqual(SentenceNavigation.replayTarget(tokens: [], from: 3), 0, "empty read replays to 0")
    expectEqual(SentenceNavigation.skipTarget(tokens: [], from: 3), 0, "empty read skips to 0")
}

print("ResumeGlide — re-entry ease")
do {
    // A quick brake resumes instantly; a real pause earns the glide.
    expect(ResumeGlide.plan(pauseDuration: 0.5) == nil, "sub-threshold pause -> no glide")
    expect(ResumeGlide.plan(pauseDuration: 1.99) == nil, "just under threshold -> no glide")
    let glide = ResumeGlide.plan(pauseDuration: 2.0)
    expect(glide != nil, "threshold pause -> glide")
    expectEqual(glide?.backStep, ResumeGlide.backStepWords, "resume glide steps back 3 words")
    expectEqual(glide?.span, ResumeGlide.easeSpan, "resume glide eases over 8 tokens")

    // The curve: peak on the first token, monotonically settling to exactly 1.
    let g = ResumeGlide.landing()
    expectEqual(g.backStep, 0, "landing ease has no back-step — the flick chose the spot")
    expectClose(g.multiplier(atToken: 0), ResumeGlide.peakMultiplier, "token 0 runs at the 1.6x peak")
    for k in 1..<g.span {
        expect(g.multiplier(atToken: k) <= g.multiplier(atToken: k - 1) + 1e-12,
               "glide multiplier never increases (token \(k))")
        expect(g.multiplier(atToken: k) > 1.0, "glide is still easing inside the span (token \(k))")
    }
    expectEqual(g.multiplier(atToken: g.span), 1.0, "at the span boundary pacing is exactly normal")
    expectEqual(g.multiplier(atToken: g.span + 50), 1.0, "well past the span stays exactly normal")
}

print("ReaderGestures — zone resolution (both reading hands)")
do {  // plain scope — these checks don't throw
    // A 390pt screen with the production 0.42 rail fraction: rail spans 163.8pt on
    // the reading-hand edge, the rest is bare canvas. The zones must MIRROR exactly
    // between hands — same widths, opposite edges — and never overlap.
    let W = 390.0, cf = 0.42
    func zone(_ x: Double, left: Bool) -> GestureZone {
        ReaderGestures.zone(touchX: x, width: W, controlFraction: cf, leftHanded: left)
    }
    // Right-handed: rail hugs the trailing (right) edge.
    expectEqual(zone(10, left: false), .canvas, "right-hand: far-left touch is canvas")
    expectEqual(zone(195, left: false), .canvas, "right-hand: center touch is canvas")
    expectEqual(zone(380, left: false), .rail, "right-hand: far-right touch is the rail")
    expectEqual(zone(W * (1 - cf) + 1, left: false), .rail, "right-hand: just inside the right rail edge is rail")
    expectEqual(zone(W * (1 - cf) - 1, left: false), .canvas, "right-hand: just outside the rail is canvas")
    // Left-handed: rail hugs the leading (left) edge — the perfect mirror.
    expectEqual(zone(10, left: true), .rail, "left-hand: far-left touch is the rail")
    expectEqual(zone(195, left: true), .canvas, "left-hand: center touch is canvas")
    expectEqual(zone(380, left: true), .canvas, "left-hand: far-right touch is canvas")
    expectEqual(zone(W * cf - 1, left: true), .rail, "left-hand: just inside the left rail edge is rail")
    expectEqual(zone(W * cf + 1, left: true), .canvas, "left-hand: just outside the rail is canvas")
    // Symmetry: a point and its mirror land in matching zones across the two hands.
    for x in stride(from: 5.0, through: 385.0, by: 10.0) {
        let right = zone(x, left: false)
        let mirrored = zone(W - x, left: true)
        expectEqual(right, mirrored, "zone at x=\(x) mirrors its left-hand counterpart")
    }
    expectEqual(ReaderGestures.zone(touchX: 100, width: 0, controlFraction: cf, leftHanded: false),
                .canvas, "degenerate zero-width surface is all canvas")
}

print("ReaderGestures — global hold-to-read (anywhere on the surface)")
do {  // plain scope — these checks don't throw
    // Press-and-hold starts a precision read from a resting state, no matter where on
    // the surface it began — the model takes no zone, so left/center/right/word/context
    // are all identical. Mid-cruise it's a no-op (words already stream); mid-hold and
    // the idle/completed surfaces are inert.
    expectEqual(ReaderGestures.holdIntent(startState: .ready), .beginPrecisionRead, "hold from ready -> precision read")
    expectEqual(ReaderGestures.holdIntent(startState: .paused), .beginPrecisionRead, "hold from paused -> precision read")
    expectEqual(ReaderGestures.holdIntent(startState: .cruisePlaying), .none, "hold mid-cruise -> no precision read")
    expectEqual(ReaderGestures.holdIntent(startState: .precisionHeld), .none, "hold while already holding -> no-op")
    expectEqual(ReaderGestures.holdIntent(startState: .idle), .none, "hold on the idle surface -> no-op")
    expectEqual(ReaderGestures.holdIntent(startState: .completed), .none, "hold on the review screen -> no-op")
}

print("ReaderGestures — tap/hold boundary")
do {
    // An unhurried tap (~180 ms) must stay a tap; a deliberate short hold must
    // not feel laggy. Both the surface and the Threadline band read this value.
    expect(ReaderGestures.holdToReadDelay > 0.18, "an unhurried 180 ms tap stays below the hold boundary")
    expect(ReaderGestures.holdToReadDelay < 0.3, "a deliberate hold starts reading within 300 ms")
}

print("ReaderGestures — global tap semantics (symmetric, side-independent)")
do {  // plain scope — these checks don't throw
    // Single and double taps both toggle Cruise: at rest a tap starts it, while
    // cruising a tap brakes. These hold for any surface point, either hand — the
    // model takes no side/zone argument, so symmetry is structural.
    expectEqual(ReaderGestures.tapIntent(.double, state: .ready), .toggleCruise, "double tap at ready -> enter cruise")
    expectEqual(ReaderGestures.tapIntent(.double, state: .paused), .toggleCruise, "double tap at paused -> resume cruise")
    expectEqual(ReaderGestures.tapIntent(.double, state: .cruisePlaying), .toggleCruise, "double tap while cruising -> exit cruise")
    expectEqual(ReaderGestures.tapIntent(.single, state: .cruisePlaying), .pauseCruise, "single tap while cruising -> brake")
    expectEqual(ReaderGestures.tapIntent(.single, state: .ready), .toggleCruise, "single tap at rest -> start cruise")
    expectEqual(ReaderGestures.tapIntent(.single, state: .paused), .toggleCruise, "single tap while paused -> resume cruise")
    expectEqual(ReaderGestures.tapIntent(.single, state: .precisionHeld), .none, "single tap mid-hold -> no-op")
    expectEqual(ReaderGestures.tapIntent(.single, state: .completed), .none, "single tap on the review screen -> no-op")
    expectEqual(ReaderGestures.tapIntent(.double, state: .precisionHeld), .none, "double tap mid-hold -> no-op")
    expectEqual(ReaderGestures.tapIntent(.double, state: .completed), .none, "double tap on the review screen -> no-op")
    expectEqual(ReaderGestures.tapIntent(.single, state: .idle), .none, "single tap on the idle screen -> no-op")
}

print("ReaderGestures — global steering (slide/scrub anywhere in a live session)")
do {  // plain scope — these checks don't throw
    // Steering is as global as hold/tap: a slide/scrub fires from a press that began
    // anywhere on the open surface, in any live session. The model takes no zone, so
    // left/center/right/edge are structurally identical — the whole screen is the
    // joystick.
    expectEqual(ReaderGestures.steerIntent(.slide, startState: .cruisePlaying), .changeSpeed, "slide mid-cruise -> speed change")
    expectEqual(ReaderGestures.steerIntent(.slide, startState: .ready), .changeSpeed, "slide at rest -> speed change")
    expectEqual(ReaderGestures.steerIntent(.slide, startState: .paused), .changeSpeed, "slide while paused -> speed change")
    expectEqual(ReaderGestures.steerIntent(.slide, startState: .precisionHeld), .changeSpeed, "slide mid-hold -> speed change")
    expectEqual(ReaderGestures.steerIntent(.scrub, startState: .cruisePlaying), .scrubPosition, "horizontal slide mid-cruise -> scrub")
    expectEqual(ReaderGestures.steerIntent(.scrub, startState: .paused), .scrubPosition, "horizontal slide while paused -> scrub")
    expectEqual(ReaderGestures.steerIntent(.scrub, startState: .precisionHeld), .scrubPosition, "horizontal slide while held -> scrub")
    expectEqual(ReaderGestures.steerIntent(.scrub, startState: .ready), .scrubPosition, "horizontal slide at rest -> scrub")
    // No steer ever brakes or toggles cruise — taps own those alone.
    for steer in [RailSteer.slide, .scrub] {
        for state in [ReaderState.ready, .paused, .cruisePlaying, .precisionHeld] {
            let intent = ReaderGestures.steerIntent(steer, startState: state)
            expect(intent != .toggleCruise && intent != .pauseCruise && intent != .beginPrecisionRead,
                   "steer \(steer) in \(state) never leaks a tap/hold action")
        }
    }
    // No steering on the idle/completed surfaces.
    expectEqual(ReaderGestures.steerIntent(.slide, startState: .idle), .none, "no steering on the idle surface")
    expectEqual(ReaderGestures.steerIntent(.scrub, startState: .completed), .none, "no steering on the review screen")
}

print("ReadTimeEstimate")
do {
    // Compact formatting bands.
    expectEqual(ReadTimeEstimate.compact(42), "0:42", "under a minute → 0:SS")
    expectEqual(ReadTimeEstimate.compact(5), "0:05", "pads single-digit seconds")
    expectEqual(ReadTimeEstimate.compact(102), "1:42", "single minutes → m:ss")
    expectEqual(ReadTimeEstimate.compact(599), "9:59", "just under ten minutes stays m:ss")
    expectEqual(ReadTimeEstimate.compact(600), "10 min", "ten minutes → whole minutes")
    expectEqual(ReadTimeEstimate.compact(1440), "24 min", "long reads → whole minutes")
    expectEqual(ReadTimeEstimate.compact(0), "0:00", "empty read → 0:00")

    // Seconds sum uses the real per-token multipliers, so it exceeds the flat
    // word-count estimate for punctuated, multi-paragraph prose.
    let tokens = Tokenizer.tokenize("the quick brown fox")
    let paced = ReadTimeEstimate.seconds(tokens: tokens, wpm: 400)
    let expectedPaced = tokens.reduce(0.0) { $0 + (60.0 / 400.0) * $1.delayMultiplier }
    expectClose(paced, expectedPaced, "sums real paced durations")
    expect(paced > 4.0 * (60.0 / 400.0),
           "paced estimate exceeds the flat word-count estimate (trailing paragraph pause)")
    expectEqual(ReadTimeEstimate.seconds(tokens: [], wpm: 400), 0, "empty stream → 0s")

    // Speed scales the estimate inversely — a faster cruising speed ⇒ shorter
    // time. At ≤400 WPM the boundary floors are inert, so halving is exact.
    let slow = ReadTimeEstimate.seconds(tokens: tokens, wpm: 200)
    let fast = ReadTimeEstimate.seconds(tokens: tokens, wpm: 400)
    expect(slow > fast, "lower WPM yields a longer estimate")
    expectClose(slow, fast * 2, "halving WPM doubles the estimate (floors inert ≤400)")

    // Above 400 WPM the boundary floors hold pauses open, so the estimate stays
    // honest about playback: doubling 300 → 600 saves less than half, because
    // the paragraph-final pause floors at 0.40s instead of shrinking.
    let s300 = ReadTimeEstimate.seconds(tokens: tokens, wpm: 300)
    let s600 = ReadTimeEstimate.seconds(tokens: tokens, wpm: 600)
    expect(s300 < s600 * 2, "floors make the fast estimate longer than pure halving")
    expectClose(s600, 3 * 0.1 + 0.4, "600 WPM estimate includes the floored paragraph pause")

    // End-to-end convenience path tokenizes then estimates.
    expectClose(ReadTimeEstimate.seconds(text: "the quick brown fox", wpm: 400), paced,
                "text convenience matches token-stream estimate")
}

print("Comprehension Models")
do {
    expectEqual(ChoiceKey.allCases.count, 4, "four choice keys")
    expectEqual(QuestionType.mainPoint.rawValue, "main_point", "main_point raw value")
    expectEqual(QuestionType.supportingDetail.rawValue, "supporting_detail", "supporting_detail raw value")
    expectEqual(QuestionType.pressureTest.rawValue, "pressure_test", "pressure_test raw value")
    expectEqual(ComprehensionGenerationKind.generateMore.rawValue, "generate_more", "generate_more raw value")
    expectEqual(ComprehensionStatus.notStarted.rawValue, "not_started", "not_started raw value")

    let choices = ComprehensionChoices(a: "alpha", b: "bravo", c: "charlie", d: "delta")
    expectEqual(choices.text(for: .c), "charlie", "choices.text(for:) reads the right slot")
    expectEqual(choices.all, ["alpha", "bravo", "charlie", "delta"], "choices.all is a..d in order")

    // A draft decoded from the exact JSON shape the model returns.
    let json = """
    {"questions":[{"question":"Q?","choices":{"a":"A","b":"B","c":"C","d":"D"},
      "correctChoice":"b","explanation":"because B.","supportingQuote":"the supporting words here",
      "type":"main_point"}]}
    """.data(using: .utf8)!
    let draft = try! JSONDecoder().decode(ComprehensionCheckDraft.self, from: json)
    expectEqual(draft.questions.count, 1, "draft decodes one question")
    expectEqual(draft.questions[0].correctChoice, .b, "draft decodes correctChoice")
    expectEqual(draft.questions[0].type, .mainPoint, "draft decodes type from snake_case")
}

print("QuestionPlan")
do {
    expectEqual(QuestionPlan.initialQuestionCount(wordCount: 149), 0, "<150 → no check")
    expectEqual(QuestionPlan.initialQuestionCount(wordCount: 150), 1, "150 → 1 (manual)")
    expectEqual(QuestionPlan.initialQuestionCount(wordCount: 349), 1, "349 → 1")
    expectEqual(QuestionPlan.initialQuestionCount(wordCount: 350), 2, "350 → 2")
    expectEqual(QuestionPlan.initialQuestionCount(wordCount: 900), 3, "900 → 3")
    expectEqual(QuestionPlan.initialQuestionCount(wordCount: 1999), 3, "1999 → 3")
    expectEqual(QuestionPlan.initialQuestionCount(wordCount: 2000), 5, "2000 → 5")
    expectEqual(QuestionPlan.initialQuestionCount(wordCount: 50000), 5, "huge → 5")

    expectEqual(QuestionPlan.types(forCount: 1), [.mainPoint], "1 → main point")
    expectEqual(QuestionPlan.types(forCount: 2), [.mainPoint, .supportingDetail], "2 → main+support")
    expectEqual(QuestionPlan.types(forCount: 3), [.mainPoint, .supportingDetail, .implication], "3 → +implication")
    expectEqual(QuestionPlan.types(forCount: 5),
                [.mainPoint, .supportingDetail, .supportingDetail, .implication, .implication],
                "5 → main, 2x support, 2x implication")
    expectEqual(QuestionPlan.generateMoreTypes(),
                [.supportingDetail, .implication, .pressureTest], "generate-more mix")

    // Eligibility: all four flags AND ≥150 words (the check floor) AND no existing check.
    expect(QuestionPlan.shouldPreGenerate(wordCount: 350, aiEnabled: true, consentAccepted: true,
            hasKey: true, hasInitialCheck: false), "eligible when all conditions hold")
    expect(QuestionPlan.shouldPreGenerate(wordCount: 150, aiEnabled: true, consentAccepted: true,
            hasKey: true, hasInitialCheck: false), "eligible at the 150-word check floor")
    expect(!QuestionPlan.shouldPreGenerate(wordCount: 149, aiEnabled: true, consentAccepted: true,
            hasKey: true, hasInitialCheck: false), "below 150 words → no check, no pre-gen")
    expect(!QuestionPlan.shouldPreGenerate(wordCount: 350, aiEnabled: false, consentAccepted: true,
            hasKey: true, hasInitialCheck: false), "AI disabled blocks pre-gen")
    expect(!QuestionPlan.shouldPreGenerate(wordCount: 350, aiEnabled: true, consentAccepted: false,
            hasKey: true, hasInitialCheck: false), "missing consent blocks pre-gen (no modal on paste)")
    expect(!QuestionPlan.shouldPreGenerate(wordCount: 350, aiEnabled: true, consentAccepted: true,
            hasKey: false, hasInitialCheck: false), "missing key blocks pre-gen")
    expect(!QuestionPlan.shouldPreGenerate(wordCount: 350, aiEnabled: true, consentAccepted: true,
            hasKey: true, hasInitialCheck: true), "existing check blocks duplicate pre-gen")

    expectEqual(QuestionPlan.initialCacheKey(textHash: "abc", model: "m1", promptVersion: 1),
                "abc|m1|1", "initial cache key includes promptVersion")
    let pid = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    expectEqual(QuestionPlan.generateMoreCacheKey(parentCheckId: pid, model: "m1", promptVersion: 1, batchIndex: 2),
                "00000000-0000-0000-0000-000000000001|m1|1|2", "generate-more key shape")
}

print("QuoteNormalize")
do {
    // Curly quotes and apostrophes → straight.
    expectEqual(QuoteNormalize.normalize("the \u{201C}data\u{201D} pipeline\u{2019}s edge"),
                "the \"data\" pipeline's edge", "curly quotes/apostrophes normalized")
    // En/em dash and minus → hyphen.
    expectEqual(QuoteNormalize.normalize("a\u{2014}b \u{2013} c \u{2212}d"), "a-b - c -d", "dash variants → hyphen")
    // NBSP and newlines and tabs collapse to single spaces.
    expectEqual(QuoteNormalize.normalize("the\u{00A0}data\tpipeline\n\nchanged"),
                "the data pipeline changed", "nbsp/tab/newline collapse")
    // Leading/trailing whitespace and punctuation trimmed.
    expectEqual(QuoteNormalize.normalize("  ...the pipeline changed.  "),
                "the pipeline changed", "edge punctuation/space trimmed")
    // Idempotence: normalizing twice equals normalizing once.
    let once = QuoteNormalize.normalize("  \u{201C}A\u{2014}B\u{201D}  pipeline\u{00A0}edge. ")
    expectEqual(QuoteNormalize.normalize(once), once, "normalize is idempotent")
}

print("ComprehensionValidation")
do {
    let source = """
    Skim helps users finish long text faster without feeling lost. If getting text into the
    app is not instant, it becomes a cool demo instead of a daily reflex that people reach for.
    """
    func q(_ quote: String,
           choices: ComprehensionChoices = .init(
                a: "It helps people finish long text without feeling lost",
                b: "It grades readers the way a school exam would",
                c: "It treats fast scrolling as proof of understanding",
                d: "It saves every passage to a shared public timeline"),
           question: String = "What is the main point?",
           explanation: String = "Because the passage says so.") -> ComprehensionQuestionDraft {
        .init(question: question, choices: choices, correctChoice: .a,
              explanation: explanation, supportingQuote: quote, type: .mainPoint)
    }

    // A clean, grounded, right-length quote (10 words) passes. It's a contiguous
    // prefix of the source, ending just before the first period.
    let good = ComprehensionCheckDraft(questions: [q("Skim helps users finish long text faster without feeling lost")])
    expect(ComprehensionValidation.validate(good, requestedCount: 1, sourceText: source).isEmpty,
           "valid grounded draft passes")

    // A real excerpt with a non-breaking space spliced in still grounds — the NBSP
    // normalizes to a regular space before the substring check.
    let typo = ComprehensionCheckDraft(questions: [q("becomes a cool demo instead of a daily\u{00A0}reflex that people reach for")])
    expect(ComprehensionValidation.validate(typo, requestedCount: 1, sourceText: source).isEmpty,
           "typography-tolerant grounding accepts a real excerpt")

    // Wrong count.
    expectEqual(ComprehensionValidation.validate(good, requestedCount: 2, sourceText: source).first,
                .wrongCount(got: 1, want: 2), "rejects wrong count")

    // Fabricated quote (not in source).
    let fake = ComprehensionCheckDraft(questions: [q("the quick brown fox jumped over the lazy sleeping dog twice")])
    expectEqual(ComprehensionValidation.validate(fake, requestedCount: 1, sourceText: source).first,
                .quoteNotGrounded(index: 0), "rejects ungrounded quote")

    // Too-short quote (3 words).
    let short = ComprehensionCheckDraft(questions: [q("Skim helps users")])
    expectEqual(ComprehensionValidation.validate(short, requestedCount: 1, sourceText: source).first,
                .quoteWrongLength(index: 0, words: 3), "rejects sub-8-word quote")

    // Duplicate answer choices within a question (a == b), other choices clean.
    let dupChoice = ComprehensionCheckDraft(questions: [q(
        "Skim helps users finish long text faster without feeling lost",
        choices: .init(a: "It helps people finish long text without feeling lost",
                       b: "It helps people finish long text without feeling lost",
                       c: "It treats fast scrolling as proof of understanding",
                       d: "It saves every passage to a shared public timeline"))])
    expect(ComprehensionValidation.validate(dupChoice, requestedCount: 1, sourceText: source)
            .contains(.duplicateChoices(index: 0)), "rejects duplicate choices")

    // Duplicate questions across the set.
    let g = q("Skim helps users finish long text faster without feeling lost")
    let dupQ = ComprehensionCheckDraft(questions: [g, g])
    expectEqual(ComprehensionValidation.validate(dupQ, requestedCount: 2, sourceText: source).first,
                .duplicateQuestion(first: 0, second: 1), "rejects duplicate questions")
}

print("ComprehensionValidation item-quality")
do {
    let source = """
    Skim is a calm casual flow-reading instrument, not a speed-reading app. The comprehension
    check is a trust layer, not school. You bring your own key, and pre-generation only happens
    after consent so nothing leaves the device by surprise.
    """
    func item(_ choices: ComprehensionChoices) -> ComprehensionCheckDraft {
        ComprehensionCheckDraft(questions: [.init(
            question: "What is Skim's stance?", choices: choices, correctChoice: .a,
            explanation: "Because the passage frames it that way.",
            supportingQuote: "Skim is a calm casual flow-reading instrument, not a speed-reading app",
            type: .mainPoint)])
    }

    // Balanced, plausible distractors → clean.
    let balanced = item(.init(
        a: "A calm flow-reading instrument for casual reading",
        b: "A speed-reading drill that pushes maximum word rate",
        c: "A graded school quiz that scores your recall",
        d: "A cloud service that syncs your reading history"))
    expect(ComprehensionValidation.validate(balanced, requestedCount: 1, sourceText: source).isEmpty,
           "balanced plausible distractors pass")

    // Correct answer far longer than the distractors → answer-shape giveaway.
    let lopsided = item(.init(
        a: "A calm casual flow-reading instrument designed to keep low-friction reading effortless for daily readers",
        b: "A speed app", c: "A school quiz", d: "A cloud sync"))
    expect(ComprehensionValidation.validate(lopsided, requestedCount: 1, sourceText: source)
            .contains(.choicesImbalanced(index: 0)), "rejects answer-length giveaway")

    // 'All of the above' style choice.
    let allAbove = item(.init(
        a: "A calm flow-reading instrument for casual reading",
        b: "A speed-reading drill that pushes maximum word rate",
        c: "A graded school quiz that scores your recall",
        d: "All of the above"))
    expect(ComprehensionValidation.validate(allAbove, requestedCount: 1, sourceText: source)
            .contains(.bannedChoicePhrase(index: 0, key: .d)), "rejects 'all of the above'")

    // An absolute the source does NOT support.
    let absolute = item(.init(
        a: "A calm flow-reading instrument for casual reading",
        b: "A tool that never lets a reader lose the thread",
        c: "A graded school quiz that scores your recall",
        d: "A cloud service that syncs your reading history"))
    expect(ComprehensionValidation.validate(absolute, requestedCount: 1, sourceText: source)
            .contains(.unsupportedAbsolute(index: 0, key: .b, word: "never")),
           "rejects an unsupported absolute")

    // The same absolute IS allowed once the source uses it.
    let supportedSource = source + " A good check never fabricates a quote."
    expect(!ComprehensionValidation.validate(absolute, requestedCount: 1, sourceText: supportedSource)
            .contains(.unsupportedAbsolute(index: 0, key: .b, word: "never")),
           "source-supported absolute is allowed")

    // A junk one-character choice.
    let tiny = item(.init(
        a: "A calm flow-reading instrument for casual reading",
        b: "A speed-reading drill that pushes maximum word rate",
        c: "A graded school quiz that scores your recall",
        d: "x"))
    expect(ComprehensionValidation.validate(tiny, requestedCount: 1, sourceText: source)
            .contains(.choiceTooShort(index: 0, key: .d)), "rejects junk too-short choice")
}

print("ComprehensionShuffle")
do {
    let base = ComprehensionQuestionDraft(
        question: "Q?", choices: .init(a: "Alpha", b: "Bravo", c: "Charlie", d: "Delta"),
        correctChoice: .b, explanation: "e", supportingQuote: "the supporting words here",
        type: .mainPoint)

    var rng = SeededRNG(seed: 42)
    let s = ComprehensionShuffle.shuffled(base, using: &rng)
    expectEqual(s.choices.text(for: s.correctChoice), "Bravo", "correct answer text survives the shuffle")
    expectEqual(Set(s.choices.all), Set(["Alpha", "Bravo", "Charlie", "Delta"]), "all four texts preserved")
    expectEqual(s.question, "Q?", "non-choice fields untouched")

    // Deterministic: same seed → identical order.
    var rngA = SeededRNG(seed: 7)
    var rngB = SeededRNG(seed: 7)
    expectEqual(ComprehensionShuffle.shuffled(base, using: &rngA).choices.all,
                ComprehensionShuffle.shuffled(base, using: &rngB).choices.all,
                "same seed → identical order")

    // It actually permutes for at least one seed in a small range.
    var permuted = false
    for seed in UInt64(0)..<64 {
        var r = SeededRNG(seed: seed)
        if ComprehensionShuffle.shuffled(base, using: &r).choices.all != ["Alpha", "Bravo", "Charlie", "Delta"] {
            permuted = true; break
        }
    }
    expect(permuted, "shuffle changes order for some seed")

    // Check-level shuffle maps over every question and tracks each correct answer.
    let check = ComprehensionCheckDraft(questions: [base, base])
    var rc = SeededRNG(seed: 99)
    let sc = ComprehensionShuffle.shuffled(check, using: &rc)
    expectEqual(sc.questions.count, 2, "check shuffle preserves question count")
    expect(sc.questions.allSatisfy { $0.choices.text(for: $0.correctChoice) == "Bravo" },
           "every question keeps its correct answer after shuffle")
}

print("ComprehensionChunking")
do {
    let short = "word " + String(repeating: "lorem ", count: 100)   // ~101 words
    expectEqual(ComprehensionChunking.sampleForGeneration(short), short, "short text passes through unchanged")

    // Build a long doc: 200 short paragraphs, ~30 words each ≈ 6000 words.
    let paras = (0..<200).map { p in "Paragraph \(p) " + String(repeating: "alpha beta gamma. ", count: 8) }
    let long = paras.joined(separator: "\n\n")
    expect(ComprehensionChunking.wordCount(long) > ComprehensionChunking.fullTextWordLimit, "long doc exceeds limit")

    let sample = ComprehensionChunking.sampleForGeneration(long)
    expect(sample != long, "long text is sampled, not sent whole")
    expect(ComprehensionChunking.wordCount(sample) < ComprehensionChunking.wordCount(long),
           "sample is smaller than the source")
    expect(sample.contains("Paragraph 0"), "sample includes the beginning")
    expect(sample.contains("Paragraph 199") || sample.contains("Paragraph 198"),
           "sample includes the ending")
    // Whole paragraphs only → it never ends a chunk on a bare 'alpha beta' mid-sentence
    // fragment; every excerpt boundary falls on a paragraph we pulled whole.
    expect(sample.contains("[…]"), "excerpts are joined with an elision marker")
}

print("ComprehensionScoring")
do {
    let choices = ComprehensionChoices(a: "a", b: "b", c: "c", d: "d")
    func mk(_ correct: ChoiceKey, disputed: Bool = false) -> ComprehensionQuestion {
        ComprehensionQuestion(question: "Q", choices: choices, correctChoice: correct,
                              explanation: "e", supportingQuote: "q", type: .mainPoint, disputed: disputed)
    }
    let q1 = mk(.a), q2 = mk(.b), q3 = mk(.c)

    // 3/3 → top band.
    let all = ComprehensionScoring.result(questions: [q1, q2, q3],
                answers: [q1.id: .a, q2.id: .b, q3.id: .c])
    expectEqual(all.correct, 3, "all correct counted")
    expectEqual(all.scored, 3, "all scored")
    expectEqual(all.headline, "Clean comprehension.", "100% headline")
    expectEqual(all.guidance, "Your current speed looks good for this kind of text.", "100% guidance verbatim")

    // 2/3 → middle band.
    let two = ComprehensionScoring.result(questions: [q1, q2, q3],
                answers: [q1.id: .a, q2.id: .b, q3.id: .a])
    expectEqual(two.correct, 2, "two correct")
    expectEqual(two.headline, "Mostly kept the thread.", "~67% headline")
    expectEqual(two.guidance, "Consider slowing slightly for dense reads.", "~67% guidance verbatim")

    // 1/3 → bottom band, softened copy (not "Too fast").
    let one = ComprehensionScoring.result(questions: [q1, q2, q3],
                answers: [q1.id: .a, q2.id: .a, q3.id: .a])
    expectEqual(one.headline, "Thread got shaky.", "≤33% headline is softened")
    expect(one.guidance.contains("50–100 WPM"), "≤33% guidance suggests dropping WPM")

    // A disputed wrong answer is excluded from the denominator: 2 correct of 2 scored → top.
    let disputed = mk(.d, disputed: true)
    let withDispute = ComprehensionScoring.result(questions: [q1, q2, disputed],
                answers: [q1.id: .a, q2.id: .b, disputed.id: .a])   // disputed answered wrong
    expectEqual(withDispute.scored, 2, "disputed question excluded from denominator")
    expectEqual(withDispute.headline, "Clean comprehension.", "disputed wrong answer can't force a low score")

    // Nothing answered yet.
    let none = ComprehensionScoring.result(questions: [q1, q2], answers: [:])
    expectEqual(none.scored, 0, "no answers → nothing scored")
    expectEqual(none.headline, "Nothing scored yet.", "neutral headline when unscored")
    expectEqual(none.guidance, "", "unscored guidance is empty")
}

print("APIKeyStore")
do {
    let store = InMemoryAPIKeyStore()
    expect(!store.hasOpenAIKey(), "starts empty")
    expectEqual(try! store.loadOpenAIKey(), nil, "no key to load")
    expectEqual(store.maskedKey(), nil, "no mask when empty")

    try! store.saveOpenAIKey("sk-test-1234567890abcd")
    expect(store.hasOpenAIKey(), "has key after save")
    expectEqual(try! store.loadOpenAIKey(), "sk-test-1234567890abcd", "loads saved key verbatim")
    expectEqual(store.maskedKey(), "sk-••••••abcd", "masks all but last 4")

    try! store.deleteOpenAIKey()
    expect(!store.hasOpenAIKey(), "key gone after delete")
}

print("SkimStore comprehension")
do {
    let store = try! SkimStore(path: ":memory:")
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let choices = ComprehensionChoices(a: "a", b: "b", c: "c", d: "d")
    let q = ComprehensionQuestion(question: "Main point?", choices: choices, correctChoice: .b,
                explanation: "because", supportingQuote: "a grounded excerpt of eight words here now",
                type: .mainPoint)
    let check = ComprehensionCheck(readId: "read-1", textHash: "hash-1", model: "m1",
                promptVersion: 1, generatedAt: now, kind: .initial, batchIndex: 0, questions: [q])

    expect(!(try! store.hasInitialCheck(textHash: "hash-1", model: "m1", promptVersion: 1)),
           "no check before insert")
    try! store.insertCheck(check)
    expect(try! store.hasInitialCheck(textHash: "hash-1", model: "m1", promptVersion: 1),
           "check present after insert")
    // promptVersion is part of the key: a bump misses the cache.
    expect(!(try! store.hasInitialCheck(textHash: "hash-1", model: "m1", promptVersion: 2)),
           "promptVersion bump invalidates the cached check")

    let loaded = try! store.initialCheck(textHash: "hash-1", model: "m1", promptVersion: 1)
    expectEqual(loaded?.questions.count, 1, "round-trips its question")
    expectEqual(loaded?.questions.first?.correctChoice, .b, "round-trips correctChoice")
    expectEqual(loaded?.questions.first?.type, .mainPoint, "round-trips type")
    expectEqual(loaded?.questions.first?.id, q.id, "preserves question id")

    // Dispute flag persists.
    try! store.setQuestionDisputed(questionId: q.id, disputed: true)
    let disputed = try! store.checks(forReadId: "read-1").first?.questions.first?.disputed
    expectEqual(disputed, true, "dispute flag persists")

    // Answers persist and read back as a map.
    try! store.recordAnswer(questionId: q.id, selectedChoice: .b, isCorrect: true, answeredAt: now)
    expectEqual(try! store.answers(forCheckId: check.id), [q.id: .b], "answer round-trips")

    // Re-answering the same question overwrites (ON CONFLICT upsert), not duplicates.
    try! store.recordAnswer(questionId: q.id, selectedChoice: .c, isCorrect: false, answeredAt: now)
    expectEqual(try! store.answers(forCheckId: check.id), [q.id: .c], "re-answer overwrites the prior choice")

    // Batch index increments for generate-more under a parent.
    expectEqual(try! store.nextBatchIndex(parentCheckId: check.id), 1, "first follow-up batch is index 1")

    // Completion stamps score.
    try! store.markCheckCompleted(checkId: check.id, score: 1, completedAt: now)
    expectEqual(try! store.checks(forReadId: "read-1").first?.score, 1, "score persists on completion")
}

print("ScreenWake — the screen stays lit only while words advance")
do {  // plain scope — these checks don't throw
    // Both directions of the promise: a cruise (no touches) must hold the screen
    // awake, and every parked state must hand the idle timer back. Exhaustive over
    // all six states so a future case can't silently leak a wake lock.
    expect(ScreenWake.shouldStayAwake(.precisionHeld), "a held read keeps the screen awake")
    expect(ScreenWake.shouldStayAwake(.cruisePlaying), "cruise keeps the screen awake — it has no touches to do it")
    expect(!ScreenWake.shouldStayAwake(.idle), "idle never holds the screen")
    expect(!ScreenWake.shouldStayAwake(.ready), "ready (parked, pre-read) never holds the screen")
    expect(!ScreenWake.shouldStayAwake(.paused), "paused restores the idle timer")
    expect(!ScreenWake.shouldStayAwake(.completed), "the review screen restores the idle timer")
}

print("ReadTimeEstimate — remaining time (\"can I finish this?\")")
do {  // plain scope — these checks don't throw
    let tokens = Tokenizer.tokenize("One two three four five. Six seven eight nine ten.")
    let wpm = 300
    let total = ReadTimeEstimate.seconds(tokens: tokens, wpm: wpm)

    expectClose(ReadTimeEstimate.remainingSeconds(tokens: tokens, from: 0, wpm: wpm), total,
                "remaining from the start is the full estimate")
    expectClose(ReadTimeEstimate.remainingSeconds(tokens: tokens, from: tokens.count, wpm: wpm), 0,
                "remaining at the end is zero")
    expectClose(ReadTimeEstimate.remainingSeconds(tokens: tokens, from: -3, wpm: wpm), total,
                "an index before the start clamps to the full estimate")
    expectClose(ReadTimeEstimate.remainingSeconds(tokens: tokens, from: tokens.count + 50, wpm: wpm), 0,
                "an index past the end clamps to zero")
    // Monotone: reading forward can only shrink what's left.
    var previous = total
    for i in 1...tokens.count {
        let remaining = ReadTimeEstimate.remainingSeconds(tokens: tokens, from: i, wpm: wpm)
        expect(remaining <= previous + 1e-9, "remaining never grows as the reader advances (index \(i))")
        previous = remaining
    }
    // Multiplier-aware: a paragraph-broken tail outlasts a flat tail of the same
    // token count, because the pause multipliers live in the remainder.
    let flat = Tokenizer.tokenize("alpha beta gamma delta epsilon zeta")
    let broken = Tokenizer.tokenize("alpha beta gamma.\n\ndelta epsilon zeta")
    expect(ReadTimeEstimate.remainingSeconds(tokens: broken, from: 2, wpm: wpm) >
           ReadTimeEstimate.remainingSeconds(tokens: flat, from: 2, wpm: wpm),
           "a pause-heavy tail estimates a longer remainder than a flat one")
    // Empty stream: nothing to read, nothing left.
    expectClose(ReadTimeEstimate.remainingSeconds(tokens: [], from: 0, wpm: wpm), 0,
                "an empty stream has zero remaining")
}

print("TextCleanup")
@MainActor
func cleaned(_ input: String) -> String { TextCleanup.clean(input).text }
do {
    expectEqual(cleaned(" alpha    beta      gamma "), "alpha beta gamma", "collapse horizontal whitespace and trim edges")
    expectEqual(cleaned("alpha\n\n\n\nbeta"), "alpha\n\nbeta", "collapse 3+ blank lines to one")
    expectEqual(cleaned("This sentence was copied from\na narrow column and continues."),
                "This sentence was copied from a narrow column and continues.",
                "repair a wrapped line that continues lowercase")
    expectEqual(cleaned("This is done.\nThis starts again."), "This is done.\nThis starts again.",
                "do not repair across a sentence break")
    expectEqual(cleaned("- first item\n- second item"), "- first item\n- second item",
                "do not repair list-like lines")
    expectEqual(cleaned("The result was significant [1]."), "The result was significant.",
                "remove a bracketed numeric citation")
    expectEqual(cleaned("Backed by many [1][2][3]."), "Backed by many.",
                "remove a compact citation run")
    expectEqual(cleaned("Backed by many [1, 2, 7]."), "Backed by many.",
                "remove a comma-separated citation")
    expectEqual(cleaned("The command [build] failed."), "The command [build] failed.",
                "preserve non-numeric bracketed prose")
    expectEqual(cleaned("Before\nhttps://example.com/report\nAfter"), "Before\nAfter",
                "remove a standalone URL line without merging neighbours")
    expectEqual(cleaned("Details are at https://example.com/report and will be updated."),
                "Details are at [link] and will be updated.",
                "replace an inline URL with [link]")
    expectEqual(cleaned("Send it to joe@example.com by noon."), "Send it to joe@example.com by noon.",
                "preserve email addresses")
    expectEqual(cleaned("Tom &amp; Jerry"), "Tom & Jerry", "decode &amp;")
    expectEqual(cleaned("Main paragraph.\nSubscribe to our newsletter\nNext paragraph."),
                "Main paragraph.\nNext paragraph.", "remove a whole boilerplate line")
    expectEqual(cleaned("The newsletter became the company's main product."),
                "The newsletter became the company's main product.",
                "preserve boilerplate words inside prose")
    expectEqual(cleaned("We use cookies to improve your experience\nThe article starts here."),
                "The article starts here.", "remove a cookie-consent line")
    expectEqual(cleaned("Share\nThe story begins."), "The story begins.",
                "remove an isolated share/navigation line")
    expectEqual(cleaned("Image: A chart showing revenue growth.\nRevenue increased in Q2."),
                "Revenue increased in Q2.", "remove an image caption line")
    expectEqual(cleaned("Figure 2 shows revenue growth."), "Figure 2 shows revenue growth.",
                "preserve an in-prose Figure reference")
    expectEqual(cleaned("The company changed its privacy policy after the incident."),
                "The company changed its privacy policy after the incident.",
                "preserve privacy-policy inside prose")
    expectEqual(cleaned(""), "", "empty input -> empty output")
    expectEqual(cleaned("   \n  \n "), "", "whitespace-only input -> empty output")
}
do {
    // Operations are inspectable.
    let url = TextCleanup.clean("Before\nhttps://example.com/report\nAfter")
    expect(url.operations.contains { $0.kind == .removeStandaloneUrl }, "records removeStandaloneUrl")
    let cite = TextCleanup.clean("The result was significant [1].")
    expect(cite.operations.contains { $0.kind == .removeBracketCitation }, "records removeBracketCitation")
}
do {
    // A PDF is a primary source: cleanup repairs layout artifacts but never
    // mistakes citations, captions, or URLs for disposable web chrome.
    let source = "Image: Revenue by quarter.\nhttps://example.com/source\nThe result [12] was inter-\nnational."
    let pdf = TextCleanup.clean(source, profile: .pdfDocument)
    expectEqual(
        pdf.text,
        "Image: Revenue by quarter.\nhttps://example.com/source\nThe result [12] was international.",
        "PDF cleanup keeps source-bearing lines and repairs a split word")
    expect(pdf.operations.contains { $0.kind == .dehyphenateLineBreak },
           "PDF cleanup records dehyphenation for Proof")
}
do {
    // Idempotence: cleaning twice equals cleaning once.
    let inputs = [
        " alpha    beta      gamma ", "alpha\n\n\n\nbeta",
        "This sentence was copied from\na narrow column and continues.",
        "This is done.\nThis starts again.", "- first item\n- second item",
        "The result was significant [1].", "Backed by many [1][2][3].",
        "Backed by many [1, 2, 7].", "The command [build] failed.",
        "Before\nhttps://example.com/report\nAfter",
        "Details are at https://example.com/report and will be updated.",
        "Send it to joe@example.com by noon.", "Tom &amp; Jerry",
        "Main paragraph.\nSubscribe to our newsletter\nNext paragraph.",
        "We use cookies to improve your experience\nThe article starts here.",
        "Share\nThe story begins.",
        "Image: A chart showing revenue growth.\nRevenue increased in Q2.",
        "Figure 2 shows revenue growth.",
    ]
    var idempotent = true
    for input in inputs {
        let once = TextCleanup.clean(input).text
        let twice = TextCleanup.clean(once).text
        if once != twice { idempotent = false }
    }
    expect(idempotent, "clean(clean(x)) == clean(x) for every fixture")
}

// MARK: - Ledger tokenizer (v2 pipeline, docs/tokenizer-v2-proposal.md)

/// First field-level difference between two token arrays, or nil when identical
/// (ignoring `id`, which is random by design in v1).
@MainActor
func firstTokenMismatch(_ got: [ReadingToken], _ want: [ReadingToken]) -> String? {
    if got.count != want.count { return "count \(got.count) vs \(want.count)" }
    for (g, w) in zip(got, want) {
        if g.text != w.text || g.delayMultiplier != w.delayMultiplier
            || g.sentenceIndex != w.sentenceIndex || g.paragraphIndex != w.paragraphIndex
            || g.tokenIndex != w.tokenIndex || g.boundary != w.boundary {
            return "token \(w.tokenIndex) '\(w.text)': got (mult \(g.delayMultiplier), s\(g.sentenceIndex), p\(g.paragraphIndex), \(g.boundary)) want (mult \(w.delayMultiplier), s\(w.sentenceIndex), p\(w.paragraphIndex), \(w.boundary))"
        }
    }
    return nil
}

/// Hand-picked texts covering every boundary rule, abbreviation class, number
/// shape, closer/opener combination, markdown mark, and whitespace pattern the
/// tokenizer spec calls out.
let ledgerCorpus: [String] = [
    "the quick brown fox",
    "  spaced\t\tout   words  ",
    "",
    "   \n  \n",
    "first, second; third: fourth",
    "One sentence. Two sentences! Three? Done.",
    "Dr. Smith met Mrs. Jones at 3 p.m. Yes.",
    "See fig. 4 and vol. 2, ch. 3 for details.",
    "It rained etc. The picnic ended.",
    "It rained etc. so we left early.",
    "Born Jan. 3, shipped Feb. 14. Signed.",
    "J. R. R. Tolkien lived in the U.K. and wrote U.S.A. stories.",
    "Wait... what? Hmm… ok then... Fine.",
    "He said \"stop.\" Then he left.",
    "(really!) [sure?] {fine.} \"done,\" she said.",
    "“Curly quotes,” he said. ‘Single ones.’ «Guillemets.»",
    "pi is 3.14. The next sentence starts.",
    "version 3.14.2 shipped with 1,000,000 users and 100000 downloads at 12.5% growth",
    "Wait—really now – yes, state-of-the-art dash-work",
    "don't can't won't o'clock 'quoted'",
    "First paragraph.\n\nSecond paragraph here.\n\n\n\nThird one.",
    "no terminal punctuation paragraph\n\nanother one",
    "line one\nline two continues the paragraph\n\nnew paragraph",
    "crlf line one\r\ncrlf line two\r\n\r\nnext paragraph",
    "# Heading\n\nSome **bold** and *italic* and `code` and [link](https://example.com) text.\n\n- item one\n- item two",
    "```\ncode block. stays! verbatim?\n```\nafter the fence.",
    "extraordinarily incomprehensible antidisestablishmentarianism",
    "a I x",
    "café — naïve résumé. Done.",
    "🎉 party 👍🏽 emoji 🎉🎉 stress. New sentence.",
    "日本語 テスト words mixed in. Latin resumes.",
    "trailing closers everywhere.\")]} next",
    "e.g. lowercase then e.g. Uppercase follows.",
    "No. 5 is a title use. no. still counts.",
    "ends mid-clause,\n\nthen a paragraph",
    "…", "...", "\"", "((", "a.", "A.",
]

@MainActor
func fuzzTexts(count: Int, seed: UInt64) -> [String] {
    var rng = SeededRNG(seed: seed)
    let prefixes = ["", "", "", "", "\"", "'", "(", "“", "‘", "[", "(\"", "{"]
    let cores = [
        "the", "cat", "extraordinary", "Dr", "dr", "mrs", "etc", "e.g", "i.e",
        "U.S.A", "J", "K.L", "3.14", "3.14.2", "1,000,000", "100000", "12.5%",
        "state-of-the-art", "Wait—really", "now–then", "don't", "hello", "WORLD",
        "Ok", "naïve", "café", "counterintuitive", "a", "I", "jan", "No", "vol",
        "pp", "x2", "…", "🎉", "👍🏽", "日本語", "snake_case", "#tag", "**bold**",
        "`code`", "a—", "—b",
    ]
    let suffixes = [
        "", "", "", "", ".", ",", "!", "?", ";", ":", "...", "..", "….",
        "…", ".\"", "!)", "?\"", ".”", ",\"", ".'", ".)", "—", "-", ".}",
    ]
    let seps = [" ", " ", " ", " ", "  ", "\t", "\n", " \n ", "\n\n", "\n \n", "\n\n\n"]

    var texts: [String] = []
    for _ in 0..<count {
        let n = Int.random(in: 1...60, using: &rng)
        var parts: [String] = []
        for _ in 0..<n {
            parts.append(prefixes.randomElement(using: &rng)!
                + cores.randomElement(using: &rng)!
                + suffixes.randomElement(using: &rng)!)
            parts.append(seps.randomElement(using: &rng)!)
        }
        texts.append(parts.joined())
    }
    return texts
}

let ledgerFuzz = fuzzTexts(count: 300, seed: 0xC0FFEE)

print("\nLedger tokenizer")
do {
    // The core equivalence oracle: the ledger pipeline must reproduce the frozen
    // v1 reference field-for-field on the hand-picked corpus.
    var mismatch: String?
    for text in ledgerCorpus {
        if let m = firstTokenMismatch(Ledger.tokenize(text).readingTokens, ReferenceTokenizerV1.tokenize(text)) {
            mismatch = "corpus \(String(text.prefix(28)).debugDescription): \(m)"
            break
        }
    }
    expect(mismatch == nil, "ledger == frozen v1 reference across corpus\(mismatch.map { "  [\($0)]" } ?? "")")
}
do {
    var mismatch: String?
    for text in ledgerFuzz {
        if let m = firstTokenMismatch(Ledger.tokenize(text).readingTokens, ReferenceTokenizerV1.tokenize(text)) {
            mismatch = "fuzz \(String(text.prefix(40)).debugDescription): \(m)"
            break
        }
    }
    expect(mismatch == nil, "ledger == frozen v1 reference across 300 seeded fuzz texts\(mismatch.map { "  [\($0)]" } ?? "")")
}
do {
    // The public API pin: `Tokenizer.tokenize` must keep matching the frozen
    // reference through (and after) the internal swap to the ledger.
    var mismatch: String?
    for text in ledgerCorpus + ledgerFuzz {
        if let m = firstTokenMismatch(Tokenizer.tokenize(text), ReferenceTokenizerV1.tokenize(text)) {
            mismatch = m
            break
        }
    }
    expect(mismatch == nil, "Tokenizer.tokenize == frozen v1 reference (corpus + fuzz)\(mismatch.map { "  [\($0)]" } ?? "")")
}
do {
    // Source anchoring: every token's UTF-16 range must slice its exact text out
    // of the canonical string, and anchors must be strictly increasing.
    var failuresHere: [String] = []
    var checked = 0
    for text in ledgerCorpus + ledgerFuzz {
        let result = Ledger.tokenize(text)
        let ns = result.canonical.text as NSString
        var lastStart = -1
        for token in result.tokens {
            checked += 1
            let r = token.word.sourceRange
            guard r.lowerBound >= 0, r.upperBound <= ns.length, r.lowerBound > lastStart else {
                failuresHere.append("bad range \(r) for '\(token.word.text)'")
                break
            }
            lastStart = r.lowerBound
            let slice = ns.substring(with: NSRange(location: r.lowerBound, length: r.count))
            if slice != token.word.text {
                failuresHere.append("range slice '\(slice)' != token '\(token.word.text)'")
                break
            }
        }
        if result.anchors != result.tokens.map({ $0.word.sourceRange.lowerBound }) {
            failuresHere.append("anchors array diverges from token ranges")
        }
        if !failuresHere.isEmpty { break }
    }
    expect(failuresHere.isEmpty && checked > 1000,
           "source ranges slice canonical text exactly (\(checked) tokens)\(failuresHere.first.map { "  [\($0)]" } ?? "")")
}
do {
    // Pace cues: the v1 policy over cues must reproduce the projected multiplier.
    var bad: String?
    var checked = 0
    for text in ledgerCorpus + ledgerFuzz {
        let result = Ledger.tokenize(text)
        for (token, projected) in zip(result.tokens, result.readingTokens) {
            checked += 1
            if PacePolicyV1.multiplier(token.cues) != projected.delayMultiplier {
                bad = "'\(token.word.text)': cues \(PacePolicyV1.multiplier(token.cues)) vs projected \(projected.delayMultiplier)"
                break
            }
        }
        if bad != nil { break }
    }
    expect(bad == nil && checked > 1000, "PacePolicyV1(cues) == projected delayMultiplier (\(checked) tokens)\(bad.map { "  [\($0)]" } ?? "")")
}
do {
    expectEqual(Ledger.segmentationVersion, 1, "segmentation version is declared and 1")
}

print("\nBoundary pause floors")
do {
    // At and below 400 WPM every product equals the plain multiplier math — the
    // tuned everyday feel is untouched (sentence 2.0×0.15 = 0.30 ≥ 0.28 floor, etc.).
    expectClose(Pacing.secondsPerToken(wpm: 400, multiplier: 2.0, boundary: .sentence), 0.30, "400 WPM sentence unchanged")
    expectClose(Pacing.secondsPerToken(wpm: 400, multiplier: 2.8, boundary: .paragraph), 0.42, "400 WPM paragraph unchanged")
    expectClose(Pacing.secondsPerToken(wpm: 300, multiplier: 1.4, boundary: .clause), 0.28, "300 WPM clause unchanged")
    expectClose(Pacing.secondsPerToken(wpm: 300, multiplier: 1.0, boundary: .none), 0.2, "plain word unchanged")
    // At high bands the boundary pauses stop shrinking: absolute floors keep the
    // rhythm linguistic (attentional-blink recovery needs ~90ms+ of closure; a
    // 2.0× sentence pause at 1000 WPM is only 120ms total).
    expectClose(Pacing.secondsPerToken(wpm: 1000, multiplier: 2.0, boundary: .sentence), 0.28, "1000 WPM sentence floors at 0.28s")
    expectClose(Pacing.secondsPerToken(wpm: 1000, multiplier: 2.8, boundary: .paragraph), 0.40, "1000 WPM paragraph floors at 0.40s")
    expectClose(Pacing.secondsPerToken(wpm: 1000, multiplier: 1.4, boundary: .clause), 0.18, "1000 WPM clause floors at 0.18s")
    // Ellipsis rides the clause boundary with a 2.0 multiplier: floored the same way.
    expectClose(Pacing.secondsPerToken(wpm: 1000, multiplier: 2.0, boundary: .clause), 0.18, "1000 WPM ellipsis-clause floors at 0.18s")
    // Words that end no boundary never floor — only pauses are protected.
    expectClose(Pacing.secondsPerToken(wpm: 1000, multiplier: 1.15, boundary: .none), 0.069, "1000 WPM long word unfloored")
    expectClose(Pacing.secondsPerToken(wpm: 0, multiplier: 2.0, boundary: .sentence), 0.0, "zero WPM still guarded")
    expectClose(Pacing.secondsPerToken(band: SpeedBand(wpm: 1000), multiplier: 2.0, boundary: .sentence), 0.28, "band overload floors too")
}

print("\nPhrase mode invariants")
do {
    // The word -> phrase map inverts wordRange bookkeeping: every word index maps
    // to the phrase that contains it, so the reader can align any word-based
    // seek (scrub, flick, resume) onto its display unit.
    let tokens = Tokenizer.tokenize("of the world, and then some more.\n\nA fresh paragraph here.")
    let phrases = PhraseChunker.chunk(tokens)
    let map = PhraseChunker.wordToPhraseMap(phrases, wordCount: tokens.count)
    expectEqual(map.count, tokens.count, "map covers every word")
    var coherent = true
    for (w, p) in map.enumerated() {
        guard phrases.indices.contains(p), phrases[p].wordRange.contains(w) else { coherent = false; break }
    }
    expect(coherent, "every word maps to the phrase whose wordRange contains it")
    expectEqual(PhraseChunker.wordToPhraseMap([], wordCount: 0), [], "empty stream -> empty map")
}
do {
    // Invariant the reading surface leans on: a sentence start is always a phrase
    // start (a boundary stops phrase extension), so sentence replay lands cleanly
    // on a phrase in phrase mode.
    var ok = true
    for text in ledgerCorpus {
        let tokens = Tokenizer.tokenize(text)
        let phrases = PhraseChunker.chunk(tokens)
        let starts = Set(phrases.map { $0.wordRange.lowerBound })
        for (i, t) in tokens.enumerated() where i > 0 && tokens[i - 1].boundary != Boundary.none {
            if !starts.contains(t.tokenIndex) { ok = false }
        }
        if !starts.isEmpty && !starts.contains(0) { ok = false }
    }
    expect(ok, "every boundary-following word opens a phrase (sentence starts are phrase starts)")
}

print("\nPhrasePacing — sentence-honest rhythm redistribution")
do {
    // A sentence that mixes 3-word phrases with a lone content word:
    // "It was one | of the best | days | of the year."
    let tokens = Tokenizer.tokenize("It was one of the best days of the year. Cat naps. More short bits here.")
    let phrases = PhraseChunker.chunk(tokens)
    let wpm = 400.0
    let base = 60.0 / wpm
    let durations = PhrasePacing.durations(phrases: phrases, tokens: tokens, wpm: wpm)
    expectEqual(durations.count, phrases.count, "one duration per phrase")
    expect(durations.allSatisfy { $0 > 0 }, "all durations positive")

    func natural(_ phrase: PhraseToken) -> Double {
        phrase.wordRange.reduce(0.0) {
            $0 + Pacing.secondsPerToken(wpm: wpm, multiplier: tokens[$1].delayMultiplier,
                                        boundary: tokens[$1].boundary)
        }
    }

    // 1) Sentence honesty: within every sentence, the redistributed sum equals
    //    the word-mode sum exactly — progress, estimates, and the WPM label all
    //    stay truthful at sentence granularity.
    var sums: [Int: (got: Double, want: Double)] = [:]
    for (k, phrase) in phrases.enumerated() {
        var e = sums[phrase.sentenceIndex] ?? (0, 0)
        e.got += durations[k]
        e.want += natural(phrase)
        sums[phrase.sentenceIndex] = e
    }
    expect(sums.values.allSatisfy { abs($0.got - $0.want) < 1e-9 },
           "every sentence's total time equals word mode exactly")

    // 2) Lone words between phrases stop flashing: any 1-word unit in a sentence
    //    with donor capacity holds for at least the minimum (1.4× base).
    let minHold = PhrasePacing.minimumHoldFactor * base
    var flashFixed = true
    for (k, phrase) in phrases.enumerated()
    where phrase.wordRange.count == 1 && natural(phrase) < minHold {
        let group = phrases.enumerated().filter { $0.element.sentenceIndex == phrase.sentenceIndex }
        let hasDonor = group.contains { $0.element.wordRange.count > 1 }
        if hasDonor && durations[k] + 1e-9 < minHold { flashFixed = false }
    }
    expect(flashFixed, "lone words reach the minimum hold when a phrase can fund them")

    // 3) Donors stay comfortable: a multi-word phrase never gives up more than
    //    30% of its natural time, and never holds shorter than its own final
    //    (boundary-carrying) word would have held alone.
    var donorsSafe = true
    for (k, phrase) in phrases.enumerated() where phrase.wordRange.count > 1 {
        let n = natural(phrase)
        let lastWord = Pacing.secondsPerToken(
            wpm: wpm,
            multiplier: tokens[phrase.wordRange.upperBound - 1].delayMultiplier,
            boundary: tokens[phrase.wordRange.upperBound - 1].boundary)
        if durations[k] + 1e-9 < max(PhrasePacing.donorRetention * n, lastWord) { donorsSafe = false }
    }
    expect(donorsSafe, "donor phrases keep ≥70% of natural time and ≥ their boundary word")
}
do {
    // A sentence of only single words has no donors: word mode is untouched.
    let tokens = Tokenizer.tokenize("Cat naps quietly today.")
    let phrases = PhraseChunker.chunk(tokens)
    let wpm = 400.0
    let durations = PhrasePacing.durations(phrases: phrases, tokens: tokens, wpm: wpm)
    var unchanged = true
    for (k, phrase) in phrases.enumerated() where phrase.wordRange.count == 1 {
        let n = phrase.wordRange.reduce(0.0) {
            $0 + Pacing.secondsPerToken(wpm: wpm, multiplier: tokens[$1].delayMultiplier,
                                        boundary: tokens[$1].boundary)
        }
        if abs(durations[k] - n) > 1e-9 { unchanged = false }
    }
    expect(unchanged, "an all-singles sentence keeps word-mode pacing exactly")
}
do {
    // Sentence honesty holds above 400 WPM too, where boundary floors are live.
    let tokens = Tokenizer.tokenize("It was one of the best days of the year. Onward we go now.")
    let phrases = PhraseChunker.chunk(tokens)
    let wpm = 800.0
    let durations = PhrasePacing.durations(phrases: phrases, tokens: tokens, wpm: wpm)
    var sums: [Int: (got: Double, want: Double)] = [:]
    for (k, phrase) in phrases.enumerated() {
        var e = sums[phrase.sentenceIndex] ?? (0, 0)
        e.got += durations[k]
        e.want += phrase.wordRange.reduce(0.0) {
            $0 + Pacing.secondsPerToken(wpm: wpm, multiplier: tokens[$1].delayMultiplier,
                                        boundary: tokens[$1].boundary)
        }
        sums[phrase.sentenceIndex] = e
    }
    expect(sums.values.allSatisfy { abs($0.got - $0.want) < 1e-9 },
           "sentence honesty survives the high-band pause floors")
    expect(PhrasePacing.durations(phrases: [], tokens: [], wpm: 400).isEmpty, "empty stream -> empty durations")
    expect(PhrasePacing.durations(phrases: phrases, tokens: tokens, wpm: 0).allSatisfy { $0 == 0 },
           "zero WPM guarded like Pacing")
}

print("\nPositionReconciler")
do {
    let anchors = [0, 4, 10, 18]
    expectEqual(PositionReconciler.tokenIndex(nearestTo: 0, anchors: anchors), 0, "exact first anchor")
    expectEqual(PositionReconciler.tokenIndex(nearestTo: 10, anchors: anchors), 2, "exact middle anchor")
    expectEqual(PositionReconciler.tokenIndex(nearestTo: 9, anchors: anchors), 1, "between anchors -> earlier word")
    expectEqual(PositionReconciler.tokenIndex(nearestTo: 18, anchors: anchors), 3, "exact last anchor")
    expectEqual(PositionReconciler.tokenIndex(nearestTo: 999, anchors: anchors), 3, "past end clamps to last")
    expectEqual(PositionReconciler.tokenIndex(nearestTo: -5, anchors: anchors), 0, "negative clamps to first")
    expectEqual(PositionReconciler.tokenIndex(nearestTo: 7, anchors: []), 0, "empty anchors -> 0")
}
do {
    // Round-trip: reconciling a token's own anchor recovers its index.
    let text = "First paragraph here.\n\nSecond one — with 1,000 numbers and \"quotes.\" Done."
    let result = Ledger.tokenize(text)
    var ok = true
    for token in result.tokens {
        if PositionReconciler.tokenIndex(nearestTo: token.word.sourceRange.lowerBound, anchors: result.anchors) != token.word.ordinal {
            ok = false
            break
        }
    }
    expect(ok && !result.tokens.isEmpty, "anchor round-trips to its own token index")
}

print("\nLaTeX markup — display grouping without re-segmentation")
do {
    let source = #"\epsilon and $x + y$ then \[\frac{a}{b}\]."#
    let stripped = Markdown.strip(source)
    expect(stripped.contains(#"\[\frac{a}{b}\]"#),
           "Markdown cleanup preserves LaTeX bracket delimiters")
    let tokens = Tokenizer.tokenize(stripped)
    let spans = LatexMarkup.spans(in: tokens)
    expectEqual(tokens.map(\.text),
                [#"\epsilon"#, "and", "$x", "+", "y$", "then", #"\[\frac{a}{b}\]."#],
                "LaTeX recognition leaves durable whitespace tokens unchanged")
    expectEqual(spans.count, 3, "bare, inline, and display expressions are recognized")
    expectEqual(spans[0].latex, #"\epsilon"#, "standalone Greek command is preserved")
    expectEqual(spans[1].tokenRange, 2..<5, "spaced inline formula groups across tokens")
    expectEqual(spans[1].latex, "x + y", "inline delimiters are removed from rendered math")
    expectEqual(spans[2].latex, #"\frac{a}{b}"#, "display formula keeps nested LaTeX")
    expectEqual(spans[2].suffix, ".", "sentence punctuation stays outside the formula")
    expect(spans[2].isDisplay, "bracket-delimited formula uses display style")

    let map = LatexMarkup.wordToSpanMap(spans, wordCount: tokens.count)
    expectEqual(Array(map[2...4]), [1, 1, 1], "every formula token maps to its display span")
}
do {
    let tokens = Tokenizer.tokenize("The price is $250 today.")
    expect(LatexMarkup.spans(in: tokens).isEmpty,
           "an unmatched currency marker is not treated as LaTeX")
}

print("\nSpeechTiming — narration tracker alignment")
do {
    let tokens = Tokenizer.tokenize("Hello, well-known world. Twenty readers remain.")
    let transcript = [
        TranscribedWordTiming(word: "Hello", start: 0.10, end: 0.45),
        TranscribedWordTiming(word: "well", start: 0.55, end: 0.75),
        TranscribedWordTiming(word: "known", start: 0.75, end: 1.05),
        TranscribedWordTiming(word: "world", start: 1.10, end: 1.55),
        // The source's "Twenty" intentionally has no match: it must be
        // interpolated between the measured words around it.
        TranscribedWordTiming(word: "readers", start: 2.10, end: 2.55),
        TranscribedWordTiming(word: "remain", start: 2.60, end: 3.10),
    ]
    let cues = SpeechTiming.cues(tokens: tokens[...], transcript: transcript, duration: 3.3)
    expectEqual(cues.map(\.tokenIndex), Array(tokens.indices), "one cue preserves every canonical token index")
    expectClose(cues[0].start, 0.10, "exact transcript word anchors its real start")
    expectClose(cues[1].start, 0.55, "split transcript words anchor one hyphenated source token")
    expect(cues[3].start >= cues[2].end && cues[3].end <= cues[4].start,
           "unmatched source word interpolates between surrounding timestamps")
    expect(zip(cues, cues.dropFirst()).allSatisfy { $0.start <= $1.start },
           "cue starts are monotonic")
    expectEqual(SpeechTiming.cueIndex(atOrAfter: 3, in: cues), 3,
                "cached playback seeks to the persisted token cue")
    expectEqual(SpeechTiming.cueIndex(at: 0.70, in: cues), 1,
                "media-time lookup selects the active measured cue")
    expectEqual(SpeechTiming.cueIndex(at: 0.12, in: cues), 0,
                "media-time lookup moves backward after a rewind")
    expect(SpeechTiming.playbackReachedEnd(
        currentTime: 0, lastObservedTime: 6.504, duration: 6.504),
        "MP3 completion survives AVAudioPlayer resetting currentTime to zero")
    expect(!SpeechTiming.playbackReachedEnd(
        currentTime: 0, lastObservedTime: 2.0, duration: 6.504),
        "an early playback stop is not mistaken for natural completion")
}
do {
    let tokens = Tokenizer.tokenize("One, two three.")
    let cues = SpeechTiming.cues(tokens: tokens[...], transcript: [], duration: 2.4)
    expectEqual(cues.count, tokens.count, "duration fallback still covers every token")
    expectClose(cues.first?.start ?? -1, 0, "duration fallback begins with the audio")
    expectClose(cues.last?.end ?? -1, 2.4, "duration fallback ends with the audio")
    expect(cues[0].end < cues[1].end && cues[1].end < cues[2].end,
           "duration fallback advances through the whole chunk")
}

print("\nReadAloudChunking — stable cache boundaries")
do {
    let text = [
        "Alpha one. Alpha two.",
        "Beta one. Beta two.",
        "Gamma one. Gamma two.",
        "Delta one. Delta two.",
        "Epsilon one. Epsilon two.",
    ].joined(separator: "\n\n")
    let tokens = Tokenizer.tokenize(text)
    let ranges = ReadAloudChunking.ranges(tokens: tokens, maxCharacters: 10_000)
    expect(ranges.count >= 2, "paragraph-bounded narration creates multiple chunks")
    expectEqual(ranges.first?.lowerBound, 0, "narration partition begins at the document start")
    expectEqual(ranges.last?.upperBound, tokens.count, "narration partition covers the document end")
    expect(zip(ranges, ranges.dropFirst()).allSatisfy { $0.upperBound == $1.lowerBound },
           "narration chunks are contiguous")

    if let first = ranges.first, first.count > 1 {
        let resumed = ReadAloudChunking.range(containing: first.lowerBound + 1, tokens: tokens,
                                               maxCharacters: 10_000)
        expectEqual(resumed, first, "mid-chunk resume reuses the document-relative chunk")
    }
}

print("\nSkimStore position durability")
do {
    // New columns round-trip through upsert, updatePosition, and the row mapper.
    let store = try SkimStore(path: ":memory:")
    let now = Date()
    var item = ReadItem(body: "alpha beta gamma", source: .manual, wordCount: 3, createdAt: now, updatedAt: now)
    item.tokenizerVersion = 1
    item.lastCharOffset = 6
    item.isPinned = true
    try store.upsertReadItem(item)
    var loaded = try store.readItem(id: item.id)
    expectEqual(loaded?.tokenizerVersion, 1, "upsert stores tokenizer_version")
    expectEqual(loaded?.lastCharOffset, 6, "upsert stores last_char_offset")
    expectEqual(loaded?.isPinned, true, "upsert stores pinned state")

    try store.updatePosition(id: item.id, tokenIndex: 2, wpm: 425, readingHand: "left",
                             charOffset: 11, tokenizerVersion: 1, updatedAt: now.addingTimeInterval(1))
    loaded = try store.readItem(id: item.id)
    expectEqual(loaded?.lastTokenIndex, 2, "updatePosition still stores token index")
    expectEqual(loaded?.lastCharOffset, 11, "updatePosition stores char offset")
    expectEqual(loaded?.tokenizerVersion, 1, "updatePosition stores tokenizer version")
} catch {
    expect(false, "position durability roundtrip threw: \(error)")
}
do {
    // A database created before the columns existed migrates additively: opening
    // it adds the columns with legacy defaults (version 0, offset -1) and leaves
    // existing rows readable.
    let path = FileManager.default.temporaryDirectory
        .appendingPathComponent("corechecks-legacy-\(UUID().uuidString).sqlite").path
    defer { try? FileManager.default.removeItem(atPath: path) }
    try makeLegacyReadItemsDatabase(at: path, rowId: "legacy-row")

    let store = try SkimStore(path: path)
    let loaded = try store.readItem(id: "legacy-row")
    expectEqual(loaded?.lastTokenIndex, 7, "legacy row keeps its token index")
    expectEqual(loaded?.tokenizerVersion, 0, "legacy row migrates with tokenizer_version 0")
    expectEqual(loaded?.lastCharOffset, -1, "legacy row migrates with last_char_offset -1")
    expectEqual(loaded?.isPinned, false, "legacy row migrates as unpinned")

    try store.setReadPinned(id: "legacy-row", isPinned: true)
    expectEqual(try store.pinnedReads().map(\.id), ["legacy-row"],
                "migrated row accepts pinned-state writes")

    try store.updatePosition(id: "legacy-row", tokenIndex: 9, wpm: 400, readingHand: "right",
                             charOffset: 42, tokenizerVersion: 1, updatedAt: Date())
    let updated = try store.readItem(id: "legacy-row")
    expectEqual(updated?.lastCharOffset, 42, "migrated row accepts new-column writes")
    expectEqual(updated?.tokenizerVersion, 1, "migrated row accepts version writes")
} catch {
    expect(false, "legacy migration check threw: \(error)")
}

print("\nDocument audio — normalization, semantic chunks, and manifest")
do {
    let normalized = DocumentAudioTextNormalizer.normalize(sections: [
        .init(
            title: "Chapter One",
            text: "Page 12\nA carefully wrapped\nsentence continues here.\n\nSecond paragraph stays.",
            ordinal: 0),
        .init(
            title: "Chapter Two",
            text: "Another complete sentence. A final sentence follows.",
            ordinal: 1),
    ])
    expect(!normalized.contains("Page 12"), "obvious structural page markers are removed")
    expect(normalized.hasPrefix("Chapter One\n\n"), "section heading is preserved")
    expect(normalized.contains("sentence continues here.\n\nSecond paragraph"),
           "paragraph structure survives normalization")
    expect(normalized.contains("\n\n\nChapter Two\n\n"), "section breaks remain stronger than paragraphs")

    let first = DocumentAudioSemanticChunker.chunks(from: normalized, maxCharacters: 58)
    let second = DocumentAudioSemanticChunker.chunks(from: normalized, maxCharacters: 58)
    expectEqual(first, second, "semantic chunk ordering and hashes are deterministic")
    expectEqual(first.map(\.index), Array(first.indices), "chunk indexes run in document order")
    expect(first.allSatisfy { $0.text.count <= 58 }, "every normal chunk respects the API budget")
    expect(first.allSatisfy { !$0.text.isEmpty }, "chunking never emits empty work")
    expect(first.flatMap { Ledger.tokenize($0.text).readingTokens }.map(\.text)
        == Ledger.tokenize(normalized).readingTokens.map(\.text),
        "chunking preserves every normalized word in order")

    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let manifest = DocumentAudioManifest(
        documentID: UUID().uuidString,
        normalizedTextHash: TextHash.of(normalized),
        voice: VoiceConfiguration(),
        state: .generating(progress: 0.5),
        chunks: first.map {
            DocumentAudioChunkRecord(
                index: $0.index,
                textHash: $0.textHash,
                relativePath: String(format: "audio/%03d.aac", $0.index + 1))
        },
        createdAt: now,
        updatedAt: now)
    let data = try JSONEncoder().encode(manifest)
    let decoded = try JSONDecoder().decode(DocumentAudioManifest.self, from: data)
    expectEqual(decoded, manifest, "resumable playlist manifest round-trips")
    expectEqual(decoded.chunks.map(\.textHash), first.map(\.textHash),
                "manifest keeps deterministic text-to-audio association")
} catch {
    expect(false, "document audio core checks threw: \(error)")
}

print("\nSkimStore document audio association")
do {
    let store = try SkimStore(path: ":memory:")
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let document = ImportedDocument(
        title: "Offline book",
        sourceFilename: "book.pdf",
        pageCount: 12,
        importState: .ready,
        createdAt: now,
        updatedAt: now)
    try store.upsertDocument(document)
    let audio = DocumentAudioMetadata(
        state: .ready,
        duration: 123.5,
        byteCount: 4_096,
        voice: "marin",
        model: "gpt-4o-mini-tts",
        generatedAt: now,
        generationVersion: DocumentAudioManifest.currentGenerationVersion,
        updatedAt: now)
    try store.upsertDocumentAudio(documentId: document.id, metadata: audio)
    expectEqual(try store.document(id: document.id)?.audio, audio,
                "audio metadata round-trips on the existing document")
    try store.deleteDocument(id: document.id)
    expectEqual(try store.document(id: document.id)?.audio, nil,
                "document deletion cascades through its audio association")
} catch {
    expect(false, "document audio store association threw: \(error)")
}

print("\nSkimStore tolerates two reads on one section")
do {
    // Review finding #13: library refresh built `Dictionary(uniqueKeysWithValues:)`
    // over read_items keyed by section_id, which has no unique index, so a single
    // duplicate row would trap on every launch. The newest read must win instead.
    let store = try SkimStore(path: ":memory:")
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let document = ImportedDocument(
        title: "Duplicated", sourceFilename: "dup.pdf", pageCount: 1,
        importState: .ready, createdAt: now, updatedAt: now)
    try store.upsertDocument(document)
    let section = DocumentSection(
        id: "dup-section", documentId: document.id, title: "Only", ordinal: 0,
        origin: .automatic, blockIds: [], pageStart: 0, pageEnd: 0, wordCount: 3,
        createdAt: now, updatedAt: now)
    try store.upsertSection(section)
    for (id, offset) in [("older", 0.0), ("newer", 60.0)] {
        try store.upsertReadItem(ReadItem(
            id: id, body: "one two three", source: .pdfDocument, wordCount: 3,
            createdAt: now, updatedAt: now.addingTimeInterval(offset),
            documentId: document.id, sectionId: section.id, sectionOrdinal: 0))
    }
    let summary = try store.documentSummary(id: document.id)
    expect(summary != nil, "document summary survives a duplicated section read")
    expectEqual(try store.activeSection(documentId: document.id)?.id, section.id,
                "active section resolves despite the duplicate read")
} catch {
    expect(false, "duplicate section read check threw: \(error)")
}

print("")
if failures.isEmpty {
    print("All checks passed ✅")
} else {
    print("\(failures.count) check(s) FAILED ❌")
    for f in failures { print("  - \(f)") }
    exit(1)
}
