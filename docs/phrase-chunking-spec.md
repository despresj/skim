# Phrase chunking specification

## Scope

This document defines `PhraseChunker.chunk(_:)`, the deterministic grouping
stage that turns the word tokens of
[`tokenizer-spec.md`](tokenizer-spec.md) into phrase units for the reading
surface. It covers:

- the phrase data model and its word-range bookkeeping;
- the exact grouping rules and their evaluation order;
- the frozen leader (function-word) vocabulary;
- phrase-eligibility (hostile-input degradation) rules;
- the word and character budgets;
- invariants that every output must satisfy.

It does not define word tokenization, text cleanup, phrase-aware pivot
calculation, rendering, persistence migration, or application adoption. Those
are separate stages; adoption of phrase tokens by the reader and exporters is
its own deployable change per the roadmap.

**Status:** implemented in core. `PhraseChunker` is pure Foundation-only Swift
with no `NaturalLanguage`, regular expressions, locale-sensitive segmentation,
or probabilistic rules. It is not yet consumed by the app; word tokens remain
the production reading unit until the adoption change lands.

---

## Why phrases

The philosophy commits Skim to pacing as rhythm: the instrument reads *with*
the meaning. Isolated function words — `the`, `of`, `a`, `to` — carry almost no
meaning on their own, yet in word mode each occupies a full cadence slot. That
is visual churn without comprehension. Grouping unstressed function words with
the content word they lead into reduces churn while leaving honest reading
time untouched: a phrase holds the screen exactly as long as its member words
would have held it in sequence.

Phrase chunking is therefore a display-unit decision, not a pacing decision
and not a comprehension shortcut. Nothing is skipped, summarized, or
reordered.

---

## Contract

`PhraseChunker.chunk(_:)` takes the `[ReadingToken]` array produced by
`Tokenizer.tokenize(_:)` and returns `[PhraseToken]` such that:

- every word token belongs to exactly one phrase, in order (the phrase word
  ranges partition the input contiguously);
- `text` is the member words joined by a single space, unchanged;
- `delayMultiplier` is the exact sum of the member multipliers, so total paced
  duration is identical to the word stream;
- `boundary` is the last member's boundary;
- `sentenceIndex` and `paragraphIndex` are shared by all members (guaranteed
  because a phrase never crosses a boundary);
- `phraseIndex` is contiguous and zero-based;
- `wordRange` is the half-open range of member `tokenIndex` values, preserving
  word-based semantics for counts, progress, persistence, and exports;
- empty input produces an empty array.

All constants below are product decisions, not settings. Phrase reading shipped
(2026-07-11) as a single opt-in toggle on iPhone — off by default, no length
knobs, no per-chunk configuration. The word stream remains the canonical model:
the toggle changes only the display unit, and the phrase pivot is the standard
length-bucketed ORP of the joined text, so a one-word phrase is pixel-identical
to word mode. Display timing is **sentence-honest** rather than per-phrase-exact
(`PhrasePacing`): within every sentence the total display time equals the word
stream's exactly, but lone words are raised to a minimum hold (1.4× base) funded
proportionally by the sentence's longer phrases — donors keep ≥70% of their
natural time and never drop below their boundary word's own duration. The
`PhraseToken.delayMultiplier` sum contract is unchanged; `PhrasePacing` is a
display-rhythm layer above it. Multi-word units render with phrase ink (leaders
at 70%, content word full, no accented letter) and arrive on an ~80ms crossfade
(hard cut under Reduce Motion and in word mode).

---

## Data model

```swift
public struct PhraseToken: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let text: String            // members joined by one space
    public let delayMultiplier: Double // exact sum of member multipliers
    public let sentenceIndex: Int      // shared by all members
    public let paragraphIndex: Int     // shared by all members
    public let phraseIndex: Int        // contiguous, zero-based
    public let wordRange: Range<Int>   // member tokenIndex values
    public let boundary: Boundary      // last member's boundary
}
```

`delayMultiplier` on a phrase routinely exceeds the sentence pause (three
ordinary words sum to `3.0`). As the tokenizer spec already requires, no
consumer may infer boundary kind from the multiplier; read `boundary`.

---

## Grouping algorithm

Chunking is a single greedy left-to-right pass. Each unconsumed word starts a
phrase. The phrase is then extended one word at a time while **all** of the
following hold, evaluated in this order:

| # | Condition |
|---:|---|
| 1 | the phrase currently holds fewer than `maxWordsPerPhrase` (3) words |
| 2 | the current last word's `boundary` is `.none` |
| 3 | the current last word is a **leader** (see vocabulary below) |
| 4 | a next word exists |
| 5 | the next word is **phrase-eligible** (see below) |
| 6 | the joined text including one joining space stays within `maxPhraseCharacters` (16) |

When any condition fails, the phrase is emitted and the next word starts a new
phrase.

Consequences of this rule set:

- Content words never merge with each other. `brown fox` stays two units;
  only a leader pulls the following word in.
- Leader chains group naturally: `of the sea` is one phrase because `of` and
  `the` are both leaders.
- A phrase may *end* on a leader when the chain is cut by a boundary, budget,
  or hostile next word (`of the` before `3.14159`). Degradation is local and
  predictable.
- Condition 2 means a phrase can absorb its final boundary word (`we adapt.`)
  but never cross a clause, sentence, or paragraph boundary. Paragraph
  transitions are always phrase breaks because paragraph-final tokens carry
  `.paragraph`.
- The boundary word's pause rides along in the sum (`we adapt.` at paragraph
  end is `1.0 + 2.8 = 3.8`).

### Budgets

| Constant | Value | Rationale |
|---|---:|---|
| `maxWordsPerPhrase` | 3 | one comfortable fixation group; beyond three words a unit reads as a line, not a glance |
| `maxPhraseCharacters` | 16 | keeps the unit inside the iPhone safe margins at the base reading size in the common case, so `PivotFitSolver` shrink stays the exception |

Character counting uses Swift `Character` counts of the joined display text,
punctuation included.

---

## Leader vocabulary

A word is a leader when its core — the token stripped of the tokenizer's
surrounding opener/closer quotes and brackets, then lowercased — exactly
matches an entry below. Any other remaining punctuation (a trailing comma, an
internal apostrophe or dash) defeats the match; in the trailing-punctuation
case the word usually carries a boundary and could not extend anyway.

Articles and determiners:

```text
a an the this these those each every some any no all both
```

Conjunctions and subordinators:

```text
and or but nor so yet if as than that because while when
where though once until unless
```

Prepositions:

```text
of in on at to by for with from into onto over under about
above below across after before behind between beyond during
through toward towards upon within without near off out up
down per via
```

Pronouns and possessives:

```text
i you he she it we they me him her us them my your his its
our their
```

Auxiliaries and negation:

```text
am is are was were be been being do does did has have had
will would shall should can could may might must not
```

Interrogatives, locatives, and connectives:

```text
there here then who whom whose which what how why
```

The list is frozen: additions or removals follow the change protocol below,
with fixtures, because every entry changes grouping shape across all content.

---

## Phrase eligibility

Phrase reading must degrade toward word units on dense or code-like input. A
word is **phrase-eligible** when all of the following hold:

- it contains at least one Unicode letter;
- it contains no Unicode digit;
- it contains none of the code/URL symbols:

```text
/ \ _ = + * # @ & % $ ^ ~ | < > `
```

An ineligible word never joins a phrase — it cannot be appended (condition 5),
and it cannot extend (it is never a leader, since every leader is purely
alphabetic). It therefore always stands alone, exactly as in word mode, with
its own tokenizer pacing. Numbers, decimals, versions, identifiers, URLs
surviving cleanup, bare dashes, and symbol runs all take this path.

Hyphenated compounds (`state-of-the-art`) and em-dash words (`alpha—beta`)
remain eligible as tails; the em-dash word carries a clause boundary, so it
can only end a phrase.

---

## Worked examples

`The quick brown fox jumped over the lazy dog.`

| Phrase | Why | Boundary | Multiplier |
|---|---|---|---:|
| `The quick` | leader `The` pulls in `quick`; `quick` is not a leader | `.none` | 2.0 |
| `brown` | content word, no leader before it | `.none` | 1.0 |
| `fox` | content word | `.none` | 1.0 |
| `jumped` | content word | `.none` | 1.0 |
| `over the lazy` | leader chain, capped at three words | `.none` | 3.0 |
| `dog.` | paragraph-final token, absorbs nothing | `.paragraph` | 2.8 |

`He said, in time, we adapt.`

| Phrase | Boundary | Multiplier |
|---|---|---:|
| `He said,` | `.clause` | 2.4 |
| `in time,` | `.clause` | 2.4 |
| `we adapt.` | `.paragraph` | 3.8 |

`Pi is 3.14159 forever… almost.`

| Phrase | Why | Boundary | Multiplier |
|---|---|---|---:|
| `Pi` | not a leader | `.none` | 1.0 |
| `is` | leader, but next word is ineligible | `.none` | 1.0 |
| `3.14159` | ineligible (digits), complex-number pacing | `.none` | 1.15 |
| `forever…` | ellipsis before lowercase | `.clause` | 2.0 |
| `almost.` | paragraph-final | `.paragraph` | 2.8 |

---

## Invariants

Every output must satisfy, for any input:

1. **Partition.** Phrase `wordRange`s are contiguous, non-overlapping, start
   at the first token, and end at the last.
2. **Reconstruction.** Each phrase `text` equals its member texts joined by
   one space; no character is added, removed, or reordered.
3. **Duration.** The sum of phrase multipliers equals the sum of word
   multipliers (float-tolerant comparison in checks; the implementation sums
   the same values once).
4. **Boundary containment.** Every non-final member has `boundary == .none`;
   the phrase boundary is the final member's boundary.
5. **Index coherence.** All members share the phrase's `sentenceIndex` and
   `paragraphIndex`; `phraseIndex` is contiguous from zero.
6. **Budget.** No phrase exceeds three words; no multi-word phrase exceeds 16
   characters. (A single word longer than 16 characters still forms its own
   phrase — the budget limits joining, never splits a word.)

---

## Accepted limitations

- The leader vocabulary is English. Other languages degrade to word-per-phrase
  display, which is the shipped behavior today, not a regression.
- Leader matching is exact after opener/closer stripping. Contractions
  (`don't`, `it's`) are not leaders and read as content words.
- Grouping is syntax-blind beyond the leader rule: no noun-phrase detection,
  no phrasal-verb list, no frequency model. `picked up` stays two units. This
  is deliberate — a wrong merge shatters meaning, while a missed merge merely
  keeps word-mode behavior.
- A phrase ending in a stranded leader (`of the` before an ineligible word)
  is accepted; it reads as a natural lead-in beat.
- Character budgeting counts characters, not rendered width. `PivotFitSolver`
  remains the safety net for wide glyphs.

---

## Regression coverage

CoreChecks must assert, at minimum:

- the worked examples above, including phrase texts, boundaries, and
  multipliers;
- leader chains and the three-word cap (`it to the sea`);
- the character budget refusing a join (`with extraordinary`);
- hostile degradation for digits, symbols, and letterless tokens;
- opener-stripped leader matching (`"the end."`);
- paragraph separation producing distinct phrase paragraph indices;
- empty input;
- an invariant sweep (partition, reconstruction, duration, boundary
  containment, index coherence, budgets) over a corpus of realistic
  multi-paragraph texts.

---

## Change protocol

1. Update this document's rule table, vocabulary, or budgets before changing
   implementation behavior.
2. Add or revise deterministic helpers rather than embedding overlapping
   conditions in the grouping loop.
3. Add matching CoreChecks fixtures for both new groupings and intentional
   non-groupings.
4. Keep the tokenizer's word-token contract untouched; chunking consumes it
   and must never feed back into it.
5. Run `swift build`, `swift run CoreChecks`, and the relevant Xcode build.

Reader and exporter adoption — phrase-aware pivot calculation, rendering, and
word-ordinal migration for progress and persistence — is specified and shipped
as its own change, with physical-device feel verification, per the roadmap.
