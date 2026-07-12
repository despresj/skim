# RSVP Reader Research Review

**Reviewed:** 2026-07-04  
**Scope:** Product and implementation material in this repository only. No external literature review was performed.

> **Superseded for external evidence (2026-07-11):** the peer-reviewed literature review this document
> called for now exists at [rsvp-literature-review.md](rsvp-literature-review.md), with machine-readable
> citations in [rsvp-literature-review.json](rsvp-literature-review.json). It verifies or corrects each
> claim in the evidence-status table below (see its §5 product-claims audit and Appendix). This file
> remains the internal product-gap audit.

## Executive summary

Skim has a coherent thesis: RSVP is most useful as an external cadence and attention aid, not as a promise of superhuman reading speed. The product already addresses several known failure modes identified in its own documents—loss of context, difficult recovery, robotic pacing, control overload, interruption, and uncertainty about comprehension.

The central weakness is evidence quality. The repository contains product reasoning, specifications, and several quantitative claims, but no bibliography, linked studies, interview notes, usability reports, experiment results, or usage data. Statements about physiological limits, regression rates, fatigue, preference, phrase reading, and ADHD accommodations should therefore be treated as hypotheses until their sources are restored or the claims are tested.

The highest-priority product gaps are:

1. Phrase-level presentation is still missing, despite being the main proposed answer to isolated-word churn.
2. The text-cleanup engine exists but is not wired into the production import pipeline.
3. The 300–1,000 WPM range conflicts with the repo's own comfort-first framing and claimed 500–600 WPM sustainable ceiling.
4. Comprehension checks are promising but unvalidated, BYOK-only, vulnerable to bad answer keys, and primarily measure immediate recall.
5. There is no documented real-device user research showing that Skim improves completion, comprehension, comfort, or repeat use relative to ordinary reading.

## What the repository currently establishes

### 1. The strongest product framing is attention, not speed

The product philosophy argues that the burden being removed is **self-pacing under distraction**. Skim supplies cadence while the reader supplies attention. This is more defensible and differentiated than a generic “read 3× faster” claim, and it aligns with the repeated design choice to favor calm completion over performance metrics.

Implications:

- Market the product around finishing, focus, and being carried through text.
- Treat increased speed as a possible outcome, not the primary promise.
- Avoid leaderboards, streaks, public reading totals, and speed-first onboarding.
- Validate whether external pacing actually helps the proposed audiences rather than assuming it does.

Primary internal sources: [product philosophy](docs/skim-product-philosophy.md), [original product spec](rsvp_casual_reader_spec.md), and [risk register](docs/dragons.md).

### 2. Recovery is a prerequisite, not an accessory

The repo correctly identifies RSVP's removal of regressions and parafoveal context as a core cost. A reader who misses one unit can lose the thread quickly. Skim's response is well aligned with that problem:

- release or tap to pause;
- paused Threadline with surrounding prose;
- flick left to replay semantically by sentence;
- flick right to skip a sentence;
- a brief back-step and eased cadence after a meaningful pause;
- ordinary scrolling and scrubbing while parked.

This is one of the product's strongest areas. The remaining question is empirical: which recovery mechanism do users discover, trust, and use under real reading conditions?

Primary internal sources: [original product spec](rsvp_casual_reader_spec.md), [full-surface design](docs/full-surface-and-themes-spec.md), and [pleasure pass](docs/superpowers/specs/2026-07-02-pleasure-pass-design.md).

### 3. Rhythm matters more than uniform WPM

The tokenizer and playback engine already vary timing for punctuation, paragraphs, long words, and visually complex numbers. Paragraph transitions also receive a visual breath. This addresses the repo's concern that fixed-rate word flashing feels robotic.

However, the current pacing model is still mostly mechanical. It does not account for lexical rarity, syntax, semantic density, ambiguity, list structure, code, formulas, or individual comprehension. Those are explicitly discussed as important, but they are not implemented or validated.

Primary internal sources: [tokenizer specification](docs/tokenizer-spec.md), [pacing implementation](Sources/SkimCore/Pacing.swift), and [risk register](docs/dragons.md).

### 4. Phrase presentation is the most important unfinished reading capability

The product materials repeatedly propose short phrases as a way to reduce visual churn and preserve meaning. The planned design is sensible: phrases must not cross semantic boundaries, total reading time must remain honest, and hostile content should fall back locally to words.

What exists today is the word-token foundation and explicit clause, sentence, and paragraph boundaries. There is no final chunking specification, phrase tokenizer, phrase pivot strategy, production rendering, or device validation. Until this is tested, “phrase reading will improve comfort or comprehension” remains a hypothesis rather than a result.

Primary internal sources: [roadmap](docs/ROADMAP.md), [trance-pass record](docs/trance-pass-spec.md), and [tokenizer specification](docs/tokenizer-spec.md).

### 5. Input friction is strategically important

The clipboard-first wedge is coherent: copied text is available across apps and requires no account or library setup. Deep links and text-file imports extend this path. The product also preserves active reads when the clipboard changes, avoiding an interruption during reading.

The remaining input problem is content quality and reach. Real copied articles contain navigation, URLs, citations, captions, and broken line wrapping. The deterministic cleanup engine addresses this conservatively and records its mutations, but production loading still calls the tokenizer directly. Native Share extension, Safari extraction, and PDF extraction remain deferred.

Primary internal sources: [text-cleanup specification](docs/text-cleanup-spec.md), [roadmap](docs/ROADMAP.md), and [ReaderViewModel](App/ReaderViewModel.swift).

### 6. Comprehension proof is central but not yet proven

The product philosophy proposes a repeat-use loop of **doubt → proof → escalation**: a reader completes a check, gains trust, and attempts harder material later. The shipped optional comprehension flow supports this thesis with grounded questions, answer validation, a dispute affordance, and non-punitive guidance.

Important limitations are already acknowledged internally:

- generated answer keys can be wrong;
- an immediate quiz partly measures short-term recall, not durable comprehension;
- pre-generation can upload abandoned text and spend the user's money;
- BYOK setup creates substantial friction and selection bias;
- no evidence in the repo shows that checks increase trust, retention, or willingness to read harder material.

The check should be treated as an experiment, not yet as validated proof that RSVP works.

Primary internal source: [comprehension-check design](docs/superpowers/specs/2026-06-25-comprehension-checks-design.md).

## Research claims and evidence status

| Claim found in the repo | Repository evidence | Status |
|---|---|---|
| Sustainable reading is capped around 500–600 WPM. | Asserted in `docs/dragons.md`; no citation or study details. | Unverified external claim |
| Readers regress 10–15% of the time in normal reading. | Asserted in `docs/dragons.md`; no citation. | Unverified external claim |
| RSVP reduces parafoveal preview and regressions. | Asserted in the risk register and reflected in recovery design; no cited evidence. | Plausible, uncited |
| RSVP can feel more demanding and reduce blinking. | Asserted in `docs/dragons.md`; no citation or product measurement. | Unverified external claim |
| Phrase chunks improve RSVP processing. | Product hypothesis; phrase mode is not implemented or tested. | Unvalidated product hypothesis |
| ORP anchoring improves recognition and visual stability. | Deterministic implementation and checks exist; no comparative user evidence. | Implemented hypothesis |
| Punctuation-aware pacing improves rhythm or comprehension. | Implemented and mechanically tested; no human outcome study. | Implemented hypothesis |
| External pacing helps people with ADHD or weak sustained attention. | Proposed positioning in product philosophy; no interviews or accessibility study. | High-risk positioning hypothesis |
| Comprehension checks build trust and repeat use. | Feature exists; no experiment or retention evidence. | Core growth hypothesis, unvalidated |
| Clipboard-first input gets users reading in under two seconds. | Designed for and implemented; no measured task-time report. | Testable, not measured |

## Product gap analysis

### P0 — gaps blocking confidence in the core experience

#### Phrase reading is absent

The planned default experience and the current product differ at the reading-unit level. Complete a focused phrase specification, implement it behind an internal research switch, and compare it with word mode before making it the default. Test at least news, fiction, dense email, legal/technical prose, lists, names, numbers, and code-adjacent text.

#### Cleanup is not in the production pipeline

`TextCleanup.clean` is implemented and tested, but fresh loads and resumes still tokenize stored text directly. This leaves the exact “RSVP potholes” the cleanup work was intended to remove. Integration also needs a policy for whether raw, cleaned, or both forms are persisted and shown in review/export.

#### The speed model contradicts the stated research and philosophy

The original spec recommends a casual default near 300 WPM and a top “Blast” band around 650 WPM. Current code defaults to 400 WPM, bottoms out at 300, reaches 1,000, uses 25-WPM steps, and visibly labels exact WPM. This conflicts with both the asserted 500–600 WPM sustainable ceiling and the doctrine that exact speed should remain secondary.

This does not prove the implementation is wrong, but it demands testing. At minimum, determine whether 300 WPM is too fast for first-time or dense-text users and whether 650–1,000 WPM has any product value beyond demonstration.

#### There is no outcome validation

Core checks validate deterministic software behavior, not reading outcomes. The repository contains no study comparing Skim with a normal scroll reader on:

- main-idea and inference comprehension;
- delayed recall;
- completion rate;
- time on task;
- perceived effort, comfort, anxiety, and fatigue;
- recovery frequency and recovery success;
- willingness to use the product again.

Without this, the team can show that the engine behaves as designed but not that the design helps readers.

### P1 — gaps likely to limit adoption or trust

#### Comprehension checks have high setup and validity costs

BYOK means the users who can test the central trust loop are unusually technical and motivated. Bad generated questions can reduce trust rather than build it. A research build should include a small, human-authored corpus and fixed questions so the reading method can be evaluated separately from model quality and API-key friction.

#### First-use teaching is incomplete

There is a one-time gesture coaching overlay, but the roadmap's guided sample read is not implemented. The open question is whether users can discover hold, Cruise, speed steering, replay, and Threadline without instruction overload. Gesture discoverability should be observed, not inferred from the gestures' physical metaphors.

#### Accessibility scope is undefined

RSVP can conflict with several needs even when the rest of the app is accessible. The repo does not document research or acceptance criteria for:

- low vision and required text sizes;
- dyslexia and cognitive accessibility;
- vestibular sensitivity or motion reduction;
- attention disorders;
- switch control and motor limitations;
- VoiceOver, which is structurally at odds with rapid visual presentation;
- color-vision differences and pivot emphasis without color.

The product should state who RSVP is and is not suitable for, then test alternatives or graceful fallbacks where possible.

#### Language and content-domain support is English-centric

Abbreviation tables, capitalization heuristics, whitespace tokenization, ORP placement, and phrase plans assume English prose. German compounds, non-Latin scripts, languages without whitespace word boundaries, bidirectional text, math, code, and legal citations are not covered. Input should either detect unsupported content and degrade safely or set explicit support boundaries.

#### Import reach remains narrow

Clipboard, deep links, and text files work, but a native Share extension and article extraction would remove repeated copy/paste friction. PDF extraction needs separate research because reading order, headers, footnotes, formulas, and tables can make a linear RSVP stream misleading.

### P2 — gaps that matter after the core is validated

#### Personalization is configuration-based rather than outcome-based

The reader can choose speed, hand, theme, and Cruise behavior, but the system does not learn which pace works for a person or content type. Adaptive pacing is mentioned but has no safe model, input signals, or success definition. Any adaptation must remain legible and controllable; invisible speed changes can feel erratic or paternalistic.

#### Local research instrumentation is missing

The philosophy correctly rejects surveillance-heavy analytics and performance dashboards. That does not preclude privacy-preserving research instrumentation. A consented research build could record local or opt-in aggregate events such as pauses, replays, speed changes, abandonment point, completion, and check disputes. Today, product assumptions cannot be evaluated systematically from the app.

#### Source structure is flattened

Headings, lists, block quotes, tables, links, footnotes, and emphasis carry meaning. Markdown stripping and whitespace tokenization largely flatten them. The pacing model recognizes paragraph boundaries but not richer document structure. Before adding extraction sources, define which structures must survive into the reading stream and how they should sound visually.

## Yet to be discovered

These are the highest-value unanswered research questions.

### User and job

1. For whom is externally paced reading a repeated need rather than a novelty?
2. Which job wins: finishing despite distraction, reading one-handed, reading faster, reducing scrolling, or maintaining focus?
3. Which content types create the strongest repeat use, and which should never be RSVP'd?
4. Does ADHD-oriented positioning reflect user experience and clinical/accessibility guidance, or only a plausible narrative?

### Reading efficacy

5. At equal reading time, how do word RSVP, phrase RSVP, and ordinary scrolling compare on main idea, inference, detail recall, and delayed recall?
6. What speed range maximizes comprehension-adjusted throughput for first-time and experienced users?
7. Does ORP highlighting materially improve recognition or comfort compared with centered unhighlighted text?
8. Which pacing cues matter most: punctuation, paragraph breath, word length, number complexity, syntax, or rarity?
9. Does phrase presentation reduce fatigue and replay behavior, or does chunking introduce new parsing errors?

### Comfort and control

10. How long can people comfortably use RSVP before fatigue, eye strain, blink suppression, or irritation appears?
11. Are hold-to-read and whole-surface steering comfortable in bed, on a couch, standing, and walking?
12. Which recovery path is fastest and most trusted: sentence replay, pause context, scrub, or ordinary-text fallback?
13. Does exact WPM increase confidence or create performance pressure?
14. Does the 1,000-WPM ceiling encourage harmful expectations or serve a legitimate skimming/demo use case?

### Trust and retention

15. Do comprehension checks increase trust, or do they make a calm reader feel like school?
16. Is immediate quiz performance correlated with next-day understanding or only short-term recall?
17. Do users escalate to harder material after successful checks, as the product loop predicts?
18. How often do generated questions or answer keys fail, and how damaging is one false “wrong” verdict?
19. Does a human-authored check produce a different trust effect from an AI-generated check?

### Product mechanics

20. What is the best default speed by content type and user experience level?
21. What phrase-chunking error rate is tolerable before word mode is preferable?
22. Can content difficulty be detected reliably enough to alter pacing without surprising the reader?
23. Which source structures must be preserved for a linear stream to remain faithful?
24. How much does clipboard cleanup improve completion and comfort, and how often does it remove meaningful content?
25. Can onboarding teach the gesture model in one read without delaying time to value?

## Recommended research sequence

1. **Restore the evidence trail.** Add citations for every quantitative or physiological claim in `docs/dragons.md`. Downgrade or remove claims whose sources cannot be recovered.
2. **Establish a baseline study.** Compare the current word reader with ordinary scrolling using a fixed corpus and human-authored comprehension questions. Measure time, comprehension, completion, comfort, and intended reuse.
3. **Run qualitative device sessions.** Observe 8–12 target users reading in realistic postures. Focus on gesture discovery, missed-word recovery, speed selection, fatigue, and the point at which they stop trusting the stream.
4. **Prototype phrase mode as an experiment.** Compare word and phrase conditions on the same outcomes. Review every chunking failure before selecting a default.
5. **Validate the trust loop independently.** First use fixed human-authored questions; then introduce generated questions to isolate model-quality effects.
6. **Test longitudinal value.** A two-week diary or instrumented beta should answer whether people return, what they read, whether they finish, and whether successful checks lead to harder material.

Suggested primary metrics:

- comprehension-adjusted throughput: comprehension score × words per minute;
- completion rate for texts intentionally started;
- successful recovery rate after a self-reported miss;
- perceived effort and visual comfort;
- next-day recall on a small subset;
- repeat use over 7 and 14 days;
- trust in understanding, measured before and after objective feedback.

## Documentation gaps found during review

- `docs/dragons.md` says its risks are backed by research, but its citations are absent.
- No dedicated research directory, bibliography, interview archive, test protocol, or findings log exists.
- Historical product specs mix user problems, design decisions, and factual claims without labeling their evidence level.
- Several docs refer to `docs/ROADMAP.md`; it currently exists as an untracked working-tree file and should be committed if it is the declared backlog authority.
- README and documentation claims should be rechecked after cleanup and phrase work so “current,” “planned,” and “historical” behavior stay distinct.

## Decision summary

Continue investing in recovery, calm interaction, and semantic rhythm; those choices directly address RSVP's most credible weaknesses. Do not make stronger claims about comprehension, ADHD support, physiological limits, or superior reading performance until sources or product studies support them. The next major product bet should be phrase reading, but the next research action should be a baseline human study—otherwise phrase mode will be tuned against intuition rather than measurable reading outcomes.
