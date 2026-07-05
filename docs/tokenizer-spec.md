# Tokenizer hardening specification

## Scope

This document defines `Tokenizer.tokenize(_:)`, the word-token foundation used
by the reader. It covers:

- word splitting;
- pacing multipliers;
- clause, sentence, and paragraph boundaries;
- sentence and paragraph indices;
- deterministic handling of abbreviations, initials, decimals, ellipses, and
  closing punctuation.

It does not define text cleanup, phrase chunking, function-word grouping, phrase
pivots, rendering, persistence migration, or application UI.

**Status:** implemented. `Tokenizer` emits explicit boundaries and the full
CoreChecks matrix below is green. The boundary engine remains Foundation-only
and does not use `NaturalLanguage`, locale-sensitive segmentation, regular
expressions, or probabilistic rules. The preceding `Markdown.strip` call does
use regular expressions for Markdown syntax removal; that is a separate stage.

---

## Contract

`Tokenizer.tokenize(_:)` returns one `ReadingToken` per whitespace-delimited
word after `Markdown.strip`.

For every output token:

- `text` preserves the stripped source word exactly;
- `tokenIndex` is contiguous and zero-based;
- `paragraphIndex` is contiguous and zero-based across non-empty paragraphs;
- `sentenceIndex` is monotonic and advances after each sentence boundary and at
  each non-empty paragraph transition;
- `boundary` records the strongest boundary after the token;
- `delayMultiplier` is the maximum applicable pacing multiplier.

Blank lines separate paragraphs. Other whitespace separates words. Empty and
whitespace-only input produces no tokens.

The tokenizer does not silently clean URLs, citations, boilerplate, Unicode
debris, or wrapped words. Those belong to a separate preprocessing stage.

---

## Execution pipeline

The implementation is a deterministic, left-to-right pass with one-token
lookahead. Its stages are:

1. **Strip Markdown.** `Markdown.strip` normalizes CRLF/CR newlines, removes
   common block markers and thematic breaks, unwraps common inline formatting,
   replaces Markdown links and images with their labels, drops code-fence
   markers, and preserves fenced code contents. This transformed text—not the
   raw input—is the token source.
2. **Normalize newlines again.** `paragraphize` converts CRLF and CR to LF. This
   is intentionally harmless after Markdown normalization and keeps the helper
   correct if its input path changes.
3. **Build non-empty paragraphs.** A line empty after trimming Foundation's
   `.whitespaces` character set closes the current paragraph. Runs of blank
   lines collapse into one
   transition. A non-blank line is split on all Unicode whitespace and appended
   to the current paragraph, so a single newline behaves like a space rather
   than a paragraph break.
4. **Walk paragraphs and words.** The outer loop assigns contiguous
   `paragraphIndex` values. The inner loop passes the current word, the next word
   in the same paragraph (if any), and a paragraph-final flag to `classify`.
5. **Compute non-boundary pacing.** `classify` starts at `1.0`, raises the base
   to `1.15` for a long word or visually complex number, then asks
   `classifyBoundary` for the structural boundary and its pause.
6. **Classify the boundary.** `classifyBoundary` applies the ordered decision
   table below. The first matching rule wins; rules are not combined.
7. **Emit immutable metadata.** The original post-Markdown word is stored with
   the current sentence, paragraph, and global token indices, the selected
   boundary, and the greater of the base and boundary multipliers.
8. **Advance indices.** `tokenIndex` advances after every token. A `.sentence`
   boundary advances `sentenceIndex` immediately. At the end of every non-empty
   paragraph, the paragraph transition advances it once unless the final token
   already advanced it. In the current classifier, paragraph-final precedence
   makes the last token `.paragraph`, so the transition is the advancement path.

No helper mutates display text during classification. Stripping surrounding
quotes or brackets, skipping trailing closers, and counting letters/digits all
operate on temporary character views.

### Worked example

For `Dr. Rivera paused… Then left.\n\nNext part`:

| Token | Why | Boundary | Delay | Sentence | Paragraph |
|---|---|---|---:|---:|---:|
| `Dr.` | exact title abbreviation | `.none` | 1.0 | 0 | 0 |
| `Rivera` | ordinary word | `.none` | 1.0 | 0 | 0 |
| `paused…` | ellipsis before uppercase `Then` | `.sentence` | 2.0 | 0 | 0 |
| `Then` | ordinary word after sentence advance | `.none` | 1.0 | 1 | 0 |
| `left.` | paragraph-final precedence | `.paragraph` | 2.8 | 1 | 0 |
| `Next` | first token after paragraph advance | `.none` | 1.0 | 2 | 1 |
| `part` | paragraph-final precedence | `.paragraph` | 2.8 | 2 | 1 |

The example also shows why `.paragraph` does not encode whether the source word
had terminal punctuation: paragraph structure is stronger and replaces the
weaker boundary.

---

## Data model

`ReadingToken` exposes the explicit boundary produced by classification:

```swift
public enum Boundary: Sendable, Equatable {
    case none
    case clause
    case sentence
    case paragraph
}

public let boundary: Boundary
```

The initializer defaults `boundary` to `.none` for source compatibility with
fixtures and callers that construct tokens directly.

Boundary precedence is:

```text
paragraph > sentence > clause > none
```

`delayMultiplier` must not be used to infer a boundary. Future phrase tokens may
sum several ordinary word delays and therefore have multipliers greater than a
sentence pause without representing a sentence boundary.

---

## Pacing constants

| Condition | Multiplier |
|---|---:|
| ordinary word | 1.0 |
| more than 8 letters or digits | 1.15 |
| visually complex number | 1.15 |
| clause boundary or internal em/en dash | 1.4 |
| sentence boundary | 2.0 |
| paragraph boundary | 2.8 |

When several conditions apply, use the largest multiplier. Paragraph-final
punctuation therefore receives `2.8`, not an additive combination.

A visually complex number contains at least one digit and either:

- contains `,` or `.`; or
- contains at least six digits.

An internal dash is `—` or `–` with a letter or number on both sides. It creates
a clause boundary without splitting the word.

---

## Punctuation vocabulary

```swift
sentenceEnders = [".", "!", "?", "…"]
clauseEnders   = [",", ";", ":"]
closers        = ["\"", "'", "”", "’", "»", ")", "]", "}"]
openers        = ["\"", "'", "“", "‘", "«", "(", "[", "{"]
```

Sentence and clause classification looks through any trailing run of `closers`.
For example, `pipeline.")` is classified using its period while its text remains
unchanged.

Classification also strips surrounding `openers` and `closers` when comparing
an abbreviation or initial. It never changes the displayed token.

---

## Abbreviation classes

Comparison is case-insensitive except for the initial/acronym shape, which is
case-sensitive.

### Titles: never a sentence boundary

```text
mr. mrs. ms. dr. prof. st. sr. jr. gen. sen. rep. gov.
capt. sgt. lt. col. rev. hon. mt. vs. fig. no. vol. ch.
sec. pp. ed. cf.
```

These remain nonterminal even before an uppercase word because `Dr. Smith` and
`No. 5` are more common and more damaging to split than the accepted miss where
a sentence genuinely ends on a title abbreviation.

### Context abbreviations: boundary only before uppercase prose

```text
etc. e.g. i.e. approx. est. incl. dept. inc. ltd. co. corp.
misc. al. a.m. p.m. jan. feb. mar. apr. jun. jul. aug. sep.
sept. oct. nov. dec.
```

A context abbreviation is a sentence boundary when the next word's first core
character, after skipping openers, is an uppercase letter. At paragraph end,
the stronger paragraph boundary applies. A following digit is not
sentence-start evidence, preserving `Jan. 3`, `approx. 40`, and similar forms.

### Initials and acronyms: never a sentence boundary

After surrounding punctuation is stripped, a token is an initial or acronym
when it consists entirely of one or more repetitions of:

```text
uppercase letter + period
```

Examples: `J.`, `U.K.`, `U.S.A.`. Implement this with a deterministic character
walk. The accepted miss is a sentence that genuinely ends with an initial or
acronym.

---

## Sentence and boundary decision table

Evaluate the following rules in order. `next` means the next word in the same
paragraph.

| Priority | Condition | Boundary | Multiplier effect |
|---:|---|---|---:|
| 1 | paragraph-final token | `.paragraph` | 2.8 |
| 2 | closer-skipped token ends in `!` or `?` | `.sentence` | 2.0 |
| 3 | initial or acronym ending in `.` | `.none` | none |
| 4 | title abbreviation ending in `.` | `.none` | none |
| 5 | context abbreviation ending in `.` and next starts uppercase | `.sentence` | 2.0 |
| 6 | other context abbreviation ending in `.` | `.none` | none |
| 7 | ellipsis and next starts uppercase | `.sentence` | 2.0 |
| 8 | other ellipsis | `.clause` | 2.0 |
| 9 | other closer-skipped token ending in `.` | `.sentence` | 2.0 |
| 10 | closer-skipped token ending in `,`, `;`, or `:` | `.clause` | 1.4 |
| 11 | token contains an internal em/en dash | `.clause` | 1.4 |
| 12 | otherwise | `.none` | none |

Paragraph precedence means a final `Mr.` still receives `.paragraph` and the
paragraph breath even though it is not independently classified as a sentence.
The paragraph transition increments `sentenceIndex` exactly once.

Unlike the earlier trance-pass draft, an ordinary period always ends a sentence.
This preserves current behavior for lowercase starts such as `done. next` and
avoids silently weakening punctuation because capitalization is unreliable in
casual text and OCR output.

An ellipsis is either the single character `…` or a closer-skipped trailing run
of at least two periods. It always receives the 2.0 rest; lookahead determines
whether its boundary is `.sentence` or `.clause`.

Decimals need no dedicated rule or detector. Classification only inspects a
token's trailing character after skipping closers, so a bare decimal such as
`3.14` carries no trailing terminal mark and resolves to `.none`, while `3.14.`
ends in an ordinary period and resolves to `.sentence` (or `.paragraph` when
paragraph-final) through the ordinary-period rule. A trailing run of two or more
periods such as `3.14...` is an ellipsis by the rule above. The internal period
of a decimal is never examined, so no separate decimal detector is required.

---

## Sentence-index algorithm

Tokenize one paragraph at a time with one-token lookahead:

```text
sentenceIndex = 0

for each non-empty paragraph:
    lastEndedSentence = false

    for each word:
        classify boundary
        emit token with current sentenceIndex

        if boundary == sentence:
            sentenceIndex += 1
            lastEndedSentence = true
        else:
            lastEndedSentence = false

    if paragraph was non-empty and !lastEndedSentence:
        sentenceIndex += 1
```

A `.paragraph` boundary does not itself increment inside the word loop because
the paragraph transition performs that increment. This prevents double advances
for paragraph-final sentence punctuation while ensuring an unterminated
paragraph still starts the next paragraph in a new sentence.

---

## Edge cases and accepted limitations

### Input and paragraph structure

- Empty input, whitespace-only input, and Markdown that strips to no words emit
  an empty array.
- LF, CRLF, and CR line endings behave identically. One newline joins prose into
  the same paragraph; one or more whitespace-only lines create a paragraph
  break. Empty paragraphs are not represented, so paragraph indices have no
  gaps.
- Markdown list items on adjacent lines remain in one paragraph after their
  markers are stripped. A blank line is required to create paragraph metadata.
- Punctuation is never emitted separately. `hello,`, `alpha—beta`, and
  `pipeline.")` each remain one display token.
- Cleanup is not part of this function. URLs, citations, OCR debris, soft-hyphen
  artifacts, and hard-wrapped prose can therefore become awkward tokens unless
  the caller runs the separate cleanup stage first.

### Boundary precedence

- Every final token of a non-empty paragraph is `.paragraph` with delay `2.8`,
  including `word`, `word.`, `Mr.`, `3.14`, and `Wait…`. Consumers cannot recover
  the weaker punctuation boundary from `boundary` alone.
- `!` and `?` win before abbreviation checks. An unusual token such as `Dr.?`
  is a sentence boundary.
- A trailing clause mark wins before an internal em/en dash because clause-end
  punctuation is checked first; both produce the same `.clause` result.
- An ellipsis classified as `.clause` still has delay `2.0`, not the ordinary
  clause delay `1.4`. Boundary kind and pacing strength are intentionally
  independent.

### Abbreviations and lookahead

- Abbreviation recognition is an exact allow-list match after stripping only
  supported surrounding quotes/brackets. Unknown forms such as `Ph.D.` and
  `Ave.` fall through to the ordinary-period rule.
- Titles always suppress a sentence break when not paragraph-final. A genuine
  sentence ending in `Dr.` followed by more text in the same paragraph is an
  accepted false negative.
- Initial/acronym recognition is case-sensitive and accepts only repeated
  uppercase-letter-plus-period pairs. `J.` and `U.S.A.` match; `j.`, `Ph.D.`,
  and `U.S` do not. A genuine sentence ending in a recognized acronym is also an
  accepted false negative.
- Context abbreviations and ellipses use only the next whitespace token in the
  same paragraph. After supported opening quotes/brackets are skipped, only an
  uppercase letter is sentence-start evidence. Lowercase text, digits, emoji,
  symbols, or an absent lookahead do not qualify.
- The capitalization heuristic uses Swift Unicode character properties, not a
  language model or locale-specific sentence segmenter. Caseless scripts and
  prose that intentionally starts lowercase cannot provide uppercase evidence.
- The supported opener/closer sets are finite. Backticks, CJK brackets, and
  other quote systems are not skipped unless Markdown preprocessing removes
  them.

### Periods, ellipses, and numbers

- Only the last significant character controls ordinary period detection.
  Internal periods in `3.14`, `example.com`, and `v1.2` do not end a sentence;
  adding a final period does.
- A closer-skipped run of two or more final periods is an ellipsis. This means
  malformed or editorial forms such as `word..` use ellipsis behavior too.
- Visual-number pacing is deliberately broad: any token containing a digit and
  an ASCII comma or period qualifies, as does any token containing at least six
  Unicode numeric characters. Dates, versions, product identifiers, and a
  punctuation-bearing token such as `item1,` may therefore receive `1.15`.
- Only ASCII `,` and `.` count as numeric separators. Locale-specific decimal or
  thousands separators are not recognized by the complexity rule.
- Long-word pacing counts Unicode letters and numbers and ignores punctuation.
  The threshold is strictly greater than eight, so eight alphanumeric
  characters remain at `1.0` and nine qualify for `1.15`.

### Dashes and punctuation coverage

- Only em dash (`—`) and en dash (`–`) are clause dashes. ASCII hyphen-minus is
  treated as ordinary punctuation, preserving hyphenated compounds.
- A dash must have an immediately adjacent letter or number on both sides.
  `alpha—beta` qualifies; `alpha — beta`, `—alpha`, `beta—`, and
  `alpha—“beta”` do not.
- Sentence recognition understands `.`, `!`, `?`, and `…`; clause recognition
  understands ASCII comma, semicolon, and colon. Other terminators such as the
  ideographic full stop are preserved but have no non-paragraph boundary.

These limitations are intentional consequences of a small deterministic word
tokenizer. Expanding them should be done with fixtures because even a seemingly
broader punctuation or abbreviation rule changes navigation, replay, pacing,
and export timing.

---

## Regression coverage

### Existing behavior that must remain green

- whitespace splitting and contiguous token indices;
- punctuation preserved in token text;
- comma, semicolon, and colon clause pacing;
- period, exclamation, and question sentence pacing;
- punctuation behind closing quotes and brackets;
- paragraph separation and paragraph-final breath;
- long-word and complex-number pacing;
- internal em/en-dash pacing;
- decimals such as `3.14` not ending a sentence;
- terminal decimals such as `3.14.` ending a sentence;
- `done. next here` remaining two sentences.

### Boundary assertions

Each fixture must assert `boundary`, `delayMultiplier`, and `sentenceIndex` where
applicable:

| Fixture | Required result |
|---|---|
| `Mr. Smith arrived.` | `Mr.` is `.none`; `arrived.` is `.paragraph` |
| `etc. this continues` | `etc.` is `.none` |
| `etc. The next sentence` | `etc.` is `.sentence`; next token advances |
| `J. K. Rowling wrote. Then left.` | initials do not split; `wrote.` does |
| `No. 5 arrived.` | `No.` does not split |
| `Jan. 3 arrived.` | `Jan.` does not split |
| `Wait… this continues` | ellipsis is `.clause` with multiplier 2.0 |
| `Wait… This restarts` | ellipsis is `.sentence` |
| `end.") Next` | closer-skipped period is `.sentence` |
| `He left. 40 remained.` | ordinary period is `.sentence` before a digit |
| `done. next here` | ordinary period remains `.sentence` before lowercase |
| `alpha beta\n\ngamma` | `beta` is `.paragraph`; `gamma` has next sentence index |
| `"Dr." Smith arrived.` | closer-stripped `"Dr."` is `.none`; `arrived.` is `.paragraph` |
| `"etc." The next sentence` | closer-stripped `"etc."` is `.sentence` before uppercase |
| `state-of-the-art model shipped.` | hyphenated term is `.none`; an ordinary hyphen is not a clause dash |
| `alpha—beta shipped.` | internal em dash makes `alpha—beta` a `.clause` |
| `The value was 3.14. Then left.` | `3.14.` is `.sentence`; a bare `3.14` would be `.none` |

As a repository audit, verify that application code does not infer pause kind
from multiplier thresholds. At this writing the app is already clean: the only
`delayMultiplier` comparisons live in `Sources/CoreChecks/main.swift`, and
`ReaderViewModel.nextGlideMultiplier()` governs resume glide, not boundaries.
Preserve this by reading the explicit `boundary` wherever pause kind is needed.

---

## Change protocol

1. Update the decision table and abbreviation/punctuation vocabulary before
   changing implementation behavior.
2. Add or revise deterministic helpers rather than embedding overlapping
   punctuation conditions in the main loop.
3. Add a matching CoreChecks fixture that asserts `boundary`,
   `delayMultiplier`, and `sentenceIndex` where applicable.
4. Audit callers for attempts to infer structure from `delayMultiplier`.
5. Run `swift build`, `swift run CoreChecks`, and the relevant Xcode build.

Keep text cleanup and phrase chunking separate from tokenizer changes so each
stage retains a deterministic contract and independently testable fixtures.
