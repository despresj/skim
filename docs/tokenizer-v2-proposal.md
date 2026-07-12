# Tokenizer v2 proposal: ledger tokenization

**Status:** implemented, 2026-07-11 (same day as proposed). `docs/tokenizer-spec.md` remains the spec
of shipped tokenizer *behavior*, which is unchanged — CoreChecks proves the ledger pipeline
field-identical to a frozen copy of the v1 tokenizer over a hand-picked corpus plus 300 seeded fuzz
texts (9,502 tokens). Evidence citations refer to [rsvp-literature-review.md](rsvp-literature-review.md).

Implementation state by migration step (§6):
1. ✅ Golden oracle: `Sources/CoreChecks/ReferenceTokenizerV1.swift` (frozen verbatim v1 copy) +
   equivalence corpus/fuzz checks in `Sources/CoreChecks/main.swift`.
2. ✅ Layers landed: `Ledger.swift` (canonical text, anchored segmentation, annotation),
   `EnglishProfile.swift` (shared vocabulary), `BoundaryPolicy.swift`, `PacePolicy.swift`,
   `PositionReconciler.swift`.
3. ✅ `Tokenizer.tokenize` is now a façade over `Ledger.tokenize(_:).readingTokens`.
4. ◐ Consumers: tokenizer + `PhraseChunker` now share one vocabulary (`EnglishProfile`).
   Deferred: `Context.proseMap` → `sourceRange` lookup (changes Threadline's displayed text —
   needs a device feel pass) and `ORP` decomposition reuse (ORP skips *any* non-letter prefix,
   not just openers; semantics intentionally untouched).
5. ✅ Persistence: `read_items` gains `tokenizer_version` / `last_char_offset` (additive ALTER
   migration for legacy files), both view models save anchors and reconcile version-mismatched
   positions via `PositionReconciler`.
6. ✅ Pace policy v1 over cues drives the projection (numbers identical); playback still consumes
   `delayMultiplier`, so floor/tier experiments are now policy bumps. The first such bump shipped
   the same day: `BoundaryPauseFloor` (sentence 0.28s / paragraph 0.40s / clause 0.18s absolute
   dwell floors, inert at ≤400 WPM) via `Pacing.secondsPerToken(wpm:multiplier:boundary:)`, adopted
   by both playback loops, `ExportTimeline`, and `ReadTimeEstimate`.

## Summary

The current tokenizer's *rules* are good — the boundary ladder is the best-supported timing policy in
the RSVP literature, and the decision table is careful and well-tested. Its *output* is the problem:
each `ReadingToken` is a **verdict** (one collapsed multiplier, one boundary, three indices) that
discards every observation the classifier made along the way — the punctuation decomposition, the
abbreviation match, the character composition, and above all the token's location in the source text.

The proposal: keep the rules, change what a token *is*. Tokenize into a **ledger of facts** —
source-anchored, decomposed, annotated words — and move boundary resolution and timing into small,
versioned, pure **policy** functions that read those facts. Today's exact behavior becomes *policy
v1*, proven equivalent against the existing CoreChecks corpus. Nothing about word ordinals, boundary
outcomes, or pacing values changes on day one; what changes is what becomes *possible* afterwards
without breaking saved positions: durable persistence, evolvable pacing, a real seam for non-English
text, structure-aware paragraphs, and the deletion of three parallel re-implementations of "strip the
quotes."

---

## 1. What v1 gets right (all preserved)

- **Deterministic, Foundation-only, regex-free, lookahead-1** (`Tokenizer.swift:41-89`). This is the
  right architecture for persistence stability, testability, and offline privacy
  (review §2J) — v2 keeps the constraint absolutely.
- **The boundary decision table** (`Tokenizer.swift:128-157`): 12 ordered rules, first match wins,
  with the title/context-abbreviation split and the capitalization tiebreak. Externally validated in
  direction (Masson 1983; Castelhano & Muter 2001; Hirotani et al. 2006). v2 re-expresses it verbatim.
- **`Boundary` as an explicit channel** (`ReadingToken.swift:6-11`) so no consumer infers structure
  from a number. v2 generalizes exactly this insight.
- **Word-based semantics** for counts, progress, persistence, exports (CLAUDE.md hard constraint).
  Untouched: v2 emits the same words in the same order with the same ordinals.

## 2. Diagnosis: verdict-tokens

Seven structural costs, all traceable to tokens carrying conclusions instead of records.

1. **Timing is fossilized into the token.** `delayMultiplier` is computed at tokenize time
   (`Tokenizer.swift:117-124`) and every consumer reads the number (`ReaderViewModel.swift:1205`,
   `MacReaderViewModel.swift:231`, `ExportTimeline.swift`, `ReadTimeEstimate.swift`,
   `PhraseChunker.swift:116` — which then *sums* it into phrase tokens, baking it in twice). Any
   pacing change — the literature-flagged absolute-time floors above ~600 WPM (review §4 row 11), a
   rare-word tier (§4 row 6), an ellipsis rethink — requires re-tokenizing everything. Note the
   existing tell: the spec must warn "never infer boundary from `delayMultiplier`" precisely because
   the multiplier is a lossy projection; `boundary` was added as a second channel to recover what the
   number destroyed. Verdict-tokens will keep needing new channels.

2. **`max()` destroys composition** (`Tokenizer.swift:123`). A 12-letter sentence-final word and
   "cat." get identical multipliers; the fact that the first was *also* long is unrecoverable.
   The ellipsis rule (clause boundary, sentence-sized pause, `Tokenizer.swift:147`) is only
   expressible because the tokenizer holds both pens — a timing exception smuggled through the
   boundary channel.

3. **No source anchoring.** Tokens carry no character range into the text they came from. Three
   costs: (a) `last_token_index` persistence breaks silently if segmentation ever changes — the
   literature review's highest-priority durability finding (§2K, §4 row 25); (b)
   `ReadingContext.proseMap` (`Context.swift:89-107`) must *re-derive* the text↔token mapping by
   reconstruction — a parallel implementation guarded by a dedicated refactor test because drift
   would corrupt Threadline highlighting; (c) the reconstruction only works because it re-joins
   tokens with single spaces, i.e. it maps into a text that never existed.

4. **Consumers re-parse the raw string.** `PhraseChunker.isLeader` re-strips openers/closers
   (`PhraseChunker.swift:133-142`, duplicating `coreToken`, `Tokenizer.swift:161-166`);
   `PhraseChunker.isEligible` re-scans characters; `ORP.pivotIndex` re-skips leading punctuation
   (`ORP.swift:23-40`). The comment at `Tokenizer.swift:10-11` ("shared with PhraseChunker … so the
   two stages can never disagree") is the coupling admitting itself: three implementations of the
   same decomposition, kept honest only by discipline.

5. **`Markdown.strip` destroys structure before tokenization** (`Tokenizer.swift:44`,
   `Markdown.swift`). Headings, list items, and blockquotes flatten into indistinguishable
   paragraphs, so the stream can never give a heading its own breath or a list its rhythm
   (review §2B; internal review P2 "source structure is flattened"). Worse for persistence: tokens
   implicitly index into the *stripped* text, which is never stored — there is currently no stable
   string a character anchor could reference.

6. **English interpretation is fused into segmentation.** The frozen abbreviation lists
   (`Tokenizer.swift:19-32`) are interpretation, but they live inside the segmenter, so "tokenizer
   v1 is an English tailoring" (UAX #29's own conformance concept) cannot be declared at any seam,
   and non-Latin scripts degrade silently instead of detectably (review §4 row 34).

7. **Random token identity.** `id: UUID = UUID()` (`ReadingToken.swift:29`) makes two identical
   tokenizations `!=` under `Equatable`, so tokens cannot be snapshot-tested by equality, cached, or
   diffed. Determinism currently holds for observable fields only.

## 3. The scheme: four layers

**Principle: record facts at tokenize time; render verdicts at read time.** Facts are stable across
product evolution; verdicts (boundaries, pauses) are versioned policies over facts.

### Layer 0 — canonical text

```swift
/// The exact string tokens index into: sanitize → TextCleanup.clean → Markdown.strip,
/// each at a pinned version. Derivable from the stored raw body + versions, so it
/// need not be persisted — only its hash and the version triple are.
public struct CanonicalText: Sendable, Equatable {
    public let text: String
    public let hash: UInt64            // TextHash.of(text)
    public let pipeline: PipelineVersion
}

public struct PipelineVersion: Sendable, Equatable, Codable {
    public let cleanup: Int            // TextCleanup rule version
    public let markdown: Int           // Markdown.strip rule version
    public let segmentation: Int       // Layer-1 version
}
```

This fixes critique 5's persistence half and defines the contract the iOS/macOS import paths must
share (today macOS cleans before storing, iOS doesn't — `MacApp/MacReaderViewModel.swift:128` vs
`App/ReaderViewModel.swift:559-578`; the canonical layer makes the divergence a type error rather
than a convention).

### Layer 1 — segmentation (versioned, declared tailoring)

Whitespace word-splitting and blank-line paragraphs, byte-for-byte as today
(`Tokenizer.swift:93-112`) — **word ordinals are the red line and do not move.** Two changes:

```swift
public struct Word: Sendable, Equatable {
    public let ordinal: Int                    // == today's tokenIndex
    public let sourceRange: Range<Int>         // UTF-16 offsets into CanonicalText.text
    public let paragraphIndex: Int
    // Decomposition, computed once (today recomputed by Tokenizer, PhraseChunker, ORP):
    public let leading: Range<Int>             // openers prefix (may be empty)
    public let core: Range<Int>                // letters/digits/word-internal marks
    public let trailing: Range<Int>            // closers + terminal punctuation run
}
```

Segmentation lives behind a seam (`enum WhitespaceSegmenter: Segmenter`) so a future UAX #29 or CJK
segmenter is a *new version*, not an edit — and version-stamped positions survive it (see §5).

### Layer 2 — annotation (facts, no decisions)

```swift
public struct WordFacts: Sendable, Equatable {
    public let terminal: Terminal              // observation of the trailing run
    public let shape: Shape
    public let lexical: LexicalClass
    public let script: ScriptClass             // latin / cjk / rtl / mixed / symbolic

    public enum Terminal: Sendable, Equatable {
        case none
        case period                            // closer-skipped '.'
        case bangOrQuestion
        case clauseMark(Character)             // , ; :
        case ellipsis                          // '…' or 2+ periods
    }
    public struct Shape: Sendable, Equatable {
        public let coreLength: Int             // letters+digits (today's coreLength)
        public let digits: Int
        public let separators: Int             // , . inside the word
        public let hasInternalDash: Bool
        public let isInitialism: Bool          // J. / U.S.A. (today's isInitialOrAcronym)
        public let startsUppercase: Bool       // first core char — the lookahead fact,
    }                                          // read from word n+1 by the boundary policy
    public enum LexicalClass: Sendable, Equatable {
        case plain
        case closedClassLeader                 // ← PhraseChunker.leaders moves here
        case titleAbbreviation                 // ← Tokenizer.titles
        case contextAbbreviation               // ← Tokenizer.contextAbbreviations
        case hostile                           // ← PhraseChunker.hostileSymbols
    }
}
```

Every field is a mechanical observation. The frozen English lists become one **locale profile**
(`EnglishProfile`) consumed at this layer — the single vocabulary Tokenizer and PhraseChunker share
by construction instead of by comment (critiques 4 and 6).

### Layer 3 — interpretation (versioned pure policies)

```swift
public enum BoundaryPolicyV1 {
    /// The 12-rule table from docs/tokenizer-spec.md, verbatim, over facts.
    /// (word n's facts + word n+1's facts + paragraph-final flag) → Boundary
    public static func boundary(_ w: Annotated, next: Annotated?, paragraphFinal: Bool) -> Boundary
}

/// Timing stops being a stored number. Tokens expose *cues*; the pacing layer
/// converts cues → seconds at read time, under a named policy version.
public struct PaceCues: Sendable, Equatable {
    public let boundary: Boundary
    public let longWord: Bool                  // shape.coreLength > 8
    public let complexNumber: Bool             // digits>0 && (separators>0 || core>=6)
    public let ellipsis: Bool                  // the current clause-with-2.0 exception
}

public enum PacePolicyV1 {
    /// Reproduces today's max() exactly: 2.8 / 2.0 / 1.4 ladder, 1.15 long/number,
    /// ellipsis always 2.0. Byte-identical output to Tokenizer v1.
    public static func multiplier(_ cues: PaceCues) -> Double
}
```

`Pacing.secondsPerToken` gains an overload taking `PaceCues` + `SpeedBand`; policy v1 calls the
multiplier derivation. A future v2 can add absolute-time floors ("a sentence pause is
`max(2.0 × base, 300ms)`") — the literature-flagged fix for pauses that shrink below the ~90 ms
attentional-blink recovery threshold at high bands — as a *policy bump*, with exports
(`ExportTimeline`), estimates (`ReadTimeEstimate`), and both readers moving in lockstep because they
consume the same policy. Nothing persisted changes: no multiplier is ever stored (verified: the only
consumers are the two playback loops and the export/estimate paths).

Sentence indices are derived here too (they depend on boundaries), by the same
advance rules as today (`Tokenizer.swift:75-85`).

### The assembled token

```swift
public struct LedgerToken: Identifiable, Sendable, Equatable {
    public let word: Word                      // ordinal, ranges, decomposition
    public let facts: WordFacts
    public let boundary: Boundary              // resolved by BoundaryPolicyV1
    public let sentenceIndex: Int
    public var id: Int { word.ordinal }        // deterministic identity (critique 7)
    public var text: Substring { /* canonical[word.sourceRange] */ }
}
```

`ReadingToken` remains as a **projection** during migration:
`LegacyProjection.readingTokens(canonical:)` produces today's exact array (modulo `UUID`), so every
existing consumer and all ~110 tokenizer assertions in CoreChecks keep passing before any consumer
migrates.

## 4. What each critique becomes

| # | Today | Under the ledger |
|---|---|---|
| 1 | Pacing changes require re-tokenizing | Pacing = versioned policy over cues; tokens untouched |
| 2 | `max()` loses long+boundary composition | Cues carry both; v1 derivation reproduces `max()`, later policies can do better |
| 3 | No source anchor; proseMap reconstructs | `sourceRange` is ground truth; `proseMap` becomes a lookup; persistence gains `(hash, versions, ordinal, charOffset)` |
| 4 | PhraseChunker/ORP re-parse strings | They read `facts.lexical`, `word.leading/core/trailing` — one decomposition, computed once |
| 5 | Markdown flattens structure pre-tokenizer | Canonical layer pins the text; `Markdown` can later emit `Break(kind: .heading/.listItem/…)` as a segmentation-version bump |
| 6 | English lists fused into segmenter | `EnglishProfile` at the annotation seam; script facts enable detect-and-degrade for non-Latin paste |
| 7 | Random UUID identity | `id = ordinal`; tokenization is value-equal and snapshot-testable |

## 5. Persistence: the durable position

With ranges and versions in hand, the review's §2K model lands almost for free:

```
read_items += tokenizer_version INTEGER NOT NULL DEFAULT 1,
              last_char_offset INTEGER NOT NULL DEFAULT -1   -- start of last word, canonical UTF-16
```

Resume logic: versions match → use `last_token_index` (today's path, unchanged). Versions differ →
re-derive the ordinal from `last_char_offset` against the re-tokenized canonical text (nearest word
start at/before the offset); hash mismatch → proportional fallback. Every future segmentation change
— UAX #29, CJK, structure-aware breaks — stops being a breaking change. `PhraseToken.wordRange`
already keeps phrase display persistence-safe on top of this; nothing there moves.

## 6. Migration plan (each step green before the next)

1. **Golden corpus lock.** Add a CoreChecks pass that snapshots `Tokenizer.tokenize` output (all
   fields except `id`) across the existing fixture corpus plus the TextCleanup fixtures — the
   equivalence oracle.
2. **Land layers 0–3 unused.** New files (`CanonicalText`, `Segmentation`, `Annotation`,
   `BoundaryPolicy`, `PacePolicy`), plus `LegacyProjection`. CoreChecks: projection output ==
   golden snapshots, and all existing tokenizer assertions re-run against the projection.
3. **Swap `Tokenizer.tokenize` internals** to call the ledger + projection. Public API, outputs, and
   every consumer unchanged. This is the riskiest step and it is fully oracle-covered.
4. **Migrate consumers off re-parsing** (independent, any order): `PhraseChunker` reads
   `facts.lexical`/`shape`; `ORP`/`PivotFit` read the decomposition; `Context.proseMap` reads
   `sourceRange` (its reconstruction path and refactor-guard test retire).
5. **Persistence columns + re-derivation** (§5), with CoreChecks covering version-mismatch resume.
6. **Pacing to cues** behind `PacePolicyV1` (identical numbers), unlocking floor/tier experiments as
   future policy versions gated on the literature-review experiments (E3, §4 row 11).

Steps 1–3 are the proposal's core and are pure refactor; 4–6 are the payoff and can each ship alone.

## 7. What deliberately does not change

- Whitespace segmentation semantics, word ordinals, word counts, progress, exports — the CLAUDE.md
  word-semantics constraint is the design's spine.
- The 12-rule boundary table's outcomes, the 1.15/1.4/2.0/2.8 values, max-composition — at policy v1,
  byte-identical.
- Determinism, Foundation-only, no `NaturalLanguage`, no regex in tokenization, lookahead-1.
- The ban on inferring structure from timing — *strengthened*: timing is now derived from structure
  and never stored at all.
- English-only support — now *declared* (a UAX #29-style tailoring) instead of implicit, with script
  facts enabling honest degradation.

## 8. Alternatives considered and rejected

- **Adopt UAX #29 segmentation now.** Correctness win for emoji/ZWJ/combining sequences, but it
  renumbers ordinals — catastrophic before position versioning exists — and drags in large property
  tables for content no current import path produces. Right move: versioning first (§5), UAX #29 as
  a possible segmenter v2 behind the Layer-1 seam.
- **`NLTokenizer` / NaturalLanguage.** Locale-sensitive and OS-version-sensitive output is exactly
  the persistence poison the determinism constraint exists to prevent. Rejected on constraint.
- **Punkt-style learned sentence detection.** The accuracy gain on open-class abbreviations is real
  (Kiss & Strunk 2006: 98.7%), but Skim's failure cost is a mistimed pause, not data loss, and
  trained state breaks reproducibility. The annotation seam captures the cheap 80%: locale profiles
  are pluggable, testable frozen lists.
- **Character-canonical stream (words as derived spans).** Maximal durability, but it inverts every
  consumer and demotes word ordinals to derived data. The same durability arrives by *adding* ranges
  to word tokens. Rejected as inversion without payoff.
- **Splitting punctuation into separate tokens** (classic NLP tokenization). Breaks word-count
  semantics and every word-based invariant downstream. Rejected on the hard constraint.

## 9. Open questions

1. UTF-16 vs Unicode-scalar offsets for `sourceRange` — UTF-16 matches `NSRange`/Threadline today;
   scalars are encoding-stable if the store ever syncs across platforms. Lean UTF-16 (matches
   `Context.proseMap` and `UITextView`), document the choice.
2. Should `Break` records (paragraph, future heading/list) be tokens in the stream or side metadata?
   Lean side metadata keyed by ordinal, to keep "token = word" inviolate.
3. Dropping the UUID requires a quick audit of SwiftUI `ForEach`/`Identifiable` uses (none found in
   the reading path; `ContextStrip` windows iterate by index) — verify on device before step 3.
4. Does `CanonicalText` ever need persisting (vs re-deriving from raw body + versions)? Re-derive,
   unless profiling shows tokenize-on-resume latency matters for very large pastes.

## 10. Cost

Steps 1–3: roughly 500–700 new core lines plus the golden-corpus harness, no behavior change, fully
oracle-tested. Steps 4–6: net-negative consumer code (three re-parsers deleted), one two-column
schema addition. The recurring dividend: every future pacing, chunking, structure, or language
decision stops touching the token stream and starts being a versioned policy — which is what lets
saved positions live forever.
