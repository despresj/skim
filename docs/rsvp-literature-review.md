# RSVP Reading Systems: A Literature Review Grounded in the Skim Codebase

**Date:** 2026-07-11
**Scope:** Peer-reviewed research on Rapid Serial Visual Presentation as a reading method and product architecture — presentation, timing, comprehension, navigation, interaction, adaptation, accessibility, and persistence — connected to the current implementation of Skim (iOS + macOS). Supersedes the external-evidence gap identified in [docs/research-review.md](research-review.md), which audited internal materials only.

**Method.** The repository was inspected first (all pipeline, timing, navigation, persistence, UI, and test code, with file:line references throughout), then a fan-out literature search was run across eight research areas. 50 sources were individually verified against live publisher/PubMed/ACM records; bibliographic details absent from those records are omitted rather than guessed. Twelve load-bearing empirical claims were additionally stress-tested by paired adversarial fact-checkers instructed to refute them; two were corrected as a result (noted in the Appendix). Machine-readable citations: [rsvp-literature-review.json](rsvp-literature-review.json) (CSL-JSON). Research notes and raw annotation records are kept outside the repository.

**Evidence vocabulary** used for every conclusion: **strong evidence** (replicated, well-powered, or causal designs), **moderate evidence** (solid single studies), **weak evidence** (small-N, indirect, or unpublished details), **mixed evidence** (conflicting results), **engineering inference** (follows from established mechanism or standards, not tested), **product hypothesis** (plausible, untested), **unknown**. Displayed words per minute is never treated as a reading outcome; speed, immediate comprehension, delayed recall, inference, comfort, fatigue, and preference are assessed separately.

---

## Executive summary

**What the research establishes.** RSVP is a legitimate reading mode with a narrow, real value proposition and hard, well-documented limits. Removing saccades makes very high word rates *attainable* — normally sighted readers reached 1,171 vs. 303 WPM on page text under a coarse comprehension gate (Rubin & Turano, 1992) — but attainability is not comprehension. The strongest convergent findings:

1. **Comprehension parity holds only at moderate speeds and short-to-medium texts.** At 250–350 WPM nominal, single-word RSVP matches page reading on overall/gist comprehension (Di Nocera et al., 2018, N=210; Juola et al., 1982; Kosch et al., 2020). Degradation begins around 400–450 nominal and is severe by 500–1,000 (natives fell from 81% to 57%/51%; Boo & Conklin, 2015; static text beat RSVP at 700–1,000; Acklin & Papesh, 2017). Literal/verbatim comprehension may already trail page reading at ~250 WPM (Benedetto et al., 2015). *Strong-to-moderate evidence.*
2. **Blocking rereading damages comprehension globally.** When regressions are made useless, comprehension drops for ordinary sentences, not just tricky ones, while voluntary regressions cost little time and repair failed comprehension (Schotter, Tran & Rayner, 2014). Skilled readers regress on ~10–15% of saccades (verbatim in Rayner, 1998). *Strong evidence — the central structural cost of RSVP.*
3. **Momentary comprehension is not retention.** Sentences are understood at 12 words/s, but paragraphs presented that way are remembered poorly; encoding, not just perception, fails at speed (Potter et al., 1980; Masson, 1983). Almost no delayed-retention data exist for any RSVP product configuration. *Moderate evidence; major gap.*
4. **Structure-aware pauses are the highest-value timing feature.** ~500 ms inter-sentence pauses repaired most of uniform RSVP's deficit and 1,000 ms added nothing (Masson, 1983); punctuation/clause pauses were the best-liked modification at no efficiency cost (Castelhano & Muter, 2001); slack belongs at boundaries while the within-sentence rate stays high (Rahman & Muter, 1999). *Moderate evidence, strongly convergent.*
5. **Attention-gated playback is the highest-value interaction feature.** Under distraction, free-running RSVP comprehension collapsed to 23.9%; gating play/pause on an attention signal restored 57.5%, on par with normal reading (Guo & Wang, 2018). *Moderate evidence.*
6. **Focal-letter (ORP) alignment is theory-sound but empirically unvalidated.** The optimal-viewing-position effect is real and quantified (~20 ms/letter misalignment cost; O'Regan & Jacobs, 1992), but the one direct test of Spritz-style alignment and pivot coloring inside RSVP found no effect on comprehension, workload, or EEG (Kosch et al., 2020). *Strong theory; null direct evidence.*
7. **Fatigue: blink suppression is measured; subjective fatigue is not.** RSVP halved blink rate (4.67 vs. 8.5/min) and raised perceived workload, but the study's own visual-fatigue scale showed no difference — the fatigue claim is an inference from a proxy (Benedetto et al., 2015, corrected under adversarial verification). *Moderate evidence, commonly overstated.*

**Direct verdicts on the framing questions.**

- *Can RSVP meaningfully increase reading throughput?* Yes, mechanically — and modestly in practice at parity-preserving speeds (~350 vs. ~280 baseline; Kosch et al., 2020). Claims of 2–3× with preserved comprehension are contradicted (Rayner et al., 2016).
- *What happens to comprehension?* Preserved at ≤350 nominal for gist; verbatim degrades first; degradation is monotonic with speed.
- *What happens to retention?* Fragile beyond single sentences at high rates; essentially unmeasured at product speeds — treat all immediate scores as upper bounds.
- *How important are regressions?* Central. Their removal is RSVP's largest cost; sentence-unit replay is the compensating control readers actually use (Muter et al., 1988).
- *Does focal-letter alignment help?* Unproven. Plausibly harmless; keep it, never claim it.
- *Word-based or phrase-based?* Words as the canonical/persistence model; meaningful ~12–16-character phrase chunks as the evidence-favored display bet, pending validation of Skim's specific chunker.
- *Fixed or adaptive timing?* Deterministic rule-based timing with boundary pauses now; adaptation only as visible, user-controlled suggestions — silent fine-grained adaptation is deliberately avoided even by its proponents.
- *Is RSVP suitable for long-form reading?* Unknown, leaning no for careful reading; defensible for triage/gist at ≤350 nominal.
- *What should Skim claim?* Calm, paced, distraction-resistant reading of short-to-medium texts with strong recovery affordances. *Not*: faster reading with equal comprehension, scientific ORP superiority, low-vision accessibility, or clinical ADHD benefit.

**Where Skim stands.** The audit (§4) finds Skim's core architecture unusually well aligned with the evidence: the boundary-pause ladder, sentence-unit flick navigation, hold-to-read gating, paused-context Threadline, conservative ramp, absence of gamification, and word-canonical persistence all sit on the supported side of the literature. The genuine conflicts are: (a) the top half of the 300–1,000 WPM grid presented within a "reading" frame; (b) multiplicative pauses that stop doing cognitive work at high bands; (c) the accessibility floor (no Dynamic Type or VoiceOver on the reading surface); (d) `TextCleanup` wired on macOS but not iOS; (e) unversioned position persistence; and (f) three uncited or overstated claims in `docs/dragons.md`. The highest-value experiments are the recovery-stack validation, word-vs-phrase comparison, and the 350-vs-400 default (§3E).

---

## 1. Top papers in RSVP and their connection to Skim

Fifty verified sources, organized into eight research areas. Each entry states the study's question, method, population, findings, limitations, evidence strength, its mechanism-level relevance to RSVP architecture, and its concrete connection to Skim code (file:line), ending with a classification: *Supports the design / Partially supports / Challenges the design / Relevant but does not directly test it*. The **paper-to-code mapping table** required by this review is provided per group (“Mapping: group A” … “Mapping: group H”) at the end of each subsection; together the eight tables cover all 50 sources.

### A. Foundational RSVP and visual-attention research

#### Potter, M. C., & Levy, E. I. (1969). *Recognition memory for a rapid sequence of pictures*. Journal of Experimental Psychology, 81(1), 10–15.

| | |
|---|---|
| **Research question** | How well are pictures presented in a rapid continuous sequence recognized later, and does presentation rate determine whether items are retained in memory? |
| **Method & population** | Laboratory RSVP experiment: sequences of 16 unrelated pictures shown at 125–2000 ms per picture (0.5–8 pictures/s), followed by an old/new recognition test against 16 distractors with Yes/Maybe/No responses. N not stated in the sources retrieved (no abstract available; secondary sources do not report it). |
| **Materials / IVs / measures** | 272 magazine photographs forming 16-picture presentation sequences and 16-picture distractor sets. IV: presentation duration/rate per picture (125–2000 ms). Measure: recognition accuracy on the old/new test. |
| **Main findings** | Recognition was poor at fast rates (only about half of pictures shown for 250 ms were recognized) but exceeded 90% at 2 s per picture. The authors concluded each rapidly presented item is processed only for the time it is in view and is not held with other items in short-term memory — an early demonstration that momentary comprehension does not guarantee later memory. |
| **Limitations** | Single 1969 laboratory study with N not visible in retrieved sources; unrelated magazine photographs rather than text or connected discourse, so generalization to reading is indirect; recognition memory was the sole outcome (no comprehension measure); details drawn partly from secondary descriptions. |
| **Evidence strength** | moderate — foundational and influential, but a single old study with unreported N, picture stimuli, and details partly reconstructed from secondary sources. |

**Relevance to RSVP architecture.** This is the foundational serial-presentation memory result behind RSVP research: each item in a stream is processed only while displayed, and consolidation into memory needs more time than momentary recognition. Any RSVP reader therefore inherits a structural gap between in-the-moment intake and retention.

**Connection to Skim.** The mechanism — per-item processing bounded by on-screen time — maps directly onto `Pacing.secondsPerToken = (60/wpm) × multiplier` at `Sources/SkimCore/Pacing.swift:8-15`, which gives each word a base exposure of 200 ms at 300 WPM down to 60 ms at 1000 WPM on the `SpeedBand` grid (`Sources/SkimCore/SpeedBand.swift:17-23`). Skim's consolidation affordances — the 2.0/2.8 sentence/paragraph delay multipliers at `Sources/SkimCore/Tokenizer.swift:34-39` and the 0.2 s paragraph blank at `App/ReaderViewModel.swift:161, 1209-1219` — are exactly the kind of extra-time insertions this result motivates. Applicability is limited: the stimuli were unrelated photographs, not connected prose, and recognition of pictures may consolidate differently from linguistically structured text.

**Classification:** Relevant but does not directly test it.

---

#### Forster, K. I. (1970). *Visual perception of rapidly presented word sequences of varying complexity*. Perception & Psychophysics, 8(4), 215–221.

| | |
|---|---|
| **Research question** | Whether syntactic complexity (number of sentences in the deep-structure analysis of a word sequence) affects visual perception of rapidly presented word sequences — via a technique the paper explicitly names "rapid serial visual presentation (RSVP)". |
| **Method & population** | Four experiments with words photographed on successive 16-mm film frames and projected one at a time at roughly the same retinal location. Exp 1: six-word sequences at 16 words/s (~62.5 ms/word) with written whole report (N=50). Exp 2: monitor vs. recall at 12 words/s, sentences vs. scrambled (N=40). Exp 3: blurred static copies as a visual-degradation control (N=12). Exp 4: mask vs. no-mask, effectively 16 vs. 4 words/s (N=39). Paid volunteer undergraduates, naive to purpose. |
| **Materials / IVs / measures** | Six-word filmed sequences: simple sentences (one deep-structure sentence), complex sentences (two underlying sentences), and scrambled strings (Exp 1: 9 simple, 15 complex, 10 scrambled). IVs: syntactic complexity, sentence vs. scrambled, presentation rate, task (monitor vs. recall), visual degradation, with word length and serial position analyzed as confounds. Measures: words correct in position per item, target-detection probability, word-length/serial-position functions, grammatical adjacencies in scrambled reports. |
| **Main findings** | Substantial report was possible even at 16 words/s. Sentences far exceeded scrambled strings (F(1,49)=277.21, p<.001; simple sentences 3.87 words vs. ~2.26–2.42 scrambled), and simple sentences exceeded complex ones (F(1,49)=25.88, p<.001) with no complexity effect within scrambled strings. Monitoring beat recall, so some registered words never reach short-term memory. Blurring reproduced the sentence advantage but not the complexity effect, and slowing the rate reduced but did not eliminate complexity effects — the complexity cost reflects the rate at which structural representations can be built. This paper originated the RSVP paradigm. |
| **Limitations** | Author-acknowledged word-length confound with complexity (4.46 vs. 4.66 letters); serial-position and word-length effects complicate between-type comparisons; whole written report conflates perception with memory/output; reconstruction from English redundancy not fully ruled out (Exp 3 possibly insensitive at N=12); small sets of six-word sentences; undergraduate volunteers; 1970 film-projector apparatus. |
| **Evidence strength** | moderate — clear, large statistical effects across four converging experiments, but acknowledged confounds, short artificial materials, and 1970-era apparatus. |

**Relevance to RSVP architecture.** The founding demonstration that single-location serial presentation is readable at very high rates and that the limiting factor is linguistic structure-building, not raw visual intake. It argues for pacing that respects sentence structure — preserving sentence order and allotting extra time around structurally complex regions and clause boundaries — rather than a purely uniform word clock.

**Connection to Skim.** Forster's 16 words/s (~62.5 ms/word) corresponds almost exactly to Skim's top of the `SpeedBand` grid (60 ms base at 1000 WPM via `Sources/SkimCore/Pacing.swift:8-15`), and his sentence-superiority result underwrites Skim's decision to pace by sentence-structural boundaries: the clause=1.4, sentence=2.0, paragraph=2.8 multipliers at `Sources/SkimCore/Tokenizer.swift:34-39`. But his central complexity finding exposes a gap: Skim's tokenizer explicitly has "NO word-frequency, predictability, or syntactic-complexity input anywhere" (`Sources/SkimCore/Tokenizer.swift`, decision table at :128-157) — punctuation is used as a structural proxy, so a syntactically dense clause with no commas gets the same clock as a simple one. Applicability limit: Forster measured whole report of isolated six-word sequences, which conflates perception with memory and does not directly measure comprehension of continuous text like Skim's clipboard imports.

**Classification:** Partially supports.

---

#### Potter, M. C., Kroll, J. F., & Harris, C. (1980). *Comprehension and memory in rapid sequential reading*. In R. Nickerson (Ed.), Attention and Performance VIII (pp. 395–418). Erlbaum.

| | |
|---|---|
| **Research question** | Can readers comprehend and remember text presented word-by-word at rates far above normal reading speed, and does immediate comprehension translate into durable memory? |
| **Method & population** | Laboratory RSVP experiments: single sentences and paragraphs presented word-by-word at up to 12 words/s (~720 WPM), with immediate recall and comprehension measures; sentence recall compared against scrambled word lists. Population/N not visible in sources consulted (chapter paywalled). |
| **Materials / IVs / measures** | RSVP single sentences (e.g., 10-word sentences), scrambled lists of the same words, and multi-sentence paragraphs. IVs: presentation rate (up to 10–12 words/s), sentence vs. scrambled, sentence vs. paragraph length. Measures: immediate recall accuracy, comprehension, paragraph memory. |
| **Main findings** | Single RSVP sentences can be read and accurately recalled at 12 words/s (~2× normal speed): ~9 of 10 words recalled vs. ~6 scrambled. But RSVP paragraphs that seem understood at that rate are remembered poorly — gist survives while sentences and details are lost. Rapid conceptual processing is not sufficient for retention without additional consolidation time. |
| **Limitations** | 1980 book chapter; Ns and detailed procedures not visible (paywalled; details verified via secondary citations); isolated sentences and short paragraphs rather than extended natural texts. |
| **Evidence strength** | moderate — a foundational result consistent with Potter's replicated later work, but a paywalled chapter with unverifiable Ns and short materials. |

**Relevance to RSVP architecture.** The clearest foundational statement of the gist-vs-retention dissociation: RSVP delivers genuine momentary comprehension at high rates but fragile memory for connected text. It argues for boundary pauses, sentence navigation, and consolidation moments rather than maximizing continuous WPM.

**Connection to Skim.** This finding is the direct rationale for three concrete Skim mechanisms: the sentence=2.0 and paragraph=2.8 boundary multipliers at `Sources/SkimCore/Tokenizer.swift:34-39` (consolidation time where discourse units close), sentence-level replay via flick in `Sources/SkimCore/SentenceNavigation.swift:19-30,36-46`, and the comprehension-check design in `App/Comprehension/` — whose `QuestionPlan` (min 150 words, 1–5 questions by length) probes retention of connected text, and whose scoring is guidance-only and never auto-changes speed (`ComprehensionScoring.swift:23`), matching the paper's message that a high momentary reading rate says little about memory. Applicability limit: the demonstrated fragility was for short paragraphs with immediate tests; Skim's typical clipboard articles are longer, where the retention gap plausibly worsens — a reason the 300–1000 WPM grid's upper bands (`Sources/SkimCore/SpeedBand.swift:17-23`) exceed what this evidence supports for sustained reading.

**Classification:** Supports the design.

---

#### Potter, M. C. (1984). *Rapid serial visual presentation (RSVP): A method for studying language processing*. In D. Kieras & M. Just (Eds.), New Methods in Reading Comprehension Research (pp. 91–118). Erlbaum.

| | |
|---|---|
| **Research question** | How is language comprehended when text is presented one word at a time at rapid, experimenter-controlled rates, and what does RSVP performance reveal about the memory and processing systems supporting reading? |
| **Method & population** | Methodological book chapter formalizing RSVP for language research, reporting laboratory experiments in which sentences and matched unstructured word lists were presented word-by-word at controlled rates, followed by immediate recall and comprehension tests; RSVP isolates online comprehension from eye-movement control and rehearsal. N not visible in retrieved sources (typical small adult lab samples). |
| **Materials / IVs / measures** | Single sentences (~14 words in cited experiments) and unrelated word lists at a fixed screen location; per-word exposures of 83–100 ms at the fastest rates. IVs: presentation rate (up to at least 12 words/s), coherent sentences vs. unrelated lists. Measures: immediate recall accuracy, sentence comprehension. |
| **Main findings** | A sentence presented one word at a time is readily understood and recalled at 10–12 words/s (83–100 ms/word), far exceeding word-list recall at identical rates. Potter attributes this to a large-capacity, rapidly accessed conceptual short-term memory (CSTM) that structures incoming words online rather than via rehearsal. The chapter named and formalized RSVP as a language-research method. |
| **Limitations** | Findings concern single short sentences with immediate recall and do not establish sustained comprehension of extended passages (later literature reports degraded inferential comprehension and fatigue at high RSVP rates for longer texts); Ns and materials details not visible; likely small-N 1980s experiments, though the sentence-superiority result was replicated in Potter's later journal work. |
| **Evidence strength** | moderate — the core result is robust and replicated, but the chapter itself reports small unverifiable experiments limited to single sentences. |

**Relevance to RSVP architecture.** The foundational source legitimizing word-at-a-time presentation: short, well-formed sentences are fully understood at rates far above normal reading, so a high speed ceiling is cognitively plausible for sentence-level spans — but only because online structuring in CSTM does the work, which does not guarantee cross-sentence consolidation.

**Connection to Skim.** Potter's demonstrated 10–12 words/s comprehension window (83–100 ms/word) covers Skim's grid up to roughly 600–720 WPM, whereas the top of the `SpeedBand` grid (1000 WPM = 60 ms base via `Sources/SkimCore/Pacing.swift:8-15` and `Sources/SkimCore/SpeedBand.swift:17-23`) lies beyond the demonstrated range — the default cruise of 400 WPM (`SpeedBand.swift:33`) sits comfortably inside it. The CSTM mechanism (structure computed online, not rehearsed) also justifies why Skim never scrambles or reorders tokens and preserves word-based semantics, and why consolidation supports exist around the stream: boundary multipliers at `Sources/SkimCore/Tokenizer.swift:34-39`, `ResumeGlide`'s 3-word back-step on re-entry (`Sources/SkimCore/ResumeGlide.swift:15-22,37-57`), and paused prose context in `App/Threadline.swift`. Applicability limit: evidence is for isolated ~14-word sentences with immediate tests, not the multi-paragraph articles Skim targets.

**Classification:** Supports the design.

---

#### Raymond, J. E., Shapiro, K. L., & Arnell, K. M. (1992). *Temporary suppression of visual processing in an RSVP task: An attentional blink?* Journal of Experimental Psychology: Human Perception and Performance, 18(3), 849–860.

| | |
|---|---|
| **Research question** | Does identifying a target in an RSVP stream produce a temporary post-target deficit in processing subsequent items, and is that deficit attentional (tied to active target identification) rather than sensory (masking)? |
| **Method & population** | Four within-subject RSVP experiments: black uppercase letters at fixation at 11.11 items/s (15 ms exposure, 75 ms ISI), one white target letter mid-stream with 8 post-target letters. Exp 1: report target plus next three letters. Exp 2: identify target then detect a black X probe at post-target positions 0 to +8 vs. an ignore-target control. Exps 3–4: blank intervals (0/90/180/270 ms) after the target or after the +1 item. University of Calgary volunteers with normal/corrected vision: N=5, 10, 10, 10 across experiments. |
| **Materials / IVs / measures** | Streams of 7–15 pre-target plus 8 post-target block letters (0.82°) on gray, chinrest at 35 cm, Macintosh II. IVs: probe lag (0 to +8, ~90–720 ms), identify vs. ignore target, probe presence, post-target blank duration and placement. Measures: report probability by serial position; probe-detection accuracy by lag; false alarms; target errors including +1 intrusions. |
| **Main findings** | With target identification required, probe detection dropped below 60% for probes ~180–450 ms post-target, recovering for +1 (~80%) and later probes; in the ignore-target control with identical stimulation detection stayed ≥85%, showing an attentional, not sensory, deficit. A ≥90 ms blank immediately after the target abolished the deficit (Exp 3), but the same blanks after the +1 item did not (Exp 4): the blink triggers only when a novel item arrives before target identification completes, then runs ballistically for several hundred ms. The paper coined "attentional blink" and proposed a confusion-triggered shut-and-lock gating model; >2,800 citations (June 2020) and a successful 2021 direct replication are documented. |
| **Limitations** | Very small samples (5–10) of young volunteers; single letters at fixation at one rate (11.11 items/s), so generalization to words, sentences, or other rates is untested here; eye movements/blinks not systematically measured; shut-and-lock model post hoc; dual-task target-then-probe design differs from ordinary continuous reading. |
| **Evidence strength** | strong — a rigorously controlled within-subject design with an identical-stimulation control, later directly replicated, despite small original Ns. |

**Relevance to RSVP architecture.** After attending to a demanding item in an RSVP stream, items arriving ~180–450 ms later are at risk of being missed unless processing of the first item completes uninterrupted — and even a ~90 ms gap is enough to let it complete. For a serial reader this is the core argument for non-uniform pacing with breathing room after high-load events.

**Connection to Skim.** At Skim's speeds the blink window spans one to several words: with `Pacing.secondsPerToken` (`Sources/SkimCore/Pacing.swift:8-15`) the base exposure is 200 ms at 300 WPM but only 60 ms at 1000 WPM, putting roughly 3–7 subsequent words inside a 180–450 ms suppression window at the top of the grid. Skim's boundary multipliers act as the functional blanks Exp 3 validates: a sentence token at 2.0× yields +150 ms of extra dwell at the 400 WPM default (above the 90 ms threshold), though at 1000 WPM the same 2.0× adds only +60 ms — below it; clause=1.4, sentence=2.0, paragraph=2.8, longWord/complex-number=1.15 at `Sources/SkimCore/Tokenizer.swift:34-39` give heavier tokens more time but the max-not-sum rule (:117-124) caps stacked load. Applicability limit: this is a dual-target detection paradigm with unrelated letters, not connected reading — the paper itself notes linked items are processed more easily, so meaningful prose likely blinks less.

**Classification:** Partially supports.

---

#### Dux, P. E., & Marois, R. (2009). *The attentional blink: A review of data and theory*. Attention, Perception, & Psychophysics, 71(8), 1683–1700.

| | |
|---|---|
| **Research question** | What causes the attentional blink (AB) — reduced ability to report a second target appearing 200–500 ms after a first target in RSVP — and which theoretical account best explains the empirical record? |
| **Method & population** | Narrative literature review synthesizing behavioral, individual-differences, and modeling evidence; evaluates competing accounts (two-stage bottleneck, temporary loss of control, boost-and-bounce, delayed re-engagement, and formal models such as CODAM, eSTST, and locus coeruleus–norepinephrine accounts). Not applicable as a review; underlying studies use healthy adults, no pooled N. |
| **Materials / IVs / measures** | Reviewed studies use RSVP at a single location at ~100 ms/item (~10 items/s), commonly letter targets among digit distractors with end-of-stream report. IVs across studies: T1–T2 lag, T1 difficulty, distractor presence/category, target-category uniformity, individual differences. Measures: T2 accuracy by lag (AB magnitude), T1 accuracy, lag-1 sparing. |
| **Main findings** | The AB arises because T1's attentional demands — selection, working-memory encoding, episodic registration, response selection — deplete a capacity-limited central attentional resource unavailable to T2 at short lags; T1 processing also impairs attentional redeployment and distractor inhibition. Key evidence: lag-1 sparing, AB growth with T1 difficulty, inverse T1-accuracy/AB correlations, and AB disappearance with uniform three-target sequences interpreted as resource trade-offs. |
| **Limitations** | Reflects the authors' theoretical stance; accuracy-based paradigm cannot temporally pinpoint processing stages; unresolved which T1 processes drive the effect, whether one central or multiple domain-specific bottlenecks exist, and how the AB relates to repetition blindness. |
| **Evidence strength** | mixed — an authoritative synthesis of a large, convergent empirical literature, but itself non-empirical and theoretically committed. |

**Relevance to RSVP architecture.** At ~10 items/s, any attention-demanding event opens a 200–500 ms window of poor registration for subsequent items. Two design corollaries: pace non-uniformly (extra delay after cognitively heavy tokens) and never interleave interactive targets or salient feedback into the live stream.

**Connection to Skim.** The capacity-depletion mechanism supports Skim's load-sensitive multipliers — longWord=1.15, complex-number=1.15, clause=1.4, sentence=2.0, paragraph=2.8 at `Sources/SkimCore/Tokenizer.swift:34-39` — and, more strongly, its interaction model: comprehension questions are asked only after reading (`App/Comprehension/`), the reading surface stays visually quiet with no per-word animation (hard cut, `App/ReadingView.swift:404,1211`), and the WPM readout is hidden during steady cruise (`App/ReadingView.swift:1547-1562`), all of which keep central resources off competing targets during the stream. The review's "AB grows with T1 difficulty" finding again flags Skim's missing frequency/predictability signal: heavy but unpunctuated words (rare terms without digits or length >8) receive no extra dwell under the Tokenizer's 12-rule table (`Tokenizer.swift:128-157`). Applicability limit: the reviewed paradigms are dual-target letter/digit detection, not connected reading, and lag-1 sparing plus reduced blinks for linked items suggest prose attenuates the effect.

**Classification:** Relevant but does not directly test it.

---

#### Grassi, M., Crotti, C., Giofrè, D., Boedker, I., & Toffalini, E. (2021). *Two replications of Raymond, Shapiro, and Arnell (1992), The Attentional Blink*. Behavior Research Methods, 53(2), 656–668.

| | |
|---|---|
| **Research question** | Can the attentional blink (Raymond, Shapiro, & Arnell, 1992, Experiment 2) be reliably replicated under modern research practices (preregistration, larger samples, Bayesian analysis, data sharing)? |
| **Method & population** | Two direct replications of the original Experiment 2: identify a white target letter in a rapid stream of black letters, then detect an "X" probe at varying lags; control condition required probe detection only. Run by independent teams in different countries. Exp 1: 100 University of Padova undergraduates (mean age 21.25, 70% female; final N=98). Exp 2: 29 Liverpool John Moores undergraduates (mean age 26.20, 72% female). |
| **Materials / IVs / measures** | RSVP streams of black capital letters at screen center on gray; white target letter, "X" probe. IVs: condition (control vs. target-plus-probe) and lag (probe positions 0–8). Measures: correct probe detections conditional on correct target identification, target accuracy, odds ratios across lags. |
| **Main findings** | Both experiments replicated the attentional blink: probe detection was markedly impaired at short lags after a correctly identified target. Differences from the original: lower overall accuracy (~75% vs. ~90% in control), blink peaking one lag earlier, smaller lag-1 sparing (18% vs. 30% advantage). Experiment 2 almost perfectly reproduced Experiment 1 despite different participants, country, and lab; an 11-member expert panel rated the replication highly successful (mean 6.4/7). |
| **Limitations** | Deviations from the original in stimulus timing (SOA differences from monitor refresh), font, room luminance, and post-probe masking; the original N=10 likely yielded imprecise effect estimates, complicating exact quantitative comparison. |
| **Evidence strength** | strong — preregistered, large-sample (N=98 + N=29), cross-lab direct replication with shared data. |

**Relevance to RSVP architecture.** Puts the attentional blink on modern evidentiary footing: deep processing of one stimulus reliably suppresses detection of items arriving in roughly the next 200–500 ms. Any RSVP design decision premised on the blink (post-load pauses, no mid-stream targets) now rests on replicated evidence rather than a single small 1992 study.

**Connection to Skim.** This replication strengthens the mechanistic case for Skim's non-uniform clock: extra dwell on high-load tokens (clause=1.4, sentence=2.0, paragraph=2.8, longWord/complex-number=1.15 at `Sources/SkimCore/Tokenizer.swift:34-39`) fed through `Pacing.secondsPerToken` (`Sources/SkimCore/Pacing.swift:8-15`) gives comprehension of one word time to complete before the next arrives, and cautions against placing critical content immediately after demanding words at the high end of the 300–1000 grid (`Sources/SkimCore/SpeedBand.swift:17-23`), where the 60 ms base exposure puts several following words inside the suppression window. The earlier-peaking blink and weaker lag-1 sparing found here suggest the vulnerable window can start sooner than the original implied. Applicability limit: like the original, this is dual-target letter detection, not connected reading, so it establishes the attentional mechanism rather than a comprehension cost in prose.

**Classification:** Partially supports.

---

#### Mapping: group A

| Source | Main finding | Evidence strength | Skim component (file) | Relationship to design | Architectural implication |
|---|---|---|---|---|---|
| Potter & Levy (1969) | Rapidly presented items are processed only while on screen; memory needs more time than momentary recognition (≈50% recognition at 250 ms vs. >90% at 2 s) | moderate | Per-token exposure clock `Pacing.secondsPerToken` (`Sources/SkimCore/Pacing.swift:8-15`); boundary multipliers (`Sources/SkimCore/Tokenizer.swift:34-39`) | Relevant but does not directly test it | Keep conservative defaults (400 WPM cruise) and consolidation pauses; do not equate on-screen recognition with retention |
| Forster (1970) | Sentences reported far better than scrambled strings at up to 16 words/s; syntactically complex sentences suffer more as rate rises | moderate | Boundary-based delay multipliers and 12-rule decision table (`Sources/SkimCore/Tokenizer.swift:34-39,128-157`) | Partially supports | Sentence-structural pacing is right in kind, but punctuation-only proxies miss complexity; a complexity/frequency signal is a candidate future input |
| Potter, Kroll & Harris (1980) | Single sentences recallable at ~720 WPM, but paragraphs "understood" at that rate are poorly remembered — gist survives, details lost | moderate | Sentence/paragraph pauses (`Sources/SkimCore/Tokenizer.swift:34-39`); sentence replay (`Sources/SkimCore/SentenceNavigation.swift:19-30`); guidance-only comprehension scoring (`ComprehensionScoring.swift:23`) | Supports the design | Boundary pauses, easy re-reading, and post-hoc comprehension checks are the correct responses to the gist-vs-retention gap; sustained top-band reading exceeds the evidence |
| Potter (1984) | Single sentences fully understood and recalled at 10–12 words/s via conceptual short-term memory structuring words online | moderate | `SpeedBand` 300–1000 grid and 400 default (`Sources/SkimCore/SpeedBand.swift:17-23,33`); `ResumeGlide` re-entry (`Sources/SkimCore/ResumeGlide.swift:15-22`) | Supports the design | High speed ceilings are plausible for sentence spans; 1000 WPM exceeds the demonstrated 10–12 w/s range, so upper bands are extrapolation |
| Raymond, Shapiro & Arnell (1992) | Identifying one RSVP target suppresses detection of items ~180–450 ms later; a ≥90 ms post-target blank abolishes the deficit | strong | Boundary/load multipliers as functional blanks (`Sources/SkimCore/Tokenizer.swift:34-39`) against 60–200 ms base exposures (`Sources/SkimCore/Pacing.swift:8-15`) | Partially supports | Insert extra dwell after high-load tokens; at 1000 WPM the 2.0× sentence pause adds only 60 ms — under the 90 ms recovery threshold — so top-band pauses may be too short |
| Dux & Marois (2009) | AB reflects a capacity-limited central attentional resource depleted by T1 encoding; grows with T1 difficulty; lag-1 sparing | mixed (authoritative but non-empirical review) | Quiet reading surface, no mid-stream targets or animation (`App/ReadingView.swift:404,1211,1547-1562`); max-not-sum multiplier rule (`Sources/SkimCore/Tokenizer.swift:117-124`) | Relevant but does not directly test it | Keep interaction and feedback out of the live stream; heavier tokens deserve more time, arguing for load-aware pacing beyond punctuation |
| Grassi et al. (2021) | Attentional blink directly replicated cross-lab (N=98, N=29), with earlier peak and weaker lag-1 sparing than the original | strong | Same pacing chain: `Sources/SkimCore/Tokenizer.swift:34-39` → `Sources/SkimCore/Pacing.swift:8-15` at the `SpeedBand` grid (`Sources/SkimCore/SpeedBand.swift:17-23`) | Partially supports | Blink-premised pause design rests on replicated evidence; an earlier-starting vulnerable window strengthens the case for pauses immediately after demanding tokens |

### B. RSVP reading speed and comprehension

#### Rayner, K., Schotter, E. R., Masson, M. E. J., Potter, M. C., & Treiman, R. (2016). *So Much to Read, So Little Time: How Do We Read, and Can Speed Reading Help?* Psychological Science in the Public Interest.

| | |
|---|---|
| **Research question** | Can speed-reading training programs or apps (including RSVP-based technologies) enable readers to read substantially faster without loss of comprehension, given what is scientifically known about the reading process? |
| **Method & population** | Comprehensive narrative review synthesizing decades of reading research (eye-movement studies, RSVP experiments, evaluations of trained speed readers, studies of skimming), written by leading reading scientists for a public-interest audience; no new empirical study and no formal meta-analysis. Not applicable as population; synthesizes studies of typical adult readers and trained speed readers; no single N. |
| **Materials / IVs / measures** | Existing literature on eye movements, RSVP paradigms, speed-reading training programs (e.g., Evelyn Wood Reading Dynamics), and smartphone speed-reading apps. IVs across reviewed studies: presentation method (normal text vs. RSVP), presentation rate, speed-reading training, skimming vs. careful reading, reader language skill. Outcomes: reading speed (WPM), comprehension and recall accuracy, eye-movement measures (fixations, saccades, regressions). |
| **Main findings** | Speed–accuracy trade-off: readers are unlikely to double or triple speed (e.g., 250 to 500–750 WPM) while understanding text as well as at normal speed. Trained speed readers gain speed at the cost of comprehension. RSVP eliminates saccades — which normally return the eyes to inadequately understood material — and their elimination impairs recall accuracy at faster speeds. Skimming yields moderate comprehension when thorough understanding is not the goal. The only route to faster reading with preserved comprehension is greater language skill (e.g., vocabulary built through extensive reading). |
| **Limitations** | No new data and no formal effect-size synthesis; conclusions about apps extrapolated from laboratory RSVP paradigms rather than long-term field trials of consumer apps; reviewed RSVP studies often used short texts and immediate recall/comprehension tests rather than naturalistic extended reading. |
| **Evidence strength** | strong — authoritative expert synthesis of a large converging literature, though it is not itself empirical and offers no pooled effect sizes |

**Relevance to RSVP architecture.** The review implies an RSVP app must not promise comprehension-preserving speed gains, and must compensate for the regressions RSVP removes — easy pause, sentence back-navigation, and context re-display — treating high WPM as a skimming mode rather than a substitute for careful reading.

**Connection to Skim.** The regression-loss mechanism is exactly what Skim's recovery stack addresses: sentence flick-back with a 2-token grace window (`Sources/SkimCore/SentenceNavigation.swift:19-30`), hold-to-pause gestures (`App/ReadingView.swift:48-84,807-932`), full-prose paused context in `Threadline` (`App/Threadline.swift`, highlight via `Sources/SkimCore/Context.swift:89-107`), and `ResumeGlide`'s 3-word back-step on re-entry (`Sources/SkimCore/ResumeGlide.swift:15-22,37-57`) — each a software substitute for the regressive saccades RSVP eliminates. The review's speed–accuracy trade-off directly challenges the uncited "500–600 wpm" sustainable-cap claim at `docs/dragons.md:3` and casts the upper half of the 300–1000 WPM grid (`Sources/SkimCore/SpeedBand.swift:17-23`) as a skimming zone, not a comprehension-preserving one; note the reviewed evidence concerns immediate recall and comprehension on mostly short texts, not delayed recall. It squarely supports the philosophy's prohibition on speed gamification (`docs/skim-product-philosophy.md:86-90`).

**Classification:** Partially supports.

---

#### Benedetto, S., Carbone, A., Pedrotti, M., Le Fevre, K., Yahia Bey, L. A., & Baccino, T. (2015). *Rapid serial visual presentation in reading: The case of Spritz*. Computers in Human Behavior.

| | |
|---|---|
| **Research question** | Do Spritz's developer claims hold — does eliminating saccades via ORP-aligned single-word RSVP reduce visual fatigue and improve comprehension relative to traditional left-to-right on-screen reading? |
| **Method & population** | Between-subjects experiment (Spritz vs. traditional on-screen reading), one condition per participant, randomly allocated; SMI RED 5 eye tracker at 500 Hz. Spritz simulated in Matlab/Psychtoolbox-3, nominal 250 WPM (actual ~225 WPM due to word/sentence-length pauses), spacebar pausing allowed; traditional condition self-paced. N = 60 (30 female, mean age 28, SD 9), native French speakers, no prior Spritz experience; 3 excluded from comprehension analyses, 8 from eye-data analyses. |
| **Materials / IVs / measures** | First chapter of Orwell's *1984* in French (6,169 words); 15 literal + 15 inferential four-option MCQs; Visual Fatigue Scale pre/post; Raw Task Load Index. IV: reading modality (Spritz ORP-aligned RSVP vs. traditional page format), font held constant. Outcomes: literal and inferential comprehension accuracy, blinks/minute, VFS, reading speed (WPM), RTLX, fixation/saccade metrics. |
| **Main findings** | Literal comprehension lower with Spritz (60% vs. 72%; F(1,55)=7.30, p=.009, η²p=.12); inferential comprehension did not differ (44% vs. 48%). Spritz produced far fewer blinks per minute (4.67 vs. 8.5), argued to promote dry eye, though subjective VFS showed no between-modality difference. Spritz perceived as more demanding (RTLX 59 vs. 46). Reading speed did not differ (209 vs. 200 WPM). Authors attribute the literal deficit to suppressed parafoveal preprocessing and regressions; long-term knowledge compensated at the inferential level. |
| **Limitations** | Single nominal speed (250 WPM); between-subjects design with an insensitive subjective fatigue scale; pauses allowed, so effective speed not constant; long text (25+ min) — authors suggest Spritz may suit very short texts and call for work on shorter texts, other speeds, and pacing features; 3–8 participants excluded from some analyses. |
| **Evidence strength** | moderate — randomized experiment with objective eye-tracking, but one speed, one text, and between-subjects noise |

**Relevance to RSVP architecture.** Direct experimental evidence that single-word ORP RSVP at ~250 WPM degrades immediate literal comprehension (via lost parafoveal preview and regressions), raises perceived workload, and sharply suppresses blinking over long texts — motivating pause/regression affordances, sentence-boundary pacing, short-text framing, and rest points in long sessions.

**Connection to Skim.** The literal-vs-inferential dissociation matters for Skim's comprehension checks (`App/Comprehension/`, min 150 words, 1–5 questions, `QuestionPlan`): these measure immediate recall, precisely the outcome Spritz-style RSVP degraded, while inference — which survived — is buffered by prior knowledge; neither speaks to delayed recall. The regression-suppression mechanism is countered by Skim's sentence flick (`Sources/SkimCore/SentenceNavigation.swift:19-30`) and `Threadline` paused prose (`App/Threadline.swift`); the sentence/paragraph delay multipliers 2.0/2.8 (`Sources/SkimCore/Tokenizer.swift:34-39`) mirror the punctuation-dependent pauses in the Spritz simulation. The blink-suppression finding grounds the otherwise uncited claim at `docs/dragons.md:9` and favors Skim's clipboard-length, short-text posture over the 25-minute book-chapter sessions tested; applicability is limited to ~250 WPM nominal, well below Skim's 400 WPM default cruise (`Sources/SkimCore/SpeedBand.swift:33`).

**Classification:** Partially supports.

---

#### Acklin, D., & Papesh, M. H. (2017). *Modern Speed-Reading Apps Do Not Foster Reading Comprehension*. The American Journal of Psychology.

| | |
|---|---|
| **Research question** | Do RSVP-based speed-reading apps, which eliminate natural eye movements by presenting words one at a time, preserve reading comprehension relative to normal static-text reading, and which variables (text difficulty, presentation speed, working memory capacity) moderate comprehension under RSVP? |
| **Method & population** | Laboratory experiment comparing comprehension across presentation formats: static text vs. RSVP at two speeds, crossed with two text-difficulty levels, with working memory capacity as an individual-difference predictor. Full methods paywalled; design taken from the PubMed abstract. N not reported in accessible sources. |
| **Materials / IVs / measures** | Passages at 6th-grade and 12th-grade difficulty, presented as static text or word-by-word RSVP; comprehension questions tapping verbatim and inferential understanding (specific texts and question counts not visible). IVs: text difficulty; presentation format/speed (static, RSVP 700 WPM, RSVP 1,000 WPM); working memory capacity. Outcomes: verbatim and inferential comprehension scores. |
| **Main findings** | Presentation speed/format mattered most: static text produced superior comprehension relative to either RSVP condition. Within RSVP, slower speeds yielded better verbatim comprehension while faster speeds benefited inferential comprehension. Working memory capacity did not predict scores. The digest notes the claim that comprehension was "similar when RSVP matched normal reading speed" could not be confirmed — both tested RSVP speeds were above normal reading rates and both underperformed static text. |
| **Limitations** | Full text paywalled, so author-acknowledged limitations not visible; only two RSVP speeds (700 and 1,000 WPM), both well above typical reading rates, so silent on moderate RSVP speeds (300–500 WPM); N and population unreported in accessible sources; single-session short passages may not generalize to sustained reading. |
| **Evidence strength** | moderate — peer-reviewed factorial experiment, but details verified only from the abstract and N unknown |

**Relevance to RSVP architecture.** Directly cautionary: at 700–1,000 WPM, RSVP degrades comprehension relative to static text, so an app should not push users toward extreme speeds or frame speed as the goal; the verbatim/inferential split suggests what is lost first at speed is exact content.

**Connection to Skim.** The 700 and 1,000 WPM conditions fall inside Skim's shipped grid — the 300–1000 WPM band with 25-WPM steps at `Sources/SkimCore/SpeedBand.swift:17-23`, whose upper labels are "Sprint/Blast" (`:68-76`) — so this study says the top half of that grid is a documented immediate-comprehension trade-off zone, while the 400 WPM default cruise (`:33`) sits below anything tested here. Mechanistically, verbatim loss at speed is what Skim's countermeasures target: comprehension checks (immediate recall by design; scoring is guidance-only and never auto-changes speed, `ComprehensionScoring.swift:23`), sentence flick-back (`Sources/SkimCore/SentenceNavigation.swift:19-30`), and Threadline context. Outcomes are immediate verbatim and inferential comprehension on short lab passages — the study says nothing about delayed recall or about the moderate speeds where most Skim use lives, and it contradicts any reading of `docs/dragons.md:3` that treats high WPM as comprehension-safe.

**Classification:** Challenges the design.

---

#### Di Nocera, F., Ricciardi, O., & Juola, J. F. (2018). *Rapid serial visual presentation: degradation of inferential reading comprehension as a function of speed*. International Journal of Human Factors and Ergonomics.

| | |
|---|---|
| **Research question** | What is the fastest RSVP word-presentation rate at which inferential comprehension of a long text is not significantly disrupted — where does the comprehension threshold lie between 250 and 450 WPM? |
| **Method & population** | Between-subjects experiment, six groups: control page reading vs. Spritz-style RSVP (Spreed plugin, ORP-centered, word-length and punctuation timing adjustments) at nominal 250/300/350/400/450 WPM; same 5,804-word article for all after a practice text; no pauses allowed; arcsin-transformed accuracy, one-way ANOVA with Bonferroni post-hocs. N = 210 university students (130 female, mean age 23.8, SD 2.2), native Italian speakers, 35 per condition; IRB-approved. |
| **Materials / IVs / measures** | 5,804-word Italian magazine article (Flesch 55, 10th–12th grade); 472-word practice article; 60 pt serif on 1920×1080 display. Nominal rates substantially exceeded actual delivered rates (nominal 250 = 195 actual; nominal 450 = 344 actual; control averaged 226 WPM). IV: presentation condition (6 levels). Outcome: inferential comprehension via 49 true/false questions tied to specific text ranges; guessing baseline 53% validated with 30 non-readers. |
| **Main findings** | Condition affected comprehension: F(5,204)=7.65, p<.001, η²p=.15. No differences among control and RSVP at 250, 300, 350 WPM; significantly lower comprehension at 400 and 450 WPM (e.g., 300 vs. 400: F(1,68)=6.37, p=.014). Comprehension declined monotonically (~79% control to ~67% at 450 WPM) yet stayed well above the guessing baseline. Authors place the disruption threshold near 350 WPM nominal, confirming and refining the precursor study (Ricciardi & Di Nocera, 2017). |
| **Limitations** | One text, one questionnaire, between-subjects; nominal rates overstate delivered rates (450 nominal = 344 actual), so the true threshold in delivered WPM is lower than the labels suggest; true/false format allows guessing; native-Italian university sample; no other RSVP variants or practice effects; authors frame it as a first mapping attempt. |
| **Evidence strength** | moderate — well-powered (N=210) parametric speed sweep with a validated guessing baseline, but a single text and inflated nominal rates limit generalization |

**Relevance to RSVP architecture.** Supports keeping default speeds at or below roughly 350 WPM nominal, warns that Spritz-style adaptive timing makes displayed WPM overstate actual throughput, and validates long-form RSVP sessions (~13–30 minutes) for gist — arguing for gentle ramping and honest speed labeling over gamified high-WPM targets.

**Classification note on outcomes.** The measure here is immediate inferential comprehension of a long text; it does not measure verbatim recall or delayed retention.

**Connection to Skim.** This is the study that bears most directly on Skim's numbers. The `SpeedRamp` floor — every fresh read starts at 300 WPM and eases to cruise (`Sources/SkimCore/SpeedRamp.swift:16-17,33-43`) — sits inside the comprehension-safe 250–350 zone, but the default cruise of 400 WPM (`Sources/SkimCore/SpeedBand.swift:33`) lands exactly where inferential comprehension first broke down. The mitigating mechanism is that Skim, like Spritz, delivers less than the dialed rate: `Pacing.secondsPerToken = (60/wpm) × multiplier` (`Sources/SkimCore/Pacing.swift:8-15`) with clause/sentence/paragraph multipliers of 1.4/2.0/2.8 (`Sources/SkimCore/Tokenizer.swift:34-39`) means effective throughput at "400" is below 400 — the same nominal/actual gap that made this study's 450 only 344 delivered — yet the exact-integer WPM readout in `SpeedDial` (`App/ReadingView.swift:1547-1562`) displays the nominal figure, an honesty gap this paper flags. It also undercuts the uncited "500–600 wpm" cap at `docs/dragons.md:3`: at 400–450 nominal, inferential comprehension already degraded.

**Classification:** Partially supports.

---

#### Juola, J. F., Ward, N. J., & McNamara, T. (1982). *Visual search and reading of rapid serial presentations of letter strings, words, and text*. Journal of Experimental Psychology: General.

| | |
|---|---|
| **Research question** | Whether letter strings, words, and running text presented as RSVP on a computer display can be perceived, searched, and read accurately, and whether RSVP text supports comprehension comparable to normal page-format reading. |
| **Method & population** | Laboratory experiments with computer-displayed RSVP. Exps I–II: visual search for a target letter in single strings and in RSVP sequences of 5 strings at 100/200/300 ms per string. Exp III: semantic search for category exemplars vs. target letters in 9-word RSVP sequences. Further work compared RSVP text reading against page-format reading with comprehension testing. College students; N = 28 (Exps I–II), N = 12 (Exp III); remaining Ns not visible. |
| **Materials / IVs / measures** | Letter strings, single words, and running text shown one item at a time; target letters and semantic category exemplars as search targets. IVs: presentation rate (100/200/300 ms per string), stimulus type, search target type, presentation format (RSVP vs. page). Outcomes: detection accuracy; reading comprehension of RSVP vs. page text. |
| **Main findings** | Targets were detected rapidly and accurately in single strings and 5-string RSVP sequences at 100–300 ms/string; semantic exemplars were detected more accurately than single letters in 9-word sequences. Authors concluded text can be read at rapid rates with good comprehension when presented as brief single words or small word groups. Later literature cites the study both for RSVP being as efficient as page reading and among studies showing comprehension declines as rate increases — parity holds at moderate rates, not unboundedly. |
| **Limitations** | Small samples (28 and 12 college students in visible experiments); brief laboratory texts and search tasks rather than sustained naturalistic reading; 1982-era CRT display conditions; comprehension-parity claims conditional on presentation rate. |
| **Evidence strength** | moderate — foundational multi-experiment lab work, but small student samples, brief materials, and rate-conditional conclusions |

**Relevance to RSVP architecture.** This foundational study legitimizes single-word serial presentation as a reading mode: at appropriate rates, RSVP supports comprehension comparable to page reading, and presentation rate is the critical comprehension lever — pacing controls, not maximal speed, preserve understanding.

**Connection to Skim.** This underwrites Skim's core premise — that a single pivot-anchored word stream (`Sources/SkimCore/ORP.swift:23-40`, rendered by `PivotWord` at `App/ReadingView.swift:1262-1352`) can be a legitimate reading surface rather than a stunt. Its "small groups of words" observation also anticipates `PhraseChunker` (`Sources/SkimCore/PhraseChunker.swift`, ≤3 words / ≤16 chars, currently without a production caller). The mechanism it identifies — rate as the comprehension lever — is exactly what `Pacing` (`Sources/SkimCore/Pacing.swift:8-15`) and the rhythm multipliers in `Tokenizer` (`Sources/SkimCore/Tokenizer.swift:34-39`) manipulate. Limits: outcomes were immediate detection accuracy and immediate comprehension on brief 1982-era lab materials with college students — no delayed recall, no inference-specific measure, and parity was shown only at moderate matched rates, so it cannot vouch for the upper bands of the 300–1000 WPM grid (`Sources/SkimCore/SpeedBand.swift:17-23`).

**Classification:** Supports the design.

---

#### Masson, M. E. J. (1983). *Conceptual processing of text during skimming and rapid sequential reading*. Memory & Cognition.

| | |
|---|---|
| **Research question** | Whether abbreviating "eye fixation" durations via RSVP creates conceptual processing difficulties for comprehension and memory relative to skimming conventional passages, and whether RSVP can be improved via intersentence pauses while barely changing its perceptual characteristics. |
| **Method & population** | Five laboratory experiments; passages shown whole (time-limited skimming) or as fixed-location word-by-word RSVP at matched rates (375/500/600/700 WPM; per-word 160/120/100/~86 ms). Exps 1 and 4: gist and detail questions after reading; Exp 2: one-sentence topic summaries scored against 20 careful readers per passage; Exps 3 and 5: predesignated question before each passage; Exp 4 added a 500-ms intersentence pause; Exp 5 compared 500 vs. 1,000 ms pauses with per-word duration fixed at 100 ms; no-reading control groups isolated prior knowledge. University of Victoria undergraduates: Exp 1: 48 + 24 controls; Exp 2: 48; Exp 3: 44 + 22–24 controls; Exp 4: 48; Exp 5: 32. |
| **Materials / IVs / measures** | 40 short Reader's Digest stories (mean 133 words), one gist and one detail question each; Apple II + CRT monitors; capitalization and periods signaled sentence boundaries in RSVP. IVs: format (skimming vs. RSVP), rate, intersentence pause (none/500/1,000 ms), question level (gist vs. detail), question timing (after vs. before reading), answer location. Outcomes: proportion correct (partial credit), summary idea-unit agreement, comparison against no-reading controls. |
| **Main findings** | Skimming reliably beat uniform RSVP on question answering (Exp 1: F(1,46)=8.10; Exp 3: F(1,42)=19.61) and summaries (Exp 2: F(1,46)=9.80), with slower always better; RSVP deficits hit both gist and detail and reflected long-term memory encoding failure as well as online comprehension difficulty (.655 predesignated vs. .421 from memory). Inserting a 500-ms intersentence pause improved RSVP even with identical 100-ms word exposures (Exp 5: F(1,30)=5.42); 1,000 ms bought nothing more. Interpretation: readers buffer text in working memory and integrate at syntactic (sentence) boundaries, so pauses there let buffered content be processed. |
| **Limitations** | Skimming is a problematic baseline (selective sampling, strategies varied across groups); the key Exp 4 interaction was reliable only one-tailed; modest undergraduate samples from one university; very short ~133-word passages with two questions each; subjective partial-credit scoring; summary scoring ceiling (.57); 1983 CRT timing variation; only two pause durations tested. |
| **Evidence strength** | moderate — converging results across five controlled experiments with a clean pause manipulation, but short passages, small samples, and a weak baseline |

**Relevance to RSVP architecture.** Directly supports building deliberate temporal structure into an RSVP stream: uniform word-per-tick cadence impairs comprehension and memory, but ~500 ms pauses at sentence boundaries restore much of the loss by allowing integration of working-memory-buffered content; clause-boundary breaks may help further, and headline WPM without such pauses overstates effective reading ability.

**Connection to Skim.** This is the mechanistic charter for Skim's rhythm model: the `Tokenizer` delay multipliers — clause 1.4, sentence 2.0, paragraph 2.8, max-not-sum (`Sources/SkimCore/Tokenizer.swift:34-39,117-124`) — implement exactly the syntactic-boundary pauses Masson showed to repair RSVP comprehension, and at Skim's 400 WPM default the sentence multiplier yields a pause on the order of the effective 500-ms window via `Pacing.secondsPerToken` (`Sources/SkimCore/Pacing.swift:8-15`); the 0.2 s paragraph "breath" blank (`App/ReaderViewModel.swift:161,1209-1219`) extends the same principle. His finding that 1,000 ms buys nothing beyond 500 ms bounds how large those multipliers need to be. Two caveats: his outcomes were immediate gist/detail questions and summaries on ~133-word passages — the memory-encoding failure he found is an immediate-to-short-delay effect, not tested at long delay — and his rates (375–700 WPM) overlap but do not cover Skim's full grid. His WPM-overstatement point also converges on the `SpeedDial` nominal readout (`App/ReadingView.swift:1547-1562`) and grounds the "syntactic phrases" claim at `docs/dragons.md:7`.

**Classification:** Supports the design.

---

#### Rubin, G. S., & Turano, K. (1992). *Reading without saccadic eye movements*. Vision Research.

| | |
|---|---|
| **Research question** | Do the programming and execution of saccadic eye movements impose a limit on reading speed? Compared maximum reading speeds for static page text vs. RSVP at a fixed retinal location. |
| **Method & population** | Within-subject comparison of maximum reading speed across PAGE vs. RSVP modes at multiple letter sizes; silent reading with comprehension tests (75%-correct criterion); minimum word exposure time measured (~69 ms). N = 13 normally sighted observers. |
| **Materials / IVs / measures** | Text passages on a display in static page vs. single-word RSVP formats at multiple letter sizes; comprehension questions. IVs: presentation mode (PAGE vs. RSVP); letter size. Outcomes: maximum reading speed (WPM), comprehension accuracy (75% criterion), minimum word exposure time (ms). |
| **Main findings** | RSVP consistently faster than page text at all letter sizes: at 8× acuity, mean maximum 1,171 WPM (RSVP) vs. 303 WPM (PAGE) — roughly 4×. Six of 13 subjects read at the maximum testable rate (1,652 WPM) while maintaining ≥75% comprehension. Minimum word exposure ~69 ms. Authors conclude saccade programming/execution caps conventional reading speed. The lenient 75% threshold shows speed headroom, not preserved deep comprehension. |
| **Limitations** | N = 13; coarse 75% comprehension threshold rather than graded depth; 1,652 WPM test ceiling; short passages. |
| **Evidence strength** | moderate — clean within-subject psychophysics, but a small sample and a comprehension measure too coarse to speak to understanding quality |

**Relevance to RSVP architecture.** Foundational evidence that removing saccades raises attainable WPM several-fold — but with a comprehension measure too coarse to license "no comprehension cost" claims — supporting conservative default pacing and honest speed claims.

**Connection to Skim.** This study explains why Skim's grid can extend to 1000 WPM at all: with saccade programming removed, 1,171+ WPM is perceptually attainable, so the top of the 300–1000 band (`Sources/SkimCore/SpeedBand.swift:17-23`) and the ~69 ms word-exposure floor are physiologically defensible — at Skim's 1000 WPM ceiling a plain word gets 60 ms base via `Pacing.secondsPerToken` (`Sources/SkimCore/Pacing.swift:8-15`), right at that floor before multipliers lengthen it. But the mechanism demonstrated is speed headroom under a pass/fail 75% criterion on short passages: an immediate, coarse comprehension gate, not verbatim recall, inference, or delayed retention. It therefore cannot support the uncited "500–600 wpm" sustainable-cap claim at `docs/dragons.md:3` as a comprehension claim, and it justifies Skim keeping the default cruise at 400 (`:33`) and the `SpeedRamp` 300-WPM start (`Sources/SkimCore/SpeedRamp.swift:16-17`) well below what is merely attainable.

**Classification:** Partially supports.

---

#### Mapping: group B

| Source | Main finding | Evidence strength | Skim component (file) | Relationship to design | Architectural implication |
|---|---|---|---|---|---|
| Rayner et al. (2016) | Speed–accuracy trade-off; RSVP's removal of regressive saccades impairs recall at fast rates; only language skill raises speed without cost | strong (synthesis, not empirical) | Regression substitutes: `Sources/SkimCore/SentenceNavigation.swift:19-30`, `App/Threadline.swift`, `Sources/SkimCore/ResumeGlide.swift:15-22`; grid `Sources/SkimCore/SpeedBand.swift:17-23`; `docs/dragons.md:3` | Partially supports | Keep recovery affordances first-class; frame upper WPM bands as skimming; remove or cite the 500–600 WPM claim |
| Benedetto et al. (2015) | At ~250 WPM nominal, Spritz cut literal comprehension (60% vs. 72%), halved blink rate, raised workload; inference unaffected | moderate | Comprehension checks (`App/Comprehension/`, immediate recall), sentence/paragraph multipliers `Sources/SkimCore/Tokenizer.swift:34-39`, short-text clipboard posture; `docs/dragons.md:9` | Partially supports | Favor short texts; keep boundary pauses; treat immediate verbatim loss (not inference) as the risk comprehension checks probe; consider rest points in long sessions |
| Acklin & Papesh (2017) | Static text beat RSVP at 700 and 1,000 WPM; slower RSVP better for verbatim, faster for inferential; WMC no predictor | moderate | Upper grid bands 700–1000 (`Sources/SkimCore/SpeedBand.swift:17-23`, labels :68-76); scoring guidance-only (`ComprehensionScoring.swift:23`) | Challenges the design | Top half of the grid is a documented immediate-comprehension trade-off zone; never present Sprint/Blast as comprehension-safe; default 400 untested here |
| Di Nocera et al. (2018) | Inferential comprehension of a long text matched page reading at 250–350 WPM nominal, degraded at 400–450; nominal rates overstate delivered rates | moderate | `SpeedRamp` 300 start (`Sources/SkimCore/SpeedRamp.swift:16-17`), default cruise 400 (`Sources/SkimCore/SpeedBand.swift:33`), nominal WPM readout (`App/ReadingView.swift:1547-1562`), `Sources/SkimCore/Pacing.swift:8-15` | Partially supports | Ramp floor is comprehension-safe; default 400 sits at the degradation threshold (softened by multiplier-reduced effective rate); consider honest effective-WPM labeling; further undercuts `docs/dragons.md:3` |
| Juola et al. (1982) | RSVP of single words or small word groups supports accurate perception and good comprehension at moderate rates; rate is the comprehension lever | moderate | Core premise: `Sources/SkimCore/ORP.swift:23-40`, `PivotWord` (`App/ReadingView.swift:1262-1352`), `Sources/SkimCore/PhraseChunker.swift`, `Sources/SkimCore/Pacing.swift:8-15` | Supports the design | Single-word streaming is a legitimate reading mode; pacing (not max speed) is the control surface; phrase groups are a research-plausible future reader mode |
| Masson (1983) | Uniform RSVP impairs immediate gist/detail memory vs. skimming; ~500 ms sentence-boundary pauses restore much of the loss; 1,000 ms adds nothing | moderate | Boundary multipliers clause 1.4 / sentence 2.0 / paragraph 2.8 (`Sources/SkimCore/Tokenizer.swift:34-39`), paragraph breath (`App/ReaderViewModel.swift:161,1209-1219`); `docs/dragons.md:7` | Supports the design | Sentence-aware pacing is empirically the right architecture; multiplier magnitudes near the 500-ms effective pause are sufficient; headline WPM overstates effective rate |
| Rubin & Turano (1992) | Removing saccades raises maximum speed ~4× (1,171 vs. 303 WPM) at a lenient 75% comprehension criterion; ~69 ms minimum word exposure | moderate | Grid ceiling 1000 WPM (`Sources/SkimCore/SpeedBand.swift:17-23`), 60 ms base exposure at ceiling via `Sources/SkimCore/Pacing.swift:8-15`, conservative defaults (`SpeedBand.swift:33`, `SpeedRamp.swift:16-17`) | Partially supports | High bands are perceptually attainable but comprehension-uncertified; keep defaults conservative and speed claims honest; do not cite this as evidence against comprehension cost |

### C. Eye movements and the reading mechanisms RSVP removes

#### Rayner, K. (1998). *Eye movements in reading and information processing: 20 years of research*. Psychological Bulletin.

| | |
|---|---|
| **Research question** | What do eye movements reveal about moment-to-moment cognitive processing during reading and other information-processing tasks (music reading, typing, visual search, scene perception)? |
| **Method & population** | Narrative literature review synthesizing ~20 years of eye-tracking research (moving-window/boundary paradigms, eye-movement control, individual differences). Synthesized studies are primarily skilled adult readers of alphabetic scripts, plus less-skilled and dyslexic readers; no pooled N reported. |
| **Materials / IVs / measures** | Published eye-tracking studies; across them: window size/parafoveal availability, word frequency and linguistic properties, task type, reader skill. Measures: fixation durations, saccade lengths, regression rates, perceptual-span extent, reading speed. |
| **Main findings** | Reading proceeds via fixations of ~200–250 ms; the perceptual span extends 3–4 letters left and ~14–15 letter spaces right of fixation; eye-movement data reflect moment-to-moment cognitive/linguistic processing. Less-skilled and dyslexic readers show smaller spans, shorter saccades, more regressions. The widely cited 10–15% regression figure appears verbatim in this paper (“About 10-15% of the saccades are regressions”), confirmed against the full text during adversarial verification. |
| **Limitations** | Non-systematic single-author review; strongest for skilled adult readers of alphabetic English; over 25 years old, predating E-Z Reader refinements, SWIFT, and modern RSVP-app research. |
| **Evidence strength** | not-empirical (review) — authoritative synthesis but no new data or meta-analytic pooling. |

**Relevance to RSVP architecture.** This is the reference inventory of every mechanism RSVP removes at once: parafoveal preview across the 14–15-character rightward span, self-paced fixation-duration control, and regressive saccades used for comprehension repair. Its removal implies an RSVP engine must re-supply timing intelligence (longer exposure for long/infrequent words, boundary pauses) and backward navigation externally, since the eye can no longer do either.

**Connection to Skim.** Skim's compensations map onto this inventory directly: `Sources/SkimCore/Tokenizer.swift:34-39` implements per-word delay multipliers (long-word 1.15, clause 1.4, sentence 2.0, paragraph 2.8) as a substitute for fixation-duration control, and `Sources/SkimCore/SentenceNavigation.swift:19-30` (flick-back with a 2-token grace window) substitutes for regressions. However, the tokenizer has no word-frequency or predictability input anywhere (`Sources/SkimCore/Tokenizer.swift`, 246 lines, Foundation-only), so the frequency-sensitive half of the compensation is absent. Note also that `docs/dragons.md:4` asserts the "10–15%" regression rate uncited; adversarial verification confirmed the figure verbatim in this paper, so the doc's fix is simply to add the citation (Rayner, 1998).

**Classification:** Relevant but does not directly test it.

---

#### Rayner, K. (2009). *Eye movements and attention in reading, scene perception, and visual search (The 35th Sir Frederick Bartlett Lecture)*. Quarterly Journal of Experimental Psychology.

| | |
|---|---|
| **Research question** | How do eye movements reflect cognitive processing during reading, scene perception, and visual search, and what have reading paradigms (perceptual span, preview benefit, eye-movement control, computational models) revealed about visually guided cognition? |
| **Method & population** | Narrative review / invited lecture synthesizing decades of eye-tracking research; no new data. Underlying studies mostly skilled adult readers (N not reported). |
| **Materials / IVs / measures** | Published studies using moving-window/gaze-contingent and boundary paradigms plus computational models; manipulations of window size, preview validity, word frequency/predictability, task type. Measures: fixation durations, saccade lengths, regression rates, span extent, preview-benefit magnitude, landing positions, model fits. |
| **Main findings** | Eye movements index moment-to-moment cognitive activity; documents the perceptual span, parafoveal preview benefit, and eye-movement control models; argues reading research is methodologically ahead of scene-perception and visual-search research and its paradigms should transfer. |
| **Limitations** | Non-systematic single-author review; state of the field circa 2009; cross-domain transfer claims argumentative rather than tested; underlying studies lab-based with skilled adult readers. |
| **Evidence strength** | not-empirical (review) — canonical synthesis, but conclusions inherit rather than add evidence. |

**Relevance to RSVP architecture.** The canonical mid-career synthesis of the same three mechanisms — perceptual span, parafoveal preview benefit, and regressions (roughly 10–15% of saccades) — that fixed-location single-word presentation eliminates. Its removal implies the same compensation triad: frequency/length-sensitive per-word timing, sentence-boundary pauses, and cheap backward navigation.

**Connection to Skim.** Two of the three motivated compensations are shipped: boundary-sensitive pacing via `Sources/SkimCore/Tokenizer.swift:34-39` multipliers consumed by `Pacing.secondsPerToken` (`Sources/SkimCore/Pacing.swift:8-15`), and backward navigation via `Sources/SkimCore/SentenceNavigation.swift:19-30` plus the `Sources/SkimCore/ResumeGlide.swift:15-22` three-word back-step on pauses ≥2.0 s. The third — frequency/predictability-sensitive timing — is explicitly absent from the tokenizer, which uses only surface features (length, digits, punctuation). As a review, it validates Skim's compensation direction without quantifying whether these particular multiplier values suffice.

**Classification:** Relevant but does not directly test it.

---

#### McConkie, G. W., & Rayner, K. (1975). *The span of the effective stimulus during a fixation in reading*. Perception & Psychophysics.

| | |
|---|---|
| **Research question** | From how large a region around the fixation point do skilled readers pick up various types of visual information (letter identity, word shape, word-length pattern) during a single fixation? |
| **Method & population** | Gaze-contingent moving-window experiment (this paper introduced the paradigm): display mutilated in real time outside a window around fixation. Skilled adult readers; exact N not visible in the paywalled abstract. |
| **Materials / IVs / measures** | Continuous text on a computer-driven display yoked to an eye tracker; IVs: window size and type of information preserved outside it (letter identities, word shape, word-length/spacing pattern). Measures: saccade lengths, fixation characteristics, overall reading behavior. |
| **Main findings** | The span is limited and information-type-dependent: word-length pattern acquired out to 12–15 character positions rightward (mainly driving saccade lengths); letter and word-shape information no further than ~10 characters rightward. Useful per-fixation intake is a small region, far less than the visible line. (Leftward asymmetry of ~3–4 characters pinned down in closely following studies.) |
| **Limitations** | Small-N 1970s lab study (exact N unconfirmed); skilled adult English readers only, so the rightward asymmetry is script-direction-specific; 1975-era display/tracker timing; full text paywalled. |
| **Evidence strength** | strong — foundational paradigm-defining experiment, extensively replicated since. |

**Relevance to RSVP architecture.** Characterizes the perceptual span: per fixation, readers usefully process at most ~15 characters rightward and ~10 for actual letter identity. RSVP's single fixed-point word does not remove this mechanism so much as match its limit — but it implies a hard ceiling on how wide any single-exposure chunk can be before it would force within-chunk eye movements or lose information.

**Connection to Skim.** Skim's single-word pivot presentation (`Sources/SkimCore/ORP.swift:23-40` length-bucketed pivot, `Sources/SkimCore/PivotFit.swift:35-79` fixed-anchor fitting, anchor pinned at x=110pt in `App/ReadingView.swift:48-84`) sits comfortably inside the per-fixation intake this paper measured. More pointedly, `Sources/SkimCore/PhraseChunker.swift:53` caps phrases at `maxPhraseCharacters=16` — almost exactly the 12–15-character span limit — so the chunker's geometry is empirically well-chosen. The limit of applicability: the 15-character figure is for letter/length information in linear text with skilled English readers, and PhraseChunker currently has no production caller (readers still consume word tokens), so the ceiling is respected by design but untested in the shipped reading surface.

**Classification:** Supports the design.

---

#### Rayner, K. (1975). *The perceptual span and peripheral cues in reading*. Cognitive Psychology.

| | |
|---|---|
| **Research question** | How wide is the perceptual span in silent reading, and what kinds of information (semantic vs. gross visual features) are extracted from words at different distances from fixation? |
| **Method & population** | Gaze-contingent display-change experiment — the original invisible-boundary paradigm: critical words changed during saccades so the reader never saw the change; preview effects inferred from subsequent eye behavior. Skilled adult readers; exact N not visible in accessed sources. |
| **Materials / IVs / measures** | Passages on a CRT yoked to an eye-movement monitor, critical target words replaced mid-saccade. IVs: distance of the critical word from fixation; preview-target relationship (identical vs. altered visual/semantic properties). Measures: eye-movement behavior on/around the critical word. |
| **Main findings** | Semantic interpretation of a word begins 1–6 character spaces from fixation; at 7–12 spaces readers pick up only gross visual features (word shape, initial/final letters). Established parafoveal preview benefit and the boundary technique. |
| **Limitations** | Full text paywalled (N and author-stated limits unverified); presumably small 1970s single-lab sample on CRT displays; preview benefit since replicated extensively. |
| **Evidence strength** | strong — foundational, paradigm-defining, and heavily replicated. |

**Relevance to RSVP architecture.** Characterizes parafoveal preview: skilled readers pre-acquire word shape and initial/final letters of upcoming words before fixating them, effectively head-starting lexical access. RSVP presents each word cold at fixation with zero preview, so every word starts from scratch — a per-word processing cost natural reading never pays.

**Connection to Skim.** Skim cannot restore preview within single-word presentation; its mitigation is time, not space: the `Sources/SkimCore/Tokenizer.swift:34-39` long-word (1.15×) and boundary (1.4×/2.0×/2.8×) multipliers give extra exposure exactly where cold-start processing is hardest, and `Sources/SkimCore/SpeedRamp.swift:16-17,33-43` (every read eases from 300 WPM to cruise over 1.15 s) softens re-entry into the no-preview regime. The dormant `Sources/SkimCore/PhraseChunker.swift` (3-word, 16-char phrases) is the only path to genuine within-exposure preview, and it is not consumed by any reader yet. The multipliers are surface-feature heuristics; nothing in the pipeline is anticipatory about the *next* word, which is what preview actually provides.

**Classification:** Challenges the design.

---

#### Rayner, K., Slattery, T. J., Drieghe, D., & Liversedge, S. P. (2011). *Eye Movements and Word Skipping During Reading: Effects of Word Length and Predictability*. Journal of Experimental Psychology: Human Perception and Performance.

| | |
|---|---|
| **Research question** | Do word predictability and word length influence word skipping and fixation durations independently or interactively, across a wider range of word lengths (including words beyond the word-identification span) than previously tested? |
| **Method & population** | Eye-tracking during silent sentence reading with a 3 (length) × 2 (predictability) design, preceded by a cloze norming study. N=28 undergraduate native English speakers (eye-tracking); N=93 UC San Diego undergraduates (norming). |
| **Materials / IVs / measures** | 54 sentence pairs with embedded targets: short (4–6), medium (7–9), long (10–12 letters); predictable vs. unpredictable; frequency-matched across lengths. Measures: skipping probability, first/single fixation duration, gaze duration, total time, fixation count, adjusted gaze duration. |
| **Main findings** | Short words skipped far more than medium/long; predictable words skipped more and fixated ~11–33 ms less than unpredictable; no significant length × predictability interaction on any measure (independent effects). Long words beyond the identification span were still sometimes skipped, implying skipping decisions from partial parafoveal orthographic information. |
| **Limitations** | Low long-word skipping rates limited power for pre-skip fixation analyses; possible mislocated-fixation confounds in long-word conditions; modest N=28 undergraduate English readers. |
| **Evidence strength** | moderate — well-controlled factorial eye-tracking experiment, but modest single-population sample. |

**Relevance to RSVP architecture.** Characterizes word skipping: natural readers spend little or no fixation time on short and highly predictable words, with length and predictability acting as independent levers. RSVP removes skipping — every token gets its own exposure — so a flat cadence systematically over-allocates time to exactly the words the eye would have skipped, and the correct compensation has two independent inputs, not one.

**Connection to Skim.** Skim implements the length lever but inverted in scope: `Sources/SkimCore/Tokenizer.swift:34-39` lengthens long words (>8 letters, 1.15×) but gives short function words the same 1.0× base as content words — there is no short-word discount, and the code map confirms no word-frequency, predictability, or syntactic input anywhere in the tokenizer. The predictability lever is entirely absent. `Sources/SkimCore/PhraseChunker.swift:59-81` is the closest structural analogue: its frozen function-word `leaders` set merges exactly the short, predictable words this paper shows are skipped into a single exposure — but PhraseChunker has no production caller. Applicability limit: the 11–33 ms predictability effects are small relative to Skim's 300–1000 WPM grid steps (`Sources/SkimCore/SpeedBand.swift:17-23`), so the architectural implication is about relative allocation, not exact durations.

**Classification:** Partially supports.

---

#### Rayner, K., Slattery, T. J., & Bélanger, N. N. (2010). *Eye movements, the perceptual span, and reading speed*. Psychonomic Bulletin & Review.

| | |
|---|---|
| **Research question** | Do faster readers have a larger perceptual span than slower readers, and is the span affected by font type (fixed vs. proportional width) and intra-word letter spacing? |
| **Method & population** | Gaze-contingent moving-window paradigm during sentence reading; window conditions 1-word, 2-word, 3-word, and full-line control; masks matched in pixel width. N=32 UC San Diego undergraduates, median-split into fast (>258 wpm, mean 337) and slow (<258 wpm, mean 207) readers. |
| **Materials / IVs / measures** | 160 sentences (mean 11.1 words) in Consolas or Georgia, normal or 10%-reduced letter spacing. IVs: speed group, window size, font, spacing. Measures: reading rate, mean fixation duration, forward/regressive fixation counts, forward saccade length. |
| **Main findings** | Fast readers have a larger span: slow readers plateaued at a 2-word window (~205 wpm vs. ~207 full-line), while fast readers kept gaining through 3-word and full-line conditions (~237/277/302/314 wpm); Group × Window F(3,90)=12.37, p<.0001. Span unaffected by font type; slightly reduced letter spacing marginally increased rate. |
| **Limitations** | N=32 (16 per group) from one undergraduate population; the 3-word window (~14.9 letters) may still have under-measured fast readers' asymptote; single-sentence lab reading. |
| **Evidence strength** | moderate — clean interaction in a well-designed paradigm, but small median-split groups from a single population. |

**Relevance to RSVP architecture.** Characterizes the perceptual span as the mechanism behind individual reading-speed differences: fast readers' advantage lives in parafoveal preview beyond one word. A single-word RSVP stream removes precisely that advantage — slow readers (who mostly process the fixated word anyway) lose little, while naturally fast readers are capped below their normal-reading rate. RSVP therefore flattens individual differences.

**Connection to Skim.** This cuts both ways for Skim. The finding supports word-centric pivot presentation (`Sources/SkimCore/ORP.swift:58-66`, `App/ReadingView.swift:1262-1352`) as an equalizer at moderate speeds — slow readers plateau near ~205 wpm with one word visible, well below Skim's 400 WPM default cruise (`Sources/SkimCore/SpeedBand.swift:33`), where forced pacing rather than span is doing the work. But it implies the upper bands of the 300–1000 grid (`Sources/SkimCore/SpeedBand.swift:17-23`) ask fast readers to exceed their one-word-window ceiling (~237 wpm here) purely on exposure time, and the component that would restore span-like multi-word preview — `Sources/SkimCore/PhraseChunker.swift` with its 3-word/16-char units, closely matching the study's 3-word (~14.9-letter) window — exists in core but is wired to no reader. Applicability limit: the study's rates are self-paced natural reading, not externally paced RSVP, so the ceiling transfers as a caution, not a measured RSVP limit.

**Classification:** Partially supports.

---

#### Schotter, E. R., Tran, R., & Rayner, K. (2014). *Don't believe what you read (only once): Comprehension is supported by regressions during reading*. Psychological Science.

| | |
|---|---|
| **Research question** | Do regressions (backward eye movements to reread) causally support comprehension — and does eliminating rereading, as RSVP apps like Spritz do, impair understanding? |
| **Method & population** | Within-subjects eye-tracking with a trailing-mask paradigm: each word masked with x's once the eyes moved past it, so regressions yielded no new information — simulating RSVP's read-once constraint. EyeLink 1000; yes/no comprehension question per sentence; mixed-effects models; 1,409 trials retained. N=40 UC San Diego undergraduates, native English speakers. |
| **Materials / IVs / measures** | 40 garden-path (ambiguous) sentences with matched unambiguous versions + 40 fillers; yes/no questions probing the misparse. IVs: display (normal vs. trailing mask), sentence type (ambiguous vs. unambiguous). Measures: comprehension accuracy, gaze duration on subject noun, regression probabilities. |
| **Main findings** | Comprehension significantly worse under the trailing mask (b=−0.92, z=5.09, p<.001), and the cost was global — only marginally larger for garden paths (p=.06). First-pass reading unaffected. In normal reading, comprehension after a voluntary regression (84%) matched no-regression trials (78%); failing to regress under the mask yielded 71%. Regressions cost little time and repair failed comprehension; the authors question the viability of Spritz-style RSVP beyond short simple sentences. |
| **Limitations** | Single sentences and undergraduates; the trailing mask is not literally RSVP (eye movements and forward preview remained); single yes/no probes. |
| **Evidence strength** | strong — causal within-subjects manipulation with a direct RSVP-motivated design and clear effects. |

**Relevance to RSVP architecture.** The causal evidence on regressions: rereading is a cheap, effective comprehension-repair mechanism, and removing it degrades comprehension globally, not just on pathological sentences. RSVP's read-once stream removes it by construction, so any RSVP product needs first-class, low-cost backward affordances rather than treating regression as an edge case.

**Connection to Skim.** Skim's regression affordances are exactly the mitigation this paper argues for: `Sources/SkimCore/SentenceNavigation.swift:19-30` gives a horizontal flick that replays the sentence start, with a `graceWindow=2` so a flick near a sentence start reaches the *previous* sentence — matching the paper's evidence that repair often targets earlier material; `Sources/SkimCore/ResumeGlide.swift:15-22` back-steps 3 words with an eased re-entry after any pause ≥2.0 s, making even passive pauses mildly regressive; and the Threadline (`App/Threadline.swift`, highlight via `ReadingContext.proseMap`, `Sources/SkimCore/Context.swift:89-107`) restores full prose on pause for unbounded rereading. The limit: all of these require a deliberate gesture or a pause, whereas the paper's regressions are spontaneous mid-stream repairs (~250 ms saccades) the reader often makes without halting — so the comprehension cost during uninterrupted cruise at Skim's 300–1000 WPM remains, and this study directly questions that mode for anything beyond short simple sentences.

**Classification:** Challenges the design.

---

#### Mapping: group C

| Source | Main finding | Evidence strength | Skim component (file) | Relationship to design | Architectural implication |
|---|---|---|---|---|---|
| Rayner (1998) | Reading = ~200–250 ms fixations; span 3–4 left / 14–15 right; eye movements index cognition; more regressions in weaker readers | not-empirical (review) | Delay multipliers (`Sources/SkimCore/Tokenizer.swift:34-39`); flick-back (`Sources/SkimCore/SentenceNavigation.swift:19-30`); uncited claim at `docs/dragons.md:4` | Relevant but does not directly test it | Compensation triad partially shipped; add frequency-aware timing; the 10–15% figure is verbatim in this source — cite it |
| Rayner (2009) | Canonical synthesis of span, preview benefit, and regressions that fixed-point RSVP eliminates | not-empirical (review) | Pacing (`Sources/SkimCore/Pacing.swift:8-15`); ResumeGlide (`Sources/SkimCore/ResumeGlide.swift:15-22`) | Relevant but does not directly test it | Validates timing + back-nav compensations in direction, not magnitude; frequency/predictability input still missing |
| McConkie & Rayner (1975) | Per-fixation useful intake ≤ ~15 chars rightward (letters ≤ ~10) | strong | PhraseChunker 16-char cap (`Sources/SkimCore/PhraseChunker.swift:53`); pivot layout (`Sources/SkimCore/ORP.swift:23-40`) | Supports the design | Single-word display and the 16-char phrase ceiling match measured per-fixation intake; keep chunks under ~15 chars when PhraseChunker ships |
| Rayner (1975) | Parafoveal preview: semantic intake 1–6 chars out, gross features 7–12 chars out, before fixation | strong | Long-word/boundary multipliers (`Sources/SkimCore/Tokenizer.swift:34-39`); SpeedRamp (`Sources/SkimCore/SpeedRamp.swift:33-43`); dormant `Sources/SkimCore/PhraseChunker.swift` | Challenges the design | Every RSVP word starts cold; only multi-word phrase exposure can restore genuine preview — wire PhraseChunker to a reader |
| Rayner, Slattery, Drieghe & Liversedge (2011) | Short and predictable words skipped far more; length and predictability act independently | moderate | Tokenizer multipliers, no frequency/predictability input (`Sources/SkimCore/Tokenizer.swift:34-39`); function-word `leaders` set (`Sources/SkimCore/PhraseChunker.swift:59-81`) | Partially supports | Flat base cadence over-allocates to skippable words; add a short/function-word discount or ship function-word-merging phrases |
| Rayner, Slattery & Bélanger (2010) | Fast readers exploit a larger span; slow readers plateau at a 2-word window (~205 wpm), fast readers gain through 3 words+ | moderate | Speed grid and 400 default (`Sources/SkimCore/SpeedBand.swift:17-23,33`); pivot word (`App/ReadingView.swift:1262-1352`); unwired `Sources/SkimCore/PhraseChunker.swift` | Partially supports | Single-word RSVP flattens individual differences and caps fast readers; phrase chunks (~3 words/16 chars) are the path to higher honest WPM bands |
| Schotter, Tran & Rayner (2014) | Blocking rereading degrades comprehension globally; regressions are cheap and repair comprehension; Spritz-style RSVP questioned | strong | Flick-back with grace window (`Sources/SkimCore/SentenceNavigation.swift:19-30`); 3-word back-step (`Sources/SkimCore/ResumeGlide.swift:15-22`); Threadline (`App/Threadline.swift`, `Sources/SkimCore/Context.swift:89-107`) | Challenges the design | Skim ships the recommended regression affordances, but they are gesture/pause-gated — uninterrupted cruise still carries the measured comprehension cost |

### D. Word recognition and focal alignment

A note on evidence types in this group: the first four sources establish the general optimal-viewing-position (OVP) phenomenon — fixation-position effects in normal reading and in isolated-word recognition. None of them tests RSVP. The only source here that directly tests Spritz-style ORP alignment inside an RSVP paradigm is Kosch et al. (2020), and it found **no measurable benefit** of ORP centering or red pivot-letter highlighting. On the evidence in this digest, there is no direct experimental validation that highlighted-ORP alignment improves RSVP outcomes; the pivot design rests on inference from the OVP literature, not on RSVP trials.

---

#### Rayner (1979). *Eye guidance in reading: Fixation locations within words*. Perception.

| | |
|---|---|
| **Research question** | Whether fixation locations during reading are random or under stimulus/cognitive control, and where within words readers preferentially land. |
| **Method & population** | Descriptive analyses of eye-movement records from natural text reading: within-word landing positions, conditional fixation probabilities, and saccade length vs. upcoming-word length. Skilled adult readers implied; N not visible in accessible sources. |
| **Materials / IVs / measures** | Connected English text of varying word lengths under eye tracking. IVs: word length of fixated and upcoming words; prior-word fixation. Measures: within-word landing position by letter, fixation probability, saccade length. |
| **Main findings** | Fixation locations are systematically nonrandom: readers land at a preferred viewing location roughly halfway between the beginning and the middle of a word (just left of center), with longer words fixated nearer center. Saccade length scales with upcoming word length. Introduced the concept later termed the preferred viewing location (PVL). |
| **Limitations** | Descriptive single-lab study; N not visible; 1970s apparatus and monospaced display; correlational landing-site analysis, not experimental manipulation. The PVL result was later replicated many times. |
| **Evidence strength** | strong — foundational descriptive finding, heavily replicated in later large-corpus landing-position studies. |

**Relevance to RSVP architecture.** This is the origin of the claim that the eye's natural target within a word is left of geometric center, which motivates aligning each flashed RSVP word so its recognition point sits at the reader's fixed gaze position instead of centering words. It describes where eyes land in *natural* reading with saccades; it does not measure recognition speed at imposed positions, and it says nothing about RSVP.

**Connection to Skim.** Skim's pivot-selection table in `Sources/SkimCore/ORP.swift:23-40` picks a pivot letter by length bucket (1st letter for 1-char words up to the 5th for 14+), which reproduces Rayner's pattern that the preferred position sits between word beginning and center and drifts rightward-in-letters (but stays left-of-center proportionally) as words lengthen. `PivotFitSolver.solve` (`Sources/SkimCore/PivotFit.swift:35-79`) then pins that pivot's optical center to the fixed anchor at x=110pt (`App/ReadingView.swift:48-84`), so the word appears where a saccading eye would have landed. The mechanism is a transplant: Rayner shows the eye's *targeting preference*; Skim assumes placing the word at that preference confers the same benefit when there is no saccade to make — an assumption this paper cannot itself confirm.

**Classification:** Relevant but does not directly test it.

---

#### O'Regan & Jacobs (1992). *Optimal viewing position effect in word recognition: A challenge to current theory*. Journal of Experimental Psychology: Human Perception and Performance.

| | |
|---|---|
| **Research question** | How the fixation position within a word at word onset affects word-recognition speed, and whether current word-recognition theories can account for it. |
| **Method & population** | Laboratory chronometric experiments with experimentally controlled initial fixation position in isolated printed words; naming latency and lexical decision time by fixated letter position (method details partly from secondary sources; primary abstract paywalled). Adult readers, French-language stimuli per secondary sources; N not visible in retrieved sources. |
| **Materials / IVs / measures** | High- and low-frequency words of 4, 5, 7, 9, and 11 letters. IVs: initial fixation position, word length, word frequency, task (naming vs. lexical decision). Measures: naming latency, lexical decision time; related work links viewing position to refixation probability. |
| **Main findings** | Recognition speed depends strongly on the fixated position: performance peaks at an optimal viewing position near or slightly left of word center and degrades on either side at roughly 20 ms per letter of deviation. Fixating the OVP also lowers refixation probability. The OVP effect has since replicated across tasks, languages (English, French, Japanese, Arabic, Chinese), and populations. |
| **Limitations** | Isolated single-word presentation, not natural sentence reading; N not visible (likely small-N psychophysics); original stimuli in one language, generality via later replications; exact OVP shifts with word length and script; latencies are indirect proxies for comprehension; method details drawn partly from secondary sources due to paywall. |
| **Evidence strength** | strong — chronometric effect with a quantified gradient, replicated across tasks, languages, and populations. |

**Relevance to RSVP architecture.** This is the closest general-OVP analogue to the RSVP situation: fixation position was *imposed* rather than chosen, just as an RSVP display imposes where the word falls relative to the stationary eye. The ~20 ms-per-letter misalignment cost gives the quantitative argument that pivot placement matters at RSVP speeds — though the study itself involved no rapid serial presentation.

**Connection to Skim.** At Skim's 300–1000 WPM grid (`Sources/SkimCore/SpeedBand.swift:17-23`), each word gets roughly 60–200 ms of display via `Pacing.secondsPerToken` (`Sources/SkimCore/Pacing.swift:8-15`); a 20 ms-per-letter recognition penalty would consume a large fraction of that budget, which is the strongest single justification for `PivotFitSolver`'s fixed-anchor discipline (`Sources/SkimCore/PivotFit.swift:35-79` shrinks font to minimum before ever shifting the pivot off anchor) and for the length-bucket pivot in `Sources/SkimCore/ORP.swift:23-40` approximating the slightly-left-of-center OVP. The limit of applicability: the 20 ms gradient was measured in naming/lexical decision on isolated words, not in continuous RSVP with context, so the magnitude may not transfer even if the direction does — and Kosch et al. (2020, below) failed to detect any alignment effect in actual RSVP.

**Classification:** Partially supports.

---

#### Nazir, Heller & Sussmann (1992). *Letter visibility and word recognition: The optimal viewing position in printed words*. Perception & Psychophysics.

| | |
|---|---|
| **Research question** | Whether the OVP effect is caused by letter visibility declining with eccentricity from fixation (visual-acuity account) or by other cues such as word shape. |
| **Method & population** | Laboratory word-recognition experiments with controlled fixation position; interletter spacing increased to reduce letter visibility at a given eccentricity, and word shape disrupted via mixed capitalization (e.g., 'aTtEmPt'). Adult participants; N not stated in accessible sources. |
| **Materials / IVs / measures** | Printed words at varying fixation positions, in normal form, spaced form (e.g., 'a_t_t_e_m_p_t'), and case-alternated form. IVs: viewing position, interletter spacing, word-shape integrity. Measures: recognition time and accuracy by fixation position. |
| **Main findings** | Increased interletter spacing exaggerated the viewing-position curve, as the acuity account predicts; destroying word shape lowered overall performance but did not change the curve's shape. The OVP effect is therefore driven largely by letter visibility falling off with distance from fixation, not by word-shape cues. |
| **Limitations** | Classic single-lab behavioral study; N not visible; isolated-word recognition under controlled fixation may not generalize to continuous reading; later work (Stevens & Grainger 2003) refined the acuity account, showing letter visibility alone does not explain the left-of-center asymmetry. |
| **Evidence strength** | moderate — clean mechanistic manipulation, but single lab, unreported N, and the acuity account was later shown incomplete. |

**Relevance to RSVP architecture.** By locating the cause of the OVP in eccentricity-dependent letter visibility, this paper implies the effect operates in any static-fixation display — including RSVP — and predicts that anything increasing letter eccentricity (wide spacing, misalignment) steepens the recognition penalty. It is mechanism evidence, not an RSVP test.

**Connection to Skim.** The acuity mechanism bears on two concrete choices. First, it explains *why* `ORP.split`'s before/pivot/after decomposition (`Sources/SkimCore/ORP.swift:58-66`) plus the fixed anchor (`App/ReadingView.swift:48-84`, pivotAnchorX=110) should matter: the pivot letter sits at maximum visibility and the rest of the word at eccentricities the layout controls. Second, it directly cautions against typography that spreads letters: Skim's rendering uses modest tracking of 0.5 on a semibold rounded system font (`App/ReadingView.swift:1275-1280`), and the finding argues against ever raising that tracking or adding decorative spacing, since spacing exaggerated the viewing-position penalty. Applicability limit: the spacing manipulation was extreme (underscore-separated letters), so it bounds the direction of the effect, not the cost of Skim's 0.5pt tracking.

**Classification:** Partially supports.

---

#### Brysbaert & Nazir (2005). *Visual constraints in written word recognition: evidence from the optimal viewing-position effect*. Journal of Research in Reading.

| | |
|---|---|
| **Research question** | Why written word recognition depends on where in the word the eye fixates, and what visual, informational, learned, and neuroanatomical factors produce the OVP effect. |
| **Method & population** | Narrative literature review synthesizing eye-fixation and letter-visibility studies; no new experiment or participant sample. Draws on readers of left-to-right (French, Dutch) and right-to-left (Hebrew, Arabic) languages. |
| **Materials / IVs / measures** | Published OVP and letter-visibility studies with cross-linguistic comparisons. Reviewed IVs: fixation position, letter distance from fixation, outer vs. inner letter status, left vs. right visual field, reading direction. Measures: OVP curves, letter identification accuracy. |
| **Main findings** | The fixated letter is most visible and visibility declines with distance, position, and visual field. In left-to-right languages the OVP lies between the beginning and middle of the word. Four factors interact: (1) distance to the farthest letter, (2) more informative word beginnings, (3) learned habitual fixation positions, (4) right-visual-field letters projecting directly to the left hemisphere. In Hebrew and Arabic the fourth factor counteracts the first three, weakening the asymmetry. |
| **Limitations** | Narrative (non-systematic, non-meta-analytic) review with no new data; relative weights of the four factors are inferential; based mostly on isolated-word paradigms; limited language set. |
| **Evidence strength** | strong — convergent multi-factor synthesis across languages and paradigms, though the factor weighting is inferential. |

**Relevance to RSVP architecture.** The review consolidates the case that an RSVP display should align each word so the recognition point — between beginning and middle, shifting with word length — sits at the fixed gaze position, and it explicitly justifies a *length-dependent* pivot rule over any fixed focal-letter rule. It also flags that the asymmetry is language- and script-dependent, so a left-of-center pivot is a left-to-right-language design, not a universal.

**Connection to Skim.** This is the best single justification for the *shape* of Skim's pivot table: `Sources/SkimCore/ORP.swift:23-40` maps length buckets to pivot ordinals (2nd letter for 2–5 letters, up to 5th for 14+), implementing exactly the length-dependent, between-beginning-and-middle placement the review derives from its four-factor account, rather than a constant offset. The same account bounds applicability: Skim's tokenizer and pivot logic are frozen English-only (`Sources/SkimCore/Tokenizer.swift:19-32` English abbreviation lists), and the review shows the left-of-center asymmetry weakens or reverses in right-to-left scripts, so the pivot table should not be assumed correct if non-LTR text is ever pasted. As a review of isolated-word and natural-reading work, it still provides no RSVP-specific test of the shipped design.

**Classification:** Supports the design.

---

#### Kosch, Schmidt, Thanheiser & Chuang (2020). *One does not Simply RSVP: Mental Workload to Select Speed Reading Parameters using Electroencephalography*. Proceedings of the 2020 CHI Conference on Human Factors in Computing Systems (CHI '20).

| | |
|---|---|
| **Research question** | How RSVP Text Alignment and Presentation Speed should be calibrated to readers' processing ability, and whether EEG can serve as a real-time workload measure for selecting those parameters. |
| **Method & population** | Within-subjects 3×3 lab experiment (Alignment × Speed) plus a full-text PDF baseline, Latin-square counterbalanced, with concurrent 32-channel EEG; per condition, 10 comprehension questions and NASA-TLX; repeated-measures ANOVAs and leave-one-out regression. N = 18 recruited (7 female, 11 male, age M = 27, SD = 3.7), 17 analyzed; non-regular RSVP users. |
| **Materials / IVs / measures** | Ten ~548-word excerpts from Quinn & Nation (1974) with unique 10-question sets; 55pt RSVP font. IVs: Text Alignment (centered; ORP-centered without color; ORP-centered with red-colored ORP letter, Spritz-like) × Speed (200/350/500 WPM). Measures: comprehension, raw NASA-TLX, normalized IAF alpha and frontal theta power, time-savings vs. normal reading speed, blinks, regression accuracy. |
| **Main findings** | Text Alignment had no significant effect on any primary measure — comprehension (F = 0.85, p = .44), workload (F = 1.39, p = .26), IAF (F = 2.37, p = .13), theta (F = 1.00, p = .38) — and no Alignment × Speed interactions. Speed drove everything (e.g., IAF F = 491.19, p < .001, ω² = .61): faster speeds raised workload and reduced comprehension. 350 WPM preserved comprehension and cortical activity comparable to normal reading (+56.6 WPM saved); 500 WPM saved more time (+206.6 WPM) at a comprehension and effort cost; 200 WPM slowed readers (−93.4 WPM vs. baseline M = 293.4). IAF/theta predicted speed gain well (R² = .96/.97) but not workload or comprehension. |
| **Limitations** | Only three speeds (<200 WPM untested); possible prior-knowledge confound in comprehension; exclusively untrained RSVP readers; modest sample (17 analyzed); lab-based, no mobile/in-motion conditions. |
| **Evidence strength** | moderate — well-controlled with physiological measures, but N = 17 untrained readers means the alignment null may reflect limited power or lack of RSVP practice rather than a true absence of effect. |

**Relevance to RSVP architecture.** This is the only study in this digest that directly tests Spritz-style ORP alignment and red pivot-letter highlighting *inside* RSVP, and it found no measurable benefit on comprehension, subjective workload, or cortical effort. It relocates the calibration burden onto presentation speed, identifying ~350 WPM as a zone that preserves comprehension while beating normal reading speed.

**Connection to Skim.** The null alignment result bears directly on the accent-colored pivot rendered via `Color.readingPivot(warmth:)` at `App/ReadingView.swift:1290` and the whole ORP stack (`Sources/SkimCore/ORP.swift:23-40`, `Sources/SkimCore/PivotFit.swift:35-79`): in the one direct test available, neither ORP centering nor pivot coloring changed outcomes for untrained readers at 200–500 WPM, so Skim's pivot machinery should be understood as plausibly-harmless inference from OVP theory, not validated benefit. Conversely, the speed findings substantively support Skim's timing architecture: the `SpeedBand` grid defaulting to 400 WPM cruise (`Sources/SkimCore/SpeedBand.swift:17-23,33`) sits between the study's comprehension-preserving 350 and costly 500, and `SpeedRamp`'s eased start from 300 WPM (`Sources/SkimCore/SpeedRamp.swift:16-17,33-43`) keeps entry near the no-cost zone. Applicability limits: N = 17 non-RSVP users at three speeds, so it neither rules out an alignment benefit for practiced readers or at Skim's 500–1000 WPM upper bands, nor tested variable word timing like Skim's delay multipliers (`Sources/SkimCore/Tokenizer.swift:34-39`).

**Classification:** Challenges the design.

---

#### Mapping: group D

| Source | Main finding | Evidence strength | Skim component (file) | Relationship to design | Architectural implication |
|---|---|---|---|---|---|
| Rayner (1979) | Fixations land nonrandomly at a preferred viewing location just left of word center; introduced the PVL concept | strong | Length-bucket pivot (`Sources/SkimCore/ORP.swift:23-40`); fixed anchor (`App/ReadingView.swift:48-84`) | Relevant but does not directly test it | Pivot placement mirrors natural landing sites, but the benefit of imposing that position in a saccade-free display is assumed, not shown here |
| O'Regan & Jacobs (1992) | Recognition speed peaks at an OVP slightly left of center; ~20 ms cost per letter of deviation | strong | `PivotFitSolver` fixed anchor (`Sources/SkimCore/PivotFit.swift:35-79`); per-token time budget (`Sources/SkimCore/Pacing.swift:8-15`) | Partially supports | Quantifies why misalignment is expensive inside 60–200 ms word budgets; keep the anchor rigid (shrink font before shifting), but the gradient is from isolated words, not RSVP |
| Nazir, Heller & Sussmann (1992) | OVP effect driven by letter visibility falling with eccentricity, not word shape; extra letter spacing worsens it | moderate | `ORP.split` layout (`Sources/SkimCore/ORP.swift:58-66`); font tracking 0.5 (`App/ReadingView.swift:1275-1280`) | Partially supports | Keep tracking tight and letters compact around the pivot; avoid decorative spacing that raises eccentricity penalties |
| Brysbaert & Nazir (2005) | OVP lies between beginning and middle, produced by four interacting factors; asymmetry is script-dependent | strong | Length-bucket pivot table (`Sources/SkimCore/ORP.swift:23-40`); English-only tokenizer lists (`Sources/SkimCore/Tokenizer.swift:19-32`) | Supports the design | Justifies length-dependent pivot ordinals over a fixed offset; flags that the pivot rule is LTR-English-specific and should not be presumed valid for RTL scripts |
| Kosch et al. (2020) | In RSVP, ORP centering and red ORP-letter highlighting had no effect on comprehension, workload, or EEG; speed drove all outcomes, with ~350 WPM comprehension-preserving | moderate | Accent pivot color (`App/ReadingView.swift:1290`); ORP/PivotFit stack; `SpeedBand` 300–1000 default 400 (`Sources/SkimCore/SpeedBand.swift:17-23,33`); `SpeedRamp` (`Sources/SkimCore/SpeedRamp.swift:16-17,33-43`) | Challenges the design | The pivot/highlight machinery lacks demonstrated RSVP benefit for untrained readers; calibration effort belongs in the speed grid, and the 400 WPM default near the 350 no-cost zone is well supported |

### E. Timing and linguistic structure

#### Pollatsek, Juhasz, Reichle, Machacek & Rayner (2008). *Immediate and Delayed Effects of Word Frequency and Word Length on Eye Movements in Reading: A Reversed Delayed Effect of Word Length*. Journal of Experimental Psychology: Human Perception and Performance.

| | |
|---|---|
| **Research question** | How do the frequency and length of an adjective influence eye fixations on that adjective (immediate effects) and on the following noun (delayed/spillover effects) during natural sentence reading? |
| **Method & population** | Three eye-tracking experiments (silent sentence reading, Dual Purkinje tracker); Experiments 2–3 used a gaze-contingent boundary paradigm denying parafoveal preview; findings tested against E-Z Reader 10 simulations. Undergraduates, approximately N = 32–40 per experiment. |
| **Materials / IVs / measures** | 48 target sentences with adjective–noun pairs; adjective frequency (roughly 100–1,000 vs. 0–10 per million) crossed with length (3–4 vs. 7–9 letters); preview availability manipulated. Measures: gaze duration (primary), first-fixation and single-fixation duration, skipping, go-past time, regressions, landing positions. |
| **Main findings** | Immediate effects as expected: longer gaze on low-frequency and on long adjectives. Delayed effects diverged: low frequency produced standard spillover onto the noun, but length produced a *reversed* delayed effect — 12–45 ms longer gaze on the noun after SHORT adjectives, attributed to saccadic overshoot, poorer landing positions, larger orthographic neighborhoods, and misidentification/repair. |
| **Limitations** | Modest undergraduate samples; unclear which neighborhood properties drive the effects; the reversed effect is partly model-explained rather than experimentally isolated; constructed adjective–noun sentences limit generality. |
| **Evidence strength** | strong — three converging experiments with a preview-controlled boundary paradigm plus computational-model validation. |

**Relevance to RSVP architecture.** Per-word processing time depends jointly on lexical frequency and word length, supporting frequency- and length-sensitive display durations rather than a flat WPM clock. But the reversed delayed length effect warns that some length effects in normal reading are oculomotor/parafoveal artifacts that RSVP eliminates, so length-based pacing should be grounded in lexical processing cost, not raw spillover patterns.

**Connection to Skim.** Skim's only word-difficulty input is length: the longWord=1.15 multiplier (>8 letters/digits) and complex-number=1.15 rule at `Sources/SkimCore/Tokenizer.swift:34-39` and `:235-245`; the code map confirms there is no word-frequency, predictability, or syntactic-complexity input anywhere (`Sources/SkimCore/Tokenizer.swift`, whole file). This paper validates keeping a length term (immediate length effects on gaze are real lexical cost) while exposing the frequency gap: low-frequency words carry immediate *and* spillover cost that Skim's uniform base duration in `Pacing.secondsPerToken` (`Sources/SkimCore/Pacing.swift:8-15`) does not absorb. The reversed length spillover, being an eye-movement targeting artifact, does *not* transfer to RSVP — Skim rightly should not pad the word *after* a short word.

**Classification:** Partially supports.

---

#### Kliegl, Nuthmann & Engbert (2006). *Tracking the Mind During Reading: The Influence of Past, Present, and Future Words on Fixation Durations*. Journal of Experimental Psychology: General.

| | |
|---|---|
| **Research question** | Beyond immediate effects of the fixated word, do length, frequency, and predictability of the previous word (lag effects) and the upcoming word (successor effects) also influence current fixation durations — implying distributed/parallel rather than strictly serial word processing? |
| **Method & population** | Large-scale corpus-analytic eye-tracking study: nine pooled samples, regression-type analyses of first-pass single-fixation and gaze durations as a function of properties of words n−1, n, n+1 plus fixation-location and saccade-amplitude variables; EyeLink I/II recording. N = 222 readers aged 16–84 (German native speakers); predictability norms from a separate sample of 272. |
| **Materials / IVs / measures** | Potsdam Sentence Corpus: 144 German sentences (1,138 words), length and frequency decorrelated; CELEX frequency (0–25,153 per million), cloze predictability (logit-transformed). IVs: length, frequency, predictability of words n−1, n, n+1. Measures: single-fixation and gaze durations, fixation probabilities (skipping, refixation). |
| **Main findings** | Replicated immediate length/frequency/predictability effects across 222 readers; newly demonstrated lag effects (low-frequency word n−1 lengthens fixation on word n) and successor effects, including an inverted n+1 predictability effect (more predictable next word → longer current fixation). Concludes the mind processes several words in parallel, challenging immediacy/eye-mind assumptions. |
| **Limitations** | Correlational corpus-regression design, not experimental manipulation; parafoveal-on-foveal effects and the parallel-processing interpretation were directly contested by Rayner et al. (2007) as possibly reflecting mislocated fixations and calibration error; isolated German sentences; heterogeneous samples on two tracker models. |
| **Evidence strength** | strong — 222 readers with well-normed materials, though correlational and with a published contested interpretation of the successor effects. |

**Relevance to RSVP architecture.** Natural reading distributes recognition across neighboring words via parafoveal preview and carryover — exactly the support structure RSVP removes by showing one word at a time. It argues per-word durations should be modulated by length, frequency, and predictability, and that pacing should absorb spillover cost from a difficult previous word rather than assuming each word finishes within its own slot.

**Connection to Skim.** Skim's max-not-sum multiplier composition at `Sources/SkimCore/Tokenizer.swift:117-124` assigns each token an independent delay with no carryover term, and the tokenizer has no frequency or predictability input (`Tokenizer.swift:34-39` covers only length, numbers, and punctuation boundaries) — so the lag-effect finding identifies a concrete gap: a rare word's processing cost bleeds into the next display slot that Skim's per-token model cannot represent. It also implicates the fixed-length `PhraseChunker` limits (`maxWordsPerPhrase=3`, `maxPhraseCharacters=16` at `Sources/SkimCore/PhraseChunker.swift:52-53`), which could restore some multi-word parallelism RSVP removes, though the chunker has no production caller. Applicability limit: these are eye-movement data from self-paced natural reading, so effect sizes do not translate directly into RSVP multiplier values.

**Classification:** Challenges the design.

---

#### Just & Carpenter (1980). *A Theory of Reading: From Eye Fixations to Comprehension*. Psychological Review.

| | |
|---|---|
| **Research question** | Can moment-to-moment eye-fixation durations during natural reading be explained by a process model of comprehension at word, clause, and text levels — do readers' pauses index the cognitive load of the currently fixated material? |
| **Method & population** | Eye-tracking combined with the READER computational model (built on eye-mind and immediacy assumptions); multiple regression of per-word gaze durations on psycholinguistic predictors. Undergraduate/college students (exact N not visible in the sources fetched). |
| **Materials / IVs / measures** | Scientific passages from popular magazines (Newsweek, Time), including the "flywheel" passage, classified into text-grammatical categories. IVs: word frequency, word length, serial position, clause/sentence-final position, clause importance. Measure: gaze duration per word; variance explained (reported as 72% in citing literature). |
| **Main findings** | Readers pause longer where processing load is greater: on infrequent words, on important clauses, and at sentence ends where inferences are made — extra gaze time on clause- and sentence-final words ("wrap-up"). Introduced the eye-mind and immediacy assumptions. |
| **Limitations** | Single study, small undergraduate sample, narrow genre; eye-mind/immediacy assumptions later contested (preview and spillover effects); regression methodology drew a published critique (Olson, Kliegl & Davidson); correlational, no experimental manipulation of boundary position. |
| **Evidence strength** | moderate — foundational and high-variance-explained, but a single correlational study whose core assumptions have been contested. |

**Relevance to RSVP architecture.** RSVP removes the reader's ability to self-allocate extra gaze time, so the pacer must supply that time itself: added delay at clause and sentence boundaries (wrap-up) and for low-frequency/long words is a comprehension requirement, not a stylistic choice.

**Connection to Skim.** This is the direct theoretical warrant for Skim's boundary delay ladder — clause=1.4, sentence=2.0, paragraph=2.8 at `Sources/SkimCore/Tokenizer.swift:34-39`, carried on the token's `Boundary` enum (`Sources/SkimCore/ReadingToken.swift:6-11`) and converted to time by `Pacing.secondsPerToken` (`Sources/SkimCore/Pacing.swift:8-15`): sentence-final wrap-up load → 2.0× dwell at the period. It equally supports the longWord=1.15 rule but flags the same frequency gap as Kliegl et al. — Just & Carpenter found infrequent words demand extra time, and Skim's uniform base duration ignores frequency entirely. Limit: the study is self-paced eye-movement reading, so it establishes *that* boundary time is needed, not that 1.4/2.0/2.8 are the right ratios for paced presentation.

**Classification:** Supports the design.

---

#### Warren, White & Reichle (2009). *Investigating the causes of wrap-up effects: Evidence from eye movements and E-Z Reader*. Cognition.

| | |
|---|---|
| **Research question** | Do clause- and sentence-final wrap-up effects reflect increased integrative processing, or do other mechanisms (e.g., oculomotor/low-level responses to punctuation) contribute? Do integrative complexity and punctuation interact at the critical word? |
| **Method & population** | Eye-tracking experiment (EyeLink 1000, 1000 Hz) with a 2×3 factorial manipulation at a critical word, followed by E-Z Reader simulations. N = 48 University of Pittsburgh undergraduates, native English speakers. |
| **Materials / IVs / measures** | 54 sentence items; critical verb was sentence-final (period), ended a comma-marked clause, or an unmarked clause; complexity via syntax (simple conjunction vs. object cleft); font/spacing controlled. Measures: first-fixation, gaze, go-past, regressions out, saccade length, landing position. |
| **Main findings** | Punctuation reliably lengthened reading times across measures; complexity affected mainly regression measures; the two factors did not interact. E-Z Reader reproduced the pattern by varying integration time and integration-failure probability — integration-only accounts of wrap-up are incomplete; low-level responses to punctuation contribute alongside integration. |
| **Limitations** | Single small-N study (48) with one 54-item materials set; E-Z Reader imperfectly predicted first-fixation effects in complex conditions; natural eye-movement reading, so extension to paced presentation is inferential. |
| **Evidence strength** | moderate — a clean factorial design with model corroboration, but single small-sample study. |

**Relevance to RSVP architecture.** Boundary pauses are partly triggered by the punctuation mark itself, not solely by integration demand, and boundary cost is separable from syntactic complexity. That legitimizes a punctuation-driven pacing rule: extra display time keyed to commas and periods is a defensible proxy without parsing the sentence.

**Connection to Skim.** Skim's timing is punctuation-driven by construction: the 12-rule decision table at `Sources/SkimCore/Tokenizer.swift:128-157` assigns clause=1.4 on `, ; :` and internal em/en dashes, sentence=2.0 on terminators, ellipsis (`…` or ≥2 periods) always 2.0, with sentence-vs-clause disambiguated by next-word capitalization (`:178-187`) — and no syntactic-complexity input exists, which this paper's punctuation-main-effect/no-interaction result renders reasonable rather than merely convenient. The finding also aligns with the project constraint that delay multipliers encode timing, not sentence meaning. Limit: complexity did move regression measures, and RSVP offers no regressions except the manual sentence flick (`Sources/SkimCore/SentenceNavigation.swift:19-30`), so punctuation timing alone cannot cover complex-syntax repair.

**Classification:** Supports the design.

---

#### Hirotani, Frazier & Rayner (2006). *Punctuation and intonation effects on clause and sentence wrap-up: Evidence from eye movements*. Journal of Memory and Language.

| | |
|---|---|
| **Research question** | Whether clause- and sentence-final wrap-up effects reflect pausing driven by punctuation and implicit intonational phrasing (a prosodic "dwell time" account) rather than purely semantic/integrative processing. |
| **Method & population** | Three eye-tracking experiments during silent sentence reading, comparing critical words at clause-internal, clause-final (± comma), and sentence-final positions; Exp 1 crossed boundary/punctuation with sentence complexity; Exp 2 tested non-redundant commas at obligatory intonational boundaries (vocatives, parentheticals); Exp 3 restrictive vs. non-restrictive relatives. Adult English readers (university lab samples); per-experiment N not visible in sources accessed. |
| **Materials / IVs / measures** | English sentences manipulating critical-word position, comma presence, complexity, and comma-at-obligatory-intonational-boundary structures. Measures: first-pass fixation times on critical/pre-boundary regions and total sentence reading times. |
| **Main findings** | A clause-final comma facilitated overall sentence reading times even though first-pass times were longer at comma-marked clause ends — readers dwell at punctuation and it pays off globally. Fixations on the critical word: longest sentence-finally, intermediate at comma-marked clause ends, shortest at unmarked clause-final and clause-internal positions; no complexity × punctuation interaction. Exps 2–3 supported an intonation/implicit-prosody account; readers exploit punctuation the way listeners use intonation. |
| **Limitations** | Small psycholinguistic lab samples; Warren, White & Reichle (2009) noted the complexity manipulation may have been too weak to rule out the integrative account; natural eye-movement reading of punctuated English, so other presentation modes are inferential. |
| **Evidence strength** | moderate — three converging experiments, but small samples and a later-noted weak complexity manipulation. |

**Relevance to RSVP architecture.** Readers naturally dwell at commas and clause/sentence boundaries as at intonational phrase breaks, and that dwelling speeds overall comprehension. An RSVP pacer should insert extra display time at punctuation-marked boundaries because it otherwise removes the reader's ability to self-schedule these wrap-up pauses.

**Connection to Skim.** The paper's ordinal dwell pattern — sentence-final > comma-marked clause-final > unmarked positions — is exactly the monotone ordering of Skim's multipliers: sentence=2.0 > clause=1.4 > none=1.0 at `Sources/SkimCore/Tokenizer.swift:34-39`, applied as max-not-sum at `:117-124`. Mechanism: prosodic dwell time at punctuation → boundary tokens get proportionally longer display slots via `Pacing.secondsPerToken` (`Sources/SkimCore/Pacing.swift:8-15`). The facilitation result (commas speed *total* reading) supports treating these delays as throughput-positive rather than overhead. Notably, Skim gives *unmarked* clause boundaries nothing — its tokenizer keys only on punctuation characters — which this paper's short unmarked-clause-final fixations suggest is roughly the right call. Limit: eye-movement dwell durations do not calibrate the exact 1.4/2.0 ratios for paced display.

**Classification:** Supports the design.

---

#### Fodor (2002). *Prosodic Disambiguation In Silent Reading*. Proceedings of the North East Linguistic Society (NELS) 32, GLSA Publications.

| | |
|---|---|
| **Research question** | Does silent reading involve a mentally projected (implicit) default prosodic contour, and does that contour causally influence syntactic ambiguity resolution (the Implicit Prosody Hypothesis)? |
| **Method & population** | Theoretical synthesis plus review of CUNY-group experiments, with a four-step abductive test procedure; reviewed evidence includes self-paced silent reading (Hirose 1999, Japanese), production duration measurements, and attachment questionnaires (Lovric et al., Croatian). Not a single-experiment paper; the one visible N is ten college students in the Croatian production study. |
| **Materials / IVs / measures** | Syntactically ambiguous sentences across three constructions and four languages: Japanese pre-nominal modifier attachment (short vs. long modifiers), relative-clause attachment (N1-N2-RC), Croatian genitives ± the prosodically potent but semantically empty preposition "od". IVs: constituent length ("heaviness") and prosodic-boundary-inducing function words. Measures: self-paced reading times; pre-pausal lengthening (e.g., N1 +113 ms with "od", p<.01); attachment percentages (e.g., "od" lowered high attachment from 69.8% to 56.3% for long RCs, p<.01). |
| **Main findings** | Purely phonological manipulations shift ambiguity resolution in silent reading the same way overt prosody shifts it in listening, across constructions and languages; Fodor concludes implicit prosody is a cause, not a correlate, of parsing preferences. Long constituents attract prosodic breaks at their edges; short ones resist them. |
| **Limitations** | Implicit prosody cannot be directly observed — established only abductively; step 3 (ruling out direct non-prosodic effects) is the weakest link; introspection unreliable; key Croatian data from only ten participants; some cited evidence unpublished at the time. Citation note: the originally supplied citation conflated this with Murakami et al. (2024, Glossa Psycholinguistics); cite the NELS 32 paper. |
| **Evidence strength** | moderate — cross-linguistic converging evidence for a coherent hypothesis, but abductive, review-based, and resting partly on very small samples. |

**Relevance to RSVP architecture.** Silent readers impose a prosodic contour with phrase- and clause-boundary structure, so a pacer that inserts time at prosodic boundaries aligns with the reader's internal rhythm rather than fighting it. It also warns that phrase chunking is itself a prosodic act: chunk boundaries at unnatural prosodic positions could bias parsing and hurt comprehension.

**Connection to Skim.** For timing, the IPH gives Skim's punctuation-keyed clause/sentence/paragraph multipliers (`Sources/SkimCore/Tokenizer.swift:34-39`) a mechanism — they land where the inner voice pauses — including the ellipsis-always-2.0 and internal em/en-dash-as-clause rules at `:178-187` and `:34-39`. For chunking, it bears directly on `PhraseChunker` (`Sources/SkimCore/PhraseChunker.swift:52-88`): the greedy function-word-leader rule with `maxWordsPerPhrase=3` and `maxPhraseCharacters=16` approximates small prosodic words but is length-capped, not prosody-aware, so it could split constituents at prosodically unnatural points; since the chunker has no production caller, the risk is currently latent. Limit: the evidence is about ambiguity resolution in self-paced reading, not paced single-word display, so it motivates boundary placement principles rather than specific multiplier values.

**Classification:** Relevant but does not directly test it.

---

#### Mapping: group E

| Source | Main finding | Evidence strength | Skim component (file) | Relationship to design | Architectural implication |
|---|---|---|---|---|---|
| Pollatsek et al. (2008) | Immediate frequency and length effects on gaze; frequency spillover is standard but delayed length effect is *reversed* (oculomotor artifact) | strong | longWord=1.15 rule; absent frequency input (`Sources/SkimCore/Tokenizer.swift:34-39`, `:235-245`) | Partially supports | Keep length term; add frequency sensitivity; do not import eye-movement spillover patterns into RSVP timing |
| Kliegl, Nuthmann & Engbert (2006) | Length, frequency, predictability of words n−1, n, n+1 all modulate fixation durations; processing is distributed across words | strong | Max-not-sum per-token multiplier, no frequency/predictability input (`Sources/SkimCore/Tokenizer.swift:117-124`); dormant `PhraseChunker` (`Sources/SkimCore/PhraseChunker.swift:52-53`) | Challenges the design | Per-token independent delays cannot absorb lag/spillover cost of hard previous words; frequency/predictability modulation and carryover are missing |
| Just & Carpenter (1980) | Gaze time tracks processing load: longer on infrequent words and at clause/sentence ends (wrap-up) | moderate | Boundary delay ladder 1.4/2.0/2.8 and `Boundary` enum (`Sources/SkimCore/Tokenizer.swift:34-39`, `Sources/SkimCore/ReadingToken.swift:6-11`, `Sources/SkimCore/Pacing.swift:8-15`) | Supports the design | Wrap-up pauses at boundaries are a comprehension requirement RSVP must supply; frequency gap remains |
| Warren, White & Reichle (2009) | Punctuation itself lengthens reading times; no punctuation × complexity interaction — wrap-up is not integration-only | moderate | Punctuation-keyed 12-rule decision table (`Sources/SkimCore/Tokenizer.swift:128-157`, `:178-187`) | Supports the design | Punctuation-driven delay rules are a legitimate proxy without syntactic parsing; complexity-driven regressions remain uncovered except manual flick |
| Hirotani, Frazier & Rayner (2006) | Readers dwell at commas/sentence ends as at intonational breaks (sentence > comma-clause > unmarked); commas speed total reading | moderate | Monotone multiplier ordering 2.0 > 1.4 > 1.0 (`Sources/SkimCore/Tokenizer.swift:34-39`, `:117-124`) | Supports the design | Boundary delays are throughput-positive prosodic dwell time; no delay at unmarked clause ends is consistent with the data |
| Fodor (2002) | Implicit prosody: silent readers project a default prosodic contour that causally shapes parsing; constituent length attracts/repels breaks | moderate | Boundary multipliers (`Sources/SkimCore/Tokenizer.swift:34-39`); length-capped greedy chunking (`Sources/SkimCore/PhraseChunker.swift:52-88`) | Relevant but does not directly test it | Pacing at punctuation aligns with inner-voice rhythm; if PhraseChunker ever ships, chunk boundaries must respect default prosodic phrasing, not just character caps |

### F. Phrase-based and adaptive RSVP

#### Cocklin, Ward, Chen & Juola (1984). *Factors influencing readability of rapidly presented text segments*. Memory & Cognition, 12(5), 431–442.

| | |
|---|---|
| **Research question** | How should text be segmented and presented in RSVP to maximize comprehension relative to normal page reading — specifically the roles of practice, inter-segment information overlap, segment size/duration, and linguistic structure of segments. |
| **Method & population** | Three laboratory experiments on a computer terminal: Exp. 1 compared normal page vs. RSVP segments over several days of practice with an overlapping- vs. non-overlapping-segment manipulation; Exp. 2 crossed segment size and duration across rates and text difficulties (a secondary account describes six window sizes from 5.9 to 19.6 characters and rates from 200 to 800 WPM); Exp. 3 compared short idea units vs. random segments of equal average length. Participant N and demographics not stated in the retrieved records. |
| **Materials / IVs / measures** | Paragraph-length texts of varying difficulty; IVs: presentation format, segment overlap, segment size × duration, rate, difficulty, segment structure (idea units vs. random), days of practice. Measure: paragraph comprehension scores. |
| **Main findings** | With several days of practice, RSVP comprehension equaled normal page reading. Overlapping successive segments slightly hurt comprehension. Comprehension was maximal for segments averaging about 12 character spaces across rates and difficulties. Meaningful idea-unit segments beat random segments of equal average length. Authors conclude an optimized RSVP format could be superior for some text-processing tasks. |
| **Limitations** | 1984 terminal-era study; N not visible in retrieved records; short experimental sessions rather than sustained real-world reading; the ~12-character optimum may interact with modern fonts/screens; benefits required days of practice, which casual first-time app users won't have. |
| **Evidence strength** | moderate — multi-experiment peer-reviewed design, but unreported N and dated apparatus limit confidence. |

**Relevance to RSVP architecture.** This is the foundational evidence that multi-word RSVP segments must be linguistically meaningful units with a character-length budget near ~12 characters, that successive segments should not overlap, and that comprehension improves with practice — so a segmenting engine should optimize for idea-unit boundaries under a hard length cap rather than uniform word counts.

**Connection to Skim.** `Sources/SkimCore/PhraseChunker.swift` implements exactly this shape: greedy left-to-right chunking capped at 3 words and 16 joined characters (`maxWordsPerPhrase=3` at :52, `maxPhraseCharacters=16` at :53), extending only through a frozen English function-word `leaders` set (:59-81) so chunks approximate idea units, never merging content words with each other, and emitting non-overlapping units with canonical `wordRange` bookkeeping (:120). Skim's 16-character budget sits just above the ~12-character comprehension optimum, and its function-word-leader rule is a cheap deterministic proxy for "idea unit," not a syntactic parse — the study tested linguist-formed idea units, so the proxy's fidelity is untested. Crucially, the code map records that `PhraseChunker` has no production caller (readers consume word tokens, per the pipeline note in the code map and `Sources/CoreChecks/main.swift` as its only consumer), so this evidence supports a designed-but-unshipped mechanism.

**Classification:** Supports the design.

---

#### Muter, Kruk, Buttigieg & Kang (1988). *Reader-Controlled Computerized Presentation of Text*. Human Factors, 30(4), 473–486.

| | |
|---|---|
| **Research question** | Whether giving readers control over RSVP — self-pacing, regressions (backward jumps), and analogue vs. digital speed control — is feasible, and how it affects reading speed, comprehension, and comfort versus normal page reading. |
| **Method & population** | Five laboratory experiments; self-paced RSVP at a fixed locus, with Exps. 2–5 adding regressions of varying sizes (back two words vs. back to sentence beginning) and analogue (mouse) vs. digital (keystroke) speed control; Exp. 5 had subjects read for over two hours in self-paced RSVP-with-regressions vs. normal page. Adult lab participants; per-experiment N not visible in accessible sources. |
| **Materials / IVs / measures** | Continuous text on a computer screen via fixed-locus RSVP with mouse/keystroke controls; IVs: self-pacing availability, regression availability/size, control modality, format (Exp. 5). Measures: reading speed, comprehension, regression-use frequency by size, speed-change frequency, subjective discomfort. |
| **Main findings** | Larger regressions yielded slower reading; sentence-beginning regressions were used more often than two-word regressions. Analogue vs. digital speed control made no difference to speed or comprehension, though analogue invited more speed changes. In Exp. 5 (2+ hours), discomfort did not differ from page reading, but RSVP speed was roughly half page-reading speed with no compensating comprehension advantage. Conclusion: reader control in RSVP is feasible but may result in slow reading. |
| **Limitations** | 1988 display/input hardware; per-experiment N not visible (likely small); materials and sessions differ from naturalistic mobile reading; era-typical coarse comprehension measures; results may reflect novice rather than practiced RSVP users. |
| **Evidence strength** | moderate — five converging peer-reviewed experiments including a long-duration test, but unknown Ns and dated hardware. |

**Relevance to RSVP architecture.** Establishes that the regression unit readers actually want is the sentence beginning, not a fixed word count; that slider-vs-stepper speed control is roughly equivalent for outcomes (analogue just invites fiddling); and that leaning too hard on self-pacing plus regressions can halve effective speed — so paced flow should be the default and control a lightweight interruption.

**Connection to Skim.** Skim's primary regression is exactly the one this paper found readers use: `Sources/SkimCore/SentenceNavigation.swift` maps flick-left to replay of the current sentence start, going to the previous sentence when within a 2-token `graceWindow` of the start (:19-30), triggered by a horizontal flick ≥44pt on the live surface (`App/ReadingView.swift:48-84,807-932`). The analogue-vs-digital null result bears on Skim's speed slide, which is analogue in gesture (vertical slide, 18pt deadzone over a 240pt span, `App/ReadingView.swift`) but digital in effect, quantizing onto the 300–1000 WPM, step-25 grid of `Sources/SkimCore/SpeedBand.swift` (:17-23) — a hybrid the paper suggests costs nothing in speed or comprehension while damping fiddling. The halved-speed caution maps onto Skim's default posture: continuous paced playback via sequential async sleeps (`App/ReaderViewModel.swift:1200-1223`) with pauses as brief holds/taps, not per-segment key advances; the paper did not test hold-to-read gating, so its speed penalty for fully self-paced RSVP does not directly quantify Skim's cost.

**Classification:** Supports the design.

---

#### Rahman & Muter (1999). *Designing an Interface to Optimize Reading with Small Display Windows*. Human Factors, 41(1), 106–117.

| | |
|---|---|
| **Research question** | What is the best way of presenting electronic text when display space is limited, maximizing efficiency (speed × comprehension) and preference — comparing RSVP and sentence-by-sentence formats (with/without completion meters) against a normal page, and whether self-paced RSVP with regressions can be made efficient. |
| **Method & population** | Two within-subjects lab experiments, each a 5-condition design (5×5 Latin/Graeco-Latin square) over two 1-hour sessions (Day 1 practice, Day 2 test); all experimental formats advanced sentence-by-sentence by key-press with a repeat-current-sentence regression key; Exp. 1 set within-sentence RSVP rate to each participant's page-reading speed, Exp. 2 fixed it at ~260 WPM; ANOVAs with Tukey/Bonferroni post-hocs. Exp. 1: N=20 university students (6 men, 14 women, ages 18–26, mean 21.1); Exp. 2: N=20 (6 men, 14 women, ages 19–38, mean 22.1); total N=40. |
| **Materials / IVs / measures** | 20 GRE study-guide passages (experimental mean 414 words), black-on-white on a 15-inch 640×480 Macintosh display, 12-point Geneva; completion meter showing sentences read/remaining. IVs: format (page, RSVP, RSVP+meter, sentence-by-sentence, sentence-by-sentence+meter); between experiments, within-sentence rate. Measures: WPM, comprehension (4–6 five-alternative MCQs per passage), efficiency (speed × comprehension), preference ranking. |
| **Main findings** | Exp. 1: sentence-by-sentence matched the page; RSVP paced at the reader's normal speed was significantly less efficient and least preferred; meters did not impair performance and were preferred in RSVP. Exp. 2 (fixed ~260 WPM within sentences): no significant efficiency or speed differences among the five conditions — the first demonstration known to the authors that self-paced RSVP with regressions matches page-reading efficiency; the meter reliably facilitated comprehension in sentence conditions; RSVP still least preferred. Design conclusions: slow RSVP by lengthening inter-sentence pauses or repeating sentences, keeping the within-sentence rate high enough to suppress eye movements; meters don't hurt and are usually preferred. |
| **Limitations** | N=20 per experiment, young students; only ~10 minutes of practice per format (authors note liking may grow with practice); only single-sentence regressions tested; few questions per passage; 1999 CRT and short GRE passages limit generalization to phones and long-form reading; meter's comprehension benefit may depend on heterogeneous passage lengths. |
| **Evidence strength** | moderate — well-controlled counterbalanced within-subjects design with full demographics, but small young samples and brief practice. |

**Relevance to RSVP architecture.** The key architectural prescription: modulate overall pace at sentence boundaries (pauses, repeats) while holding the within-sentence word rate high, provide a sentence-level regression, and show an unobtrusive completion indicator — and expect RSVP to be efficient yet disliked, so preference-oriented design matters independently of efficiency.

**Connection to Skim.** Skim's timing already concentrates slack at structural boundaries rather than dragging the word rate: `Sources/SkimCore/Tokenizer.swift` assigns delay multipliers of 2.0 at sentence and 2.8 at paragraph boundaries against a base word rate (:34-39), applied via `Pacing.secondsPerToken = (60/wpm) × multiplier` (`Sources/SkimCore/Pacing.swift:8-15`) — the paper's "lengthen inter-sentence pauses, keep within-sentence rate high" pattern in deterministic form. The repeat-current-sentence key corresponds to `Sources/SkimCore/SentenceNavigation.swift:19-30` (flick-left sentence replay), and the completion-meter finding supports Skim's 3pt progress hairline (`App/ReadingView.swift:1682-1702`) plus the parked-only time-left estimate (`ReaderViewModel:354-358`) — quiet, and per this evidence, costless or helpful. The preference warning maps to Skim's calm-surface constraints, though the study's ~260 WPM fixed rate and 400-word GRE passages sit below Skim's 300–1000 grid (`Sources/SkimCore/SpeedBand.swift:17-23`) and clipboard-length texts, so the null efficiency result should not be extrapolated to the top bands.

**Classification:** Supports the design.

---

#### Guo & Wang (2017). *SmartRSVP: Facilitating Attentive Speed Reading on Small Screen Wearable Devices*. CHI EA '17, ACM, pp. 1640–1647.

| | |
|---|---|
| **Research question** | Can camera-based visual attention tracking (as an implicit play/pause channel) and implicit physiological sensing (for real-time speed adjustment) make RSVP more enjoyable and practical on small-screen wearables such as smartwatches? |
| **Method & population** | System paper (SmartRSVP prototype) evaluated through two pilot studies — one on the camera-based attention play/pause feature, one on the feasibility of physiological-signal-driven speed adjustment. Pilot sample sizes not visible in retrieved records (the 40-participant three-study evaluation belongs to the authors' ICMI 2018 follow-up, not this abstract). |
| **Materials / IVs / measures** | SmartRSVP prototype on a smartwatch form factor with camera-based attention tracking as a play/pause channel and implicit physiological sensing for real-time speed adjustment; IV: presence of these features vs. traditional RSVP; measures: user feedback on the attention feature and feasibility indicators for adaptive speed (exact measures not visible in retrieved records). |
| **Main findings** | Positive feedback on the visual-attention play/pause feature and confirmed feasibility of the implicit speed-adjusting feature. (The stronger quantitative results — 57.5% vs. 23.9% comprehension, comfort 3.8 vs. 2.1, 83.3% adaptation precision across 40 participants — belong to the ICMI 2018 full paper.) |
| **Limitations** | CHI Extended Abstracts late-breaking work with lighter juried review; pilots only, with unreported (likely small) N; no formal comprehension or speed statistics in this version; smartwatch context may not transfer to phones; requires camera and physiological sensing hardware. |
| **Evidence strength** | weak — a juried late-breaking abstract reporting pilots with unreported N and no formal statistics. |

**Relevance to RSVP architecture.** Frames RSVP's core failure mode as attention lapses under forced serial presentation and proposes implicit, low-effort play/pause and effort-aware pacing as remedies — a direction statement rather than a result, superseded quantitatively by the 2018 full paper.

**Connection to Skim.** The mechanism this abstract gestures at — gate playback on a continuous attention signal instead of free-running — is what Skim implements without any sensing hardware: hold-anywhere-to-read with a 0.12s onset and release-to-pause (`App/ReadingView.swift:48-84,807-932`), so the finger itself is the explicit attention channel and lapses stop the stream by construction. Skim's re-entry then repairs the lapse: `Sources/SkimCore/ResumeGlide.swift` back-steps 3 words after a ≥2.0s pause and eases back in over 8 tokens (:15-22,37-57). The adaptive-speed half of the proposal is deliberately absent from Skim — the tokenizer has no attention/effort input (`Sources/SkimCore/Tokenizer.swift`, code map notes no frequency/predictability/complexity inputs), and comprehension scoring never auto-changes speed (`Sources/SkimCore/Comprehension/ComprehensionScoring.swift:23`) — so this source is directional inspiration for the pause channel only, on weak evidence.

**Classification:** Relevant but does not directly test it.

---

#### Guo & Wang (2018). *Towards Attentive Speed Reading on Small Screen Wearable Devices*. ICMI '18, ACM.

| | |
|---|---|
| **Research question** | Can camera-based visual attention tracking plus implicit PPG/HRV sensing make RSVP on smartwatch-sized displays more comprehensible, comfortable, and practical, including automatic play/pause on gaze loss and real-time speed adaptation to cognitive workload? |
| **Method & population** | Three controlled within-subjects lab studies of SmartRSVP: calibration-free binary eye-contact detection (Viola-Jones + cascaded pose regression + pupil-based gaze estimation, 21 fps) auto-pausing/resuming text, plus an RBF-SVM over 9 HR/HRV features from fingertip PPG that detects multitasking and cuts RSVP speed by 100 WPM. Study 1 (sitting, visual distractors): normal watch reading vs. traditional RSVP vs. SmartRSVP, N=18 (3 female, ages 19–46, mean 26, no RSVP experience). Study 2 (standing/treadmill walking at 1.5 mph): 2×2, N=12 (5 female, ages 18–34). Study 3 (dual-task workload; RBF-SVM vs. threshold baseline): N=14 (6 female, ages 25–33). 40 participants total; watch screen (42.0 × 35.9 mm) simulated on a Nexus 5X. |
| **Materials / IVs / measures** | Enron emails (mean 47 words), NYT articles (300–400 words), longer articles (mean 794 words); RSVP one word at a time in 20dp monospace aligned at the Optimal Recognition Point with the ORP letter in red, 200–500 WPM, tap to play/pause. IVs: interface, posture, induced workload, classifier. Measures: comprehension (literal recall), efficiency E = (words/duration) × comprehension, 5-point comfort, attention-tracking error rates, workload-classification accuracy/precision/recall, subjective ratings. |
| **Main findings** | Study 1 (sitting, distracted): comprehension 57.5% SmartRSVP vs. 23.9% traditional RSVP (p<0.0001) vs. 52.2% normal watch reading (n.s. vs. SmartRSVP); comfort 3.78 vs. 2.06 vs. 3.28; efficiency 67.16 vs. 43.93 vs. 65.16 wpm. Study 2: no significant comprehension/efficiency differences vs. normal watch reading standing or walking; SmartRSVP preferred while walking. Study 3: real-time workload detection at 70% accuracy, 83.3% precision, 50% recall (baseline 50/50/40); adaptation rated reliable (3.8) with future-use intent 4.1. Note: the headline 57.5% vs. 23.9% is under deliberate distraction, where traditional RSVP underperformed even normal watch reading. |
| **Limitations** | Small per-study samples (12–18), young population, single lab, no replication; simulated watch on a phone; literal-recall questions only, low absolute comprehension; indoor consistent lighting only; coarse binary workload detection with 50% recall; one-way fixed-magnitude speed adaptation; no tactile channel; gains are relative to unassisted RSVP under distraction, not to normal reading. |
| **Evidence strength** | moderate — three controlled studies with full statistics and demographics, but small samples and a distraction-specific headline effect. |

**Relevance to RSVP architecture.** The decisive result is that free-running fixed-rate RSVP collapses under divided attention (23.9% comprehension) and that cheap attention-gated pause/resume recovers essentially all of the loss (57.5%, on par with normal reading) — so an RSVP architecture should gate playback on a low-friction attention signal; automatic speed adaptation is feasible and welcomed but was deliberately kept coarse, one-way, and infrequent because fine-grained automatic changes risk disrupting reading.

**Connection to Skim.** Skim reaches the same gating outcome through the motor channel instead of the camera: playback runs only while the finger holds the surface (hold-to-read, 0.12s, release pauses; single tap pauses cruise — `App/ReadingView.swift:48-84,807-932`), so a distraction that pulls the hand or eyes away halts the stream, and `Sources/SkimCore/ResumeGlide.swift:15-22,37-57` (3-word back-step, eased 8-token re-entry after ≥2.0s pauses) plus `Threadline`'s paused prose context (`App/Threadline.swift:102-110`) rebuild the thread the paper shows lapses destroy. The paper's caution about fine-grained automatic speed change aligns with Skim's choices: speed changes are user-initiated on a discrete grid (`Sources/SkimCore/SpeedBand.swift:17-23`), the only automatic rate movements are the bounded, predictable `SpeedRamp` ease-in (`Sources/SkimCore/SpeedRamp.swift:16-17,33-43`) and resume glide, and comprehension results never auto-adjust speed (`Sources/SkimCore/Comprehension/ComprehensionScoring.swift:23`). Applicability limits: the evidence comes from 42mm simulated watch screens, 200–500 WPM, and deliberate-distraction protocols, whereas Skim runs 300–1000 WPM on phone/Mac; and hold-to-read demands continuous motor engagement the camera channel did not, a cost this study cannot price.

**Classification:** Supports the design.

---

#### Castelhano & Muter (2001). *Optimizing the reading of electronic text using rapid serial visual presentation*. Behaviour & Information Technology, 20(4), 237–247.

| | |
|---|---|
| **Research question** | Can added features — completion meter, shortened common-word durations, punctuation pauses, proposition-integration pauses, pause/resume control, sentence-oriented presentation — make disliked RSVP acceptable relative to page and sentence-by-sentence formats? |
| **Method & population** | Two within-subjects experiments. Exp. 1: 10 conditions (page, sentence-by-sentence, 8 RSVP variants factorially crossing completion meter, shortened common words at 115 vs. 230 ms (~260 WPM), punctuation pauses = 2× duration), magnitude-estimation preference (book page = 100); N=20 undergraduates (ages 19–24). Exp. 2: practice plus page vs. plain RSVP vs. modified RSVP (460 ms punctuation pauses, 460 ms proposition-integration pauses on clause-boundary words, pause/resume key); N=18 (ages 19–36). Total N=38. |
| **Materials / IVs / measures** | GRE study-guide passages, ~153 words each, black on white, centered words. IVs: presentation format; RSVP modifications (meter, word duration, punctuation pauses; then combined clause pauses + interruption control). Measures: preference ratings, WPM, comprehension % (mostly inferential MCQs), efficiency (WPM × accuracy). |
| **Main findings** | Exp. 1: page and sentence-by-sentence preferred over all RSVP variants (F(9,171)=8.47, p<.01); punctuation pauses were the best-liked modification (F(2,38)=6.84, p<.01); shortened common words gave no benefit; RSVP preference rose with practice (slope 4.32, p<.01). Exp. 2: modified RSVP significantly preferred over plain RSVP though page still won (F(2,34)=8.81, p<.01); efficiency did not differ across formats; modified RSVP was slower in WPM with numerically (n.s.) higher comprehension. Net: structure-aware pauses at punctuation and clause boundaries improved acceptability at no efficiency cost. |
| **Limitations** | Small undergraduate samples; ~260 WPM fixed within-sentence rate; short GRE passages; Exp. 2's kitchen-sink design cannot isolate which modification helped; little RSVP practice. |
| **Evidence strength** | moderate — factorial within-subjects design with reported statistics, but small samples and a confounded second experiment. |

**Relevance to RSVP architecture.** The most direct experimental support for punctuation- and clause-aware RSVP pacing plus user-controllable pausing: structure-linked pauses are the best-liked modification and cost nothing in efficiency, while speeding up frequent words yields no benefit — so pacing intelligence should live at linguistic boundaries, not in per-word frequency tricks.

**Connection to Skim.** Skim's `Sources/SkimCore/Tokenizer.swift` is a direct descendant of this prescription: deterministic delay multipliers of 1.4 at clause punctuation (`, ; :` plus internal em/en dashes), 2.0 at sentence ends, 2.8 at paragraph breaks (:34-39), resolved by a 12-rule decision table (:128-157) — Castelhano & Muter's fixed 460 ms punctuation/clause pauses expressed as WPM-relative multipliers through `Pacing.secondsPerToken` (`Sources/SkimCore/Pacing.swift:8-15`). Their no-benefit result for shortened common words is matched by an absence: Skim has no word-frequency input anywhere in the tokenizer (code map, Tokenizer section) — its only per-word slowdowns are long-word/complex-number 1.15× multipliers, which the study did not test. Their pause/resume key maps to Skim's richer control set (hold-to-read, tap-pause, `App/ReadingView.swift:48-84,807-932`), and the practice effect tempers first-session judgments of the app. One boundary must be respected per Skim's own constraints: these multipliers are timing only, and clause meaning must never be inferred back from a delay multiplier — Skim keeps structure in the token's `Boundary` enum (`Sources/SkimCore/ReadingToken.swift:6-11`), not in the number.

**Classification:** Supports the design.

---

#### Mapping: group F

| Source | Main finding | Evidence strength | Skim component (file) | Relationship to design | Architectural implication |
|---|---|---|---|---|---|
| Cocklin et al. (1984) | Idea-unit segments of ~12 characters beat random equal-length segments; RSVP matches page reading after practice; avoid segment overlap | moderate | `Sources/SkimCore/PhraseChunker.swift` (3-word/16-char function-word-leader chunks, no overlap) | Supports the design | Phrase mode is evidence-backed; the 16-char cap is near the ~12-char optimum, but the chunker must be wired to a reader to realize the benefit — it currently has no production caller |
| Muter et al. (1988) | Sentence-beginning regressions are the ones readers use; analogue vs. digital speed control makes no outcome difference; heavy self-pacing halves speed | moderate | `Sources/SkimCore/SentenceNavigation.swift:19-30` (flick-left sentence replay); `Sources/SkimCore/SpeedBand.swift:17-23` (stepped speed grid) | Supports the design | Keep sentence-flick as the canonical regression; the quantized slide-gesture speed control is safe; keep paced flow the default, control a lightweight interruption |
| Rahman & Muter (1999) | Self-paced RSVP with sentence regressions matches page efficiency when within-sentence rate stays high and slack goes to inter-sentence pauses; completion meters help or are neutral; RSVP still least preferred | moderate | `Sources/SkimCore/Tokenizer.swift:34-39` (2.0/2.8 sentence/paragraph multipliers); `App/ReadingView.swift:1682-1702` (progress hairline) | Supports the design | Modulate pace at sentence/paragraph boundaries, never by dragging the word rate; retain a quiet progress indicator; invest in preference (calm surface), not just efficiency |
| Guo & Wang (2017, CHI EA) | Pilot feedback positive for attention-gated play/pause and feasibility of implicit speed adaptation | weak | `App/ReadingView.swift:48-84,807-932` (hold-to-read gating) | Relevant but does not directly test it | Directional only: validates an implicit pause channel as RSVP's key fix; defer any adaptive-speed work to stronger evidence |
| Guo & Wang (2018, ICMI) | Under distraction, fixed-rate RSVP comprehension collapses to 23.9%; attention-gated pause/resume restores 57.5% (≈ normal reading); coarse one-way speed adaptation feasible and liked | moderate | `App/ReadingView.swift:48-84,807-932` (hold-to-read); `Sources/SkimCore/ResumeGlide.swift:15-22,37-57` (back-step re-entry); `ComprehensionScoring.swift:23` (no auto speed change) | Supports the design | Gating playback on a low-friction attention signal is the highest-leverage RSVP mechanic; avoid fine-grained automatic speed changes, which the authors deliberately did not attempt |
| Castelhano & Muter (2001) | Punctuation and clause-boundary pauses are the best-liked RSVP modification at no efficiency cost; shortening common words gives no benefit; acceptability grows with practice | moderate | `Sources/SkimCore/Tokenizer.swift:34-39,128-157` (clause 1.4 / sentence 2.0 / paragraph 2.8 multipliers, 12-rule table) | Supports the design | Keep pacing intelligence at linguistic boundaries as multipliers; do not add word-frequency speedups; treat structure (`Boundary` enum) and timing as separate facts |

### G. HCI, accessibility, and population studies

#### Rubin & Turano (1994). *Low vision reading with sequential word presentation*. Vision Research.

| | |
|---|---|
| **Research question** | Do inefficient eye movements explain why people with dense central scotomas (central field loss) read substantially slower than people without central vision loss? |
| **Method & population** | Within-subject comparison of RSVP vs conventional static page text; eye movements recorded via scanning laser ophthalmoscope in a subset of 4 subjects. N = 23 low-vision subjects: 14 with dense central scotomas (CFL), 9 without (noCFL). |
| **Materials / IVs / measures** | Text passages shown as RSVP (one word at a fixed location) vs page-formatted text; IVs: presentation mode and subject group; measures: reading rate (WPM), required word duration (ms/word), saccades per word. |
| **Main findings** | RSVP was faster than PAGE for both groups, but the gain was smaller for CFL subjects (1.5x ± 0.41) than noCFL (2.1x ± 0.38). All subjects made fewer saccades under RSVP (−1.3 ± 0.5 saccades/word), yet CFL subjects still needed longer word durations — so inefficient eye movements explain only part of the deficit; slower peripheral pattern decoding is a larger limiting factor. |
| **Limitations** | Small sample (N = 23; eye tracking in only 4); single lab study; short passages rather than sustained naturalistic reading; low-vision-specific findings may not generalize to normally sighted readers. |
| **Evidence strength** | moderate — direct within-subject measurement with eye-movement recording, but small N and short-passage tasks. |

**Relevance to RSVP architecture.** This is foundational evidence that RSVP's core mechanism — eliminating most saccades — genuinely speeds reading (~2x in subjects without central field loss). It also shows the gain is bounded by per-word decoding speed, implying that per-word duration, not raw WPM, is the real performance lever.

**Connection to Skim.** The mechanism this study validates is exactly what Skim's fixed-anchor rendering implements: the pivot letter's optical center is pinned at x=110pt (`App/ReadingView.swift:48-84`) with hard word cuts and no per-word animation (`App/ReadingView.swift:404,1211`), so the eye never saccades. The finding that decoding speed bounds the gain maps onto the delay-multiplier system in `Sources/SkimCore/Tokenizer.swift:34-39` (longWord = 1.15, complex number = 1.15), which lengthens duration where decoding is harder — though Skim's multipliers key only on length/digits, with no word-frequency or predictability input anywhere (`Sources/SkimCore/Tokenizer.swift`, decision table :128-157). Applicability limit: the population is low-vision adults, not Skim's normally sighted casual phone readers; the 2x speed figure comes from the noCFL subgroup and short lab passages, not sustained clipboard reading.

**Classification:** Supports the design.

---

#### Dingler, Rzayev, Schwind & Henze (2016). *RSVP on the go: implicit reading support on smart watches through eye tracking*. Proceedings of ISWC '16, ACM.

| | |
|---|---|
| **Research question** | Can implicit gaze-based control of smartwatch RSVP (auto-pausing when gaze leaves the display) improve comprehension over explicit touch controls, especially under distraction? |
| **Method & population** | Within-subjects lab experiment with a concurrent secondary monitoring task to simulate distraction; comprehension tests and NASA-TLX per condition; Wilcoxon-type tests. N = 15 (11 male, 4 female; mean age 26.5; mostly IT-background students; all non-native English speakers; none regular smartwatch wearers). |
| **Materials / IVs / measures** | ESL texts (~548 words) via RSVP on a Moto 360 smartwatch; Pupil Pro head-worn eye tracker; IV: control modality (explicit touch pause/resume vs implicit gaze pause/resume); measures: comprehension score, NASA-TLX, pause count, completion time, secondary-task errors. |
| **Main findings** | Gaze control gave significantly higher comprehension (Md = 18 vs 16; p = .041) but far more pauses (Md = 29 vs 8; p = .001) and longer completion times (354.1 s vs 313.3 s; p = .032). Workload and secondary-task performance did not differ. |
| **Limitations** | N = 15, homogeneous young IT participants reading in a second language; requires head-worn eye tracker; stationary lab only (walking avoided); comprehension gain costs reading time. |
| **Evidence strength** | weak — very small homogeneous L2 sample, impractical hardware, lab-only. |

**Relevance to RSVP architecture.** Demonstrates that RSVP's core fragility is missed words during attention lapses, and that pausing the stream the instant attention leaves it measurably improves comprehension at a modest time cost. Without eye tracking, the design translation is aggressive, low-friction pause/resume and backtracking.

**Connection to Skim.** Skim's hold-to-read gesture is a proxy for the study's attention signal: words play only while the finger is down (0.12s hold to start, release pauses; `App/ReadingView.swift:48-84,807-932`), so a glance away that lifts the finger stops the stream — the same mechanism as gaze-off auto-pause, but mediated by touch. `ResumeGlide` then compensates for the lapse: a pause ≥2.0s back-steps 3 words with an eased slow re-entry over 8 tokens (`Sources/SkimCore/ResumeGlide.swift:15-22,37-57`), returning the words an interruption would otherwise cost. Applicability limits: the study used a smartwatch with head-worn eye tracking and L2 readers in a stationary lab, none of which matches Skim's phone-in-hand casual reading; and Skim's finger proxy only fires when the user physically releases, so it cannot catch attention lapses where the finger stays down.

**Classification:** Supports the design.

---

#### Moussaoui, Siddiqi, Cheung & Niemeier (2025). *Reading without eye movements: Improving reading comprehension in young adults with attention-deficit/hyperactivity disorder (ADHD)*. Journal of the International Neuropsychological Society.

| | |
|---|---|
| **Research question** | Does reducing reliance on eye movements during reading improve reading comprehension in young adults with ADHD, given that impaired comprehension in ADHD is accompanied by altered eye movements? |
| **Method & population** | Within-subject comparison across FULL (standard paragraph, 35 s), PACED (word-by-word at its usual text location, 0.25 s/word), and RSVP (word-by-word at screen center, 0.25 s/word); 21 passages (~7 per condition), one 4-alternative MCQ each; online testing. N = 76 undergraduates: 38 with ADHD (median age 23.3), 38 neurotypical controls (median age 19.0). |
| **Materials / IVs / measures** | 21 short passages (~142 words, college level) with one four-alternative MCQ each; IVs: reading condition × group (interaction was the key test); measure: comprehension accuracy per condition. |
| **Main findings** | ADHD participants comprehended better under RSVP than under conditions requiring eye movements, benefiting by almost 13% relative to controls, who trended toward *worse* RSVP performance; group × condition interaction significant (χ² = 7.58, p = 0.022). Authors interpret eye movements as interfering with reading in ADHD, avoidable via RSVP. |
| **Limitations** | One MCQ per passage; only ~7 passages per condition; online-only; possible recruitment bias toward higher-performing ADHD participants; unreplicated single study; fixed 0.25 s/word (240 WPM) pacing only. |
| **Evidence strength** | moderate — decent N and a significant interaction, but single unreplicated study with thin comprehension measurement and one fixed speed. |

**Relevance to RSVP architecture.** This is the strongest evidence in the group that RSVP can be *comprehension-positive*, not merely neutral, for a specific population — by removing eye-movement demands. It supports calm centered single-word presentation and moderate default pacing, while cautioning against overclaiming benefits for neurotypical users.

**Connection to Skim.** This study directly underwrites the ADHD/distracted-reader positioning in `docs/skim-product-philosophy.md:102`, and the mechanism it credits — eliminating eye movements — is what the fixed pivot anchor in `App/ReadingView.swift:48-84` and `PivotFitSolver` (`Sources/SkimCore/PivotFit.swift:35-79`) provide. But there is a pacing mismatch: the benefit was demonstrated only at a fixed 240 WPM, below the bottom of Skim's 300–1000 WPM grid (`Sources/SkimCore/SpeedBand.swift:17-23`, default cruise 400 at :33); nothing in this study licenses extrapolating the ADHD comprehension gain to 400+ WPM. The neurotypical trend toward worse RSVP performance also means Skim's broader casual-reader audience should not be promised comprehension gains, only the ADHD subgroup — and even that from one unreplicated study.

**Classification:** Partially supports.

---

#### Schneps, Thomson, Chen, Sonnert & Pomplun (2013). *E-Readers Are More Effective than Paper for Some with Dyslexia*. PLOS ONE.

| | |
|---|---|
| **Research question** | Does reading on a small handheld e-reader with very short lines improve reading speed and comprehension relative to paper in high-school students with dyslexia, and do benefits depend on individual cognitive profiles? |
| **Method & population** | Within-subjects counterbalanced design: comparable passages at two difficulty levels on paper vs handheld device; individual-difference measures entered as moderators. N = 103 high-school students with dyslexia (mean age 17.09) at a specialized remedial school. |
| **Materials / IVs / measures** | iPod Touch, 42pt text, 3.40 words/line vs paper, 14pt Times, 13.94 words/line; Gates-MacGinitie passages and MCQs; moderators: visual attention (VA) span, TOWRE sight-word efficiency, TOWRE phoneme decoding; measures: comprehension (max 48) and speed (words/s). |
| **Main findings** | No overall main effect of medium; benefits were crossover interactions. Low-VA-span students (below 3.09) comprehended better on short lines while high-VA-span students did better on paper (p = .0114); poor decoders read faster on the device while strong decoders were faster on paper (p = .0451). ~32% fell in the VA range predicting device comprehension benefit, ~46% in the decoding range predicting speed benefit. Benefit attributed to short lines, not the device. |
| **Limitations** | Highly compensated sample already in intensive remediation at a specialized school; subset-specific crossover effects (short lines hindered strong readers); formatting cannot fix underlying phonological deficits; unreplicated in this report. |
| **Evidence strength** | moderate — solid N and counterbalanced design, but crossover effects in a non-representative remediated sample. |

**Relevance to RSVP architecture.** Supports the premise that shrinking horizontal text extent removes line-navigation demands that penalize readers with limited visual attention spans or weak decoding — the same demand RSVP removes entirely. The crossover interactions warn that minimal-span presentation is not universally better and should be a per-user choice.

**Connection to Skim.** Skim is the extreme endpoint of this study's short-line manipulation — one word at a fixed anchor (`App/ReadingView.swift:48-84`) rather than 3.4 words per line — so the mechanism (no return sweeps, no line navigation) plausibly transfers, but the study never tested single-word RSVP itself. The crossover finding cuts against Skim's current architecture: strong readers did better with conventional lines, yet Skim offers no per-user presentation choice — there is no phrase-mode or format setting in `App/SettingsView.swift` (the code map confirms: no font-size, no punctuation-timing, no phrase-mode setting), and `PhraseChunker` (`Sources/SkimCore/PhraseChunker.swift`) exists in core with no production caller. Population mismatch is substantial: remediated dyslexic high-schoolers doing test passages, not Skim's casual adult phone readers; the moderator profiles (VA span, TOWRE) that predict who benefits are invisible to Skim.

**Classification:** Partially supports.

---

#### Boo & Conklin (2015). *The impact of Rapid Serial Visual Presentation (RSVP) on reading by nonnative speakers*. Journal of Second Language Teaching and Research.

| | |
|---|---|
| **Research question** | For nonnative speakers of English, what is the impact of reading rate and single-word RSVP presentation on comprehension, relative to natural self-paced full-text reading and to native-speaker performance? |
| **Method & population** | Within-subjects counterbalanced experiment: self-paced full text on paper vs RSVP at 500 WPM vs RSVP at 1000 WPM, five MCQs per text; Wilcoxon signed-rank tests. N = 30 postgraduates: 15 native, 15 very high-proficiency nonnative English speakers (age M = 25.9). |
| **Materials / IVs / measures** | Three IELTS-adapted expository texts (<500 words) via "7 Speed Reading" software (center-aligned RSVP, not ORP); IVs: presentation mode/rate × speaker group; measure: percent MCQs correct, overall and split gist vs detail. |
| **Main findings** | Natives dropped from 81% (self-paced) to 57% at 500 WPM (p = .02) and 51% at 1000 WPM (p = .01), with no difference between 500 and 1000. Nonnatives' within-group impairment was weaker (only detail questions at 1000 WPM significant, p = .04), but against the native self-paced baseline they were impaired at both speeds. Native–nonnative comparisons at each speed were nonsignificant. |
| **Limitations** | 15 per group and few questions per condition (authors urge caution); only top-percentile nonnatives; one genre of three-option MCQs; traditional center alignment rather than ORP; desktop screen not handheld; no RSVP training; only 500 and 1000 WPM tested — no evidence about moderate speeds; no per-word timing adjustments. |
| **Evidence strength** | weak — very small groups, few items, and no moderate-speed or rhythm-adjusted conditions. |

**Relevance to RSVP architecture.** A clear warning that fixed-rate single-word RSVP at 500+ WPM substantially degrades comprehension even for skilled readers, so an RSVP app should default to moderate speeds and not claim comprehension parity at high rates. The authors' remedies — adjust per-word time for length/frequency/boundaries, mitigate the loss of regressions — map directly onto rhythm pacing and recovery affordances.

**Connection to Skim.** Skim implements both remedies the authors propose: rhythm-aware pacing via delay multipliers (longWord 1.15, clause 1.4, sentence 2.0, paragraph 2.8; `Sources/SkimCore/Tokenizer.swift:34-39`) fed into `Pacing.secondsPerToken` (`Sources/SkimCore/Pacing.swift:8-15`), and regression substitutes via `SentenceNavigation` flick-back (`Sources/SkimCore/SentenceNavigation.swift:19-30`) and the paused `Threadline` prose view (`App/Threadline.swift`). The unresolved tension is the speed grid: `SpeedBand` runs to 1000 WPM (`Sources/SkimCore/SpeedBand.swift:17-23`) — the exact rate at which natives scored 51% here — though the default cruise of 400 and the every-read `SpeedRamp` start at 300 (`Sources/SkimCore/SpeedRamp.swift:16-17`) keep defaults in the untested-but-plausibly-safer moderate zone. Note the tested software used center alignment, not Skim's ORP pivot (`Sources/SkimCore/ORP.swift:23-40`), and the population was desktop-reading postgraduates, so effect sizes may not transfer exactly.

**Classification:** Challenges the design.

---

#### Akthar, Harvey, Subramanian, Liversedge & Walker (2021). *A comparison of reading, in people with simulated and actual central vision loss, with static text, horizontally scrolling text, and rapid serial visual presentation*. Journal of Vision.

| | |
|---|---|
| **Research question** | Which text presentation format — static (single/multi-line), horizontally scrolling, or single-word RSVP — best supports reading speed, comprehension, and accuracy in people with central vision loss, and how do formats interact with eccentric-viewing strategies? |
| **Method & population** | Two within-subjects studies: Study 1, lab with gaze-contingent simulated 8-degree central scotoma plus eye tracking, N = 15 normally sighted undergraduates; Study 2, home-based tablets with actual macular degeneration, N = 37 adults (M = 77.5 years). Passages read aloud; standardized comprehension questions. |
| **Materials / IVs / measures** | YARC passages; Courier New 36pt white-on-black on a monitor (Study 1); Arial on iPad 2 / Galaxy Tab E (Study 2); IVs: presentation format × vision condition; measures: WPM, literal/inferential/overall comprehension, oral reading errors, recall, eye-movement metrics (Study 1). |
| **Main findings** | Scrolling text gave the best comprehension in both studies: with actual CVL, ~74% overall vs ~46% for RSVP (literal 79.5% vs 50.4%; inferential 70.6% vs 45.9%). RSVP error rates were dramatically higher (49.3% Study 1; 11.4% Study 2) than scrolling (1.1–1.4%) and static (<2%). Static formats were fastest. Participants largely failed to follow eccentric-viewing instructions; scrolling elicited smooth pursuit. Authors conclude scrolling has potential as a CVL reading aid. |
| **Limitations** | Simulated-scotoma generalizability; no eye tracking possible with actual CVL; oculomotor strategies of sighted participants may not match real scotomas; poor eccentric-viewing adherence; brief sessions preclude strategy development; modest samples (15 and 37). |
| **Evidence strength** | moderate — converging results across simulated and real CVL with standardized measures, but modest samples and brief sessions. |

**Relevance to RSVP architecture.** A direct caution against positioning RSVP as a low-vision accessibility aid: single-word RSVP produced the worst comprehension and by far the highest error rates for central vision loss, while scrolling text was far better. It underscores that word-at-a-time presentation removes the regressions and pursuit reading that support comprehension, so recovery affordances carry real weight.

**Connection to Skim.** Skim should not be marketed or extended as a macular-degeneration reading aid: the format it is built on scored ~46% comprehension against scrolling's ~74% in that population. Skim's accessibility surface is consistent with (but doesn't excuse) that boundary — support is sparse, with accessibilityLabels only on a few chrome buttons, no VoiceOver labels on the pivot word/gauge/progress, and Dynamic Type only in `Threadline` (`App/ReadingView.swift:301,323,586`; `App/Threadline.swift:90-96`; per the code map's Accessibility section). The comprehension safeguards the authors' findings make load-bearing do exist: `Threadline`'s full paused prose with token-to-NSRange highlighting via `ReadingContext.proseMap` (`Sources/SkimCore/Context.swift:89-107`) and sentence flick-back (`Sources/SkimCore/SentenceNavigation.swift:19-30`) restore the re-reading RSVP removes. Population mismatch runs both ways here: the elderly CVL sample is not Skim's audience, so the result forbids an accessibility claim rather than condemning the design for sighted casual readers.

**Classification:** Challenges the design.

---

#### Mapping: group G

| Source | Main finding | Evidence strength | Skim component (file) | Relationship to design | Architectural implication |
|---|---|---|---|---|---|
| Rubin & Turano 1994 | RSVP speeds reading ~2x (noCFL) by cutting saccades, but per-word decoding speed bounds the gain | moderate | Fixed pivot anchor (`App/ReadingView.swift:48-84`); delay multipliers (`Sources/SkimCore/Tokenizer.swift:34-39`) | Supports the design | Treat per-word duration as the performance lever; multipliers currently use only length/digits — no frequency or predictability signal |
| Dingler et al. 2016 | Auto-pausing when attention leaves the stream improves comprehension at a time cost | weak | Hold-to-read gesture (`App/ReadingView.swift:48-84,807-932`); `ResumeGlide` (`Sources/SkimCore/ResumeGlide.swift:15-22,37-57`) | Supports the design | Finger-down is a coarse attention proxy; back-step + eased re-entry recovers lapse-lost words without eye tracking |
| Moussaoui et al. 2025 | RSVP improved ADHD comprehension ~13% vs controls at fixed 240 WPM; controls trended worse | moderate | ADHD positioning (`docs/skim-product-philosophy.md:102`); speed grid (`Sources/SkimCore/SpeedBand.swift:17-23`) | Partially supports | Benefit shown only at 240 WPM — below Skim's 300 floor and 400 default; do not extrapolate the gain to cruise speeds or neurotypical users |
| Schneps et al. 2013 | Short lines helped low-VA-span and weak-decoding dyslexic students; crossover — strong readers better on paper | moderate | Single-word surface (`App/ReadingView.swift:48-84`); no presentation-choice setting (`App/SettingsView.swift`); dormant `PhraseChunker` (`Sources/SkimCore/PhraseChunker.swift`) | Partially supports | Minimal-span presentation should be a per-user choice; Skim ships one format with no format setting and no shipped phrase mode |
| Boo & Conklin 2015 | Fixed-rate RSVP at 500/1000 WPM cut native comprehension from 81% to 57%/51% | weak | Rhythm pacing (`Sources/SkimCore/Pacing.swift:8-15`, `Sources/SkimCore/Tokenizer.swift:34-39`); 300–1000 grid (`Sources/SkimCore/SpeedBand.swift:17-23`); `Threadline` (`App/Threadline.swift`) | Challenges the design | The grid's 500–1000 upper bands sit in the demonstrated comprehension-collapse zone; rhythm pacing and sentence-flick/Threadline are the study's own proposed mitigations but are untested at those rates |
| Akthar et al. 2021 | RSVP worst for central vision loss (~46% comprehension, highest errors); scrolling best (~74%) | moderate | Sparse accessibility (`App/ReadingView.swift:301,323,586`); Dynamic Type only in `Threadline` (`App/Threadline.swift:90-96`); recovery via `Sources/SkimCore/Context.swift:89-107` | Challenges the design | Never position Skim as a low-vision aid; keep and strengthen paused-context and re-reading affordances, which substitute for the regressions RSVP removes |

### H. Technical standards and text-processing references

#### Unicode Consortium (Josh Hadley, ed.) (2025). *Unicode Standard Annex #29: Unicode Text Segmentation*. Unicode Consortium, Unicode Standard Annex (Revision 47, Unicode 17.0.0).

| | |
|---|---|
| **What it is** | Normative technical standard specifying default algorithms for determining boundaries between grapheme clusters ("user-perceived characters"), words, and sentences in Unicode text. |
| **Key content** | Deterministic, rule-based boundary detection via character property tables plus ordered break/no-break rules; conformance clauses UAX29-C1–C3 permit either the default algorithms or declared tailored profiles for specific locales/environments; detects boundaries between elements rather than searching for the elements themselves. |
| **Limitations / scope notes** | Prescribes default behavior rather than testing reading outcomes; defaults are explicitly approximate for some scripts (languages without inter-word spaces require dictionary-based tailoring); a living document revised with each Unicode version, so citations should pin a revision number. |
| **Evidence strength** | not-empirical — a normative specification, not a study of reading behavior. |

**Relevance to RSVP architecture.** This is the authoritative, deterministic specification an RSVP tokenizer should follow (or consciously tailor) when splitting clipboard text into words and sentences, so that counts, progress, and sentence navigation behave consistently across languages, emoji, and combining sequences. Citing it grounds word/sentence segmentation in a stable normative standard rather than ad hoc whitespace heuristics.

**Connection to Skim.** Skim's tokenizer is a deterministic, Foundation-only whitespace word split at `Sources/SkimCore/Tokenizer.swift:105` with blank-line paragraph detection at `Sources/SkimCore/Tokenizer.swift:93-112` — it does not implement UAX #29 word segmentation, so the mechanism diverges wherever whitespace and Unicode word boundaries disagree (combining sequences, emoji ZWJ clusters, scripts without inter-word spaces would all arrive as single oversized "words"). Because `ReadingToken` ordinals (`Sources/SkimCore/ReadingToken.swift:15-45`) drive counts, progress, and the persisted `last_token_index` in `Sources/SkimCore/SkimStore.swift:206-221`, any future move toward UAX #29 segmentation would renumber tokens and silently invalidate saved positions. The English-only frozen abbreviation lists at `Sources/SkimCore/Tokenizer.swift:19-32` mark the tokenizer as an intentional English tailoring, which UAX #29's conformance model permits — but only if declared as such rather than assumed universal.

**Classification:** Challenges the design.

---

#### Kiss, T., & Strunk, J. (2006). *Unsupervised Multilingual Sentence Boundary Detection*. Computational Linguistics, 32(4), 485–525.

| | |
|---|---|
| **What it is** | Peer-reviewed journal paper introducing the Punkt system: an unsupervised, language-independent sentence boundary detector built on the insight that most period ambiguity comes from abbreviations. |
| **Key content** | Two-stage type/token classifier detects abbreviations via three context-independent properties (tight word–period collocation, shortness, internal periods), then applies token heuristics for initials and ordinals; uses no annotations, abbreviation lists, or case cues. Mean sentence-boundary accuracy 98.74% across eleven languages on newspaper corpora; abbreviation detection 99.38%; abbreviations constitute up to ~30% of boundary candidates. Basis of NLTK's Punkt tokenizer. |
| **Limitations / scope notes** | Corpus-based evaluation, mostly newspaper text, largely European period-marking orthographies; abbreviations are an open class so detection remains statistical; initials and ordinals need separate heuristics; deliberately ignores case cues that language-specific extensions could exploit. |
| **Evidence strength** | strong — large multilingual corpus evaluation with baselines and system comparisons, though no human participants. |

**Relevance to RSVP architecture.** An RSVP reader that paces on end-of-sentence pauses and supports sentence-flick navigation needs reliable boundary detection on arbitrary pasted text, and this paper shows period ambiguity is dominated by abbreviations, initials, and ordinals — exactly what a naive split-on-period tokenizer gets wrong. It justifies treating abbreviation-final periods specially rather than treating every period as a sentence end.

**Connection to Skim.** Skim's 12-rule ordered sentence-boundary decision table at `Sources/SkimCore/Tokenizer.swift:128-157` takes the frozen-list route Punkt was designed to avoid: 28 title abbreviations never end sentences and 26 context abbreviations end sentences only before an uppercase next word (`Sources/SkimCore/Tokenizer.swift:19-32`), with ellipsis and capitalization disambiguation at `Sources/SkimCore/Tokenizer.swift:178-187`. The mechanism difference matters because abbreviations are an open, productive class — any abbreviation outside the 54 frozen entries produces a spurious sentence boundary, which surfaces as a mistimed 2.0× pause (delay constants at `Sources/SkimCore/Tokenizer.swift:34-39`) and a wrong `SentenceNavigation` flick target (`Sources/SkimCore/SentenceNavigation.swift:19-30`). Skim's use of next-word capitalization is also a cue Punkt deliberately ignores for language independence, confirming that the current design is an English-only tailoring; errors are bounded in cost (a pause, not data loss) but structurally unavoidable with static lists.

**Classification:** Partially supports.

---

#### Read, J., Dridan, R., Oepen, S., & Solberg, L. J. (2012). *Sentence Boundary Detection: A Long Solved Problem?* Proceedings of COLING 2012: Posters, Mumbai, 985–994.

| | |
|---|---|
| **What it is** | Peer-reviewed benchmark survey running nine off-the-shelf SBD systems (rule-based, supervised, unsupervised) against six corpora spanning edited English and user-generated Web content, under a generalized task definition where every inter-character position is a candidate boundary. |
| **Key content** | Previously reported 99%+ accuracies do not hold under realistic conditions and largely reflect tuning to WSJ/Brown/GENIA; performance degrades along the formality dimension (Wikipedia > NLP blogs > Linux blogs); forcing boundaries at paragraph breaks and around mark-up block elements (headings, lists, pre-formatted text) substantially improved SBD; rule-based tokenizer and RASP were the most robust performers, with unsupervised Punkt fifth overall and competitive on blog data. |
| **Limitations / scope notes** | Several tools were trained on the very test corpora, inflating those scores; blog test sets are small (~1,000 sentences each); no tool fully supported mark-up processing so its contribution was approximated; English-only. |
| **Evidence strength** | moderate — systematic multi-system benchmark, but small informal-text samples and training/test contamination for some tools. |

**Relevance to RSVP architecture.** Punctuation-only sentence detection degrades markedly on informal, Web-sourced text — precisely what a clipboard-first reader ingests — so sentence-boundary errors will surface as mistimed pauses and navigation jumps. Its strongest positive result is that moderate document-structure interpretation (paragraph breaks as hard boundaries) is the single most reliable improvement on user-generated content.

**Connection to Skim.** Skim already implements the paper's headline recommendation mechanically: blank lines become paragraph breaks at `Sources/SkimCore/Tokenizer.swift:93-112`, and the `Boundary` enum makes paragraph a distinct, higher-priority boundary than sentence (`Sources/SkimCore/ReadingToken.swift:6-11`), so a missed period at a paragraph edge is still caught by structure. The macOS import path strengthens this further by running `TextCleanup.clean` before tokenizing (`MacApp/MacReaderViewModel.swift:128`), which removes debris lines and repairs soft wraps (`Sources/SkimCore/TextCleanup.swift:80-87`) — but iOS skips TextCleanup entirely (`Sources/SkimCore/ImportedText.swift:16-19` trims only), so the platform most likely to receive messy Web clipboard text gets the least structural normalization. The paper's degradation-on-informal-text finding predicts Skim's punctuation-plus-capitalization rules (`Sources/SkimCore/Tokenizer.swift:128-157`) will misfire on lowercase sentence starts and unpunctuated fragments common in chat and blog text.

**Classification:** Partially supports.

---

#### Mielke, S. J., Alyafeai, Z., Salesky, E., Raffel, C., Dey, M., Gallé, M., Raja, A., Si, C., Lee, W. Y., Sagot, B., & Tan, S. (2021). *Between words and characters: A Brief History of Open-Vocabulary Modeling and Tokenization in NLP*. arXiv preprint arXiv:2112.10508 (BigScience Workshop Tokenization Working Group).

| | |
|---|---|
| **What it is** | Narrative literature survey tracing tokenization from pre-neural rule-based/deterministic methods through learned subword segmentation (BPE and relatives), across granularities from bytes to multi-word expressions. |
| **Key content** | Subword approaches became dominant for small vocabularies and fast training/inference, but the survey concludes there is, and likely never will be, a silver-bullet tokenization for all applications; segmentation choices must be application-specific and taken seriously. |
| **Limitations / scope notes** | Non-peer-reviewed preprint; qualitative narrative with no new experiments or systematic-review methodology; centered on NLP/ML applications, so application to human-facing text segmentation is by analogy only. |
| **Evidence strength** | not-empirical — a survey with no experiments of its own. |

**Relevance to RSVP architecture.** Background on machine text segmentation, not human reading evidence: its lesson that no single granularity suits all purposes supports keeping a deterministic, application-specific tokenizer rather than expecting one canonical unit. It provides no data on comprehension or pacing, so display-unit choices must be justified by reading research, not this paper.

**Classification:** Relevant but does not directly test it.

**Connection to Skim.** Skim's architecture already embodies the no-silver-bullet lesson as a mechanism: the deterministic word-level tokenizer at `Sources/SkimCore/Tokenizer.swift:105` and the separate greedy `PhraseChunker` (max 3 words / 16 chars, function-word leaders only, `Sources/SkimCore/PhraseChunker.swift:52-88`) are two distinct granularities layered over the same word stream, with `wordRange` preserving canonical word ordinals at `Sources/SkimCore/PhraseChunker.swift:120` so word-based counts, progress, and persistence survive a change of display unit. That bookkeeping is exactly the migration hedge the survey implies: because `last_token_index` in `Sources/SkimCore/SkimStore.swift:206-221` is a raw word ordinal, phrase-unit display can be adopted without renumbering saved positions — but only as long as the word tokenizer itself never changes, since the store has no schema versioning to mediate a re-segmentation (`Sources/SkimCore/SkimStore.swift:204-290`).

---

#### Sorotokin, P., Conboy, G., Duga, B., Rivlin, J., Beaver, D., Ballard, K., Fettes, A., & Weck, D. (eds.); IDPF/W3C (2016; related ISO/IEC 23736-6:2020). *EPUB Canonical Fragment Identifiers 1.1*. W3C EPUB 3.3 specification suite (originally IDPF); ISO/IEC 23736-6:2020.

| | |
|---|---|
| **What it is** | Technical standard defining a canonical fragment-identifier scheme (`epubcfi(...)`) for referencing arbitrary locations inside an EPUB publication. |
| **Key content** | EBNF grammar for paths of structural steps traversing spine and XML content, with indirection into content documents; terminal steps may carry character (`:`), temporal (`~`), or spatial (`@`) offsets; ranges combine a parent path with start/end relative paths. Explicit design goal: "reading position created by one reading system should be usable by another"; use cases include reading-location maintenance, annotation, and navigation. |
| **Limitations / scope notes** | Not empirical — no user studies; the fetched W3C 1.1 page lacks a visible date/status and the IDPF 2016 draft self-describes as unstable; addressing is tied to EPUB/XML document structure and defines no word- or sentence-level reading semantics. |
| **Evidence strength** | not-empirical — a normative interoperability specification. |

**Relevance to RSVP architecture.** For an RSVP app that ever ingests EPUB content, epubcfi is the interoperable way to persist a precise reading position (down to a character offset) that round-trips with other reading systems rather than living only in app-private word indices. It also validates the premise that reading position is a first-class, durable artifact independent of any one rendering surface.

**Connection to Skim.** Skim persists position as a raw `last_token_index` word ordinal in the `read_items` table at `Sources/SkimCore/SkimStore.swift:206-221`, saved on pause/scrub/background and every 50 tokens (`App/ReaderViewModel.swift:1225-1234`) and restored with speed and hand at `Sources/SkimCore/SkimStore.swift:1071-1095` — the opposite mechanism to CFI's structure-relative, implementation-independent addressing. Because the store has no schema versioning, no PRAGMA user_version, and no migrations (only `CREATE TABLE IF NOT EXISTS`, `Sources/SkimCore/SkimStore.swift:204-290`), any change to the whitespace tokenizer at `Sources/SkimCore/Tokenizer.swift:105` renumbers ordinals and silently corrupts every saved resume position; the `text_hash` (FNV-1a 64, `Sources/SkimCore/SkimStore.swift:145-155`) can detect changed text but not changed tokenization of identical text. A CFI-style canonical position — e.g., a character offset into the sanitized body alongside the token index — would decouple resume state from segmentation, though Skim's clipboard-first plain-text pipeline would need a mapping layer between character offsets and word-token indices.

**Classification:** Challenges the design.

---

#### Griffis, D., Shivade, C., Fosler-Lussier, E., & Lai, A. M. (2016). *A Quantitative and Qualitative Evaluation of Sentence Boundary Detection for the Clinical Domain*. AMIA Joint Summits on Translational Science Proceedings, 2016, 88–97.

| | |
|---|---|
| **What it is** | Peer-reviewed comparative benchmark of five off-the-shelf NLP toolkits (Stanford CoreNLP, LingPipe, Splitta, SPECIALIST, cTAKES) on sentence boundary detection across general, conversational, biomedical, and clinical corpora, with qualitative error analysis. |
| **Key content** | All toolkits except clinical-purpose-built cTAKES performed noticeably worse on clinical text; best F1 ranged from ~0.99 (GENIA) down to ~0.55 (Switchboard). Recurring error classes: oversensitivity to semicolons/colons as terminators, non-standard abbreviations and case variants ("DR." vs "Dr."), lowercase sentence initiators, numeric patterns, parenthesized alphanumerics, and successive acronyms. |
| **Limitations / scope notes** | Off-the-shelf configurations only (may understate achievable performance); corpora use inconsistent operational definitions of a sentence boundary; whitespace handling varied across toolkits; findings specific to tested versions. |
| **Evidence strength** | moderate — solid multi-corpus benchmark, but off-the-shelf-only and with cross-corpus comparability caveats. |

**Relevance to RSVP architecture.** Generic sentence splitting is unreliable on non-standard prose, so an RSVP reader pacing on sentence boundaries should use robust, domain-aware heuristics and treat sentence-level pauses and navigation as best-effort rather than exact — especially for pasted clinical, technical, or informally formatted text.

**Connection to Skim.** The error classes this paper catalogs map directly onto Skim's decision table: Skim treats `, ; :` as clause boundaries with a 1.4× delay rather than sentence terminators (`Sources/SkimCore/Tokenizer.swift:34-39`), which avoids the semicolon/colon oversensitivity failure — a mis-clause costs a 1.4× pause instead of a false sentence break in `SentenceNavigation` (`Sources/SkimCore/SentenceNavigation.swift:19-30`). But case variants and lowercase sentence starts hit Skim squarely, because sentence-vs-clause disambiguation depends on next-word capitalization (`Sources/SkimCore/Tokenizer.swift:178-187`) and the frozen English abbreviation lists at `Sources/SkimCore/Tokenizer.swift:19-32` cannot cover domain abbreviations ("DR.") or successive acronyms. The paper supports Skim's implicit stance that boundaries are best-effort: since the multiplier only shapes timing (`Pacing.secondsPerToken`, `Sources/SkimCore/Pacing.swift:8-15`) and never encodes meaning — matching the repository constraint against inferring sentence semantics from delay — segmentation errors degrade rhythm gracefully rather than corrupting state.

**Classification:** Partially supports.

---

#### Mapping: group H

| Source | Main finding | Evidence strength | Skim component (file) | Relationship to design | Architectural implication |
|---|---|---|---|---|---|
| Unicode UAX #29 (2025) | Normative default algorithms for grapheme/word/sentence boundaries; tailoring expected per locale | not-empirical | Whitespace word split (`Sources/SkimCore/Tokenizer.swift:105`) | Challenges the design | Whitespace splitting is an undeclared English tailoring; adopting UAX #29 later would renumber tokens and break saved positions |
| Kiss & Strunk (2006) | Unsupervised abbreviation detection resolves most period ambiguity; 98.74% mean accuracy across 11 languages | strong | 12-rule boundary table + frozen abbreviation lists (`Sources/SkimCore/Tokenizer.swift:19-32,128-157`) | Partially supports | Static 54-entry lists cannot cover an open abbreviation class; unlisted abbreviations cause spurious pauses and wrong flick targets |
| Read et al. (2012) | SBD degrades sharply on informal Web text; paragraph/mark-up boundaries are the most reliable improvement | moderate | Blank-line paragraph breaks (`Sources/SkimCore/Tokenizer.swift:93-112`); macOS-only `TextCleanup` (`MacApp/MacReaderViewModel.swift:128`) | Partially supports | Structural boundaries already implemented; iOS lacking TextCleanup leaves the messiest input path least normalized |
| Mielke et al. (2021) | No silver-bullet tokenization granularity exists; segmentation must be application-specific | not-empirical | Word tokenizer + separate `PhraseChunker` with `wordRange` bookkeeping (`Sources/SkimCore/PhraseChunker.swift:52-120`) | Relevant but does not directly test it | Word-canonical ordinals with layered phrase units are the right hedge, but only reading research can justify the display unit |
| EPUB CFI 1.1 (2016/2020) | Canonical, structure-relative fragment identifiers make reading position portable across systems | not-empirical | Raw `last_token_index`, no schema versioning (`Sources/SkimCore/SkimStore.swift:204-290`) | Challenges the design | Position is coupled to one tokenizer version; a canonical character-offset anchor would survive tokenization changes |
| Griffis et al. (2016) | Off-the-shelf SBD fails on non-standard text: colons/semicolons, odd abbreviations, lowercase starts, numerics | moderate | Clause-vs-sentence delay tiers and capitalization rule (`Sources/SkimCore/Tokenizer.swift:34-39,178-187`) | Partially supports | Treating `;` `:` as clauses bounds error cost to timing; capitalization-dependent rules remain fragile on informal and technical paste |

---

## 2. Synthesis: how the literature converges on an RSVP architecture

This section synthesizes across sources rather than summarizing them. Evidence labels follow the vocabulary defined in the front matter: **strong / moderate / weak / mixed evidence**, **engineering inference**, **product hypothesis**, **unknown**.

The literature, read together, supports one central proposition: **RSVP trades the reader's self-regulation for the machine's cadence, and every design decision either repays that debt or fails to.** Normal reading self-regulates in four ways — fixation durations flex with word difficulty (Just & Carpenter, 1980; Kliegl et al., 2006), regressions repair failed comprehension (Schotter et al., 2014), parafoveal preview pre-starts the next word (Rayner, 1975), and skipping avoids spending time on predictable words (Rayner et al., 2011). RSVP removes all four at once. The successful RSVP designs in the literature are precisely the ones that re-supply these functions externally: boundary pauses (Masson, 1983; Castelhano & Muter, 2001), sentence-unit regressions (Muter et al., 1988; Rahman & Muter, 1999), attention-gated playback (Guo & Wang, 2018), and conservative rates (Di Nocera et al., 2018; Kosch et al., 2020).

### 2A. Appropriate use cases

**Where RSVP is defensible (moderate-to-strong evidence):**

- **Short-to-medium texts at moderate rates.** Comprehension parity with page reading is repeatedly demonstrated for short passages at ≤350 WPM nominal (Juola et al., 1982; Di Nocera et al., 2018; Kosch et al., 2020), and — with sentence-level self-pacing and regressions — matched *efficiency* even on 400-word passages (Rahman & Muter, 1999, Exp 2).
- **Constrained displays.** RSVP's original HCI motivation; the small-screen work (Rahman & Muter, 1999; Guo & Wang, 2018) is where it holds up best.
- **Distraction-prone reading with attention gating.** Free-running RSVP collapses under divided attention (23.9% comprehension) but attention-gated pause/resume restores parity with normal reading (57.5% vs. 52.2%; Guo & Wang, 2018). This is the single strongest product-shaped result in the corpus, and it validates cadence-as-a-service for readers whose attention wanders — Skim's stated audience.
- **ADHD readers, tentatively.** One recent study (Moussaoui et al., 2025, N=76) found RSVP improved comprehension ~13% for ADHD young adults relative to controls — at a fixed 240 WPM. Single, unreplicated, below Skim's speed floor. Moderate evidence for the mechanism; weak evidence for any product claim.

**Where RSVP should not be positioned (moderate-to-strong evidence against):**

- **As faster reading with preserved comprehension.** The definitive review (Rayner et al., 2016) concludes readers cannot double or triple speed without comprehension cost; the only validated route to faster reading is greater language skill. At 500–1000 WPM, native readers dropped from 81% to 57%/51% comprehension (Boo & Conklin, 2015); static text beat RSVP at 700–1000 WPM (Acklin & Papesh, 2017).
- **As a study or memorization tool.** Potter's foundational work shows the gist/retention dissociation: sentences are understood at 12 words/s but paragraphs presented that way are poorly remembered (Potter et al., 1980; Potter, 1984). Masson (1983) found RSVP deficits reflected long-term encoding failure, not just online difficulty.
- **As proofreading.** Verbatim comprehension is what degrades first at speed (Acklin & Papesh, 2017; Benedetto et al., 2015 literal-comprehension deficit). Engineering inference: a mode that cannot regress mid-stream is structurally wrong for error-hunting.
- **As a low-vision accessibility aid.** For central vision loss, RSVP produced the *worst* comprehension (~46% vs. ~74% for scrolling) and the highest error rates of any tested format (Akthar et al., 2021). Rubin & Turano (1994) found the RSVP speed gain is *smaller* for central-field-loss readers.
- **As long-form book reading.** Essentially unstudied beyond ~25-minute sessions, and the one long-session study found blink suppression and elevated workload (Benedetto et al., 2015). Unknown, leaning negative.

**Verdict for Skim.** Skim's clipboard-first, article-length posture and its philosophy framing ("cadence and attention aid, not speed promise", `docs/skim-product-philosophy.md:5`) sit almost exactly where the evidence is best. The parts of the product surface that stray from this zone are the 500–1000 WPM bands and any implied comprehension safety there.

### 2B. Canonical text and reading-position model

The reading science is silent on persistence; this dimension is governed by engineering references and inference, and the conclusions are firm:

- **Immutable source text, separately stored cleaned text.** TextCleanup's recorded `CleanupOperation` trail (`Sources/SkimCore/TextCleanup.swift:22-33`) already implements the auditability principle. Engineering inference, uncontested.
- **Canonical word ordinals independent of display grouping.** This is the load-bearing decision. The phrase-chunking work shows display units will change (Cocklin et al., 1984 found ~12-character idea units optimal; Skim's PhraseChunker emits 3-word/16-char phrases); the persistence layer must not care. Skim already does this right: `PhraseToken.wordRange` maps phrases back to word ordinals (`Sources/SkimCore/PhraseChunker.swift:120`), and `last_token_index` stores a word ordinal (`Sources/SkimCore/SkimStore.swift:206-221`). **Keep word ordinals canonical.**
- **But word ordinals are only stable while the tokenizer is.** Skim's whitespace split (`Sources/SkimCore/Tokenizer.swift:105`) is an undeclared English tailoring of UAX #29 (Unicode Consortium, 2025); any future segmentation change renumbers every saved position, and `SkimStore` has no schema version, no `PRAGMA user_version`, and no migration mechanism (`Sources/SkimCore/SkimStore.swift:204-290`). The EPUB CFI standard exists precisely because reading position should survive re-rendering (IDPF/W3C, 2016). **Recommendation (engineering inference, high confidence): persist a tokenizer-version integer and a redundant character-offset anchor alongside the token index**, so a future pipeline change can re-derive positions instead of silently corrupting them. `text_hash` (FNV-1a, `Sources/SkimCore/SkimStore.swift:145-155`) detects changed text but cannot detect changed tokenization of identical text.

### 2C. Word-by-word versus phrase-based presentation

The evidence favors meaningful multi-word chunks over strict single words, with qualifications:

- **For chunking:** idea-unit segments beat random segments of equal length, and ~12-character segments were optimal across rates and difficulties (Cocklin et al., 1984 — the single most direct study; moderate). Fast readers' speed advantage lives in a >1-word perceptual span: with a 1-word window, everyone plateaus near ~205-237 WPM; fast readers keep gaining through 3-word windows (Rayner et al., 2010; moderate). Reading is parallel across neighboring words (Kliegl et al., 2006; strong but contested interpretation). Single-word RSVP over-allocates time to short predictable words the eye would skip (Rayner et al., 2011; moderate). Juola et al. (1982) explicitly endorsed "small word groups."
- **Against or cautionary:** no modern well-powered study pits word-RSVP against phrase-RSVP on a phone at matched effective rates (gap; see §3). Chunk boundaries are prosodic acts — badly placed boundaries could bias parsing (Fodor, 2002; engineering inference from the Implicit Prosody Hypothesis). Cocklin's benefits required days of practice. Schneps et al. (2013) found *crossover* effects: minimal-span presentation helped low-VA-span readers and hurt strong readers, arguing against one universal format.
- **Skim specifics.** The shipped PhraseChunker respects every constraint the literature identifies: ≤16 characters (within the ~15-character letter-identity span; McConkie & Rayner, 1975), no boundary crossing, function-word leaders merging exactly the words the eye skips (Rayner et al., 2011), time-honest summed multipliers. **The evidence supports shipping phrase mode as the roadmap plans — but as an A/B-tested change, not a faith deployment**, because the chunker's function-word heuristic is a proxy for "idea unit" that no study has tested.

**Answer to the spec question:** word-based presentation is the right *canonical* model; phrase-based is the right *display* bet, evidence-backed in direction, unvalidated in Skim's specific algorithm. User-selectable modes are weakly supported (Schneps crossover argues for per-user choice; Skim's philosophy argues against knob sprawl — resolve by defaulting to phrases after validation, with word mode as the hostile-content fallback it already has).

### 2D. Focal position and typography

- **General OVP phenomenon: strong.** Recognition peaks when fixating slightly left of word center, degrading ~20 ms/letter of misalignment (O'Regan & Jacobs, 1992); the effect is acuity-driven (Nazir et al., 1992) and length-dependent (Brysbaert & Nazir, 2005). At 60–200 ms/word budgets, a 20 ms/letter penalty is material — this is the legitimate theoretical case for pivot alignment.
- **Spritz-style ORP-highlighted RSVP: unvalidated.** The one direct test (Kosch et al., 2020, N=17, EEG + comprehension + workload) found **no effect of alignment or red-letter highlighting on anything**; presentation speed drove all outcomes. So Skim's pivot stack (`Sources/SkimCore/ORP.swift:23-40`, `App/ReadingView.swift:1290`) is a plausibly-harmless product hypothesis resting on sound word-recognition theory, not a validated benefit. It should never be marketed as one.
- **Supported typography guidance:** keep tracking tight (spacing exaggerates the OVP penalty; Nazir et al., 1992); the fixed anchor with shrink-before-shift (`Sources/SkimCore/PivotFit.swift:24-32`) follows the theory correctly; hard cuts between words with no animation avoid mid-stream attentional targets (consistent with the attentional-blink literature; Dux & Marois, 2009). Dark-vs-light background and font-weight effects on RSVP: unknown — no direct evidence found.
- **Script dependence:** the left-of-center OVP weakens or reverses in right-to-left scripts (Brysbaert & Nazir, 2005). Skim's pivot table is an English/LTR design and should be understood as such.

### 2E. Timing policy

The clearest architectural convergence in the corpus:

1. **Boundary pauses are the highest-value timing feature (strong convergence).** Wrap-up effects at clause and sentence boundaries are established in self-paced reading (Just & Carpenter, 1980; Warren et al., 2009; Hirotani et al., 2006), and — critically — the RSVP-specific experiments confirm the transfer: a ~500 ms inter-sentence pause repaired most of uniform RSVP's comprehension deficit, and 1,000 ms bought nothing more (Masson, 1983); punctuation pauses were the best-liked modification at no efficiency cost (Castelhano & Muter, 2001); slack should go to sentence boundaries while the within-sentence rate stays high (Rahman & Muter, 1999). Skim's 1.4/2.0/2.8 ladder (`Sources/SkimCore/Tokenizer.swift:34-39`) is this exact policy in deterministic form, and its magnitudes are consistent with Masson's 500-ms sufficiency result at cruise speeds.
2. **Word-length term: supported (moderate).** Immediate length effects on gaze are real lexical cost (Pollatsek et al., 2008), and word-length-proportional durations helped in low-vision RSVP. The 1.15× long-word multiplier is directionally right.
3. **Word-frequency/predictability term: the identified gap, but not a proven win.** Frequency and predictability robustly modulate fixation durations (Kliegl et al., 2006; Rayner et al., 2011 — strong), so uniform base timing mismatches processing demand. But the one RSVP test of the inverse policy — *shortening* common words — produced no benefit (Castelhano & Muter, 2001), and predictability effects are 11–33 ms, small against Skim's 25-WPM grid steps. **Verdict: adding a frequency slowdown for rare words is a reasonable experiment; adding a common-word speedup is evidence-contraindicated.**
4. **Attentional-blink headroom (moderate, mechanism-level).** Post-load suppression lasts ~180–450 ms and a ≥90 ms post-target gap abolishes it (Raymond et al., 1992; replicated, Grassi et al., 2021). At 400 WPM Skim's 2.0× sentence pause adds 150 ms — above threshold. At 1000 WPM it adds 60 ms — below. The multiplier ladder stops doing its cognitive job at the top of the grid; if the 1000 ceiling stays, boundary pauses arguably need absolute-time floors, not pure multipliers. Engineering inference from mechanism evidence.
5. **Fixed vs. adaptive:** rule-based deterministic timing is the defensible present state. Closed-loop adaptation is feasible in the lab (Guo & Wang, 2018 achieved 70%-accuracy workload detection driving coarse one-way slowdowns; Kosch et al., 2020 built EEG models) but no deployable, sensor-light, validated personalization model exists (gap). Both adaptive papers deliberately kept automatic changes coarse and infrequent because fine-grained silent speed changes disrupt reading — which independently validates Skim's stance that comprehension scores never auto-change speed (`ComprehensionScoring.swift:23`). **Hybrid recommendation: deterministic rules now; personalization only as explicit, user-visible suggestions.**

Trade-off summary: deterministic rule timing wins on predictability, testability (CoreChecks asserts every multiplier), privacy, offline use, and persistence stability; it loses on fidelity to per-word processing demand. The evidence says the fidelity loss is mostly recoverable at boundaries (where Skim already pays it) and matters most for rare unpunctuated words (where Skim pays nothing).

### 2F. Regressions and navigation

The strongest single challenge to RSVP as a category: **blocking rereading degrades comprehension globally — not just on garden-path sentences — while voluntary regressions cost little time and repair failed comprehension** (Schotter et al., 2014; strong, causal design). Regressions are ~10-15% of saccades in normal reading (attributed to Rayner, 1998 — see the claims-audit caveat in §4 on this figure's provenance).

What compensating controls does the evidence rank highly?

- **Sentence-unit regression, not word-unit.** When Muter et al. (1988) offered both, readers used sentence-beginning regressions and neglected two-word back-steps. Rahman & Muter (1999) got page-equivalent efficiency with a repeat-sentence key. Skim's flick-to-sentence-start with a previous-sentence grace window (`Sources/SkimCore/SentenceNavigation.swift:19-30`) is the evidence-preferred unit.
- **Pause-and-inspect context.** No study tests Threadline-style full-prose recovery directly (gap), but the mechanism — restoring unbounded rereading on pause — is exactly what the trailing-mask deficit implies is needed. Engineering inference, well-grounded.
- **Automatic micro-regression on re-entry.** ResumeGlide's 3-word back-step (`Sources/SkimCore/ResumeGlide.swift:15-22`) has no direct evidence; it is a plausible product hypothesis consistent with interruption-recovery needs shown by Guo & Wang (2018).
- **The unresolved residue:** all of Skim's regression affordances are gesture- or pause-gated, whereas natural regressions are spontaneous ~250 ms mid-stream repairs. Uninterrupted cruise still carries the measured comprehension cost. No interface in the literature has solved spontaneous-regression-equivalents for RSVP (gap; candidate experiment in §3).

### 2G. User control

- **Playback gating on a cheap attention signal is the highest-leverage control** (Guo & Wang, 2018: comprehension 23.9% → 57.5% under distraction; Dingler et al., 2016 gaze-gating converges; weak-to-moderate individually, consistent jointly). Skim's hold-to-read is a motor-channel implementation of the same principle, with the caveat that a finger can stay down while attention leaves.
- **Manual speed selection is necessary but its precision is overrated.** Analogue vs. digital speed control made no outcome difference (Muter et al., 1988); acceptability rises with practice regardless (Castelhano & Muter, 2001; Cocklin et al., 1984). Skim's quantized slide over 29 bands is consistent with this.
- **Progress indicators are costless or mildly helpful** (completion meters never hurt and readers preferred them in RSVP; Castelhano & Muter, 2001; Rahman & Muter, 1999 — meters reliably aided comprehension in sentence formats). Skim's hairline is supported; the philosophy's fear of meters as gamification is not evidence-backed at this modest scale.
- **User control beats algorithmic sophistication today.** Every adaptive system in the corpus was either lab-bound hardware (EEG, eye trackers, PPG) or deliberately coarse. A user-held pause and a user-set band deliver most of the value at none of the trust cost. Moderate-confidence synthesis.

### 2H. Long-form reading and fatigue

- The only long-text RSVP session studied at length (25+ min, 6,169 words) halved blink rate (4.67 vs. 8.5/min), raised perceived workload (RTLX 59 vs. 46), and cut literal comprehension (Benedetto et al., 2015; moderate). Subjective fatigue scales showed no difference — objective and subjective measures dissociate.
- Gist-level comprehension of a long article survives at ≤350 WPM nominal (Di Nocera et al., 2018; N=210), so long-form *triage* is defensible; long-form *careful reading* at speed is not (Masson's encoding failures; Potter's retention fragility).
- No dose-response fatigue data, no session-length thresholds, no break-schedule evidence exist (gap). Any Skim break reminder would be a product hypothesis — a reasonable one given blink suppression, but unvalidatable today.
- **Recommendation:** keep the short-to-medium text posture; treat books/PDFs as out of scope until §3 experiments run; consider a low-key session note (time-based, not WPM-based) as a hypothesis-labeled comfort feature, or defer.

### 2I. Accessibility and individual differences

The evidence forbids treating RSVP as inherently accessible:

- **ADHD:** one supportive study at 240 WPM (Moussaoui et al., 2025). Skim's positioning survives as a hypothesis with initial support — provided the speed floor question is taken seriously (240 < Skim's 300 minimum).
- **Dyslexia:** no RSVP reading-intervention trial exists. The adjacent evidence (Schneps et al., 2013) supports short-span presentation for a *subset* (low VA span, weak decoding) and shows harm for strong readers — individual differences dominate, so user-controlled format matters more than a universal optimum.
- **Low vision:** contraindicated (Akthar et al., 2021; Rubin & Turano, 1994).
- **L2 readers:** harmed at 500–1000 WPM like natives, with detail questions suffering first (Boo & Conklin, 2015; weak). No moderate-speed L2 data.
- **Older adults, children, motor/cognitive impairments:** no usable evidence (gap).
- **Skim's concrete accessibility debt is separate from RSVP suitability:** no VoiceOver labels on the reading surface, Dynamic Type only in Threadline, one Reduce Motion accommodation (code map, Accessibility section). These are WCAG-basics engineering gaps, not research questions.

**Settings that should be user-controlled rather than optimized:** presentation format (word/phrase, once phrase ships), base speed (already), text size on the reading surface (currently fixed at 52pt base — Dynamic Type support is both an accessibility requirement and trivial to justify), pivot highlighting (evidence-null, so preference-driven; a "plain centered" option would cost nothing and serve color-sensitive readers).

### 2J. Deterministic versus learned architecture

- For **sentence boundaries**, learned systems (Punkt: 98.7% across 11 languages; Kiss & Strunk, 2006) beat frozen lists on open-class abbreviations, but all systems degrade on informal web text (Read et al., 2012) and domain text (Griffis et al., 2016). Skim's mitigation profile is actually strong: boundary errors cost only a mistimed pause or flick target — never meaning — because `Boundary` is display metadata, and paragraph structure (the most reliable signal per Read et al.) is honored independently.
- For **timing and chunking**, no learned model has demonstrated outcomes that beat rules (gap), and the two adaptive prototypes chose coarseness deliberately.
- The determinism dividend is concrete in this codebase: byte-identical tokenization enables CoreChecks' ~110 tokenizer assertions, idempotent cleanup verified over 18 fixtures, reproducible exports, offline operation, zero-telemetry privacy, and — most importantly — persistence stability, which learned segmentation would destroy on every model update.
- **Verdict: deterministic core is the right architecture for Skim** (engineering inference with strong indirect support), with two disciplined caveats: declare the English tailoring explicitly (UAX #29 conformance language), and version the pipeline so determinism-per-version doesn't become fossilization (§2B).

### 2K. Persistence and pipeline versioning

Synthesis of §2B plus the standards group:

1. `last_token_index` is coupled to tokenizer behavior with no version stamp; a tokenizer change silently mis-positions every saved read. **Highest-priority durable-position fix.**
2. Progress percentages and word counts share the same coupling (word_count is stored per read, which helps — a mismatch between stored and recomputed counts is a cheap corruption detector; engineering inference).
3. Phrase shipping is already persistence-safe by design (word ordinals canonical; `wordRange` mapping) — the roadmap's "word-ordinal progress and persistence migration" item (`docs/ROADMAP.md:36`) is correctly scoped.
4. Proposed durable position model: `(text_hash, tokenizer_version, last_token_index, char_offset_of_token_start)`. On version mismatch, re-derive the token index from the character offset; on hash mismatch, fall back to proportional position. This is CFI's philosophy (position survives re-rendering) adapted to a plain-text pipeline. Cost: one schema addition and ~20 lines of re-derivation logic; risk: near zero; payoff: every future pipeline improvement stops being a breaking change.

### 2L. Reference architecture

The spec's candidate structure survives contact with the evidence with three modifications: (a) the attention gate deserves first-class placement — it is the best-evidenced mechanic in the corpus; (b) the annotation layer should be explicitly versioned; (c) personalization shrinks to a suggestion channel.

```
source document (immutable, hash-identified)
→ cleanup (deterministic, recorded operations, idempotent)     [Skim: shipped; iOS wiring pending]
→ canonical word sequence (versioned tokenizer)                 [Skim: shipped; unversioned — fix]
→ structural annotation (boundaries, length/number classes)     [Skim: shipped]
   └─ optional lexical annotation (frequency tier)              [experiment first]
→ display-unit grouping (words now; phrases behind validation)  [Skim: built, unwired]
→ timing policy (rule ladder; absolute-time floors at high WPM) [Skim: shipped; floors absent]
→ focal-layout policy (ORP pivot = preference, not claim)       [Skim: shipped]
→ playback scheduler (attention-gated; ramp + resume glide)     [Skim: shipped — strongest layer]
→ navigation/regression layer (sentence-unit primary; pause-context; scrub)  [Skim: shipped]
→ accessibility & user controls (format, size, highlight opt-out)            [Skim: deficit]
→ persisted canonical position (word ordinal + char anchor + versions)       [Skim: partial]
→ personalization (opt-in, visible, suggestion-only)            [Skim: absent — correct for now]
```

---

## 3. Gaps in the literature and a research agenda for Skim

### 3A. Scientific gaps

1. **Long-form, sustained-session reading is essentially unstudied.** The longest RSVP session in the corpus is ~25–30 minutes (Benedetto et al., 2015; Di Nocera et al., 2018). No study characterizes comprehension, retention, or comfort over book-length material or repeated daily sessions. Rayner et al. (2016) note comprehension problems compound with length and difficulty, but the curve is unmapped.
2. **Delayed retention is almost never measured.** Nearly every outcome in the corpus is immediate comprehension or immediate recall. Potter's gist/retention dissociation (Potter et al., 1980) predicts the immediate numbers overstate what readers keep; only indirect evidence exists.
3. **No study tests whether regression *affordances* recover the comprehension that blocked regressions lose.** Schotter et al. (2014) established the cost; nobody has measured whether a sentence-replay gesture, a paused-context view, or an automatic back-step actually buys the comprehension back. This is the single most Skim-relevant unanswered question.
4. **The verbatim/inferential trade-off is unexplained.** Acklin & Papesh (2017) found slower RSVP favored verbatim and faster favored inferential comprehension — unreplicated and mechanistically puzzling.
5. **Fatigue has no dose-response data.** Blink suppression is established (Benedetto et al., 2015 — 4.67 vs. 8.5 blinks/min) but subjective fatigue did not differ in that study, and no longitudinal or session-length data exist. The claim "RSVP is fatiguing" is currently an inference from a proxy.
6. **Practice effects are uncharacterized.** Preference and comprehension improve with practice (Cocklin et al., 1984 — days of practice reached page parity; Castelhano & Muter, 2001 — preference slope positive), yet almost all studies test naive single-session users. Every negative RSVP result in the corpus may partially reflect novelty.
7. **Cross-language generality is untested.** Perceptual "speed limits" derived in English and Italian have not been tested across scripts (flagged open by Primativo et al., 2016).
8. **No validated closed-loop adaptive pacing.** Physiological signals correlate with RSVP load (Kosch et al., 2020; Guo & Wang, 2018) but no deployable model links a real-time signal to comprehension-preserving pace on consumer hardware.

### 3B. Product-specific gaps (nothing below has direct evidence)

- Skim's exact focal layout: the length-bucket pivot table (`Sources/SkimCore/ORP.swift:23-40`) and accent-colored pivot (`App/ReadingView.swift:1290`) — the one direct ORP-in-RSVP test found null effects (Kosch et al., 2020).
- The exact multiplier values 1.15/1.4/2.0/2.8 (`Sources/SkimCore/Tokenizer.swift:34-39`) — direction is well-supported (Masson, 1983; Castelhano & Muter, 2001), magnitudes are untested engineering choices.
- ResumeGlide's 3-word back-step and 1.6× ease (`Sources/SkimCore/ResumeGlide.swift:15-22`) — no evidence at all; plausible hypothesis.
- The 1000 WPM ceiling and the Sprint/Blast bands — attainability shown (Rubin & Turano, 1992), comprehension safety contradicted (Acklin & Papesh, 2017; Boo & Conklin, 2015).
- Threadline's recovery value, the hold-to-read gesture's attention-gating fidelity, the progress model, session restoration, the first-run learnability of the gesture set — unmeasured.
- PhraseChunker's function-word-leader heuristic as an "idea unit" proxy — Cocklin et al. (1984) tested linguist-segmented idea units, not this algorithm.
- Comprehension checks as a trust mechanism — no evidence in either direction.

### 3C. Population gaps

- **ADHD:** one supportive study (Moussaoui et al., 2025), young adults, 240 WPM, short texts, unreplicated. Skim's core positioning rests on this plus mechanism plausibility.
- **Dyslexia:** no RSVP reading-intervention trial; adjacent short-line evidence shows subset benefits with crossover harm (Schneps et al., 2013).
- **Older adults (typical vision):** no usable evidence.
- **Low vision:** evidence is negative (Akthar et al., 2021).
- **L2 readers:** only high-speed harm data (Boo & Conklin, 2015); moderate speeds untested.
- **Children, motor/cognitive impairments, working-memory-limited readers:** nothing.
- The entire literature over-samples young, educated, native-English/Italian university students.

### 3D. Engineering gaps

- No standard RSVP timing policy or benchmark to calibrate one against; every implementation invents its own multipliers.
- No benchmark corpora or standardized comprehension batteries for RSVP; cross-study comparison is unreliable (circulating figures like a "20–40% comprehension drop" have no traceable shared benchmark).
- No canonical reading-position model for plain-text pipelines (EPUB CFI covers structured documents only).
- No principled, evaluated phrase-chunking algorithm tied to comprehension outcomes.
- Word segmentation, pacing, and pivot placement for space-less and RTL scripts are unsolved for RSVP.
- Interruption/re-entry affordances (Skim's ResumeGlide territory) are unstudied engineering ground.

### 3E. Proposed experiments, ranked

Ranking weighs expected product value, scientific uncertainty, cost, implementation complexity, persistence risk, and commercial differentiation. All experiments assume Skim's existing corpus-free instrumentation constraint: a consented research build with local logging, per `docs/skim-product-philosophy.md`'s anti-telemetry stance (research builds are opt-in and explicitly framed).

### E1. Does Skim's recovery stack recover lost comprehension? (rank 1)

- **Research question:** Does access to sentence flick-back + Threadline paused context restore the comprehension that read-once RSVP loses relative to page reading?
- **Hypothesis:** Comprehension: page ≈ RSVP-with-recovery > RSVP-locked; recovery use concentrates after difficult sentences.
- **IV:** presentation condition (3 levels, within-subjects): normal scrollable page; Skim as shipped; Skim with flicks and pause-context disabled (playback pause only).
- **Control:** the page condition anchors normal comprehension; the locked condition isolates the affordances' contribution.
- **DVs:** immediate comprehension (fixed human-authored 6-item MCQ per passage: 2 literal, 2 inferential, 2 detail), 24-hour delayed recall on a subset, per-passage reading time, recovery-gesture counts and locations, perceived effort (NASA-TLX short form).
- **Population:** 30–40 adult habitual phone readers (not students only); within-subjects with counterbalanced passage-condition assignment.
- **Materials:** 9 matched expository passages, 400–600 words, normed for difficulty; human-authored questions (avoids the BYOK/model-quality confound the internal review flagged).
- **Sample-size reasoning:** Schotter et al.'s regression-blocking effect was large (z≈5 with N=40 on single sentences); a within-subjects N≈36 gives >80% power for a medium effect (dz≈0.5) at α=.05 across 3 paired contrasts.
- **Design/analysis:** within-subjects, Latin-square; linear mixed models (condition × question type), participants and passages as random effects.
- **Success criterion:** recovery condition closes ≥50% of the page-vs-locked comprehension gap.
- **Product decision informed:** whether recovery affordances are load-bearing (justifying prominence and onboarding investment) or cosmetic.
- **Cost:** medium (research build with condition flags + a session of moderated testing). **Persistence risk:** none. **Ethics:** minimal; consent for recording gesture logs.

### E2. Word vs. phrase presentation at matched effective rate (rank 2)

- **RQ:** Does PhraseChunker-grouped presentation improve comprehension, comfort, or replay frequency over word mode at identical total reading time?
- **Hypothesis:** phrases ≥ words on comprehension and comfort; phrase benefit largest at higher bands (restores multi-word span per Rayner et al., 2010).
- **IV:** display unit (word vs. phrase; time-honest by construction since phrase multipliers are sums, `Sources/SkimCore/PhraseChunker.swift:48-62`) × band (350 vs. 500 WPM nominal).
- **Control:** word mode = current shipped behavior.
- **DVs:** comprehension (fixed questions), comfort ratings, flick-back counts, abandonment, subjective "chunk felt wrong" reports (tap-to-flag).
- **Population:** N≈32 within-subjects (2×2), counterbalanced; general adult readers.
- **Materials:** the 8-passage matched corpus; plus a hostile-content passage (numbers, code) to verify degradation behavior.
- **Sample-size reasoning:** Cocklin et al. found segment-structure effects with (unreported but plausibly ~20-40) subjects on short texts; dz≈0.5 detectable at N=32; chunk-error flags are descriptive.
- **Analysis:** mixed models; pre-registered primary contrast = phrase vs. word at 500 WPM.
- **Success criterion:** phrases non-inferior at 350 and superior at 500 on comprehension, without increased "felt wrong" flags beyond 1/passage.
- **Decision informed:** the roadmap's phrase-shipping step and its default-on question. **Cost:** low-medium (rendering exists as designed work; chunker is built). **Persistence risk:** none (word ordinals canonical). **Ethics:** minimal.

### E3. Default-speed placement: 350 vs. 400 nominal (rank 3)

- **RQ:** Given Di Nocera et al.'s degradation threshold at 400–450 nominal, does Skim's 400 default cost comprehension relative to 350, accounting for Skim's multiplier-reduced effective rate?
- **Hypothesis:** no difference (Skim's effective rate at "400" is below Di Nocera's delivered ~344 threshold) — a cheap falsification target.
- **IV:** default cruise 350 vs. 400 vs. 450 (between-subjects first-session assignment).
- **DVs:** comprehension on first three reads, voluntary speed adjustments (direction/count), completion rate, return next day.
- **Population:** N≈60 new users (20/cell) in a beta cohort.
- **Sample-size reasoning:** Di Nocera detected the 300-vs-400 drop with 35/cell between-subjects; 20/cell is powered only for large effects — acceptable because the decision is a default, reversible, and the effective-rate calculation can be validated instrumentally (log delivered WPM) with any N.
- **Analysis:** ANCOVA on comprehension with delivered-WPM as measured mediator; descriptive adjustment behavior.
- **Success criterion:** if 400 shows a comprehension drop ≥5 points vs. 350, move the default.
- **Decision informed:** `SpeedBand.cruise` (`Sources/SkimCore/SpeedBand.swift:33`). **Cost:** low. **Persistence risk:** none (a default, not a migration). **Ethics:** minimal.

### E4. Pivot highlight on/off (rank 4)

- **RQ:** Does the accent-colored ORP pivot change comprehension, comfort, or preference vs. an unhighlighted, identically-anchored word?
- **Hypothesis (evidence-based):** null on comprehension (Kosch et al., 2020); possible preference effect either way.
- **IV:** pivot color on vs. off (within-subjects, counterbalanced), anchor identical.
- **DVs:** comprehension, preference (forced choice after both), comfort, eye-strain report.
- **Population:** N≈24 within-subjects; include several colorblind participants deliberately.
- **Sample-size reasoning:** Kosch's null at N=17 lacked power for small effects; N=24 within-subjects detects dz≈0.6; the goal is decision-grade (keep/make-configurable), not publication-grade.
- **Success criterion:** any comprehension difference → act accordingly; null + preference split → make it a setting; null + indifference → keep as is, never market it.
- **Decision informed:** `Color.readingPivot` usage (`App/ReadingView.swift:1290`) and product claims. **Cost:** trivial (one flag). **Persistence risk:** none. **Ethics:** minimal.

### E5. Immediate vs. next-day retention across bands (rank 5)

- **RQ:** How much of what Skim readers comprehend at 350/500/650 nominal survives 24 hours, vs. page reading?
- **Hypothesis:** retention decays faster for RSVP than page at matched immediate comprehension (Potter et al., 1980 mechanism).
- **IV:** modality × band; **DVs:** immediate MCQ, 24-h cued recall + recognition, confidence calibration.
- **Population:** N≈48, two-session design; **Materials:** matched corpus with parallel question forms.
- **Sample-size reasoning:** delayed-retention effects in text memory are typically medium; N=48 within-subjects powers dz≈0.42.
- **Success criterion:** quantified retention curve per band — feeds honest product claims and the comprehension-check design (which currently measures only immediate recall, `App/Comprehension/QuestionPlan.swift`).
- **Cost:** medium-high (two sessions). **Persistence risk:** none. **Ethics:** minimal.

### E6. ADHD replication at product speeds (rank 6 — highest scientific value, highest cost)

- **RQ:** Does the Moussaoui et al. (2025) ADHD comprehension benefit hold at Skim's 300–400 WPM with real app interaction (hold-to-read, recovery), not fixed lab pacing?
- **Hypothesis:** benefit persists at 300; attenuates at 400.
- **IV:** group (ADHD diagnosis vs. control) × modality (Skim vs. scroll reading); **DVs:** comprehension, completion, self-report focus, preference.
- **Population:** N≈40 ADHD + 40 controls (between-groups replication of a χ²=7.58 interaction found at 38+38 requires comparable N).
- **Materials:** the matched corpus; screening via validated ADHD self-report plus diagnosis confirmation.
- **Success criterion:** replicated interaction → the philosophy's positioning gains real support; failure → soften ADHD language to "designed for distracted reading" without clinical implication.
- **Decision informed:** the product's core wedge claim (`docs/skim-product-philosophy.md:102`). **Cost:** high (recruitment, IRB-grade ethics). **Ethics:** meaningful — clinical population, no diagnostic claims, transparent framing. **Persistence risk:** none.

### Deferred experiment sketches (run only after the above)

- Fixed multipliers vs. rare-word slowdown (needs a frequency table; contingent on E2 results).
- Session-length/fatigue dose-response with blink-rate proxy via front camera (privacy-heavy; defer).
- Long-form (book-chapter) mode viability (contingent on E5 retention results).
- Cross-language tokenizer robustness audit (engineering QA, not human study: corpus of German/French/Spanish clipboard text through `Tokenizer` + `PhraseChunker` invariants).

---

## 4. Where the literature conflicts with Skim: architecture and product audit

Every row names the shipped decision (with code), the relevant evidence, and a recommendation from the fixed vocabulary: *keep as is / keep, document as tradeoff / add tests / modify immediately / make configurable / experiment before changing / redesign / defer / reject*. Degree of conflict: **none** (evidence supports), **tension** (evidence qualifies), **conflict** (evidence contradicts).

| # | Current Skim decision | Relevant evidence | Evidence strength | Conflict | User consequence | Engineering consequence | Recommendation |
|---|---|---|---|---|---|---|---|
| 1 | RSVP as the primary reading mode (`App/ReadingView.swift`, whole surface) | Parity at ≤350 WPM for short texts (Di Nocera 2018; Juola 1982); global comprehension cost of blocked rereading (Schotter 2014); collapse under distraction without gating (Guo & Wang 2018) | strong, mixed direction | tension | Works for the intended job; risky if users expect careful long-form reading | None — recovery stack already mitigates | Keep, document as tradeoff; position for short/medium texts |
| 2 | One-word-at-a-time presentation (readers consume word tokens only) | Idea-unit chunks ≈12 chars beat words in principle (Cocklin 1984); fast readers capped by 1-word window (Rayner 2010); word skipping wasted on short words (Rayner 2011) | moderate | tension | Ceiling on comfortable speed; churn on function words | PhraseChunker built, unwired | Experiment before changing (E2), then ship phrase default |
| 3 | ORP pivot by length bucket, fixed anchor (`Sources/SkimCore/ORP.swift:23-40`, `PivotFit.swift:35-79`) | OVP theory strong (O'Regan & Jacobs 1992; Brysbaert & Nazir 2005); the one direct RSVP test found no benefit (Kosch 2020, N=17) | strong theory, null direct test | tension | Neutral-to-positive; unproven | Cheap to keep | Keep as is; never claim benefit; E4 optional |
| 4 | Accent-colored pivot letter (`App/ReadingView.swift:1290`) | Kosch 2020: red ORP letter had no effect on comprehension/workload/EEG | moderate (one null) | tension | Aesthetic thread; no known cost or benefit | Trivial flag | Keep as is; consider making configurable for color-sensitive users |
| 5 | Fixed left-third anchor position, x=110pt (`App/ReadingView.swift:48-84`) | OVP acuity mechanism (Nazir 1992) favors stable eccentricity control; no direct test of anchor screen position | inference | none | Stable gaze target | — | Keep as is |
| 6 | Base WPM model: uniform per-word clock × multipliers (`Sources/SkimCore/Pacing.swift:8-15`) | Frequency/predictability modulate real reading times (Kliegl 2006, strong); but common-word speedups gave no benefit in RSVP (Castelhano & Muter 2001) | strong premise, weak transfer | tension | Rare unpunctuated words get too little time | Frequency table = new data dependency + determinism cost | Experiment before changing (rare-word slowdown only); do not add speedups |
| 7 | 300 WPM floor (`SpeedBand.minWPM`) | ADHD benefit shown at 240 WPM (Moussaoui 2025); Kosch: 200 WPM slowed readers below baseline | moderate | tension | New/struggling readers cannot go below 300 | One constant + persistence-safe | Modify immediately is unjustified; experiment: extend floor to 250 for first-run/dense text |
| 8 | 1000 WPM ceiling; Sprint/Blast labels (`SpeedBand.swift:17-23,68-76`) | 1171+ WPM attainable at 75% gate (Rubin & Turano 1992); comprehension collapse at 500–1000 (Boo & Conklin 2015; Acklin & Papesh 2017) | moderate, convergent | conflict (as a reading mode); none (as skim/demo mode) | Users may equate displayed WPM with reading | None | Keep, document as tradeoff: frame top bands as skimming; never as comprehension-safe |
| 9 | Default cruise 400 WPM (`SpeedBand.swift:33`) | Inferential comprehension degraded at 400–450 *nominal* where delivered ≈ 310–344 (Di Nocera 2018); Skim's multipliers similarly cut delivered rate below nominal | moderate | tension | Default likely sits near the safe/unsafe boundary | One constant | Experiment before changing (E3); measure delivered WPM first |
| 10 | Multiplier ladder 1.15/1.4/2.0/2.8, max-not-sum (`Tokenizer.swift:34-39,117-124`) | Boundary pauses repair RSVP comprehension (Masson 1983: ~500 ms sufficient, 1000 ms adds nothing); punctuation pauses best-liked (Castelhano & Muter 2001); wrap-up literature (Just & Carpenter 1980; Hirotani 2006; Warren 2009) | strong convergence | none | Rhythm feels linguistic | Well-tested (CoreChecks ~110 assertions) | Keep as is; add tests only for absolute-pause floors at high WPM (see #11) |
| 11 | Multiplicative pauses shrink with WPM (2.0× sentence = 150 ms at 400, 60 ms at 1000) | Attentional blink recovery needs ≥90 ms gap (Raymond 1992; replicated Grassi 2021); Masson's repair pause was absolute (~500 ms) | strong mechanism | conflict at high bands | Sentence pauses stop doing cognitive work above ~600 WPM | Small change to `Pacing` or multiplier table | Experiment before changing: absolute-time floor for sentence/paragraph pauses at high bands |
| 12 | Word-length adjustment 1.15× >8 chars (`Tokenizer.swift:34-39,214-216`) | Immediate length effects real (Pollatsek 2008); low-vision RSVP benefited from length-proportional duration | strong direction | none | Long words get breathing room | — | Keep as is |
| 13 | Complex-number slowdown 1.15× (`Tokenizer.swift:235-245`) | No direct evidence; consistent with load-aware pacing (Dux & Marois 2009) | inference | none | Numbers less jarring | Tested | Keep as is |
| 14 | Ellipsis always 2.0×, em/en dash as clause (`Tokenizer.swift:178-187`) | No direct evidence; consistent with implicit-prosody boundary pausing (Fodor 2002) | inference | none | — | Tested | Keep as is |
| 15 | Sentence/paragraph pauses 2.0/2.8 + 0.2 s paragraph breath (`ReaderViewModel.swift:161,1209-1219`) | Masson 1983 (sentence pause repairs comprehension); discourse wrap-up literature | strong for sentence; inference for paragraph breath | none | Consolidation time where discourse closes | — | Keep as is |
| 16 | No word-frequency or predictability input | See #6 | — | tension | — | — | See #6 |
| 17 | No syntactic-complexity input | Complexity slows RSVP report (Forster 1970); punctuation main effect without complexity interaction (Warren 2009) suggests punctuation proxy is serviceable | moderate, mixed | tension | Dense unpunctuated clauses under-timed | Complexity detection = parser = determinism cost | Defer |
| 18 | No phrase grouping in production | See #2 | — | — | — | — | See #2 |
| 19 | No personalization; no auto speed adaptation (`ComprehensionScoring.swift:23` guidance-only) | Both adaptive-RSVP papers kept adaptation coarse/one-way because silent fine-grained changes disrupt reading (Guo & Wang 2018); no validated sensor-light model exists | moderate | none | Predictable instrument; user keeps control | Avoided complexity | Keep as is; personalization only as visible suggestions later |
| 20 | Rewind: ResumeGlide 3-word back-step + 1.6× ease (`ResumeGlide.swift:15-22`) | No direct evidence; interruption-recovery need shown (Guo & Wang 2018); regression value (Schotter 2014) | inference | none | Gentle re-entry | Tested | Keep as is; add tests for edge cases; validate in E1 |
| 21 | Sentence-unit flick navigation with grace window (`SentenceNavigation.swift:19-30`) | Sentence-beginning regressions are the unit readers actually use (Muter 1988); repeat-sentence key enabled page-parity efficiency (Rahman & Muter 1999) | moderate, convergent | none | The right regression unit | Tested | Keep as is |
| 22 | Paragraph navigation absent (sentence + scrub only) | No evidence either way | unknown | none | Long-jump recovery via scrub | — | Defer |
| 23 | Progress = tokenIndex/count; 3pt hairline; time-left when parked | Completion meters neutral-to-helpful (Castelhano & Muter 2001; Rahman & Muter 1999) | moderate | none | Quiet orientation | — | Keep as is |
| 24 | Exact integer WPM readout (`ReadingView.swift:1547-1562`) | Nominal WPM overstates delivered rate under multiplier pacing (Di Nocera 2018 nominal-vs-actual gap; Masson 1983) | moderate | tension | Users compare inflated nominal numbers across apps; philosophy itself wants the number secondary (`docs/skim-product-philosophy.md:86-89`) | Trivial | Keep, document as tradeoff; consider band-label-only during cruise (already) and effective-WPM in any future stats surface |
| 25 | Session restoration: raw `last_token_index`, no schema versioning (`SkimStore.swift:204-290`) | Canonical-position principle (EPUB CFI); tokenizer change renumbers ordinals silently | not-empirical standard + inference | conflict (latent) | Future pipeline change corrupts every resume position | Small schema addition | Modify immediately: add tokenizer-version + char-offset anchor |
| 26 | Typography: 52pt semibold rounded, tracking 0.5, fixed size | Tight spacing supported (Nazir 1992); no Dynamic Type on reading surface | moderate against enlarging tracking; accessibility gap on size | conflict (accessibility) | Low-vision-adjacent users excluded from the primary surface | Moderate (PivotFitSolver already handles size) | Modify immediately: user text-size control / Dynamic Type on the pivot surface |
| 27 | Hard cut between words, no animation (`ReadingView.swift:404,1211`) | No mid-stream attentional targets (blink literature); RSVP masking concerns favor clean transitions | inference | none | Calm stream | — | Keep as is |
| 28 | Hold-to-read gating; tap-pause; double-tap cruise (`ReadingView.swift:48-84,807-932`) | Attention-gated playback restores comprehension under distraction (Guo & Wang 2018; Dingler 2016) | moderate | none | The best-evidenced mechanic in the product | — | Keep as is; validate discovery in onboarding study |
| 29 | Accessibility: no VoiceOver on reading surface, Reduce Motion partial, no contrast checks | RSVP contraindicated for central vision loss (Akthar 2021); VoiceOver structurally at odds with RSVP but chrome must be labeled | moderate + platform standards | conflict | Blind/low-vision users cannot even navigate chrome reliably | Low-moderate | Modify immediately (labels, Dynamic Type, Reduce Motion audit); document RSVP unsuitability for low vision |
| 30 | Long-form positioning: clipboard articles, no books/PDF | Long-form RSVP unstudied; blink suppression over 25-min sessions (Benedetto 2015) | moderate | none | Scope matches evidence | — | Keep as is |
| 31 | ADHD-oriented positioning (`docs/skim-product-philosophy.md:102`) | One supportive study at 240 WPM (Moussaoui 2025), unreplicated; controls trended worse | weak-moderate | tension | Overclaiming risks trust and harms users who extrapolate | None | Keep, document as tradeoff: "designed for distracted reading," no clinical claims; pursue E6 |
| 32 | No speed-gamification, no streaks, no leaderboards | Speed–accuracy trade-off (Rayner 2016); WPM-maximizing UX would push users into the documented degradation zone | strong | none | Trust-preserving | — | Keep as is |
| 33 | Deterministic pipeline, no probabilistic NLP | Punkt beats frozen lists on open-class abbreviations (Kiss & Strunk 2006) but all SBD degrades on informal text (Read 2012); determinism buys testability, privacy, persistence stability | strong tradeoff clarity | tension | Occasional mistimed pause/flick on unlisted abbreviations | Frozen lists need curation | Keep, document as tradeoff; add tests for known failure classes (lowercase starts, domain abbreviations) |
| 34 | Whitespace tokenization (undeclared English tailoring vs UAX #29) | UAX #29; non-Latin scripts arrive as garbage | not-empirical standard | conflict (scope, latent) | Non-English/CJK paste degrades silently | Segmentation change breaks saved positions (see #25) | Keep, document as tradeoff + detect-and-warn on unsupported scripts; fix #25 first |
| 35 | TextCleanup wired on macOS only; iOS tokenizes raw text (`MacApp/MacReaderViewModel.swift:128` vs `App/ReaderViewModel.swift:559-578`) | Debris lines and broken wraps are exactly what degrades SBD on web text (Read 2012); cleanup exists and is tested | moderate | conflict (internal inconsistency) | iOS users hit the "RSVP potholes" cleanup was built to remove | Wiring + persistence policy for cleaned-vs-raw body | Modify immediately (roadmap already item 2) |
| 36 | Analytics: none; BYOK network only | No evidence requirement; privacy stance | — | none | Trust | Cannot measure outcomes — hence consented research builds (§3) | Keep as is; add opt-in research build |
| 37 | Comprehension checks: immediate MCQ post-read (`App/Comprehension/`) | Immediate quizzes measure what RSVP degrades least durably; retention unmeasured (Potter 1980) | moderate | tension | "Passed check" may overstate durable understanding | Question-type plan already mixes literal/inferential | Keep; document limitation; E5 informs future delayed-check option |

### Recommendation groups

### Change now (low-risk, evidence-supported)

1. **Wire `TextCleanup` into the iOS import path** (#35) — the pipeline inconsistency has no defense; the macOS path already proves it.
2. **Add pipeline versioning + a character-offset anchor to persisted positions** (#25) — cheap insurance mandated by the canonical-position principle before phrase work or any tokenizer evolution.
3. **Accessibility floor** (#29, #26): VoiceOver labels on all chrome, Dynamic Type (or an explicit text-size setting) on the reading surface, complete the Reduce Motion audit. Platform-standard work, no research needed.
4. **Cite or amend `docs/dragons.md`**: the 10–15% regression figure is verbatim in Rayner (1998) — cite it; the fatigue claim must be restated (blink suppression measured; subjective fatigue not elevated; Benedetto 2015); the 500–600 WPM "cap" should be replaced with the actual shape of the evidence (inferential comprehension degrades from ~400 nominal; attainability ≠ comprehension).

### Experiment before changing

5. **Phrase mode as default** (E2) — best-evidenced product bet, unvalidated algorithm.
6. **Default cruise 350 vs. 400** (E3) — one constant, measurable, sits on a documented threshold.
7. **Absolute-time floors for boundary pauses at high bands** (#11).
8. **Rare-word (frequency-tier) slowdown** (#6) — only the slowdown direction; speedups are contraindicated.
9. **250 WPM floor for first-run / dense text** (#7).
10. **Recovery-stack validation** (E1) — determines whether flick/Threadline are load-bearing before investing further.

### Preserve deliberately (justified despite imperfect purity)

11. The multiplier ladder and its exact values (#10, #12–15) — direction strongly supported; magnitudes are reasonable engineering within Masson's sufficiency bounds.
12. Deterministic, frozen-list tokenization (#33, #34 scope-documented) — the persistence, testability, and privacy dividends outweigh open-class abbreviation misses whose cost is a mistimed pause.
13. The ORP pivot stack and accent pivot (#3–5) — theory-sound, cost-free, benefit-unproven; keep silently.
14. Hold-to-read gating, sentence flicks, Threadline, ResumeGlide (#20, #21, #28) — the product's evidence-aligned core.
15. No personalization, no auto-adaptation, no analytics (#19, #36) — matches both the evidence on disruptive silent adaptation and the philosophy.

### Defer

16. Syntactic-complexity-aware timing (#17) — needs a parser; punctuation proxy is serviceable (Warren 2009).
17. Paragraph-unit navigation (#22); break reminders / session-length guidance (no dose-response data); long-form modes (books/PDF); cross-language support (do detect-and-degrade first).
18. Learned personalization of pacing — revisit only when a sensor-light validated model exists.

### Reject

19. **Any "read faster with equal comprehension" claim** — contradicted by the strongest evidence in the corpus (Rayner et al., 2016; Boo & Conklin, 2015; Acklin & Papesh, 2017).
20. **Marketing the ORP pivot as scientifically validated** — the only direct test is null (Kosch et al., 2020).
21. **Positioning Skim as a low-vision accessibility aid** — contraindicated (Akthar et al., 2021).
22. **Common-word speedups** (frequency-based shortening) — tested, no benefit (Castelhano & Muter, 2001).
23. **WPM leaderboards/streaks/speed goals** — would drive users into the documented comprehension-degradation zone; also philosophy-prohibited.

---

## 5. Product-claims audit: what Skim can and cannot responsibly say

RSVP products are uniquely exposed to confusing *display speed* with *reading performance*. Skim's own philosophy already refuses the speed-reading frame; this section makes the boundary precise.

### Claims Skim can make (supported)

| Claim | Basis |
|---|---|
| "Skim paces the text so you don't have to." | Descriptive; the externally-supplied-cadence mechanism is real (Guo & Wang, 2018 shows gating value under distraction). |
| "Reading flows only while you hold — look away and it waits for you." | Descriptive of hold-to-read; aligned with the attention-gating evidence. |
| "Flick back to replay a sentence; pause to see the full text." | Descriptive; sentence-unit regression is the evidence-preferred recovery control (Muter et al., 1988; Schotter et al., 2014 establishes why it matters). |
| "The rhythm follows the text — commas, sentences, and paragraphs get their own time." | Descriptive of the multiplier ladder; the mechanism is the best-supported timing policy in the literature (Masson, 1983; Castelhano & Muter, 2001). |
| "Designed for reading when your attention won't hold the page by itself." | Positioning consistent with the distraction-gating evidence; avoids clinical language. |

### Claims Skim must qualify

| Claim | Required qualification |
|---|---|
| Anything about comprehension being "maintained" | True only for gist at ≤~350 WPM nominal on short-to-medium texts; verbatim detail degrades earlier; retention unmeasured. A passed comprehension check measures immediate recall, not durable understanding. |
| Anything about ADHD | One unreplicated study at 240 WPM (below Skim's floor). "Built for distracted reading" is fine; "helps ADHD readers comprehend better" is not yet supportable. |
| The WPM number itself | Displayed (nominal) WPM overstates delivered rate because multipliers lengthen boundaries — the same nominal/actual gap documented for Spritz-style tools (Di Nocera et al., 2018). Any public speed statement should be effective-rate-honest. |

### Claims Skim must not make

1. **"Read 2–3× faster without losing comprehension."** Contradicted by the field's definitive review (Rayner et al., 2016) and the parametric studies (Boo & Conklin, 2015; Acklin & Papesh, 2017).
2. **"The highlighted pivot letter is scientifically proven to improve reading."** The only direct test is null (Kosch et al., 2020). OVP theory motivates the layout; it does not validate the product feature.
3. **"RSVP is easier on the eyes."** Blink rate is halved during RSVP and perceived workload is higher; subjective fatigue evidence is null, not favorable (Benedetto et al., 2015).
4. **Accessibility claims for low vision.** RSVP produced the worst comprehension and error rates of tested formats for central vision loss (Akthar et al., 2021).
5. **Retention/learning claims** ("remember more," "study faster"). The gist-retention dissociation runs the other way (Potter et al., 1980; Masson, 1983).
6. **Sprint/Blast bands as reading.** 500–1,000 WPM is a skimming/demo zone; presenting it as reading invites the exact backlash `docs/dragons.md:11` predicts.

### Internal documentation corrections (from the claims table in docs/research-review.md)

| Repo claim | Verdict after external review |
|---|---|
| "Sustainable reading capped around 500–600 WPM" (`docs/dragons.md:3`) | **Replace.** No source states this cap; the evidence shape is different — inferential comprehension degrades from ~400 nominal (Di Nocera et al., 2018) while raw attainability extends past 1,100 (Rubin & Turano, 1992). |
| "Readers naturally regress 10–15% of the time" (`docs/dragons.md:4`) | **Confirmed verbatim** in Rayner (1998, Psychological Bulletin) — add the citation. |
| "RSVP eliminates parafoveal preview and regressions" (`docs/dragons.md:4`) | **Confirmed** (Rayner et al., 2016; Schotter et al., 2014); preview benefit ~30–50 ms/fixation is the canonical figure. |
| "RSVP feels more demanding and reduces blinking" (`docs/dragons.md:9`) | **Confirmed with correction:** blink reduction and higher RTLX workload are measured; *subjective visual fatigue was not elevated* (Benedetto et al., 2015). |
| "Skilled readers process text in syntactic and semantic phrases" (`docs/dragons.md:7`) | **Supported** in mechanism (Kliegl et al., 2006; Cocklin et al., 1984 idea-unit advantage), but Skim's specific chunker remains untested. |
| "External pacing helps people with ADHD" (philosophy) | **Upgraded from pure hypothesis to weakly supported** (Moussaoui et al., 2025) — still one study, wrong speed, no product test. |
| "Phrase chunks improve RSVP processing" | **Supported in direction** (Cocklin et al., 1984; Young, 1984 per verification pass), evidence limited and old; validate before defaulting. |
| "ORP anchoring improves recognition and visual stability" | **Theory-supported, product-unvalidated** (O'Regan & Jacobs, 1992 vs. Kosch et al., 2020 null). |
| "Punctuation-aware pacing improves rhythm or comprehension" | **Now evidence-backed**, not just an implemented hypothesis (Masson, 1983; Castelhano & Muter, 2001). |

## 6. Unresolved questions

Carried forward for future research passes; ordered by product weight.

1. Does Skim's recovery stack (flick + Threadline + ResumeGlide) actually recover the comprehension that read-once presentation loses? (E1)
2. Does PhraseChunker's function-word heuristic approximate the idea-unit segmentation that carried Cocklin et al.'s benefit — and does phrase display beat word display on a phone at matched effective rate? (E2)
3. Where exactly is Skim's *delivered* (not nominal) WPM at each band, per real text — and does the 400 default sit above or below Di Nocera's degradation threshold once multipliers are accounted for? (E3, instrumentable without participants)
4. How much of immediate comprehension at each band survives 24 hours? (E5)
5. Does the ADHD benefit replicate at ≥300 WPM with real app interaction? (E6)
6. Do boundary pauses need absolute-time floors above ~600 WPM to stay above the ~90 ms attentional-blink recovery threshold?
7. Does pivot highlighting have any user-perceivable effect (preference, comfort, colorblind experience)? (E4)
8. How long can a Skim session run before objective strain proxies (blink rate) or comprehension decay appear — is there any dose-response at all?
9. Do comprehension checks build trust and re-use, or make calm reading feel like school? (Skim-specific; untouched by the external literature.)
10. What is the tokenizer/chunker failure-rate profile on non-English and informal clipboard text, and where should detect-and-degrade boundaries sit?
11. Is there any population for whom the 300 WPM floor is too fast as an entry point (the one ADHD study used 240)?
12. Does practice (days, not minutes) move Skim users toward the comprehension-parity and preference gains the 1984–2001 literature shows for practiced RSVP readers?

---

## 7. Full bibliography

### Peer-reviewed empirical RSVP studies

- Acklin, D., & Papesh, M. H. (2017). Modern Speed-Reading Apps Do Not Foster Reading Comprehension. *The American Journal of Psychology*, *130*(2), 183–199. https://doi.org/10.5406/amerjpsyc.130.2.0183 [evidence: moderate]
- Benedetto, S., Carbone, A., Pedrotti, M., Le Fevre, K., Yahia Bey, L. A., & Baccino, T. (2015). Rapid serial visual presentation in reading: The case of Spritz. *Computers in Human Behavior*, *45*, 352–358. https://doi.org/10.1016/j.chb.2014.12.043 [evidence: moderate]
- Castelhano, M. S., & Muter, P. (2001). Optimizing the reading of electronic text using rapid serial visual presentation. *Behaviour & Information Technology*, *20*(4), 237–247. https://doi.org/10.1080/01449290110069400 [evidence: moderate]
- Cocklin, T. G., Ward, N. J., Chen, H.-C., & Juola, J. F. (1984). Factors influencing readability of rapidly presented text segments. *Memory & Cognition*, *12*(5), 431–442. https://doi.org/10.3758/BF03198304 [evidence: moderate]
- Di Nocera, F., Ricciardi, O., & Juola, J. F. (2018). Rapid serial visual presentation: degradation of inferential reading comprehension as a function of speed. *International Journal of Human Factors and Ergonomics*, *5*(4), 293–303. https://doi.org/10.1504/IJHFE.2018.096118 [evidence: moderate]
- Forster, K. I. (1970). Visual perception of rapidly presented word sequences of varying complexity. *Perception & Psychophysics*, *8*(4), 215–221. https://doi.org/10.3758/BF03210208 [evidence: moderate]
- Juola, J. F., Ward, N. J., & McNamara, T. (1982). Visual search and reading of rapid serial presentations of letter strings, words, and text. *Journal of Experimental Psychology: General*, *111*(2), 208–227. https://doi.org/10.1037/0096-3445.111.2.208 [evidence: moderate]
- Masson, M. E. J. (1983). Conceptual processing of text during skimming and rapid sequential reading. *Memory & Cognition*, *11*(3), 262–274. https://doi.org/10.3758/BF03196973 [evidence: moderate]
- Muter, P., Kruk, R. S., Buttigieg, M. A., & Kang, T. J. (1988). Reader-Controlled Computerized Presentation of Text. *Human Factors: The Journal of the Human Factors and Ergonomics Society*, *30*(4), 473–486. https://doi.org/10.1177/001872088803000408 [evidence: moderate]
- Potter, M. C., & Levy, E. I. (1969). Recognition memory for a rapid sequence of pictures. *Journal of Experimental Psychology*, *81*(1), 10–15. https://doi.org/10.1037/h0027470 [evidence: moderate]
- Rahman, T., & Muter, P. (1999). Designing an Interface to Optimize Reading with Small Display Windows. *Human Factors*, *41*(1), 106–117. https://doi.org/10.1518/001872099779577264 [evidence: moderate]
- Rubin, G. S., & Turano, K. (1992). Reading without saccadic eye movements. *Vision Research*, *32*(5), 895–902. https://doi.org/10.1016/0042-6989(92)90032-e [evidence: moderate]

### Vision and attention research

- Grassi, M., Crotti, C., Giofrè, D., Boedker, I., & Toffalini, E. (2021). Two replications of Raymond, Shapiro, and Arnell (1992), The Attentional Blink. *Behavior Research Methods*, *53*(2), 656–668. https://doi.org/10.3758/s13428-020-01457-6 [evidence: strong]
- Nazir, T. A., Heller, D., & Sussmann, C. (1992). Letter visibility and word recognition: The optimal viewing position in printed words. *Perception & Psychophysics*, *52*(3), 315–328. https://doi.org/10.3758/BF03209148 [evidence: moderate]
- O'Regan, J. K., & Jacobs, A. M. (1992). Optimal viewing position effect in word recognition: A challenge to current theory. *Journal of Experimental Psychology: Human Perception and Performance*, *18*(1), 185–197. https://doi.org/10.1037/0096-1523.18.1.185 [evidence: strong]
- Raymond, J. E., Shapiro, K. L., & Arnell, K. M. (1992). Temporary suppression of visual processing in an RSVP task: An attentional blink? *Journal of Experimental Psychology: Human Perception and Performance*, *18*(3), 849–860. https://doi.org/10.1037/0096-1523.18.3.849 [evidence: strong]

### Eye-movement and reading research

- Kliegl, R., Nuthmann, A., & Engbert, R. (2006). Tracking the Mind During Reading: The Influence of Past, Present, and Future Words on Fixation Durations. *Journal of Experimental Psychology: General*, *135*(1), 12–35. https://doi.org/10.1037/0096-3445.135.1.12 [evidence: strong]
- McConkie, G. W., & Rayner, K. (1975). The span of the effective stimulus during a fixation in reading. *Perception & Psychophysics*, *17*, 578–586. https://doi.org/10.3758/BF03203972 [evidence: strong]
- Pollatsek, A., Juhasz, B. J., Reichle, E. D., Machacek, D., & Rayner, K. (2008). Immediate and Delayed Effects of Word Frequency and Word Length on Eye Movements in Reading: A Reversed Delayed Effect of Word Length. *Journal of Experimental Psychology: Human Perception and Performance*, *34*(3), 726–750. https://doi.org/10.1037/0096-1523.34.3.726 [evidence: strong]
- Rayner, K. (1975). The perceptual span and peripheral cues in reading. *Cognitive Psychology*, *7*(1), 65–81. https://doi.org/10.1016/0010-0285(75)90005-5 [evidence: strong]
- Rayner, K. (1979). Eye guidance in reading: Fixation locations within words. *Perception*, *8*(1), 21–30. https://doi.org/10.1068/p080021 [evidence: strong]
- Rayner, K., Slattery, T. J., & Bélanger, N. N. (2010). Eye movements, the perceptual span, and reading speed. *Psychonomic Bulletin & Review*, *17*(6), 834–839. https://doi.org/10.3758/PBR.17.6.834 [evidence: moderate]
- Rayner, K., Slattery, T. J., Drieghe, D., & Liversedge, S. P. (2011). Eye Movements and Word Skipping During Reading: Effects of Word Length and Predictability. *Journal of Experimental Psychology: Human Perception and Performance*, *37*(2), 514–528. https://doi.org/10.1037/a0020990 [evidence: moderate]
- Schotter, E. R., Tran, R., & Rayner, K. (2014). Don't believe what you read (only once): Comprehension is supported by regressions during reading. *Psychological Science*, *25*(6), 1218–1226. https://doi.org/10.1177/0956797614531148 [evidence: strong]

### Psycholinguistic research

- Fodor, J. D. (2002). Prosodic Disambiguation In Silent Reading. In M. Hirotani (Ed.), *Proceedings of the North East Linguistic Society (NELS) 32* (pp. 113–132). GLSA Publications. https://janetdeanfodor.wordpress.com/wp-content/uploads/2016/06/fodor-2002-prosodic-disambiguation-in-silent-reading.pdf [evidence: moderate]
- Hirotani, M., Frazier, L., & Rayner, K. (2006). Punctuation and intonation effects on clause and sentence wrap-up: Evidence from eye movements. *Journal of Memory and Language*, *54*(3), 425–443. https://doi.org/10.1016/j.jml.2005.12.001 [evidence: moderate]
- Just, M. A., & Carpenter, P. A. (1980). A Theory of Reading: From Eye Fixations to Comprehension. *Psychological Review*, *87*(4), 329–354. https://doi.org/10.1037/0033-295X.87.4.329 [evidence: moderate]
- Warren, T., White, S. J., & Reichle, E. D. (2009). Investigating the causes of wrap-up effects: Evidence from eye movements and E-Z Reader. *Cognition*, *111*(1), 132–137. https://doi.org/10.1016/j.cognition.2008.12.011 [evidence: moderate]

### HCI and accessibility research

- Akthar, F., Harvey, H., Subramanian, A., Liversedge, S., & Walker, R. (2021). A comparison of reading, in people with simulated and actual central vision loss, with static text, horizontally scrolling text, and rapid serial visual presentation. *Journal of Vision*, *21*(12), Article 5, 1–24. https://doi.org/10.1167/jov.21.12.5 [evidence: moderate]
- Boo, Z., & Conklin, K. (2015). The impact of Rapid Serial Visual Presentation (RSVP) on reading by nonnative speakers. *Journal of Second Language Teaching and Research*, *4*(1), 111–129. https://pops.lancashire.ac.uk/index.php/jsltr/article/download/334/137 [evidence: weak]
- Dingler, T., Rzayev, R., Schwind, V., & Henze, N. (2016). RSVP on the go: implicit reading support on smart watches through eye tracking. In *Proceedings of the 2016 ACM International Symposium on Wearable Computers (ISWC '16)* (pp. 116–119). ACM. https://doi.org/10.1145/2971763.2971794 [evidence: weak]
- Guo, W., & Wang, J. (2017). SmartRSVP: Facilitating Attentive Speed Reading on Small Screen Wearable Devices. In *Proceedings of the 2017 CHI Conference Extended Abstracts on Human Factors in Computing Systems (CHI EA '17)* (pp. 1640–1647). ACM. https://doi.org/10.1145/3027063.3053176 [evidence: weak]
- Guo, W., & Wang, J. (2018). Towards Attentive Speed Reading on Small Screen Wearable Devices. In *Proceedings of the 20th ACM International Conference on Multimodal Interaction (ICMI '18)*. ACM. https://doi.org/10.1145/3242969.3243009 [evidence: moderate]
- Kosch, T., Schmidt, A., Thanheiser, S., & Chuang, L. L. (2020). One does not Simply RSVP: Mental Workload to Select Speed Reading Parameters using Electroencephalography. In *Proceedings of the 2020 CHI Conference on Human Factors in Computing Systems (CHI '20)* (Paper 637, pp. 1–10). ACM. https://doi.org/10.1145/3313831.3376766 [evidence: moderate]
- Moussaoui, S., Siddiqi, A. A., Cheung, T. C. K., & Niemeier, M. (2025). Reading without eye movements: Improving reading comprehension in young adults with attention-deficit/hyperactivity disorder (ADHD). *Journal of the International Neuropsychological Society*, *31*(9-10), 731–742. https://doi.org/10.1017/S1355617725101628 [evidence: moderate]
- Rubin, G. S., & Turano, K. (1994). Low vision reading with sequential word presentation. *Vision Research*, *34*(13), 1723–1733. https://doi.org/10.1016/0042-6989(94)90129-5 [evidence: moderate]
- Schneps, M. H., Thomson, J. M., Chen, C., Sonnert, G., & Pomplun, M. (2013). E-Readers Are More Effective than Paper for Some with Dyslexia. *PLOS ONE*, *8*(9), e75634. https://doi.org/10.1371/journal.pone.0075634 [evidence: moderate]

### Review papers and meta-analyses

- Brysbaert, M., & Nazir, T. A. (2005). Visual constraints in written word recognition: evidence from the optimal viewing-position effect. *Journal of Research in Reading*, *28*(3), 216–228. https://doi.org/10.1111/j.1467-9817.2005.00266.x [evidence: strong]
- Dux, P. E., & Marois, R. (2009). The attentional blink: A review of data and theory. *Attention, Perception, & Psychophysics*, *71*(8), 1683–1700. https://doi.org/10.3758/APP.71.8.1683 [evidence: not-empirical]
- Rayner, K. (1998). Eye movements in reading and information processing: 20 years of research. *Psychological Bulletin*, *124*(3), 372–422. https://doi.org/10.1037/0033-2909.124.3.372 [evidence: not-empirical]
- Rayner, K. (2009). Eye movements and attention in reading, scene perception, and visual search (The 35th Sir Frederick Bartlett Lecture). *Quarterly Journal of Experimental Psychology*, *62*(8), 1457–1506. https://doi.org/10.1080/17470210902816461 [evidence: not-empirical]
- Rayner, K., Schotter, E. R., Masson, M. E. J., Potter, M. C., & Treiman, R. (2016). So Much to Read, So Little Time: How Do We Read, and Can Speed Reading Help? *Psychological Science in the Public Interest*, *17*(1), 4–34. https://doi.org/10.1177/1529100615623267 [evidence: not-empirical]

### Books and chapters

- Potter, M. C. (1984). Rapid serial visual presentation (RSVP): A method for studying language processing. In D. Kieras & M. Just (Eds.), *New Methods in Reading Comprehension Research* (pp. 91–118). Erlbaum. [evidence: moderate]
- Potter, M. C., Kroll, J. F., & Harris, C. (1980). Comprehension and memory in rapid sequential reading. In R. Nickerson (Ed.), *Attention and Performance VIII* (pp. 395–418). Erlbaum. https://doi.org/10.4324/9781315802961-25 [evidence: moderate]

### Standards and technical references

- Griffis, D., Shivade, C., Fosler-Lussier, E., & Lai, A. M. (2016). A Quantitative and Qualitative Evaluation of Sentence Boundary Detection for the Clinical Domain. *AMIA Joint Summits on Translational Science Proceedings*, *2016*, 88–97. https://pmc.ncbi.nlm.nih.gov/articles/PMC5001746/ [evidence: moderate]
- Kiss, T., & Strunk, J. (2006). Unsupervised Multilingual Sentence Boundary Detection. *Computational Linguistics*, *32*(4), 485–525. https://doi.org/10.1162/coli.2006.32.4.485 [evidence: strong]
- Read, J., Dridan, R., Oepen, S., & Solberg, L. J. (2012). Sentence Boundary Detection: A Long Solved Problem? In *Proceedings of COLING 2012: Posters* (pp. 985–994). The COLING 2012 Organizing Committee. https://aclanthology.org/C12-2096/ [evidence: moderate]
- Sorotokin, P., Conboy, G., Duga, B., Rivlin, J., Beaver, D., Ballard, K., Fettes, A., & Weck, D. (Eds.). (2016). *EPUB Canonical Fragment Identifiers 1.1* (IDPF editor's draft; also standardized as ISO/IEC 23736-6:2020). W3C EPUB 3.3 specification suite (originally IDPF EPUB Working Group). https://w3c.github.io/epub-specs/epub33/epubcfi/ [evidence: not-empirical]
- Unicode Consortium. (2025). *Unicode Standard Annex #29: Unicode Text Segmentation* (Revision 47, 2025-08-17; current version for Unicode 17.0.0). Unicode Consortium. https://www.unicode.org/reports/tr29/ [evidence: not-empirical]

### Preprints and non-peer-reviewed material

- Mielke, S. J., Alyafeai, Z., Salesky, E., Raffel, C., Dey, M., Gallé, M., Raja, A., Si, C., Lee, W. Y., Sagot, B., & Tan, S. (2021). Between words and characters: A Brief History of Open-Vocabulary Modeling and Tokenization in NLP. *arXiv preprint arXiv:2112.10508*. https://doi.org/10.48550/arXiv.2112.10508 [preprint] [evidence: not-empirical]

---

## Appendix: adversarial claim verification

Twelve load-bearing empirical claims were each independently checked by two adversarial fact-checkers instructed to refute them using live searches of the primary literature. Ten were upheld; two were corrected, and the corrections are incorporated throughout the review.

| Claim (as tested) | Verdict | Outcome |
|---|---|---|
| At speeds up to roughly 250-350 WPM, single-word RSVP yields comprehension roughly comparable to normal page reading of short passages, but comprehension and especially recall decline as RSVP speed rises toward 500-70… | Upheld (refined) | Parity confirmed for overall/gist comprehension at 250–350 WPM (Di Nocera 2018; Rayner et al. 2016); refiners note literal/verbatim comprehension can trail page reading even at ~250 WPM (Benedetto 2015). |
| Preventing readers from re-reading / making regressions impairs comprehension, particularly for difficult or ambiguous text (e.g. Schotter, Tran & Rayner 2014). | Corrected | The comprehension cost of blocking regressions is global — present for unambiguous sentences too; the sentence-type interaction was only marginal (p = .06). The review text reflects the corrected form. |
| Skilled adult readers make regressive saccades on roughly 10-15% of saccades during normal reading (Rayner reviews). | Upheld (verbatim) | “About 10–15% of the saccades are regressions” appears verbatim in Rayner (1998), confirmed against the full text. |
| Fixating a word slightly left of its center (optimal viewing position) speeds isolated word recognition, but there is little or no independent peer-reviewed evidence that Spritz-style highlighted-ORP alignment improve… | Upheld | OVP effect replicated across tasks/languages; no independent peer-reviewed validation of Spritz-style highlighted-ORP RSVP exists; the direct test (Kosch 2020) is null. |
| Fixation durations in normal reading vary systematically with word frequency, word length, and predictability, implying uniform per-word RSVP timing mismatches processing demands. | Upheld | Frequency/length/predictability effects on fixation durations are among the most replicated findings in reading science. |
| Readers show wrap-up effects: longer processing time at clause and sentence boundaries, and punctuation modulates reading times. | Upheld | Wrap-up effects (Just & Carpenter 1980; Rayner, Kambe & Duffy 2000) and punctuation modulation (Hirotani 2006) both confirmed. |
| RSVP eliminates parafoveal preview; preview benefit in normal reading is substantial (on the order of 30-50 ms per fixation), so its removal is one reason RSVP does not deliver free speed gains. | Upheld | 30–50 ms preview benefit is the canonical boundary-paradigm value (Rayner et al. 2016). |
| RSVP reading reduces blink rate and increases visual fatigue relative to conventional text reading (Benedetto et al. 2015). | Corrected | Blink-rate reduction (4.67 vs 8.5/min, p=.013) and higher RTLX workload are measured; the study's direct subjective visual-fatigue scale showed NO difference — increased fatigue was inferred, not observed. The review text reflects the corrected form. |
| The attentional blink: report of a second target is impaired when it appears roughly 200-500 ms after a first target in RSVP streams, constraining reliable per-item processing at very high presentation rates. | Upheld | AB window 200–500 ms robust and directly replicated (Grassi et al. 2021). |
| For readers with central vision loss, RSVP provides at best modest benefits over page reading; low-vision benefits of RSVP are mixed rather than established. | Upheld | CVL RSVP advantage ≈ 1.5× vs 2–4× for normal vision (Chung 2020 mini-review); Akthar 2021 found RSVP worst for comprehension in CVL. |
| Presenting multiple words or meaningful phrase chunks per RSVP frame can improve comprehension or comfort relative to strict single-word presentation at matched overall rates, but the evidence is limited and mixed. | Upheld | Chunked/phrase RSVP evidence positive but limited and dated (Cocklin 1984; Young 1984); no modern replication. |
| In Potter's RSVP sentence work, readers can extract gist at very high rates (up to ~12 words/sec) for immediate report, but retention is fragile and drops sharply with memory load or delay. | Upheld | Immediate report of single RSVP sentences is near-verbatim (~90% at 12 w/s); retention of connected text at those rates is fragile (Potter, Kroll & Harris 1980; Potter, Nieuwenstein & Strohminger 2008). |

**Sources identified during verification but not annotated in §1** (verified to exist via the checks above; cited only where noted): Rayner, Kambe & Duffy (2000, QJEP) on clause wrap-up; Potter, Nieuwenstein & Strohminger (2008, JML) on whole report in RSVP sentences; Young (1984, Behav Res Methods) on clause-unit RSVP recall; Chung (2020, OPO) mini-review on macular disease reading; Christianson et al. (2017, QJEP; 2024, JML) qualifying when rereading helps; Primativo, Spinelli, Zoccolotti, De Luca & Martelli (2016, PLoS ONE 11(4): e0153786) on RSVP speed limits, used in the gap analysis (§3).

