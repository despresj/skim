# Human Information Intake for Skim

## Screen readers, RSVP, narration, multimodal comprehension, and a product research program

**Status:** Integrated literature review, current-product audit, and research agenda  
**Research cutoff:** August 15, 2026  
**Scope:** Visual reading, rapid serial visual presentation (RSVP), screen readers,
synthetic speech, Braille, reading while listening, attention, working memory,
retention, accessibility, and implications for Skim  
**Companion review:** [`rsvp-literature-review.md`](rsvp-literature-review.md)
contains the earlier study-by-study RSVP review and its 50-record
[`CSL-JSON bibliography`](rsvp-literature-review.json). This report integrates that
work with the product as it exists now and substantially expands the auditory,
nonvisual, multimodal, accessibility, and human-factors evidence.

---

## Executive findings

1. **Skim's core thesis survives, but its honest claim is about attentional
   support—not miraculous speed.** An external cadence can remove some of the
   burden of propelling oneself through a distracting page. It can make reading
   feel easier to start and harder to abandon. It does not remove the time needed
   to recognize language, integrate ideas, notice contradictions, or build durable
   memory.

2. **There is no single “human information bandwidth.”** Sensory detection,
   word recognition, sentence integration, situation-model construction,
   retention, and useful action are different stages with different bottlenecks.
   A stream can be visible or intelligible without being understood; understood
   without being retained; and retained without being useful. WPM measures only
   delivery unless the rest is measured too.

3. **RSVP is a legitimate, narrow reading transport.** At moderate rates, on
   short or medium, relatively easy text, immediate gist can approach ordinary
   reading. As rate, density, length, inference demand, fatigue, or distraction
   rises, comprehension and control usually fall. The literature does not support
   a general promise of two- or three-fold speed with preserved comprehension.

4. **Eye movements are part of reading, not dead time.** Saccades themselves use
   only a minority of reading time. Conventional reading also supplies parafoveal
   preview and deliberate regressions. RSVP removes those mechanisms, so a good
   RSVP product must repay the user with linguistic pacing, visible context,
   immediate pause, and precise semantic recovery.

5. **Screen readers teach the most important lesson in this report: fast
   nonvisual reading is navigation plus speech or Braille—not linear audio alone.**
   Skilled users jump among headings, paragraphs, controls, links, tables, search
   results, words, and characters; change rate by task; and switch to Braille for
   exactness. Continuous “read all” is only one tool and often the least efficient
   fallback.

6. **High-speed screen-reader expertise is real but is not a consumer default.**
   In a large short-item intelligibility study, the mean fastest intelligible rate
   was about 309 WPM overall, 334 WPM for visually impaired participants, and 297
   WPM for sighted participants. Those were brief synthetic-speech tests, not
   comfortable long-form rates or delayed-comprehension tests. A small elite tail
   exceeded the study's rate ceiling. Training, age of adoption, language,
   content, hearing, and task all mattered.

7. **Listening and reading are broadly comparable only at an unhelpfully coarse
   average.** A 46-study meta-analysis found almost no overall difference, but
   self-paced reading retained an advantage and reading did better on inferential
   and general-comprehension outcomes. Audio is transient; text and Braille are
   inspectable. That difference becomes important for dense, exact, unfamiliar,
   or relational material.

8. **Synchronized text and audio can help, especially when the alternative is
   forced pacing or when decoding print is costly, but it is not universally
   additive.** The average benefit in a 30-study meta-analysis was trivial and
   disappeared against self-paced reading amid extreme heterogeneity.
   Highlighting can anchor attention, yet redundant channels can also compete. It
   should remain optional and controllable.

9. **Structure is both a cognitive aid and an accessibility primitive.** Headings,
   paragraphs, lists, links, tables, equations, figures, quotations, citations,
   and source boundaries let readers orient, predict, skip, revisit, and verify.
   Flattening them into a word string spends information that no presentation
   algorithm can reconstruct reliably later.

10. **The largest architectural opportunity is “three transports, one semantic
    spine.”** Skim should provide Focus (word/phrase RSVP), Follow (speech with
    synchronized full text), and Inspect (static, structured, searchable text),
    all over one stable reading-coordinate system linked to the best available
    provenance, with separate reading, audio, browse, preview, selection, and
    return cursors. VoiceOver and refreshable Braille should consume that same
    structure through native accessibility APIs.

11. **The product must distinguish reading, scanning, and proving.** Rates above
    the ordinary-reading range may be useful for triage, reacquaintance, or known
    material; label that honestly as Scan. An immediate generated multiple-choice
    check is a calibration and retrieval prompt, not proof of durable comprehension.

12. **The next competitive advantage is not another pacing trick.** It is the
    ability to preserve primary-source structure, move fluidly among transports,
    recover from confusion without losing place, and empirically show which mode
    works for which person, material, and goal.

## Immediate software implications (candidate roadmap decisions)

These are low-regret architectural implications of the evidence, not a second
backlog. Each change still requires an explicit [`ROADMAP.md`](ROADMAP.md) or
architecture-decision-record decision.

| Decision | What Skim should do | Why |
|---|---|---|
| **Keep** | Keep the calm full-surface Focus mode, hold-to-engage interaction, punctuation-aware pacing, phrase option, Threadline, sentence replay, and full-text narration | These implement the defensible value proposition: externally supported attention with recovery |
| **Candidate** | Define a source-neutral approved-reading projection above source-specific import/proofing models, adapting the newly implemented PDF block/provenance work rather than duplicating it | Clipboard Markdown currently loses headings, list structure, links, and other semantics before reading begins; an ADR should decide whether PDF types are wrapped, generalized, or migrated |
| **Candidate** | Make every gesture available as a named accessibility action; add adjustable rate/progress semantics; complete Dynamic Type, Reduce Motion, contrast, Voice Control, and Switch Control support | VoiceOver can query the active word, but it cannot reliably operate the core instrument |
| **Candidate** | Add section/heading orientation and sentence/paragraph/heading navigation across Focus, Follow, a future Inspect surface, VoiceOver, and Braille | Screen-reader and reading-structure evidence strongly favors reversible multiresolution navigation |
| **Candidate** | Add semantic math storage, speech, copying, and subexpression navigation while preserving ordinary pasted LaTeX | Mathematical meaning is structural and cannot be captured by an image, a placeholder, or an undifferentiated string |
| **Clarify now** | Describe comprehension checks as confidence/calibration signals; calculate elapsed time from delivered pacing; call 650–1000 WPM Scan/experimental territory | Current language can overstate what the measurements establish |
| **Experiment** | Compare static self-paced reading, word RSVP, phrase RSVP, audio-only, and synchronized text+audio at matched delivered times | The current product now spans these transports, but its evidence base does not |
| **Experiment** | Test 300, 350, and 400 WPM defaults and introduce a slower accessible range before changing defaults | 400 may work for some easy text, but it is an unvalidated universal starting point and 300 is an exclusionary floor |
| **Experiment** | Test recovery, immediate comprehension, 24-hour retention, workload, and real task success—not preference alone | The central product hypothesis is that recovery makes machine pacing safe |
| **Avoid** | Avoid “read 2–3× faster,” “proof of comprehension,” “audio equals reading,” “built for blind users,” and learning-style claims | The evidence either contradicts these claims or supports them only under narrow conditions |

The single highest-leverage implementation principle is:

> **Never throw away a distinction at import time that a reader may need for
> orientation, navigation, pronunciation, exactness, accessibility, or source
> verification later.**

## Report map

- [1–3: scope, product baseline, and the intake model](#1-what-this-report-isand-is-not)
- [4–5: conventional reading and RSVP](#4-conventional-visual-reading-what-rsvp-inherits-and-removes)
- [6–8: screen readers, narration, and multimodal presentation](#6-screen-readers-the-deeper-lesson-for-skim)
- [9–10: reader/task matrix and recommended architecture](#9-people-materials-and-goals-there-is-no-universal-mode)
- [11–13: candidate decisions, research program, and opportunities](#11-product-decision-register)
- [14–17: claims, tangents, unknowns, and limitations](#14-product-claims-and-messaging-guardrails)
- [18–19: source ledger and final synthesis](#18-selected-source-ledger)

---

## 1. What this report is—and is not

This is an integrative research review written for a concrete product decision,
not a claim to have exhaustively meta-analyzed every field that touches human
communication. It began with the repository's product philosophy, internal audit,
RSVP review, specifications, current Swift implementation, and the newly
implemented PDF workflow in the active working tree. It then expanded outward
across psycholinguistics, eye movements,
auditory perception, screen-reader HCI, accessibility standards, Braille, cognitive
load, mind wandering, retrieval practice, learning from multimedia, digital versus
paper reading, and a few deliberately tangential “information rate” papers.

The report gives priority, in roughly this order, to:

1. meta-analyses and systematic reviews with inspectable methods;
2. controlled primary studies with outcomes relevant to comprehension or task
   performance;
3. studies with blind, low-vision, print-disabled, older, or otherwise relevant
   participants rather than sighted simulations alone;
4. longitudinal and realistic-task evidence over isolated word identification;
5. current standards and platform guidance for semantic interoperability;
6. observational surveys and expert-practice reports, explicitly labeled as such.

The evidence is fragmented. “Reading,” “listening,” “intelligibility,” “recall,”
“comprehension,” “learning,” “search,” and “task completion” are often treated as
if they were interchangeable. They are not. Samples are frequently small, young,
English-speaking, and recruited from students or expert assistive-technology users.
Most tests are immediate. Many RSVP studies use a passage that is far shorter and
simpler than the work email, scientific paper, legal clause, or PDF for which Skim
may be used. Modern neural TTS has moved faster than the long-duration comprehension
literature. These limitations are not reasons to ignore the evidence; they are
reasons to keep product claims narrower than product ambition.

### 1.1 Evidence language used here

- **Strong:** multiple convergent reviews or well-replicated mechanisms, with a
  close connection to the decision.
- **Moderate:** several compatible studies, but heterogeneous populations,
  materials, or outcomes.
- **Promising:** a plausible mechanism plus one or a few positive studies that
  require product-specific replication.
- **Speculative:** an interesting direction without enough evidence to justify a
  default or public claim.
- **Contraindication:** evidence of harm or a sufficiently credible mismatch that
  the feature should not be presented as generally suitable for that population.

### 1.2 Five outcomes that must not be collapsed

| Outcome | A typical measure | What it tells us | What it does **not** tell us |
|---|---|---|---|
| Detection/intelligibility | Correctly transcribed word | The signal reached lexical recognition | The proposition was integrated or remembered |
| Immediate literal comprehension | Detail question seconds later | Some stated facts survived briefly | Inferences, mental model, delayed memory, real use |
| Inferential/general comprehension | Main idea, causal, cross-sentence question | The reader integrated relationships | Long-term retention or application |
| Delayed retention | Recall or test after hours/days | Some durable memory was formed | Transfer to a real decision or task |
| Task performance | Find, compare, explain, quote, decide, execute | The information supported a goal | Broad mastery beyond that goal |

Preference, comfort, workload, confidence, fatigue, completion, and return use are
also first-class outcomes. A technically effective mode that people abandon is
not effective in the product. Conversely, a fast and pleasant mode can create an
illusion of fluency while reducing learning. Skim must measure both.

---

## 2. Current Skim baseline

### 2.1 The defensible product thesis

The repository's strongest idea is not “speed reading.” It is that reading on a
phone asks the person to be engine and governor at once. Skim supplies a cadence,
reduces scroll and page-level distraction, and lets the person devote more of the
moment to attending. The [`product philosophy`](skim-product-philosophy.md) calls
this relief “being carried.” That is a legitimate experience hypothesis and a
more defensible market position than “absorb everything at 1,000 WPM.”

The philosophy also correctly recognizes recovery as central. Machine pacing
creates transient information: once a word is gone, the reader cannot inspect it
unless the system helps. Skim already repays some of that debt through release to
pause, sentence replay and skip, progress scrubbing, the paused Threadline, resume
from a sentence boundary, and eased re-entry. Those are not secondary controls.
They are the mechanisms that make it rational to surrender self-pacing.

### 2.2 What is actually implemented now

The live paths are source-specific rather than one universal pipeline:

```text
fresh clipboard / text / deep link
  → Markdown stripping → deterministic cleanup → Ledger

saved derived body
  → Ledger directly

proofed PDF blocks
  → section assembly → one ReadItem + independent Ledger per section

Ledger canonicalization also strips residual Markdown
  → words + anchors + boundaries + pacing facts
  → Focus RSVP / Follow narration + full text
  → shared section-local word coordinates, with separate transport cursors
```

Important current facts:

- The shared [`Ledger`](../Sources/SkimCore/Ledger.swift) gives Skim a canonical
  text string, word ordinals, offsets, token facts, and a versioned segmentation
  contract. For imported PDFs, those ordinals are section-local rather than
  document-global.
- Nominal visual rate spans **300–1000 WPM in 25-WPM steps**, with a default of
  **400 WPM**. The bands label ≥650 WPM “Blast.”
- Pacing is not uniform: punctuation multipliers and absolute floors supply at
  least 180 ms at a clause, 280 ms at a sentence, and 400 ms at a paragraph.
- Phrase display is shipped as an opt-in iPhone setting. It groups at most three
  words and conserves sentence-level display time while leaving word ordinals
  canonical.
- LaTeX spans are layered over the same word stream and visually typeset, but the
  current accessibility value is essentially raw LaTeX plus “Typeset math.”
- Read Aloud is implemented as a second transport in
  [`ReaderViewModel`](../App/ReaderViewModel.swift). Full text remains visible,
  the current spoken word is highlighted, the audio cursor is authoritative, the
  user can browse without seeking, and explicit actions jump audio or return the
  view. Rates are 0.75× through 2×.
- Saved state includes word position and a character anchor so tokenizer changes
  can reconcile a cursor. The app checkpoints periodically and sentence-rewinds
  on resume.
- The active RSVP unit has an accessibility label and many narration controls are
  labeled, but the core surface gestures, speed rail, and progress semantics do
  not yet have complete equivalent accessibility actions.

### 2.3 The most important architectural discontinuity

For ordinary pasted input, `Markdown.strip` intentionally turns presentational
Markdown into clean prose. In doing so it also flattens information a reader may
need: heading levels, list membership and numbering, quote roles, link targets,
emphasis, and other block semantics. Paragraph breaks survive; a semantic document
does not.

At the same time, the newly implemented PDF path points in a much richer direction.
Its [`PDF import models`](../Sources/SkimCore/PDFImportModels.swift) can type
headings, paragraphs, list items, quotes, equations, tables, figures, captions,
footnotes, page breaks, and placeholders and retain confidence, review state, and
page provenance. Automatic extraction currently classifies a smaller subset,
however, and complex tables and equations commonly become explicit source-linked
placeholders rather than semantic cell grids or expression trees. Section IDs and
canonical ranges are assigned during final assembly by
[`PDFSectioning`](../Sources/SkimCore/PDFSectioning.swift).
The branch does not yet preserve table cells, equation trees, figure semantics,
citations, or general inline roles.

`ImportedDocument` and `SourceRegion` are intentionally PDF-specific persistence
and proofing types: they carry local-PDF lifecycle, page count, page geometry,
checkpoint, and source-availability facts. The architectural opportunity is a
source-neutral **approved-reading projection above those source-specific models**,
not a premature renaming of the PDF aggregate and not a parallel set of competing
tables. An ADR should decide whether the emerging types are generalized, wrapped,
or migrated after the PDF storage shape settles. Markdown, HTML, rich text, EPUB,
PDF, and plain text can then project into a common semantic/block/span contract,
with provenance appropriate to each source. The word ledger remains the temporal
and persistence layer inside that projection.

### 2.4 Documentation drift found during the audit

The repository's durable research is better than its current index suggests:

- [`rsvp-literature-review.md`](rsvp-literature-review.md) is a substantial,
  externally sourced, 50-reference review. Its mechanisms and evidence synthesis
  remain useful, but its “current implementation” audit predates shipped phrase
  reading, cleanup integration, pause floors, character-anchor restoration,
  improved accessibility labels, and the entire narration mode.
- [`research-review.md`](research-review.md) is explicitly an older internal gap
  audit. It still calls phrase display absent and cleanup unwired.
- The root README and `docs/README.md` previously described phrase reading as
  unfinished and Read Aloud as proposed. Those two indexes were corrected alongside
  this report to match [`ROADMAP.md`](ROADMAP.md) and the shipped implementation.
- Some relative links in older documents—especially `research-review.md` and the
  historical `rsvp_casual_reader_spec.md`—are broken or resolve through duplicate
  `docs/docs/`, `docs/App/`, or `docs/Sources/` paths.

The practical rule should remain: shipped code and checks win, then the roadmap,
then an implementation spec, then philosophy. Research reports should separate
durable evidence from a dated code snapshot so feature shipping does not make the
literature synthesis look obsolete.

### 2.5 Product-language tensions to resolve

1. “You cannot skip ahead” conflicts with shipped sentence skip and arbitrary
   scrub. The useful principle is likely **no effortless, unintentional visual
   skimming while Focus is active**, not a ban on deliberate navigation.
2. The comprehension check is described as “proof.” Generated immediate MCQs can
   close a confidence loop, cue retrieval, and detect gross failure. They cannot
   prove durable comprehension or validate their own question quality.
3. Exact WPM is philosophically de-emphasized, yet the product exposes 300–1000
   and assigns aspirational labels. Rate can be a control without becoming the
   outcome; the UI and claims should make that distinction explicit.
4. The completion estimate uses nominal words/WPM in at least one place while
   punctuation and floor timing make delivered duration longer. Skim should report
   observed elapsed time or a duration from its real pacing schedule.

---

## 3. A better model of “information entering humans”

### 3.1 Information intake is a pipeline with feedback loops

```text
source signal
  → sensory encoding
  → letters/phonemes/tactile cells
  → words and syntax
  → propositions and discourse relations
  → situation model / understanding
  → consolidation and retrieval
  → decision, explanation, or action

       ↑ orientation · attention · prior knowledge · motivation ↓
       ← pause · inspect · regress · search · rehearse · verify →
```

Every arrow can be a bottleneck. Increasing presentation rate addresses only the
first part of the first line. It may expose a downstream bottleneck sooner, and it
may remove the feedback actions that would have resolved it.

This is why the fashionable comparison between a sensory bitrate and a reading
rate is usually category error. Coupé and colleagues estimated that languages with
very different syllable rates converge near **39 bits/second** when bits represent
statistical syllable information in their linguistic model
([Science Advances, 2019](https://doi.org/10.1126/sciadv.aaw2594)). Zheng and
Meister provocatively argued that many serial human behaviors cluster around
roughly **10 bits/second** under task-specific Shannon-choice calculations
([Neuron, 2025](https://doi.org/10.1016/j.neuron.2024.11.008)). Both are valuable
ways to ask why behavior is slow relative to sensory capacity. Neither number is a
semantic-comprehension ceiling, a WPM target, or evidence that text should be
delivered at a particular rate. The encoded choices, units, redundancy, context,
and desired output differ.

### 3.2 Working memory is small, but “four chunks” is not a product constant

Cowan's classic synthesis argues that the focus of attention is often limited to
about four chunks when rehearsal and grouping are controlled
([Behavioral and Brain Sciences, 2001](https://doi.org/10.1017/S0140525X01003922)).
The important product lesson is not to render exactly four words. A chunk is a
learned, task-dependent unit; familiar syntax and prior knowledge can compress
many surface elements, while an unfamiliar symbol may consume a chunk by itself.

Phrase display can help if it presents a coherent unit and reduces visual churn.
It can hurt if the group is syntactically awkward, too wide, or forces several
new relations into one transient exposure. Skim's conservative three-word,
16-character cap and local fallback are reasonable engineering priors. Their
benefit remains an empirical question.

### 3.3 Transience changes the task

Speech and RSVP disappear. Static text, paper, and Braille remain available for
inspection. The “transient information effect” in multimedia learning describes
the extra burden created when elements needed for integration are gone before the
learner can revisit them. Pausing, segmenting, signaling, and external records can
reduce that burden. Cognitive offloading research likewise shows that people use
the environment as part of memory and control, not merely as an input channel
([Risko & Gilbert, 2016](https://doi.org/10.1016/j.tics.2016.07.002)).

Ordinary reading's page, line, paragraph shape, and eye-movement history are part
of that external control system. A screen reader replaces some visual persistence
with a navigable accessibility tree, review cursor, heading list, search, and
Braille. Skim Focus removes most spatial persistence; Threadline, semantic rewind,
and an outline are therefore cognitive prostheses, not clutter.

### 3.4 Five different “rates” should exist in research vocabulary

1. **Nominal rate:** `60 / base-word-duration`; what a WPM control requests.
2. **Delivered rate:** words divided by real elapsed exposure, including boundary
   floors, pauses, buffering, and phrase redistribution.
3. **Attended rate:** delivered material for which the person was actually engaged.
4. **Understood rate:** delivered propositions weighted by immediate literal and
   inferential performance.
5. **Useful retained rate:** information still retrievable or usable after delay,
   divided by the full task time including replays and recovery.

Only the last two express the product ambition. They cannot be observed directly
from app events, and no single composite score should hide their components. A
useful research summary can report, side by side:

```text
completion time
× immediate literal / inference accuracy
× 24-hour retention
+ recovery cost, workload, confidence calibration, and abandonment
```

### 3.5 User control is not the opposite of useful constraint

The relevant distinction is **moment-to-moment self-propulsion** versus **safe
agency**. Skim can carry the stream while still allowing a person to pause,
rewind, slow down, change granularity, inspect a source, and leave. Screen-reader
experts demonstrate that this agency is what makes serial output efficient.

Silent, automatic rate adaptation is risky. A model may detect a difficult word,
but difficulty also depends on the reader's goal, knowledge, fatigue, hearing,
environment, and desire to savor or skim. Deterministic linguistic pacing is
predictable and inspectable. Learned adaptation should begin as an explicit
suggestion—“This section contains equations; slow down or switch to Inspect?”—and
be evaluated before it controls time without consent.

---

## 4. Conventional visual reading: what RSVP inherits and removes

### 4.1 Normal reading rates are distributions, not standards

Brysbaert's review of adult English reading-rate studies estimated typical silent
reading around **238 WPM for nonfiction** and **260 WPM for fiction**, with wide
variation by person, text, language, measurement, and purpose
([Journal of Memory and Language, 2019](https://doi.org/10.1016/j.jml.2019.104047)).
Study reading, proofreading, unfamiliar technical reading, and reading in a second
language are usually slower. Skimming can be much faster because the goal changes:
not every word or relation is processed.

Skim's 400-WPM default is therefore not absurd as an experimental externally paced
rate, but it is above the center of ordinary expository reading and should not be
described as a neutral baseline. A 300-WPM minimum excludes ordinary slower reading
by design. If the product intends to serve dense text, older adults, later-onset
screen-reader users, L2 readers, dyslexic readers, or people calibrating for
comprehension, a lower range is an accessibility and validity requirement.

A recent small experiment is useful context, not a final answer. Schwalm, Radach,
and Kuperman tested 46 readers with natural and line-by-line imposed rates from 225
to 405 WPM. Comprehension remained relatively stable through 360 and fell at 405;
faster baseline readers tolerated the constraint better, and lexical difficulty
continued to affect eye behavior
([Scientific Studies of Reading, 2026](https://doi.org/10.1080/10888438.2025.2612649)).
Unlike RSVP, the display preserved lines and eye movements. The result supports a
speed–accuracy boundary near Skim's default for that sample and task; it does not
validate 400-WPM single-word presentation for everyone.

### 4.2 Eye movements do useful work

The repository's detailed RSVP review covers this evidence extensively. The
essential correction to speed-reading marketing is from Rayner and colleagues'
review: saccades themselves consume on the order of **10%**, not 80%, of reading
time. The rest is not an eye-muscle inefficiency waiting to be engineered away
([Psychological Science in the Public Interest, 2016](https://doi.org/10.1177/1529100615623267)).

Conventional reading provides:

- **fixations**, whose duration changes with word frequency, predictability,
  length, syntax, and integration difficulty;
- **parafoveal preview**, which supplies partial information about upcoming text
  and supports where and when to move the eyes;
- **word skipping**, often for short or predictable words;
- **regressions**, sometimes accidental but often a functional response to a
  difficult or misparsed passage;
- **spatial landmarks**, which make a sentence, paragraph, heading, or earlier
  claim directly revisitable.

Schotter, Tran, and Rayner showed that masking each word after the eyes moved past
it—making regressions uninformative—reduced comprehension for both ambiguous and
unambiguous sentences
([Psychological Science, 2014](https://doi.org/10.1177/0956797614531148)). RSVP
removes preview and makes regression a separate interface action. Its focus benefit
and recovery cost are two sides of the same mechanism.

### 4.3 Structure and signaling support mental organization

Headings are not decorative labels. Signaling research shows that headings and
other cues can improve organization, conceptual recall, and problem solving under
appropriate conditions. Loman and Mayer's early controlled work found benefits
from textual signals ([Journal of Educational Psychology, 1983](https://doi.org/10.1037/0022-0663.75.3.402)).
A modern review of text-structure instruction found large immediate recall effects
and smaller summarization effects, with active representations of structure among
the useful techniques
([Reading Research Quarterly, 2021](https://doi.org/10.1002/rrq.311)). Speech
headings and prosodic cues can also change organization and recall, although the
specific effect depends on material and implementation.

For Skim, structure serves at least six jobs:

1. an overview before entering a transient stream;
2. pacing boundaries during the stream;
3. semantic destinations for rewind/skip;
4. a breadcrumb after interruption;
5. navigation for VoiceOver and Braille;
6. provenance for questions, quotations, and source verification.

### 4.4 Screen versus paper is a warning about control, not nostalgia

Clinton's meta-analysis of 33 studies and 2,799 participants found a modest print
advantage over screens (`g = -0.25` from the screen perspective), concentrated in
expository rather than narrative text, with poorer metacognitive calibration on
screens despite similar reading time
([Journal of Research in Reading, 2019](https://doi.org/10.1111/1467-9817.12269)).
Delgado and colleagues likewise found a print advantage that increased under time
pressure and for informational text
([Educational Research Review, 2018](https://doi.org/10.1016/j.edurev.2018.09.003)).

A newer network meta-analysis of 56 studies and 79 effects ranked paper, tablets,
e-readers, computers, and smartphones in that order; when scrolling was required,
paper advantages were larger, whereas no-scroll comparisons were small or
nonsignificant
([Education and Information Technologies, 2026](https://doi.org/10.1007/s10639-025-13843-8)).
These averages mix devices, eras, layouts, and readers. The practical lesson is
that navigation, spatial stability, scrolling, time pressure, and calibration are
causal candidates. A small phone is not doomed, but a fleeting stream must provide
better control than a generic screen, not less.

---

## 5. RSVP: the strongest conclusions after the update

For full study annotations, effect details, source verification, and the earlier
architecture audit, see [`rsvp-literature-review.md`](rsvp-literature-review.md).
The present section states the durable synthesis and updates its implications for
the now-shipped product.

### 5.1 What RSVP can do

**Moderate evidence:** RSVP can deliver short, straightforward text at normal to
moderately elevated rates while preserving immediate gist or literal performance
for some readers. It stabilizes the gaze, eliminates page navigation, and creates
a strong external cadence. Small-screen and wearable contexts can make those
properties useful. Phrase-based or linguistically adaptive variants are often more
comfortable or promising than mechanically equal single-word timing.

**Promising evidence:** The externally imposed stream may be especially helpful
for a subgroup whose principal barrier is attentional drift or oculomotor control.
A 2025 study of 76 young adults reported an RSVP benefit of 6.96 percentage points
within its ADHD group while controls declined 5.82 points, an interaction of 12.78
points. Words appeared for 250 ms with 50-ms blank intervals: 240 WPM
exposure-only, but approximately 200 delivered WPM including the blanks
([Journal of the International Neuropsychological Society, 2025](https://doi.org/10.1017/S1355617725101628)).
That is a compelling replication target for Skim, not permission to market an ADHD
treatment. The study used one population, task, and relatively ordinary rate.

**Clear product fit:** RSVP is well suited to a deliberate Focus mode for a user
who already chose a piece of prose, wants forward momentum, accepts a narrow field,
and can instantly recover. It may also work for reacquaintance with known material,
short messages, or low-stakes triage.

### 5.2 What RSVP cannot establish

The strongest public review concludes that extreme speed-reading methods require a
trade-off because language processing, inference, and memory still take time
([Rayner et al., 2016](https://doi.org/10.1177/1529100615623267)). Direct modern
app evidence is consistent with that conclusion.

In Benedetto and colleagues' direct Spritz comparison, effective rates were about
209 versus 200 WPM—not the advertised nominal leap. Literal comprehension was
lower with RSVP (roughly 60% versus 72%), reported workload was higher (about 59
versus 46), and blink rate was lower (about 4.67 versus 8.5 per minute); inferential
performance did not significantly differ in that experiment
([Computers in Human Behavior, 2015](https://doi.org/10.1016/j.chb.2014.12.043)).
Acklin and Papesh likewise found that modern speed-reading apps did not foster
comprehension ([American Journal of Psychology, 2017](https://doi.org/10.5406/amerjpsyc.130.2.0183)).

The narrow conclusion is not “RSVP never works.” It is:

- nominal speed is frequently not delivered speed;
- short immediate tests can preserve gist while missing detail and inference;
- people differ substantially;
- longer and harder material exposes the missing preview, regression, and
  self-pacing mechanisms;
- an impressive exposure demonstration is not evidence of retained understanding.

### 5.3 The likely speed–accuracy shape

The literature does not supply one universal threshold. The shape is better
described as a family of curves indexed by reader, language, familiarity, text,
question type, duration, environment, and recovery access. Most RSVP studies
report nominal settings, and their treatments of word, punctuation, and boundary
pauses differ. Their WPM values therefore cannot be relabeled as Skim-equivalent
delivered rates. A cautious synthesis of the study-reported rates is:

- **around 200–300 nominal WPM:** often near the conventional range, although
  literal detail can still trail page reading;
- **around 300–350 nominal WPM:** some short-to-medium studies preserve group-level
  overall or gist comprehension, with no assurance of verbatim or delayed
  retention;
- **around 400–450 nominal WPM:** parametric studies begin finding significant
  comprehension degradation;
- **around 500–1000 nominal WPM:** increasingly a scan/gist or experimental
  regime; static reading outperforms RSVP in modern 700–1000-WPM tests;
- **expert or exceptional users:** may occupy a different curve, which should be
  enabled but never used to define the default.

These are research bands, not biological constants. Skim should measure its real
schedule duration before mapping nominal controls to delivered WPM.

### 5.4 ORP and focal alignment

The optimal viewing position literature supports the general idea that fixation
location inside a word matters. It does not prove that highlighting one designated
letter produces a meaningful comprehension or speed benefit in continuous RSVP.
The direct product experiment reviewed in the companion report did not show a
clear benefit. Skim should preserve its anchored typography if it is aesthetically
and perceptually stable, but treat pivot highlighting as a testable display choice,
not foundational science.

The same restraint applies to claims about eliminating eye movement. A stable gaze
may reduce one form of motor work and visual searching, but the focal location
still needs time to encode each word, and the lost perceptual span and regressions
are meaningful costs.

### 5.5 Phrase display

Early segment-presentation research found that meaningful idea-unit segments could
outperform random equal-length chunks and that performance peaked near 12 character
spaces in one study
([Cocklin et al., 1984](https://doi.org/10.3758/BF03198304)). This supports testing
short semantic phrases, but the evidence is limited, old, and does not validate
Skim's specific chunker. A badly chosen phrase can be worse than a word.

Skim's current design has several research-friendly properties:

- the canonical unit remains the word;
- phrase display is opt-in;
- a phrase never crosses a sentence or paragraph boundary;
- hostile/code-like material falls back locally;
- total sentence time is conserved;
- word and phrase modes can therefore be compared without changing progress or
  source identity.

That makes the shipped toggle a genuine randomized-study capability. The primary
comparison should match **delivered sentence time**, not the WPM label, and inspect
both average comprehension and individual chunking failures.

### 5.6 Linguistic pacing

Word duration changes during ordinary reading with frequency, length,
predictability, ambiguity, syntactic attachment, and discourse integration.
Clause- and sentence-final wrap-up effects are well documented. Punctuation and
prosody are correlated but not equivalent.

Skim's deterministic punctuation multipliers and absolute boundary floors are
well aligned with this mechanism. They are also predictable, private, cheap, and
testable. Further improvements should prioritize reliable source structure and
language-aware boundaries before a black-box difficulty model. Possible later
signals include lexical frequency, surprisal, named entities, equations, code,
citations, and unfamiliar abbreviations, but their timing effect should be
experimented with and explainable.

### 5.7 Recovery is the central unproven product hypothesis

The strongest mechanistic criticism of RSVP is that it prevents natural rereading.
Skim has already built a richer recovery stack than most research stimuli:

- immediate release/tap to stop;
- a paused full-prose Threadline;
- one-gesture sentence replay and skip;
- arbitrary progress preview and seek;
- sentence-boundary resume with a slower glide;
- full-text narration with rewind and explicit cursor semantics.

The literature establishes the need for these mechanisms. It does **not** yet
establish that Skim's particular stack restores comprehension at a useful time
cost. This remains the first causal product study (R1 below).

### 5.8 Population boundaries

- **Central vision loss / low vision:** One especially relevant meaningful-passage
  study found the highest comprehension and lowest error rates with horizontal
  scrolling, and the lowest comprehension and highest errors with RSVP, among
  participants with macular degeneration; other short-phrase and rate-threshold
  studies are mixed
  ([Akthar et al., 2021](https://doi.org/10.1167/jov.21.12.5)). Fixed RSVP should
  not be positioned as generally suitable for central vision loss without
  individual comparison.
- **ADHD:** One recent positive interaction is promising and theoretically aligned
  with external cadence; replication and co-design are required.
- **Dyslexia:** Narrow columns, typography, and TTS may help some readers. RSVP
  evidence is insufficient, and fast transient presentation may worsen decoding.
- **Second-language readers:** Vocabulary and syntactic integration costs make a
  slower, inspectable mode particularly important. Existing RSVP evidence does
  not justify an English default across languages.
- **Older adults:** Visual, hearing, lexical-access, and working-memory changes
  increase heterogeneity; a 300-WPM floor and high transient rate are poor default
  assumptions.
- **Blind readers:** RSVP's visual hero is not a screen reader. Blind users need
  semantic navigation, native screen-reader control, speech, and Braille, not an
  accessibility label attached to a rapidly changing visual word.

### 5.9 Durable RSVP product decisions

**Preserve:** Focus as a chosen mode; external cadence; hold/release; calm surface;
punctuation and paragraph timing; sentence recovery; Threadline; opt-in phrases;
shared section-local word coordinates; local persistence.

**Low-regret candidate direction:** measure delivered rate; provide lower rates;
distinguish Read from Scan; preserve structure; make core actions accessible; use
honest comprehension language; report actual elapsed time. These require roadmap
decisions before they become commitments.

**Experiment before changing:** default speed; phrase default; pivot highlight;
lexical/adaptive timing; automatic slow-down; high-band labels; comprehension-check
frequency; recovery details.

**Reject as a general claim:** two- or three-fold comprehension-preserving speed;
eliminating eye movement as pure savings; 1,000 WPM as ordinary reading; one rate
for all texts or people; immediate quiz success as durable learning.

---
## 6. Screen readers: the deeper lesson for Skim

### 6.1 A screen reader is not a “read this text aloud” button

Four things are often collapsed in product discussion:

1. **Assistive screen reader:** a system such as VoiceOver, NVDA, JAWS, or
   TalkBack that exposes an operating system and applications through speech,
   Braille, earcons, focus, review cursors, roles, states, and navigation commands.
2. **In-app text to speech:** narration of a selected body of text, often designed
   for sighted, low-vision, dyslexic, multitasking, or fatigue-limited users.
3. **Audiobook or produced narration:** a largely linear recording with human or
   expressive synthetic prosody, chapters, and media controls.
4. **Synchronized reading while listening:** persistent visual or tactile text
   remains available while speech advances and may highlight a corresponding span.

Skim currently implements the second and fourth, and it must interoperate with the
first. It should not claim to replace the first. A blind user does not merely need
the article spoken; the user needs to discover what is present, know where they
are, choose a granularity, inspect exact content, operate controls, detect changes,
and recover from errors without sight.

The screen-reader literature therefore broadens Skim's central concept. Removing
self-pacing can reduce one burden, but removing navigation creates a larger one.
The best serial interfaces give the person extremely fast, low-latency control over
what becomes serial.

### 6.2 Expert nonvisual reading is active wayfinding

Borodin and colleagues documented how experienced screen-reader users combine
headings, Find, link and control lists, quick-navigation keys, source inspection,
OCR, and page-specific workarounds. Strategies change with the task and with page
familiarity; users sometimes navigate backward because it is faster
([W4A, 2010](https://doi.org/10.1145/1805986.1806005)). Sequential reading from
the top is what remains when better strategies fail.

This is not just an expert anecdote:

- In time diaries from 100 blind users, accessibility and usability problems—bad
  reading order, unlabeled controls, application conflicts, misleading links,
  inaccessible PDFs, crashes—consumed an average **30.4% of interaction time**
  ([Lazar et al., 2007](https://doi.org/10.1080/10447310709336964)).
- Work with 32 blind participants found that WCAG conformance captured only part
  of the barriers they encountered. Technical compliance is necessary, not a
  usability verdict ([Power et al., 2012](https://doi.org/10.1145/2207676.2207736)).
- Correct heading markup reduced task time and improved satisfaction in a small
  controlled JAWS study with four blind and 16 sighted participants
  ([Watanabe, 2009](https://doi.org/10.1080/17483100902903283)).
- Filtering redundant or irrelevant screen-reader output reduced time, cognitive
  load, and abandonment across experiments involving 76 blind participants
  ([Giraud et al., 2018](https://doi.org/10.1016/j.ijhcs.2017.10.011)).
- Broad, relatively shallow menu hierarchies were faster for 19 blind users than
  narrow, deep hierarchies; “lostness” correlated with completion time
  ([Hochheiser & Lazar, 2010](https://doi.org/10.1016/j.intcom.2010.02.003)).

The self-selected [WebAIM Screen Reader Survey #10](https://webaim.org/projects/screenreadersurvey10/)
is not population-representative, but its 1,539 respondents provide a useful
practice signal: 71.6% reported headings as the first way they locate information
on a long page; the proportion was about 78% among advanced users and 47% among
beginners. Proficiency does not simply make linear speech faster. It changes the
navigation strategy.

For Skim, the practical translation is:

- expose document → section → heading → paragraph → sentence → word → character;
- let users move both forward and backward at every meaningful level;
- report position at a useful granularity: “Methods, heading level 2, section 3 of
  9,” not only “42%”;
- retain Find, link purpose, list count, citation/footnote relations, table
  coordinates, and source provenance;
- make ambiguous absence explicit: unsupported figure, omitted object, uncertain
  OCR, or empty extraction must be announced rather than silently skipped;
- preserve standard platform behavior and VoiceOver rotor/keyboard conventions
  instead of inventing a private gesture language for accessibility users.

The applicable standards floor includes [WCAG 2.2](https://www.w3.org/TR/WCAG22/),
[W3C page-structure guidance](https://www.w3.org/WAI/tutorials/page-structure/),
[landmark patterns](https://www.w3.org/WAI/ARIA/apg/patterns/landmarks/), and
[link-purpose guidance](https://www.w3.org/WAI/WCAG22/Understanding/link-purpose-link-only.html).
Meeting them should be followed by task testing with actual users.

### 6.3 Responsiveness is part of reading speed

Expert users interrupt speech frequently. A survey of screen-reader strategies
reports an expectation that the delay from a key press to new output stay roughly
under **50–100 ms**
([Borodin et al., 2010](https://doi.org/10.1145/1805986.1806005)). A rate control
that is theoretically available but takes a menu round trip, delays audio, or
loses position is not real control.

Skim should optimize these transitions as one continuous reading operation:

- pause now;
- previous/next sentence, paragraph, heading, link, result, or citation;
- temporary slow-down while held, with exact return to the prior rate;
- spell current word or read characters;
- copy the exact current span;
- announce current source and position;
- switch Focus ↔ Follow ↔ Inspect at the same semantic location;
- return to the place from which a footnote, source lens, or table was opened.

This does not require persistent chrome. Accessibility actions, hardware commands,
rotor entries, menus, and predictable gestures can preserve the visual surface
while making the instrument operable.

### 6.4 Fast synthetic speech: genuine expertise, narrow inference

Bragg and colleagues ran an accessible online study of 453 volunteers, including
143 visually impaired participants, using brief VoiceOver questions and a binary
search for the fastest intelligible rate. The overall mean corresponded to about
**309 WPM**. Visually impaired participants averaged **334 WPM** and sighted
participants **297 WPM**, a statistically significant difference. Within visually
impaired participants, years of screen-reader experience helped explain rate;
earlier adoption correlated with faster listening. Seven people, six blind,
answered everything correctly at the highest available rate
([CHI, 2018 PDF](https://wildlab.cs.washington.edu/Publications_files/Bragg_CHI2018.pdf)).
An extension increased the sample to 1,409 and replicated the broad visually
impaired advantage
([Microsoft Research](https://www.microsoft.com/en-us/research/publication/expanding-a-large-inclusive-study-of-human-listening-rates/)).

The study is important and easy to overread. Its outcome was short-item
intelligibility, not long-form mental-model construction, comfort, fatigue, or
next-day memory. The authors explicitly note that maximum intelligible and maximum
sustainable rates may differ. The online sample was relatively technology-savvy,
one voice was used, and the ceiling failed to measure the exceptional tail.

Smaller studies show the same heterogeneity:

- In a seven-person Japanese study, advanced blind users approached roughly 500
  WPM near the study's 50%-recall criterion; novices preferred around 1.6× the
  default. Difficulty and familiarity changed the appropriate rate
  ([Asakawa et al., 2003 PDF](https://www.icad.org/Proceedings/2003/AsakawaTakagi2003.pdf)).
- Some highly trained blind listeners can understand ultra-fast speech that is
  unusable to most inexperienced sighted listeners, with neural evidence
  consistent with extensive training and cross-modal plasticity. At 16 syllables
  per second, blind participants ranged from 0% to 93% correct (mean 59.7%),
  underscoring exceptional heterogeneity
  ([Dietrich et al., 2013](https://doi.org/10.1186/1471-2202-14-74)).
- Older habitual blind rapid-speech users can outperform age-matched sighted
  adults, showing that age and expertise interact rather than define one decline
  curve ([Gordon-Salant & Friedman, 2011](https://doi.org/10.1044/1092-4388%282010/10-0052%29)).
- Compression method and the original speaker/model determine how well synthesis
  survives at extreme rates
  ([Valentini-Botinhao et al., 2015](https://doi.org/10.1016/j.specom.2015.09.002)).

Product conclusions:

- do not set a consumer default from an expert maximum;
- do not cap an expert's rate merely because a novice cannot understand it;
- separate a user's navigation-announcement, scanning, ordinary prose, and exact
  reading rates if research shows value;
- calibrate actual words or syllables per second per engine—“2×” is not portable;
- make difficulty changes suggestions, not covert commands;
- recruit blind experts and later-onset/novice users as different cohorts.

### 6.5 Braille is complementary, not obsolete

Speech is often efficient for navigation and routine prose. Refreshable or hardcopy
Braille provides persistent exact wording, spelling, punctuation, capitalization,
code symbols, mathematics, editing, privacy, and access for deafblind users. The
right architecture synchronizes both.

In a within-subject study of 34 blind fluent Braille readers using scientific
passages, Study 2 found 70.6% comprehension with hardcopy Braille and 69.7% with
refreshable Braille, versus 60.7% with screen-reader speech (`p = .02` and `.04`,
respectively). In Study 1, hardcopy Braille also exceeded human narration, 70.4%
versus 61.9% (`p = .03`). Sighted participants showed a smaller text-over-voice
pattern. The result is specific to fluent Braille readers and biology passages,
but it is direct evidence against treating speech as universally equivalent for
exact technical reading
([Stepien-Bernabe et al., 2019](https://doi.org/10.1097/OPX.0000000000001373)).

A review of Braille-literacy technologies for Braille-primary children and youth
aged 0–21 (included samples were ages 4–18, mean age 9) found only 12 studies and
176 total participants, with generally low-quality evidence and little support for
current technology. The authors recommended real-time tactile/auditory feedback
and independent editing as design priorities
([Hoskin et al., online 2022](https://doi.org/10.1080/17483107.2022.2070676)). Evidence
for single-cell sequential tactile presentation is poor at speed; it discards the
sliding contact and spatial context of normal Braille
([Russomanno et al., 2015](https://doi.org/10.1109/TOH.2015.2423492)).

Skim should not build a proprietary Braille protocol. It should expose stable,
correct native semantics so VoiceOver and connected displays can represent the
same span that visual highlight and narration use. Generated text, OCR uncertainty,
and summaries must be labeled before they reach speech or Braille.

### 6.6 Auditory skimming is hierarchical

Several systems show that listening need not be an undifferentiated stream.
SpeechSkimmer provided reversible levels over recorded speech through segmentation,
pause removal, compression, and emphasis
([Arons, 1997](https://doi.org/10.1145/244754.244758)). Connected-phrase and
touch-based nonvisual skimming prototypes helped screen-reader users search or
consume material faster while retaining much of the tested understanding
([Ahmed et al., 2012](https://doi.org/10.1145/2380116.2380164);
[Ahmed et al., 2013](https://doi.org/10.1145/2449396.2449452)).

This suggests an honest **Scan** hierarchy:

```text
document title and metadata
  → section outline
  → headings and authored abstracts
  → paragraph/topic cues
  → emphasized or matched phrases
  → full derived reading text / retained original source
```

Every compressed cue should retain a direct jump to the exact derived reading
span and, when retained, the original source. Authored structure and extracts have
stronger fidelity than an LLM summary. Generated
summaries may later serve as explicitly labeled orientation overlays, but the
positive skimming literature does not validate their omissions or hallucinations.

Concurrent speech is a more speculative expert direction. Controlled work suggests
that two spatialized streams can help targeted scanning and that three are
sometimes manageable. A separate four-talker condition had substantial early-stop
attrition: only 15 of 23 blind and 18 of 23 sighted participants completed it, so
performance beyond three streams must be interpreted cautiously. A 30-person
visually impaired study found the best scanning compromise with two voices near
278 WPM each, while a single stream compressed to equivalent bandwidth lost much
more accuracy
([Guerreiro & Gonçalves, 2015](https://doi.org/10.1145/2700648.2809840);
[Guerreiro & Gonçalves, 2016](https://doi.org/10.1145/2822910)). This is not evidence that parallel speech
doubles deep-reading bandwidth. If ever explored, it belongs in an opt-in expert
scanner for short lists or feeds, never math, dense prose, or critical alerts, and
it requires a complete mono/linear fallback.

### 6.7 Tables, charts, code, and math need specialized readers

Flattening a two-dimensional or symbolic object into a paragraph destroys the
relations that define it.

#### Tables

Useful table access begins with caption, dimensions, headers, hierarchy, and
sorting/filter state, then supplies row/column movement, repeated headers, direct
coordinate jumps, and summaries. Controlled screen-reader table work finds that
predictable semantics improve lookup accuracy, confidence, speed, and effort
([Williams et al., 2019](https://doi.org/10.1145/3342282)). The
[W3C table tutorial](https://www.w3.org/WAI/tutorials/tables/) is the technical
floor, not the final UX.

#### Charts

Co-design and small evaluations support complementary representations: overview and
trend, groups/series, individual points, filters, source notes, and underlying
table. In Kim et al., speech and tables were faster and more accurate for lookup
(`.794` and `.786` versus `.603` for structured navigation), while structured
navigation produced higher insight-quality ratings; no method universally won.
Sonification can supplement pattern perception but should not replace structured values
([Zong et al., 2022](https://doi.org/10.1111/cgf.14519);
[Kim et al., 2023](https://doi.org/10.1111/cgf.14833)).

#### Code

Exact punctuation, indentation, case, line number, symbol role, and scope matter.
Code should never enter ordinary phrase grouping or punctuation-suppressing
speech by default. It needs line/symbol/block movement, adjustable punctuation
verbosity, stable monospaced Inspect presentation, exact copy, and language-aware
navigation. The direct outcome literature is sparse; this is a task-semantics
requirement rather than a claimed comprehension effect.

#### Mathematics

Skim currently recognizes LaTeX spans and renders them visually, but its
accessibility fallback is essentially an image plus raw markup. This is not an
accessible math model. The source should retain LaTeX when present, MathML when
available, and an internal semantic expression tree or equivalent structure.

Users need:

- a structural overview;
- conventional spoken math and an exact-symbol mode;
- numerator/denominator, base/exponent, delimiter, matrix-cell, and subexpression
  movement;
- expand/collapse and return-to-parent context;
- visual, speech, focus, and Braille synchronization;
- exact notation copy and source verification.

MathML supports structured interchange. MathML 4, currently a W3C Working Draft,
defines `intent` to help assistive technology disambiguate authored meaning,
especially for speech; exact rendering effects are system-dependent, and it does
not prescribe the user's Braille math code
([MathML Core](https://www.w3.org/TR/mathml-core/);
[MathML 4](https://www.w3.org/TR/mathml4/)). Small educational studies and reviews
find interactive navigation promising but the evidence base limited
([Frankel et al., 2017](https://doi.org/10.1002/ets2.12132);
[Klingenberg et al., 2020](https://doi.org/10.1177/0264619619876975)). The sparse
evidence argues for co-design and interoperability, not for leaving formulas flat.

### 6.8 Low vision is a visual–auditory hybrid problem

Low vision is not “almost blind,” and it is not one display preference. Readers may
combine enlargement, reflow, a small magnified viewport, shortened viewing
distance, color and spacing changes, tracking highlights, optical aids, TTS, and
Braille. A 75-person survey found highly varied magnification strategies
([Granquist et al., 2018](https://doi.org/10.1097/OPX.0000000000001261)); a
controlled comparison found no universal winner between full-screen and lens
magnification ([Tang et al., 2023](https://doi.org/10.1145/3597638.3608383)).

Skim should:

- reflow ordinary prose without horizontal panning;
- support reader text size, spacing, line width, colors, contrast, and clear focus;
- keep headings, progress, and return position stable under magnification;
- allow audio-follow-focus and visual-highlight-follow-audio to be disabled
  independently;
- prevent automatic scrolling from fighting a user's magnified viewport;
- provide linear alternatives for intrinsically two-dimensional content;
- avoid claiming that fixed-center RSVP benefits central vision loss.

WCAG's [reflow criterion](https://www.w3.org/WAI/WCAG22/Understanding/reflow) and
[W3C visual-disability guidance](https://www.w3.org/WAI/people-use-web/abilities-barriers/visual/)
are useful baselines.

### 6.9 Current accessibility gap in Skim

What is already good:

- the rapidly changing visual word is queryable but not continuously announced;
- narration uses full text and does not deliberately steal VoiceOver focus with
  every highlight;
- many narration controls have labels and hints;
- Threadline is native prose rather than a rendered bitmap;
- Reduce Motion is consulted in some display transitions;
- the PDF work includes source and progress labels and a structured block domain.

What is not yet sufficient:

- hold/read, pause, Cruise, sentence replay/skip, rate change, and progress seek
  lack a complete set of semantic accessibility actions;
- the speed rail lacks an accessible adjustable value;
- the progress scrubber lacks complete seek semantics;
- fixed RSVP typography does not supply an accessible reading-size range;
- Reduce Motion coverage is partial;
- contrast claims are not backed by automated tests;
- Switch Control, Voice Control, VoiceOver, Braille, and large-text interaction
  have no complete real-device test matrix;
- the minimum visual rate is 300 WPM;
- heading, list, link, table, and equation semantics are lost for ordinary pasted
  input;
- Threadline's text view is intentionally nonselectable, limiting exact copy and
  some inspection workflows;
- ordinary pasted LaTeX survives stripping and is visually typeset, but its
  accessibility value remains raw LaTeX plus “Typeset math”; separately,
  PDF-detected equations are represented as source-linked placeholders rather
  than expression trees.

The correct accessibility strategy is not to make VoiceOver announce every RSVP
word. It is to make the instrument controllable, make Inspect structurally rich,
let the user's screen reader speak or Braille that structure, and keep all
transports aligned through the same coordinate system and best available
provenance.

---

## 7. Listening and synthetic narration

### 7.1 Reading versus listening: average parity hides task differences

Clinton-Lisell's meta-analysis included 46 studies and 4,687 participants. The
overall reading-versus-listening difference was tiny and not reliable (`g = .07`).
When reading was self-paced, however, reading had an advantage (`g = .13`), and
the advantage was larger for inferential (`g = .36`) and general (`g = .15`)
comprehension than for literal questions
([Review of Educational Research, 2022](https://doi.org/10.3102/00346543211060871)).

This supports neither “audio is inferior” nor “audio equals reading.” It says that
the average depends on control and outcome. Listening can be excellent for fluent
prose, routine material, mobility, fatigue, visual disability, or decoding relief.
Persistent text/Braille has a structural advantage when a reader must inspect,
compare, infer across sections, quote exactly, or control time locally.

Skim's read-aloud design already makes several sound choices:

- full text remains primary rather than shrinking to an audio player;
- the audio cursor and visual browse cursor are distinct;
- browsing does not silently seek;
- “Jump audio here” is explicit;
- “Back to current” repairs view/audio divergence;
- 10-second rewind is available;
- the current word is synchronized but is not turned into accessibility chatter.

The next controls should be semantic rather than only temporal: previous sentence,
paragraph, heading, citation, and return from a footnote/source lens.

### 7.2 Playback speed: intelligibility is not learning

A 2024 series of experiments on narrated learning materials used 1×, 1.5×, 2×,
and 2.5× only in Experiment 1's audio-only condition; Experiments 2–4 compared 1×
and 2× for audiovisual materials. In the 200-undergraduate audio-only experiment,
immediate multiple-choice means were approximately .46, .43, .42, and .40 across
those four rates. The categorical omnibus ANOVA narrowly missed conventional
significance (`p = .069`), as did the 1×–2.5× Tukey comparison (`p = .051`).
Audiovisual material did better than audio alone, and accompanying text could
outperform pictures for long transient narration
([Educational Psychology Review, 2024](https://doi.org/10.1007/s10648-024-09917-7)).

This is compatible with a common user experience: 1.5× or 2× can preserve enough
immediate performance for easy lecture-like material. It is not evidence that
twice as much is learned in the same time, especially after delay. Playback studies
also vary in whether participants may pause, take notes, know the topic, or are
tested on details versus relations.

Older-adult research often finds greater cost as time compression, sentence
complexity, hearing difficulty, or memory demand rises. Adults aged 75–84, for
example, showed substantial deficits at 60% compression in classic work
([Gordon-Salant & Fitzgibbons, 1989](https://doi.org/10.1044/jshr.3202.445)).
Separately, a self-paced study with 24 normal-hearing participants aged 18–26 used
clear and six-channel-vocoded cochlear-implant-simulation speech and found recall
about 6.83 percentage points higher under listener control than continuous
presentation ([Tang et al., 2023](https://doi.org/10.3389/fpsyg.2023.1225752)).

Therefore:

- keep 0.75×–2× as a useful narration range for general users;
- support expert platform screen-reader rates separately through interoperability;
- let rate change instantly and preserve position;
- add one-touch temporary slow-down;
- distinguish narration speed from Focus WPM in research and UI;
- evaluate exact, inferential, and delayed outcomes at the rate a user would keep
  for a full article—not only the fastest intelligible sentence.

### 7.3 Synthetic speech carries its own workload

Modern TTS can be highly natural, but naturalness, intelligibility, predictable
timing, workload, and comprehension are not one axis. Older synthetic-speech work
found slower lexical access and additional encoding demands, particularly for
complex or divided-attention tasks; expertise reduces some cost
([Pisoni review](https://pmc.ncbi.nlm.nih.gov/articles/PMC3507427/);
[Ralston et al., 1991](https://doi.org/10.1177/001872089103300408)). At high rates,
the compression algorithm, voice, phoneme duration, pitch contour, language, and
audio hardware change intelligibility.

Skim should maintain:

- a pronunciation lexicon for names, acronyms, citations, units, and domain terms;
- a predictable efficient voice option as well as any expressive voice;
- user-visible correction/reporting when TTS and source diverge;
- deterministic fallback timing if word cues fail;
- exact derived reading text beside or behind audio, with original-source reveal
  when retained;
- honest distinction between generated audio, its transcript, and the source.

The current shared canonical cue reconciliation is a strong foundation: audio
timings should remain a projection onto source words, never a replacement ledger.

### 7.4 Prosody should reveal structure

Prosody helps listeners segment syntax and discourse, while monotone rapid speech
can erase boundaries. Indirect evidence comes from a meta-analysis of children's
oral-reading prosody correlated with their own reading comprehension across 35
studies, 52 samples, 98 effects, and 9,349 school-age participants. It found a
substantial relation (`r ≈ .51`) but high heterogeneity; it neither tests listeners
nor shows that expressive TTS causes an equal comprehension gain
([Wolters et al., 2022](https://doi.org/10.1080/10888438.2020.1850733)). Screen-reader-specific
work on pauses and pitch remains preliminary and underpowered
([Henderson & He, 2022](https://doi.org/10.1177/1071181322661291)).

The restrained design is to encode actual semantics:

- paragraph and sentence boundaries remain perceptible at high rate;
- headings receive a concise pause and optional role announcement;
- list items have stable separation and count;
- quotations, asides, citations, and footnotes are distinguishable without relying
  on voice identity alone;
- equations and code trigger a specialized reader rather than theatrical prosody;
- a language change selects the correct pronunciation model;
- user punctuation verbosity remains independent of natural narration.

[SSML 1.1](https://www.w3.org/TR/speech-synthesis11/) exposes breaks, emphasis,
rate, pitch, language, pronunciation, and voice, though engine behavior varies.
Comprehension and correction behavior—not “sounds human”—should choose defaults.

### 7.5 Attention and mind wandering

A meta-analysis of 25 papers, 73 correlations, and 3,926 participants estimated a
negative relation between mind wandering and reading comprehension around
`r = -.21`, slightly stronger with online thought probes
([Psychonomic Bulletin & Review, 2023](https://doi.org/10.3758/s13423-022-02141-w)).
One controlled comparison found reading aloud produced the least mind wandering
and listening the most, with silent reading between them
([Frontiers in Psychology, 2013](https://doi.org/10.3389/fpsyg.2013.00892)). Other
work found self-paced reading and audio-plus-text closer
([Kopp & D'Mello, 2016](https://doi.org/10.1002/acp.3163)), showing that modality is
not destiny.

Skim's external cadence may reduce opportunities to drift for some readers, while
its transience may make a single lapse more costly. Appropriate product signals
are therefore not gaze policing or forced quizzes. They are:

- immediate pause and effortless context recovery;
- a visible/announced section anchor after interruption;
- optional, infrequent retrieval prompts at natural boundaries;
- user-controlled environment and rate;
- local, consented measures of pause, replay, and abandonment;
- no moral language that treats a wandering mind as failure.

---

## 8. Reading while listening and multimodal presentation

### 8.1 The average benefit is small and conditional

A 2023 meta-analysis of 30 studies, 1,945 participants, and 62 effects found a
trivial overall benefit for reading while listening (`g = .18`) with extreme
heterogeneity (`I² = 99.80`). The benefit was larger when the experimenter
controlled pacing (`g = .41`) and absent against self-paced reading (`g = .06`)
([ERIC record and full text](https://eric.ed.gov/?id=EJ1403866)). This is exactly
the condition in which synchronized media can repay forced transience: the text
provides a persistent anchor. It does not prove that adding narration to a
self-paced competent reader improves learning.

For readers with documented reading disabilities, a meta-analysis of 22
TTS/read-aloud studies estimated a small positive effect (`d = .35`, 95% CI .14–.56), with
substantial heterogeneity; publication-bias adjustment reduced the estimate to
about .24
([Wood et al., 2018](https://doi.org/10.1177/0022219416688170)). Voice, rate,
highlight, document format, decoding skill, age, and control likely contribute to
different outcomes.

Implications:

- Follow should remain a distinct, optional transport, not an “accessibility on”
  switch or universal enhancement;
- highlight granularity should be testable at word, phrase, and sentence levels;
- a low-vision or dyslexic user must be able to keep text still while audio moves;
- a fully blind user still benefits from synchronization for Braille, search,
  annotation, and source position even though visual highlighting is irrelevant;
- the research comparison must include self-paced static text, not only audio
  alone, or the added text will receive credit for returning control the baseline
  never had.

### 8.2 Multimedia “modality effects” are not a rule to narrate all text

Meta-analyses of multimedia instruction often find a modest benefit when words are
spoken rather than printed beside relevant graphics. Ginns's classic synthesis
reported stronger effects for system-paced and high-element-interactivity material
([Learning and Instruction, 2005](https://doi.org/10.1016/j.learninstruc.2005.07.001)).
Later reanalysis estimated much smaller publication-bias-adjusted effects around
`d = .20` ([Reinwein, 2012](https://doi.org/10.1007/s10936-011-9180-4)). A larger
2016 synthesis of 91 studies found overall retention and transfer effects around
`.24–.25`, again stronger for system-paced, short material with dynamic pictures
([Advances in Psychological Science](https://doi.org/10.3724/SP.J.1042.2016.00335)).

The mechanism is limited: using auditory words can reduce competition with a
visual diagram. Narrating the same paragraph that is already easy to read can add
redundancy or force the eyes and voice into conflict. For a table, formula, code
listing, or static argument, persistent visual/tactile structure may be the more
important channel.

Skim should choose transport by **task and representation**, not a claimed learning
style. The “meshing hypothesis” that instruction should match a person's declared
visual or auditory style lacks adequate evidence
([Pashler et al., 2008](https://doi.org/10.1111/j.1539-6053.2009.01038.x)); a
mini-meta-analysis found no supportive visual or auditory matching effect
([Cuevas, 2018](https://pmc.ncbi.nlm.nih.gov/articles/PMC6113575/)).

### 8.3 Highlighting is an attentional cue, not a comprehension guarantee

Synchronized highlighting can:

- show where the voice is;
- reduce line-finding after a distraction;
- link an unfamiliar spoken form to spelling;
- support low-vision tracking;
- make a tap/seek target explicit.

It can also:

- create visual chase and involuntary viewport movement;
- compete with a magnifier or manual browsing;
- over-segment phrases into word confetti;
- imply an exact timing match when generated audio diverges;
- make a sighted user attend to the moving color instead of the discourse.

The current read-aloud spec's split between audio cursor and browse cursor is
excellent. It lets a reader inspect without silently changing playback. The next
experiment should compare no highlight, word, phrase, and sentence highlight while
holding audio and content constant. Outcomes should include resumption after an
interruption and position-finding, where highlighting has a direct mechanism, not
only quiz accuracy.

### 8.4 The mode should be switchable without cognitive reset

A reader may begin in Focus, slow at a difficult section, switch to Inspect for an
equation, continue in Follow while walking, and return to Focus at a heading. That
is not indecision. It is rational allocation of modalities.

Switching should preserve:

- the stable reading coordinate, semantic container, and best available source
  provenance;
- the last completed sentence rather than only a fractional timestamp;
- chosen rate per transport;
- bookmarks, notes, question provenance, and source lens;
- a short context replay or visual lead-in;
- a return stack when navigating references.

The product opportunity is not to identify one superior mode. It is to make the
cost of choosing the appropriate mode close to zero. Today, canonical section
position survives the main transitions, but PDF Source Lens is deliberately
cleared while Read Aloud is active; aligned source inspection during Follow is a
future integration, not shipped behavior.

---

## 9. People, materials, and goals: there is no universal mode

### 9.1 Population matrix

| Reader/context | Likely strengths or needs | Risks in current Skim | Product/research response |
|---|---|---|---|
| Sighted fluent adult, easy familiar prose | Can tolerate moderate pacing; may value focus and completion | Fluency can conceal lost detail; 400 may still exceed successful exposition rate | Calibrate against self-paced baseline; measure inference and delayed memory |
| Sighted reader using TTS for fatigue or mobility | Natural narration and full text; flexible 1–2× rate | Background listening can increase distraction; visual highlight can chase | Preserve semantic rewind, browsing independence, and optional highlight |
| Expert blind screen-reader user | Very fast speech, heading/search/rotor shortcuts, task-specific granularity, possible Braille | In-app narration may be slower and less controllable than existing AT; flattened structure blocks expertise | Interoperate with VoiceOver/Braille; native semantics; no forced internal voice; recruit as expert cohort |
| Later-onset blind or novice screen-reader user | Explicit orientation, discoverable commands, slower speech, training | Expert defaults and hidden gestures cause lostness | Guided accessible sample, concise status, stable outline, separate cohort/defaults |
| Fluent Braille reader | Exact text, punctuation, code/math, private/tactile inspection | Speech-only representation loses exactness | Align accessibility focus and source spans; semantic math; character/punctuation controls |
| Low-vision visual/TTS hybrid user | Reflow, enlargement, color/spacing, stable viewport, optional audio/highlight | Fixed 300-WPM stream, automatic scrolling, fixed type, and central fixation can conflict with magnification or eccentric viewing and reduce comprehension | Adjustable Inspect mode; independently disable follow behaviors; do not make RSVP benefit claims |
| Reader with central vision loss | Large/reflowed or horizontally scrolling text may use an eccentric locus | Meaningful-passage evidence favors scrolling over RSVP, while short-phrase rate studies are mixed | Do not default to or claim benefit from RSVP; compare static/reflowed, scrolling, and RSVP with affected users and, where appropriate, low-vision specialists |
| Reader with dyslexia or other print disability | Decoding relief from TTS; stable highlighting/spacing; sometimes structured pacing | Fast transient words can magnify decoding failure | Offer slower range, phrase/sentence highlight, TTS, stable text; measure rather than infer benefit |
| Young adult with ADHD | External cadence/central focus may reduce a particular attention burden | Only one especially relevant positive RSVP study, at approximately 200 delivered WPM (250-ms exposures plus 50-ms blanks; 240 WPM exposure-only); current floor 300 | Replicate at 200–400 with authentic text; no treatment or universal benefit claim |
| Older adult | More heterogeneity in hearing, vision, lexical access, working memory, device experience | 300 floor, compressed TTS, small fixed display, transient material | Lower rates, clear speech, larger persistent text, semantic pauses, hearing-aware recruitment |
| L2 reader | May need spelling, vocabulary inspection, slower syntax integration, language-correct TTS | English phrase rules and high default; pronunciation/code switching | Language metadata, exact-word inspect, dictionary/pronunciation hooks, L1/L2-specific studies |
| Motor-impaired / switch / voice-control user | Semantic actions and low-action-count navigation | Full-surface gestures without equivalents can make core mode inoperable | Accessibility actions, switch scanning, Voice Control names, hardware alternatives |
| Hearing-impaired user | Persistent text, captions, clear/slow voice if useful | Audio-first assumptions and spatial-only cues | Keep text complete; never encode state only in audio; include hearing status in studies |

The product should not ask a user to declare a diagnostic identity to get a useful
mode. It can offer a calm calibration and accessible controls to everyone, then
study cohorts separately so the average does not erase meaningful differences.

### 9.2 Content matrix

| Content | Appropriate default posture | Why |
|---|---|---|
| Short familiar message | Focus at a calibrated moderate rate | Low integration burden; completion is the goal |
| Narrative prose | Focus, Follow, or Inspect by preference | Redundancy and story structure support continuity; exact source may matter less |
| Expository article | Inspect/Follow orientation first; Focus by section | Headings and cross-paragraph relations matter; inference is more vulnerable |
| Dense technical prose | Inspect with outline; slower Focus or Follow only after orientation | New terms, dependency relations, exact details, and regressions dominate |
| Contract/policy/medical instruction | Exact Inspect with source and semantic navigation | Negation, scope, quantities, and exceptions make gist unsafe; high-stakes review should not use Scan as proof |
| Math | Specialized structural reader | Meaning resides in hierarchy and spatial relations |
| Code | Exact code reader | Punctuation, indentation, casing, and scope are semantic |
| Table/chart | Overview plus interactive structural navigation | A linear paraphrase cannot support arbitrary lookup or comparison |
| Known material / review | Scan or faster Follow/Focus | Prior knowledge supplies chunks; reacquaintance is a narrower goal |
| Search/triage | Explicit Scan hierarchy | It is honest to omit or sample when the goal is relevance, not complete reading |
| Study for delayed retention | Self-paced Inspect plus retrieval; Focus/Follow as optional transport | Durable learning benefits from organization, generation, spacing, and retrieval—not exposure speed alone |

### 9.3 Goal should choose mode, not personality lore

The same reader can rationally choose different transports in one document:

- **Find:** outline, search, links, Scan.
- **Understand:** Inspect or moderate Focus/Follow with recovery.
- **Verify:** exact source, citation, character/table/math navigation.
- **Memorize:** self-testing, spacing, notes, and delayed retrieval.
- **Finish:** externally paced Focus may have its strongest emotional value.
- **Monitor while mobile:** Follow with safe controls and reduced visual demand.

This task vocabulary is preferable to “visual learner” or “auditory learner.” It
also gives first-run design a concrete question: “What are you doing with this?”
The answer can select a starting posture without creating a permanent profile or
settings maze.

---

## 10. Recommended product architecture: three transports, one semantic spine

### 10.1 The architecture in one picture

```text
                    SOURCE-SPECIFIC IMPORT / PROOFING
                  PDF · Markdown · HTML · rich text · EPUB
                                      │
             ┌────────────────────────┴────────────────────────┐
             │ source-neutral approved-reading projection     │
             │ sections · headings · paragraphs · lists       │
             │ links · quotes · code · tables · figures       │
             │ captions · notes · citations · math · language │
             └────────────────────────┬────────────────────────┘
                                      │ best available provenance
                 section-local canonical word / timing ledger
                                      │
             ┌────────────────────────┼────────────────────────┐
             │                        │                        │
        FOCUS transport          FOLLOW transport        INSPECT transport
       word / phrase RSVP       speech + full text       static structured text
       semantic cadence         cue reconciliation       search / select / copy
       hold / recover           highlight / rewind       outline / tables / math
             │                        │                        │
             └────────────────────────┼────────────────────────┘
                                      │
              one coordinate system; named transport/task cursors
          reading · audio · browse · preview · selection · return stack
                                      │
                         platform accessibility APIs
                                      │
        VoiceOver speech / refreshable Braille · Voice Control · Switch Control
```

The names describe transport, not achievement. Focus does not imply comprehension,
Follow does not imply passivity, and Inspect is not a fallback. Each is a
first-class rendering of the same approved reading projection. Focus and Follow
exist today in partial form; the semantic projection and named Inspect transport
are target architecture.

### 10.2 Adapt the existing PDF domain without collapsing its responsibilities

The newly implemented PDF workflow already contains much of the right source-side
model:

- extracted text plus user-approved reading text;
- block kind and heading level;
- original and corrected order;
- source page regions, alignment granularity, and confidence;
- review/flag status;
- sections and block membership;
- section-local canonical UTF-16 ranges assigned during final assembly;
- types for tables, equations, figures, captions, footnotes, and placeholders,
  with unsupported complex content often represented by explicit source-linked
  placeholders rather than parsed cells or expression trees.

It should not simply be renamed into the universal model. `ImportedDocument` owns
PDF filename/path, page geometry and count, import lifecycle, proofing, source
availability, and checkpoint state. Finalization currently creates one `ReadItem`
and independent `Ledger` per PDF section in
[`PDFImportCoordinator`](../App/PDFImportCoordinator.swift). Preserve those
responsibilities and add
an adapter into a source-neutral approved-reading projection. An ADR should decide
whether that projection is transient, persisted, or incrementally migrated; it
should not create a competing `ParsedDocument` database while PDF persistence is
still settling. Conceptually:

```swift
ApprovedReadingDocument
  documentID, sourceAdapter, title, author, language, version
  sections: [ReadingSection]

ReadingBlock
  id, kind, hierarchy, authoredText, readingText
  provenance: exact | approximate | unmapped
  sourceRegions, confidence, reviewStatus
  inlineSpans: [InlineSpan]
  sectionLocalCanonicalRange

InlineSpan
  sourceRange, readingRange
  role: emphasis | link | code | math | citation | language | annotation
  metadata: destination, expressionTree, pronunciation, sourceID, ...

CanonicalLedger
  documentID, sectionID, words, offsets, boundaries
  phrase projection, math projection, speech-cue projection
```

This is a research architecture, not a mandate for these exact Swift names. The
important invariants are:

1. source-specific extraction/proofing and source-neutral reading are distinct;
2. source fidelity and reading cleanup are distinct;
3. semantics are retained before words are flattened;
4. each rendered unit and accessibility-focus position maps to the best available
   provenance, with explicit granularity, confidence, and approximate or unmapped
   state;
5. generated content is never confused with source content;
6. corrections and import versions are explicit;
7. durable character/source anchors survive projection changes; word ordinals are
   versioned, section-local projections rather than immutable document-global IDs;
8. unsupported structure survives as a labeled placeholder rather than silence.

### 10.3 Import should be semantic before it is clean

Current Markdown handling optimizes for a clean word stream. The order should
become:

```text
detect source type
  → parse authored structure and inline roles
  → retain source/provenance and uncertainty
  → derive reading text per block
  → tokenize the derived text into the canonical word ledger
  → project structure and source ranges onto every word
```

For plain text, paragraph-only structure is honest. For Markdown, preserve heading
level, list nesting/number, block quote, code fence/span, link text/target,
emphasis, horizontal rule, and language hints. For HTML, consume native semantics
rather than a visual scrape. For PDF, keep the proofing/provenance pipeline. For
EPUB, retain spine, navigation, media overlays, and MathML. For OCR, store
confidence and page geometry and announce uncertainty.

Cleanup may still remove duplicated furniture, normalize whitespace, or repair
line wrapping, but it should produce a documented derived view. When the source
is retained, a user should be able to reveal it or see that a repair occurred;
ordinary clipboard input currently retains only the derived reading body.

### 10.4 Cursor design

A fractional progress value is not enough. Use one coordinate system with several
named cursors: reading, audio, browse, preview/seek, selection, and return. Each
cursor should contain or resolve:

- document and section ID;
- block ID and semantic role;
- section-local canonical word ordinal;
- source/reading character offset;
- sentence and paragraph identity;
- audio cue/time when available;
- table/math subposition when inside a specialized object;
- a return stack for footnotes, citations, links, source lens, and search;
- last completed semantic boundary for safe resume.

The current word ordinal and speech-cue reconciliation already cover the hardest
common prose case, and separate audio and browse state correctly model different
intentions. PDF canonical ranges can bridge a section's reading text to the best
available page provenance. The next move is to make structure part of the shared
coordinate contract so “previous heading” and “where am I?” are deterministic
without forcing all tasks onto one mutable cursor. A document-global position
across independently stored PDF sections would require explicit migration work.

### 10.5 Transport contracts

These are target contracts. In particular, Inspect is not yet a named, selectable,
searchable transport, and Source Lens currently remains a Focus/paused capability
rather than an aligned Follow surface.

#### Focus

- Shows one canonical word or conservative phrase projection.
- Uses deterministic semantic pacing and measured delivered time.
- Holds position when the user releases or accessibility Pause fires.
- Keeps the active unit queryable but does not issue unsolicited announcement per
  frame.
- Opens Threadline or a future Inspect surface at the same reading coordinate and
  best available provenance.
- Rewinds by sentence/paragraph/heading, with exact history available.
- Labels high rates as Scan/experimental rather than comprehension-safe.

#### Follow

- Keeps full structured text available.
- Maps every speech cue to section-local canonical spans and surfaces mismatch.
- Lets the visual browse cursor diverge without changing the audio cursor.
- Offers previous sentence/paragraph/heading in addition to seconds.
- Does not fight magnification or VoiceOver focus.
- Lets a user choose no highlight, word, phrase, or sentence if supported by
  evidence and accessibility preferences.
- Preserves a separate user-selected narration rate.

#### Inspect

- Uses native selectable, searchable, reflowing text.
- Exposes headings, lists, links, quotations, citations, code, tables, figures,
  equations, and language through native accessibility semantics.
- Provides outline and “where am I?” without losing selection.
- Supports exact copy and source reveal when the original source was retained.
- Is the primary surface for structure-heavy and high-stakes material.
- Can start Focus or Follow at any selected semantic boundary.

### 10.6 Accessibility contract

Every visually discoverable action needs a semantic equivalent:

| Visual/gesture operation | Semantic accessibility equivalent |
|---|---|
| Hold to read / release to pause | Named Read/Pause action, hardware key, Voice Control target, Switch Control action |
| Vertical rate rail | Adjustable action with current delivered/nominal label and bounded increments |
| Flick left/right sentence navigation | Previous/next sentence actions; rotor entries where appropriate |
| Progress scrub | Adjustable progress with section/heading/word context; explicit seek confirmation |
| Tap Threadline/source | Open context/source action with return-to-reading |
| Phrase toggle | Descriptive setting; current granularity announced |
| Narration browse divergence | Explicit “audio at … / view at …”; Jump audio / Back to current actions |
| Math image | Structured math element with overview, navigation, speech/Braille, and exact copy |

Test semantics, not only labels. A VoiceOver user must complete a read, change rate,
recover a sentence, inspect context, switch transport, answer or skip a check, and
resume after interruption without sighted assistance.

### 10.7 Orientation without clutter

Structure can remain latent until needed:

- before a read: title, estimated real duration, section count, current mode;
- while Focus is moving: sacred minimal surface;
- on pause: section breadcrumb, current sentence, neighboring prose, source state;
- accessibility “where am I?”: concise position on demand;
- at section boundary: a perceptible breath and optional heading cue;
- after interruption: heading + prior sentence, then eased re-entry;
- at completion: actual time, recovery actions, and optional calibration—not a
  performance scoreboard.

This preserves the product philosophy. Constraint is the default surface;
orientation is one action away.

### 10.8 Scan should be explicit

Skim currently has high WPM bands but no semantic contract for what is being
sacrificed. Create Scan as a goal/mode, not merely a faster number.

An initial Scan could remain fully deterministic:

1. authored headings and metadata;
2. first/last or user-selected sentences per section;
3. search matches with context;
4. emphasized/key terms preserved from source;
5. optional faster full-source playback labeled for gist.

Later generated cues must be labeled, show provenance, and offer one-command exact
source. Do not call a generated abstract “what the source says.” Do not feed only
the summary into a comprehension check and then claim the source was understood.

---

## 11. Product decision register

### 11.1 Candidate roadmap decisions: low-regret, evidence-aligned work

| Candidate order | Change | Evidence/rationale | Acceptance signal |
|---|---|---|---|
| First | Decide a source-neutral approved-reading projection and source adapters in an ADR | Structure supports cognition, navigation, accessibility, source verification, and every later mode; PDF proofing must retain its own responsibilities | Markdown/HTML/PDF examples project the same named roles, section-local coordinates, and best available provenance without duplicate persistence models |
| First | Add semantic accessibility actions for every core gesture/control | Current VoiceOver labels do not make the instrument operable | Full VoiceOver, Voice Control, Switch Control task scripts pass on device |
| First | Extend visual rate below 300 WPM | Current floor excludes ordinary slower and accessibility calibration; positive ADHD evidence sits below it | New range persists safely; no regression in pacing/export; first-run can calibrate below 300 |
| First | Instrument nominal and delivered duration | Boundary floors and phrase pacing invalidate nominal-only WPM | Every session can report real exposure and recovery time locally |
| First | Audit “proof” and high-speed language across public copy | Claims still risk drifting from evidence even though phrase and Read Aloud index status was corrected alongside this report | Public copy passes one evidence/implementation claims audit |
| Next | Add semantic previous/next sentence, paragraph, and heading to Follow and future Inspect | Audio seconds are poor source navigation; screen-reader evidence favors structure | Cross-mode actions resolve through the same coordinate system |
| Next | Add outline/breadcrumb and interruption reorientation | Structure and recovery are the shared mechanism across reading modes | Users can answer “where am I?” and resume after interruption without hunting |
| Next | Build Inspect as selectable, searchable, reflowing, and source-aware | Persistent exact text repays transience and supports low vision/Braille | Exact quote/citation tasks are possible; retained PDFs also support original-source reveal |
| Next | Establish a semantic math path | Raw pasted LaTeX and PDF equation placeholders do not provide structural accessibility | A VoiceOver/Braille user can inspect a representative fraction, exponent, and matrix |
| Next | Add actual contrast and Reduce Motion verification | Declarative accessibility claims need tests | Automated color tests plus physical-device motion checklist |
| Next | Replace broad `try?` persistence swallowing and coarse position checkpointing | Unexplained cursor loss undermines trust and corrupts field measures | Storage failures are diagnosable; dirty position flush loses negligible progress |

“First” and “Next” express evidentiary and dependency order, not authorization to
ship. The direction does not depend on proving an RSVP effect, but only an explicit
`ROADMAP.md` entry turns any row into a commitment.

### 11.2 Experiment before changing defaults

| Question | Do not assume | Required comparison |
|---|---|---|
| Should 400 WPM remain default? | Faster-looking completion means better intake | 300/350/400 or individualized baseline; delivered time; inference and 24-hour memory |
| Should phrase mode become default? | Fewer flashes always reduce load | Word vs phrase at matched sentence time; inspect chunk failures and individual effects |
| Does pivot highlighting help? | ORP theory means the colored letter is causal | Alignment and color factored separately; accuracy, workload, visual comfort |
| Should pacing adapt to difficulty? | A language model knows when this reader needs time | Deterministic baseline vs feature ablations; suggestions before forced adaptation |
| Does word highlight help Follow? | Temporal alignment always improves comprehension | none/word/phrase/sentence; tracking, interruption recovery, workload, low-vision behavior |
| How often should checks appear? | More questions prove more reading | none/section/end; quality, annoyance, retrieval, delayed memory, return use |
| Should high rates be exposed differently? | “Blast” motivates without distorting the goal | Copy/label study plus behavior; speed escalation, calibration, abandonment, comprehension |
| Does recovery repair RSVP's cost? | Availability equals use and full repair | Recovery stack on/off/variants; garden-path and normal prose; full time cost |

### 11.3 Preserve deliberately

- Clipboard immediacy for ordinary short text.
- Local-first storage and minimal account pressure.
- One calm Focus surface with physical engagement.
- User-initiated pause as an honest attention signal.
- Punctuation and paragraph breath.
- Sentence-level recovery and eased resume.
- Versioned, section-local word coordinates plus durable character/source anchors
  as the common progress currency.
- Opt-in phrase projection rather than destructive retokenization.
- Full text as the primary Read Aloud surface.
- Explicit browse-versus-audio cursor semantics.
- Source Lens and the source-specific PDF proofing/provenance direction.
- No silent automatic rate changes based on quiz performance.
- No leaderboards, streak pressure, or “fastest reader” mechanics.
- No AI summary that silently substitutes for the source.

### 11.4 Reject or quarantine

- A general “2×/3× full comprehension” promise.
- “Saccades waste 80% of reading time.”
- “Eliminate subvocalization.”
- Treating 650–1000 WPM as ordinary careful reading.
- A 300-WPM accessibility floor.
- Blind-user positioning based on high-speed speech anecdotes.
- Central-vision-loss positioning for fixed RSVP.
- A generated immediate MCQ as proof of durable comprehension.
- Universal modality recommendations based on learning styles.
- Silent model-driven acceleration.
- Flattened tables, code, or math passed through the prose tokenizer as if nothing
  was lost.
- Continuous VoiceOver announcements of the changing RSVP hero.
- Parallel/spatial speech as a general reading mode.
- WCAG conformance as the end of usability validation.

---

## 12. A research program Skim can actually execute

### 12.1 Research principles

1. **Measure the product, not a demo.** Include the real hold, pause, Threadline,
   phrase timing, boundary floors, narration, and recovery behavior.
2. **Use delivered time.** Nominal WPM is an independent variable label, not the
   denominator of the result.
3. **Make self-paced static reading the anchor.** Without it, a transient mode can
   look beneficial merely because all alternatives were equally constrained.
4. **Separate reading, scanning, and memorizing tasks.** Omission is legitimate in
   Scan and failure in exact reading.
5. **Include immediate literal, inference, delayed retention, and real tasks.** A
   single MCQ category is too easy to optimize accidentally.
6. **Model people, not only group means.** Report distributions, baseline skill,
   rate, and within-person response.
7. **Test accessibility with target users.** Sighted VoiceOver simulation finds
   technical issues, not expert strategy or lived workload.
8. **Preregister confirmatory claims.** Exploratory instrumentation should generate
   hypotheses; it should not silently turn into proof.
9. **Protect privacy.** Reading content can be exceptionally sensitive. Default
   research events should remain local; export/upload must be explicit, minimized,
   inspectable, and revocable.
10. **Publish nulls and trade-offs internally.** The purpose is to choose a useful
    instrument, not validate the founding story.

### 12.2 Build the benchmark before testing features

Create a versioned, human-authored benchmark corpus. A practical first set:

- 24 passages, balanced across narrative, general exposition, technical/product,
  and policy/argument;
- short (~400–600 words), medium (~1,000–1,500), and long (~2,500–4,000)
  sections;
- controlled readability, prior-knowledge screening, and named difficult spans;
- representative headings, lists, quotes, links, citations, numbers, negation,
  repeated words, abbreviations, and a small number of tables/equations handled in
  specialized tasks;
- human-written literal, inference, integration, anomaly, and source-location
  questions;
- open-ended summaries with blind scoring rubrics;
- parallel forms for immediate and 24-hour tests;
- explicit answer source spans and adjudicated ambiguity;
- licenses that permit repository storage and study use.

Do not use generated questions as the benchmark authority. Models may draft items,
but humans must verify the keyed answer, distractors, inference burden, source span,
and independence from trivia. Keep a dispute log and item statistics; retire poor
questions without rewriting past outcomes.

### 12.3 Establish each participant's baseline

Before mode comparisons, measure:

- self-paced rate and comprehension on matched prose;
- preferred and maximum comfortable visual Focus rate;
- preferred and maximum comfortable TTS rate;
- language background, reading habits, relevant disability, age, hearing/vision,
  assistive-technology and Braille experience;
- prior knowledge per content domain;
- device and speech engine;
- a short practice session until novelty stabilizes.

Randomize and counterbalance passage/mode order. Rate conditions should include
absolute product points and relative points such as 1.0×, 1.25×, and 1.5× the
person's successful baseline. This lets Skim learn whether its bands mean similar
things across readers.

### 12.4 Study sequence

#### R0 — pacing and instrumentation validation

**Question:** What does every WPM setting actually deliver?

Run the benchmark corpus through word and phrase pacing without humans. Record
nominal WPM, real scheduled duration, punctuation/floor share, phrase
redistribution, text type, and platform/export differences. Assert cross-platform
determinism where intended.

**Decision:** Fix measurement and implementation divergence before interpreting
human results.

#### R1 — recovery stack causality

**Question:** Do sentence flick-back, Threadline, semantic scrubbing, and eased
resume restore understanding enough to justify machine pacing?

Within-person conditions:

1. self-paced Inspect;
2. Focus with pause only;
3. Focus with sentence rewind;
4. Focus with full recovery stack.

Use ordinary exposition plus deliberately ambiguous/garden-path items. Record
whether and when recovery is used, corrected answers, recovery time, workload,
confidence, and delay. Predefine a comprehension noninferiority margin; “not
significant” is not equivalence.

**Decision:** If recovery is unused, hard to discover, or fails to repair, redesign
it before pushing speed.

#### R2 — word versus phrase at matched delivered time

**Question:** Does the shipped phrase projection improve comprehension, comfort,
tracking, or fatigue?

Compare word and phrase modes at equal sentence schedules. Stratify failures by
chunk type: stranded function word, number, named entity, long phrase, punctuation,
line width, and language. Include no-pivot and phrase-centered variants only if
sample/power permits.

**Decision:** Default phrase mode only if benefit is meaningful and hostile-input
fallback is trustworthy; otherwise preserve opt-in.

#### R3 — default-speed placement

**Question:** Is 400 a useful starting rate, and who needs slower?

Compare 250/300/350/400 delivered targets or a calibrated equivalent on authentic
exposition. Use first-session and after-practice blocks. Primary outcomes: inference
and calibrated confidence; secondary: literal detail, completion, workload,
abandonment, and delayed retention.

**Decision:** Choose a calm starting rate or brief calibration. Keep faster rates
available without framing them as progression.

#### R4 — transport comparison

**Question:** Which transport works for which task?

Conditions:

- self-paced Inspect;
- Focus word;
- Focus phrase;
- audio-only with semantic control;
- Follow full text + audio.

Match content and, where scientifically meaningful, exposure windows; also report
natural user-chosen time. Run separate understand, find, exact-quote, and
resume-after-interruption tasks.

**Decision:** Build task-aware starting suggestions, not a universal winning mode.

#### R5 — highlighting and follow behavior

**Question:** What visual synchronization helps without stealing control?

Compare none, word, phrase, and sentence highlight. Include magnification and manual
browsing tasks. Measure reorientation time, viewport conflict, comprehension,
workload, and preference. Explicitly observe whether the reader looks at highlight,
surrounding prose, or away.

**Decision:** Keep granular and optional; never force auto-follow under
magnification.

#### R6 — accessible control and nonvisual wayfinding

**Question:** Can blind and motor-impaired readers operate and understand the same
document efficiently?

Co-design before summative testing. Recruit congenital/early blind experts,
later-onset or novice users, refreshable-Braille users, low-vision hybrid users,
Voice Control users, and Switch Control users as distinct groups. Tasks:

- locate a section;
- read and explain an inference across two sections;
- retrieve an exact quote and citation;
- determine whether requested information is absent, inaccessible, or uncertain;
- inspect a table and equation;
- change rate/granularity;
- resume after interruption;
- compare a generated cue with its source.

**Decision:** Accessibility ships based on independent task completion and
interoperability, not accessibility-tree snapshots alone.

#### R7 — ADHD replication

Replicate the promising 2025 result with clinically characterized, more diverse
participants, longer authentic text, delayed tests, medication/comorbidity planned
in advance, and eye or interaction measures. Compare central RSVP, page-position
pacing, sentence spotlight, and clutter-reduced Inspect at individualized rates.

**Decision:** Determine whether central fixation, clutter removal, external cadence,
or some combination drives benefit. Make no clinical claim from an app-only pilot.

#### R8 — field durability

After controlled mechanisms are understood, run a consented longitudinal field
study. Ask whether Skim increases completion of intended primary sources, reduces
abandonment, supports accurate recall, and remains comfortable across weeks.
Include experience sampling sparingly and a final interview. Do not infer
comprehension from streaks, minutes, or completed progress alone.

### 12.5 Sample planning

Do not choose one sample size for all studies. Use:

- **8–12 per distinct cohort** for early co-design and task walkthroughs, stopping
  when the interaction model is stable rather than claiming population effects;
- **24–36** for instrument/passage pilots and variance estimation;
- **formal power analysis** for confirmatory within-person studies, powered from a
  smallest effect or noninferiority margin that would change a product decision;
- roughly **80–120 total** may be a plausible starting order for moderate
  within-person effects, but passage reliability, clustering, attrition, and
  multiple cohorts can require more;
- oversample for 24-hour follow-up and report attrition by condition and cohort.

Use mixed-effects models with participant and passage effects where appropriate.
Predeclare primary outcomes, correction strategy, exclusions, and missing-data
handling. Report effect sizes and uncertainty, not only p-values.

### 12.6 Event schema for local research instrumentation

An opt-in local event log can record behavior without recording source content:

```text
session_started(mode, content_profile, app_version, pipeline_version)
transport_changed(from, to, canonical_ordinal, semantic_boundary)
rate_changed(from, to, reason=user|suggestion, elapsed)
play_started / paused(reason, boundary, elapsed)
rewind_requested(unit, distance, origin_mode)
threadline_opened / inspect_opened / source_opened
progress_previewed / seek_committed
highlight_follow_disabled / recentered
interruption_detected / resume_started / context_replayed
question_answered(item_id, type, correct, confidence, disputed)
session_completed / abandoned(reason_if_volunteered)
storage_or_alignment_error(code, no_source_text)
```

`content_profile` should use derived categories such as word count, paragraph
count, readability band, semantic-object counts, and input type—never raw text,
title, URL, clipboard content, or question answer unless a participant explicitly
exports a study bundle. The user should be able to inspect and delete the log.

### 12.7 Outcome dashboard

Report a profile, not one “comprehension-adjusted WPM” number:

| Dimension | Measures |
|---|---|
| Time | scheduled exposure, actual elapsed, active, paused, recovery, task completion |
| Comprehension | literal, inference, integration, anomaly detection, open summary |
| Retention | 24-hour recall/recognition, source attribution, confidence |
| Control | pauses, rewinds, outline/search use, speed/granularity changes, lostness |
| Experience | workload, comfort, eye/ear fatigue, perceived control, trust, preference |
| Calibration | confidence–accuracy gap, question disputes, predicted versus actual success |
| Accessibility | independent task success, action count, announcements, focus errors, Braille/source alignment |
| Product | completion, abandonment, return use, mode switching, content entrusted over time |

Show speed–accuracy Pareto frontiers and individual trajectories. A faster condition
with slightly lower accuracy may be rational for Scan and unacceptable for Learn.
The decision needs both axes and the goal label.

### 12.8 Comprehension checks as a research object

Retrieval practice can improve durable learning. Roediger and Karpicke's prose
experiments showed that repeated study created greater immediate confidence while
testing produced better delayed retention
([Psychological Science, 2006](https://doi.org/10.1111/j.1467-9280.2006.01693.x)).
A classroom meta-analysis estimated a moderate testing effect around `d = .56`
([Schwieren et al., 2017](https://doi.org/10.1177/1475725717695149)); feedback and
test construction matter.

Skim's check can therefore provide value beyond measurement, but that creates a
confound: a condition with a check may be better remembered because it retrieved
the material, not because the reading transport was better. Research should:

- use a common assessment schedule across transport conditions;
- separate the items used for immediate retrieval from delayed outcome items;
- include confidence and “question is wrong/ambiguous”;
- label feedback and source spans;
- validate generated items against the human benchmark;
- never auto-accelerate after success or shame a user after failure;
- describe the result as a check/calibration signal, not proof.

---


## 13. Opportunity map

This section translates the evidence into possible product increments. Rankings
combine likely value, evidentiary support, architectural leverage, and risk. They
are not delivery commitments; only `ROADMAP.md` should become the backlog.

### 13.1 Highest-leverage opportunities

#### 1. Semantic pause sheet

When Focus pauses, extend Threadline into a structured inspection surface:

- current heading and section position;
- previous/current/next sentence;
- paragraph and source breadcrumb;
- links, citations, note, table, equation, or OCR status when relevant;
- actions for previous/next sentence, paragraph, heading, exact copy, source;
- Start Follow / Continue Focus at this span.

This preserves the sacred moving surface and puts orientation exactly where
transience creates demand. It is supported by eye-regression, structure, offloading,
and screen-reader navigation evidence.

#### 2. Accessibility action layer

Create a single action model in `ReaderViewModel` rather than attaching one-off
labels in views. Visual gestures, hardware shortcuts, VoiceOver actions, Voice
Control, Switch Control, and future Mac commands should invoke the same named
operations and expose the same state. This reduces divergence and makes automated
semantic tests possible.

#### 3. Temporary slow-down

Let a user hold or issue an action to slow the current sentence/technical object,
then resume the exact prior rate at the next safe boundary. Screen-reader practice,
playback evidence, and ordinary fixation variation all support immediate
task-specific control. Test discoverability and whether the temporary transition itself
causes loss.

#### 4. Real duration and “delivered pace” inspector

Internally compute scheduled and actual delivered rate. Public UI can remain calm,
but review and research should not call `wordCount / nominalWPM` honest. A debug or
research inspector should attribute time to words, clauses, sentences, paragraphs,
phrases, pauses, audio buffering, and user recovery.

#### 5. Structure-preserving Markdown/HTML import

Replace destructive stripping with parse → semantic blocks → derived reading text.
This is a prerequisite for heading prosody, outline, accessibility navigation,
link/citation handling, and valid content-type research. It is also a direct
application of the PDF branch's best principles through a source-neutral adapter,
without absorbing PDF-specific proofing and persistence responsibilities.

#### 6. Semantic audio rewind

Keep 10-second rewind, but add prior sentence, paragraph, and heading. Audio time
is an implementation coordinate; readers think in meaning. Reconciliation can map
the semantic target back to a cue/time while keeping the audio cursor and shared
section-local reading coordinate coherent.

#### 7. Reader calibration, not a speed test

Use two or three short passages with one literal and one inference prompt, offer a
range including ~200–400, and choose a conservative starting suggestion. Frame it
as “find a pace that feels carried without losing the thread.” Never score speed,
rank the person, or treat one pass as a stable ability. Recalibration should be
optional and content-aware.

#### 8. Exact/technical object mode

When code, math, table, a dense citation, or a long number appears, allow Focus to
pause and open a specialized Inspect object. The user can hear/read/copy it exactly
and return at the next canonical word. Silently flashing raw tokens is both a
comprehension and accessibility failure.

#### 9. Interruption pre-roll

On a meaningful interruption or long pause, announce/show heading plus prior
sentence, then ease into the current sentence. The existing sentence-boundary
resume is close. Compare one clause, one sentence, and adaptive semantic pre-roll;
do not infer that more repetition is always better.

#### 10. Source uncertainty and provenance vocabulary

Define consistent badges/announcements for source, cleaned, OCR, user-corrected,
generated, unsupported, and low-confidence. This becomes crucial as PDF import,
questions, narration transcripts, and future scan cues coexist.

### 13.2 Medium-term opportunities to test

| Idea | Evidence level | Why it may help | Main risk/test |
|---|---|---|---|
| Section boundary card/breath | Moderate | Consolidation and orientation | Interrupts flow; compare quiet pause, heading, and card |
| Phrase/sentence highlight in Follow | Promising | Larger linguistic unit may reduce chase | Could obscure exact audio position or increase visual load |
| Deterministic “slow zones” for number/name/negation/repetition | Mechanistically promising | These tokens are costly or dangerous to miss | Over-pacing common text; ablation study required |
| Heading/list prosody | Moderate mechanism, weak direct TTS outcome | Makes structure audible | Voice variation can become noise at speed |
| User pronunciation corrections | Strong task rationale | Names/terms affect trust and exactness | UI burden; corrections must be local and portable |
| Inspect outline/rotor | Strong | Orientation and search | Bad extracted headings are worse than honest uncertainty |
| Search-to-Focus | Strong task rationale | Lets users select relevant source, then enter cadence | Search result context and return stack must remain clear |
| Read/Scan goal toggle | Strong conceptual case | Makes high-rate tradeoff explicit | Another top-level choice; first-run wording must stay simple |
| Session rest cue | Promising | Blink suppression and sustained-load concern | Nagging without dose-response evidence; keep optional |
| Focus window/progressive fade | Promising adjacent evidence | Preserves upcoming context while imposing cadence | Different product feel; test against phrase/Inspect, not assume transfer |
| Local comprehension calibration history | Promising | Helps user learn task-specific successful pace | Can become a score/leaderboard or false precision |
| Accessible table/math modules | Strong semantic need, sparse outcome evidence | Unlocks structure-heavy sources | Significant scope; co-design and standards compatibility |

### 13.3 Research-only or later speculative directions

- two-stream spatial speech for expert scanning of short lists;
- physiological workload sensing;
- covert adaptive TTS timing;
- automatic topic-sentence or key-phrase selection;
- generative section summaries;
- personalized language-model surprisal pacing;
- haptic boundary cues;
- longitudinal fast-listening training;
- social/environment-aware audio rate.

These can be fascinating research. None belongs in the default before structure,
control, accessibility, and basic outcome validation are solved.

---

## 14. Product claims and messaging guardrails

### 14.1 Claims Skim can make now

Subject to ordinary product verification, Skim can say:

- “Skim gives text a steady cadence so you do not have to scroll it forward.”
- “Hold to read; release to pause; replay a sentence when you lose the thread.”
- “Choose single words, short phrases, or synchronized read aloud.”
- “Skim retains your full derived reading text rather than replacing it with a
  summary; retained PDFs can also reveal the original source.”
- “Punctuation and paragraph boundaries give the stream extra breathing room.”
- “Within each reading item, progress and saved position use one shared word
  stream across reading modes.”
- “Read Aloud keeps the full text visible and highlights the current word.”
- “Skim is designed to support focused completion, not to rank your reading speed.”

These are descriptions of implemented behavior or restrained design intent, not
claims of a universal cognitive effect.

### 14.2 Claims that require qualification

| Claim | Required qualification |
|---|---|
| “Helps you focus” | A design goal with plausible mechanism and early external evidence; validate in Skim and avoid universal language |
| “Read faster” | Some users can complete some material faster; report delivered time and comprehension together |
| “Phrase reading is easier” | Promising hypothesis; current product has not established population benefit |
| “Read Aloud improves comprehension” | TTS/read-along effects are small and heterogeneous; benefit depends on user, pacing, task, and control |
| “Useful for ADHD” | One promising young-adult study at approximately 200 delivered WPM (240 WPM exposure-only); not replicated in Skim and not a treatment claim |
| “Accessible” | Name the supported operations and tested AT/device combinations; do not imply full blind/low-vision suitability |
| “Adaptive pacing follows language” | Deterministic punctuation/boundary behavior is implemented; broader semantic difficulty adaptation is not established |
| “Comprehension check” | A grounded immediate calibration/retrieval prompt whose item may be wrong; not proof or diagnosis |

### 14.3 Claims Skim should not make

- “Read two, three, or four times faster with the same comprehension.”
- “1,000 WPM reading.” Use “presentation” or “scan” if the setting remains.
- “Eliminates wasted eye movement.”
- “Stops subvocalization.”
- “Scientifically proven to increase human bandwidth.”
- “Audio is as good as reading.”
- “Made for visual/auditory learners.”
- “Proves you understood.”
- “Treats ADHD, dyslexia, low vision, or another condition.”
- “Blind users listen at 500–1,000 WPM.”
- “RSVP is easier on the eyes.” Blink suppression and higher workload have been
  observed; subjective fatigue did not differ significantly between formats in the
  key Spritz study.
- “WCAG compliant, therefore usable.”
- “AI verifies your comprehension.” The model generates a fallible item; the user
  and source remain authoritative.

### 14.4 Target positioning after Inspect and cross-transport source alignment ship

> **Skim is a reading instrument for when your attention will not hold the page by
> itself. Choose a cadence, pause whenever meaning slips, and switch between
> focused text, full-text inspection, retained-source verification, and
> synchronized narration without losing your place.**

This is target positioning, not a description of the complete current surface:
Inspect is not yet a named selectable/searchable mode, and Source Lens does not
yet remain open during Follow. The statement keeps the emotional promise—being
carried—while making recovery and the source part of the intended value
proposition. It does not force the research to prove an implausible universal
speed multiplier.

---

## 15. Tangential findings worth keeping in the research program

### 15.1 Completion may be the outcome users value most

A modest comprehension-equivalent rate improvement may matter less than converting
an intended but abandoned article into a completed one. Traditional lab studies
hold motivation and task completion artificially constant. Skim's strongest
real-world benefit may be **intention-to-completion conversion**, especially when
self-pacing under distraction is the barrier.

That outcome is legitimate but cannot be inferred from a progress bar. A field
study should ask what the person intended to read, whether they finished, whether
they used the information, and what they would have done without Skim. “More text
passed the display” is not completion in the meaningful sense.

### 15.2 Constraint can support attention only while exit is safe

The product philosophy treats constraint as a gift. Human-factors evidence adds a
boundary: constraint feels supportive when the user trusts pause, recovery,
orientation, and exit. Without that trust it becomes time pressure. The design
question is not “how few controls?” but “how little visible control can still
guarantee agency?”

### 15.3 Expertise changes representation

Screen-reader experts do not merely perform the novice procedure faster. They use
different strategies, granularities, shortcuts, and memories of structure. This
suggests that Skim's long-term user may need progressive command discovery, not a
permanent beginner UI or an explosion of settings. Expert actions can exist in
rotors, hardware shortcuts, and menus while the primary surface remains minimal.

### 15.4 Primary-source accountability is a real differentiator

As machine-generated summaries proliferate, tools that retain explicit provenance,
allow rapid source inspection, and reveal transformations have increasing value.
Skim's refusal to substitute a summary for the reading body can become more than
philosophy if the architecture stores best-available source mappings, their
granularity and uncertainty, generated-question provenance, audio alignment, and
corrections. Retained PDFs can already support original-page inspection; ordinary
clipboard input cannot until source retention changes. “Human in the loop” is
meaningful only when the human can reach the available evidence.

### 15.5 Calibration may matter more than optimization

People are poor at judging comprehension from fluency, and digital reading can
worsen calibration. A gentle check can help a person discover that a particular
rate/material combination is too fast. The goal is not an algorithm that always
maximizes WPM; it is a user who develops a more accurate sense of when to Focus,
Follow, Inspect, slow down, or stop.

### 15.6 Training transfer must be demonstrated

Practice can improve performance on fast speech or RSVP. That does not guarantee
better conventional reading, durable learning, or general cognitive capacity. The
text-fading dyslexia literature contains promising transfer examples, while one
central-vision-loss temporal-letter-training study improved letter-recognition
threshold and RSVP maximum reading speed but not MNREAD or 100-word passage speed
([Chung, 2021](https://doi.org/10.1167/jov.21.1.14)). Any future “train your
reading” program must predefine an untrained transfer outcome.

### 15.7 Information intake is social and environmental

Audio competes with speech, alerts, navigation, work, and safety signals. Visual
Focus demands sustained gaze and may suppress blinking. Braille can be private and
quiet. A rate that works in headphones at a desk may fail on a bus, while walking,
or around family. Field research should capture environment and concurrent task
without encouraging unsafe use.

### 15.8 Haptics may encode control better than content

Skim already uses physical holding and haptic confirmation. Haptics are likely best
for boundaries, state, and action acknowledgement—start, pause, section, limit,
error—rather than a private high-bandwidth code. Any semantic haptic vocabulary
would require training and accessibility alternatives. This is a plausible design
space, not a current evidence-backed priority.

---

## 16. What remains unknown

### RSVP and visual presentation

- Does Skim's recovery stack actually restore comprehension at an acceptable full
  time cost?
- Does phrase grouping help because of syntax, fewer transitions, wider visual
  exposure, or novelty?
- What is the distribution of successful delivered rates by content and reader?
- Does the pivot's color, alignment, or both matter?
- How much does sustained use change blinking, comfort, and abandonment?
- Does a focus window that preserves upcoming text dominate pure RSVP?
- How do non-Latin scripts, unspaced languages, bidirectional text, and mixed code
  change the model?

### Listening and multimodal use

- What are comfortable, sustainable neural-TTS rates for full articles and
  next-day retention?
- Which highlight granularity supports reorientation without visual chase?
- Does semantic rewind outperform 10-second rewind for real users?
- How often do users switch transport, and are switches a success or a symptom of
  mismatch?
- How should pronunciation uncertainty be surfaced without constant interruption?
- Does text plus narration help after controlling for self-pacing and source
  persistence?

### Screen readers and accessibility

- Can the minimal visual interaction model coexist with complete nonvisual and
  switch control without a separate app experience?
- How do expert and novice VoiceOver users understand Focus, Follow, and Inspect?
- What semantic model is sufficient for useful math, table, chart, code, and
  citation navigation on Apple platforms?
- How should Braille focus behave while audio moves and the user inspects elsewhere?
- What happens under 200–400% text enlargement and a small magnified viewport?
- Which app actions belong in the VoiceOver rotor, custom actions, keyboard, or
  explicit controls?

### Learning and calibration

- Do checks improve retention, merely measure it, or annoy users into abandonment?
- Can a generated-question dispute signal improve the benchmark without capturing
  sensitive source text?
- What confidence language helps users calibrate without turning reading into a
  test?
- Does successful completion lead users to entrust harder material, as the product
  philosophy predicts?
- Does that escalation improve primary-source accountability or encourage unsafe
  overconfidence?

### Product and field behavior

- What job causes repeat use: focus, completion, triage, mobile listening, study,
  accessibility, or something else?
- What content is abandoned before versus during Skim?
- How often is a fast band chosen for a legitimate Scan goal?
- Do users want exact rate visibility, felt bands, or both?
- What is the smallest orientation layer that prevents lostness without breaking
  the sacred surface?
- How much local research instrumentation will users accept for a sensitive reading
  tool?

---

## 17. Limitations of this report

1. This is an aggressive integrative review, not a registered systematic review
   with dual independent screening and a complete database search string.
2. The relevant literatures use incompatible outcomes and populations; effect
   sizes are not directly comparable across intelligibility, comprehension,
   learning, navigation, and clinical reading.
3. Many foundational RSVP and screen-reader studies are old. Mechanisms and
   interaction lessons remain useful, but displays, TTS, mobile hardware, and user
   expectations have changed.
4. Modern neural TTS is underrepresented in long-duration, delayed-comprehension,
   disability-specific work.
5. Much general reading/listening research uses sighted students and cannot be
   generalized to blind expertise, low vision, dyslexia, aging, or second-language
   reading.
6. Blind and low-vision samples are often small because recruitment is hard; this
   makes qualitative strategy evidence and convergent replication particularly
   important.
7. Screen-reader surveys are self-selected and describe practice, not causal
   benefit or population prevalence.
8. The current-product audit includes an active working tree whose code, roadmap,
   and implementation contract mark PDF import as implemented on August 15, 2026,
   but whose PDF changes remained uncommitted during this audit. Exact types and
   storage details may therefore continue to move.
9. Code line numbers will drift. Architectural descriptions and named types are
   more durable than the current snapshot.
10. No Skim user outcome dataset existed in the repository at the research cutoff.
    All product efficacy conclusions are therefore hypotheses until the proposed
    program runs.

---

## 18. Selected source ledger

The companion [`RSVP review`](rsvp-literature-review.md) contains 50 individually
checked RSVP, eye-movement, psycholinguistic, accessibility, HCI, and standards
records with annotations, evidence ratings, limitations, and a full bibliography.
The list below emphasizes the additional sources that anchor this integrated
report. Links point to a DOI, publisher, primary paper, authoritative standard, or
open record.

### Reading rate, eye movements, RSVP, and digital reading

- Acklin, D., & Papesh, M. H. (2017). *Modern Speed-Reading Apps Do Not Foster
  Reading Comprehension.* [DOI](https://doi.org/10.5406/amerjpsyc.130.2.0183)
- Akthar, F., Harvey, H., Subramanian, A., Liversedge, S. P., & Walker, R. (2021).
  *A comparison of reading, in people with simulated and actual central vision
  loss, with static text, horizontally scrolling text, and rapid serial visual
  presentation.*
  [DOI](https://doi.org/10.1167/jov.21.12.5)
- Benedetto, S. et al. (2015). *Rapid serial visual presentation in reading: The
  case of Spritz.* [DOI](https://doi.org/10.1016/j.chb.2014.12.043)
- Brysbaert, M. (2019). *How many words do we read per minute? A review and
  meta-analysis of reading rate.*
  [DOI](https://doi.org/10.1016/j.jml.2019.104047)
- Clinton, V. (2019). *Reading from paper compared to screens: A systematic review
  and meta-analysis.* [DOI](https://doi.org/10.1111/1467-9817.12269)
- Cocklin, T. G. et al. (1984). *Factors influencing readability of rapidly
  presented text segments.* [DOI](https://doi.org/10.3758/BF03198304)
- Delgado, P. et al. (2018). *Don't throw away your printed books: A meta-analysis
  on the effects of reading media on reading comprehension.*
  [Publisher](https://www.sciencedirect.com/science/article/pii/S1747938X18300101)
- Di Nocera, F., Ricciardi, O., & Juola, J. F. (2018). *Rapid serial visual
  presentation: degradation of inferential reading comprehension as a function of
  speed.* [DOI](https://doi.org/10.1504/IJHFE.2018.096118)
- Moussaoui, S. et al. (2025). *Reading without eye movements: Improving reading
  comprehension in young adults with attention-deficit/hyperactivity disorder
  (ADHD).*
  [DOI](https://doi.org/10.1017/S1355617725101628)
- Rayner, K. (1998). *Eye movements in reading and information processing: 20 years
  of research.* [PubMed](https://pubmed.ncbi.nlm.nih.gov/9849112/)
- Rayner, K. et al. (2016). *So Much to Read, So Little Time: How Do We Read, and
  Can Speed Reading Help?*
  [DOI](https://doi.org/10.1177/1529100615623267)
- Schotter, E. R., Tran, R., & Rayner, K. (2014). *Don't believe what you read
  (only once): Comprehension is supported by regressions during reading.*
  [DOI](https://doi.org/10.1177/0956797614531148)
- Schwalm, L., Radach, R., & Kuperman, V. (2026). *Testing the Speed-Accuracy
  Trade-Off in Reading: Effects of Reading Speed on Comprehension and Eye
  Movements.* [DOI](https://doi.org/10.1080/10888438.2025.2612649)

### Reading, listening, narration, and multimodal learning

- Clinton-Lisell, V. (2022). *Listening ears or reading eyes: A meta-analysis of
  reading and listening comprehension.*
  [DOI](https://doi.org/10.3102/00346543211060871)
- Clinton-Lisell, V. (2023). *Does Reading while Listening to Text Improve
  Comprehension Compared to Reading Only? A Systematic Review and Meta-Analysis.*
  [ERIC record and PDF](https://eric.ed.gov/?id=EJ1403866)
- Ginns, P. (2005). *Meta-analysis of the modality effect.*
  [DOI](https://doi.org/10.1016/j.learninstruc.2005.07.001)
- Chen, A., Kumar, S. E., Varkhedi, R., & Murphy, D. H. (2024). *The effect of
  playback speed and distractions on the comprehension of audio and audio-visual
  materials.*
  [DOI](https://doi.org/10.1007/s10648-024-09917-7)
- Hansen, T. A., O'Leary, R. M., Svirsky, M. A., & Wingfield, A. (2023).
  *Self-pacing ameliorates recall deficit when listening to vocoded discourse: a
  cochlear implant simulation.*
  [DOI](https://doi.org/10.3389/fpsyg.2023.1225752)
- Henderson, C. A., & He, Y. (2022). *Screen Reader Voices: Effects of Pauses and
  Voice Changes on Comprehension.*
  [DOI](https://doi.org/10.1177/1071181322661291)
- Reinwein, J. (2012). *Does the modality effect exist? And if so, which modality
  effect?* [DOI](https://doi.org/10.1007/s10936-011-9180-4)
- Wang et al. (2016). *A meta-analysis of the modality effect in multimedia
  learning.* [DOI](https://doi.org/10.3724/SP.J.1042.2016.00335)
- Wood, S. G. et al. (2018). *Does Use of Text-to-Speech and Related Read-Aloud
  Tools Improve Reading Comprehension for Students With Reading Disabilities?*
  [DOI](https://doi.org/10.1177/0022219416688170)
- Wolters, A. P., Kim, Y.-S. G., & Szura, J. W. (2022). *Is Reading Prosody
  Related to Reading Comprehension? A Meta-analysis.*
  [DOI](https://doi.org/10.1080/10888438.2020.1850733)

### Attention, working memory, offloading, and retrieval

- Bonifacci et al. (2023). *Mind wandering and reading comprehension: a
  meta-analysis.* [Open full text](https://pmc.ncbi.nlm.nih.gov/articles/PMC9971160/)
- Cowan, N. (2001). *The magical number 4 in short-term memory.*
  [PubMed](https://pubmed.ncbi.nlm.nih.gov/11515286/)
- Kopp, K., & D'Mello, S. (2016). *The Impact of Modality on Mind Wandering during
  Comprehension.* [DOI](https://doi.org/10.1002/acp.3163)
- Risko, E. F., & Gilbert, S. J. (2016). *Cognitive offloading.*
  [DOI](https://doi.org/10.1016/j.tics.2016.07.002)
- Roediger, H. L., & Karpicke, J. D. (2006). *Test-enhanced learning.*
  [DOI](https://doi.org/10.1111/j.1467-9280.2006.01693.x)
- Schwieren, J., Barenberg, J., & Dutke, S. (2017). *The testing effect in the
  psychology classroom: a meta-analytic perspective.*
  [DOI](https://doi.org/10.1177/1475725717695149)
- Varao Sousa, T. L., Carriere, J. S. A., & Smilek, D. (2013). *The way we
  encounter reading material influences how frequently we mind wander.*
  [DOI](https://doi.org/10.3389/fpsyg.2013.00892)

### Screen-reader strategy, speech rate, Braille, and wayfinding

- Ahmed, F. et al. (2012). *Accessible Skimming: Faster Screen Reading of Web
  Pages.* [DOI](https://doi.org/10.1145/2380116.2380164)
- Arons, B. (1997). *SpeechSkimmer: a system for interactively skimming recorded
  speech.* [DOI](https://doi.org/10.1145/244754.244758)
- Borodin, Y. et al. (2010). *More than meets the eye: a survey of screen-reader
  browsing strategies.* [DOI](https://doi.org/10.1145/1805986.1806005)
- Bragg, D. et al. (2018). *A Large Inclusive Study of Human Listening Rates.*
  [DOI](https://doi.org/10.1145/3173574.3174018). See also Bragg et al. (2021),
  *Expanding a Large Inclusive Study of Human Listening Rates*,
  [DOI](https://doi.org/10.1145/3461700).
- Dietrich, S. et al. (2013). *Ultra-fast speech comprehension in blind subjects
  engages primary visual cortex, fusiform gyrus, and pulvinar—a functional
  magnetic resonance imaging (fMRI) study.*
  [DOI](https://doi.org/10.1186/1471-2202-14-74)
- Giraud, S. et al. (2018). *Web accessibility: Filtering redundant and irrelevant
  information improves website usability for blind users.*
  [DOI](https://doi.org/10.1016/j.ijhcs.2017.10.011)
- Gordon-Salant, S., & Friedman, S. A. (2011). *Recognition of rapid speech by
  blind and sighted older adults.*
  [DOI](https://doi.org/10.1044/1092-4388%282010/10-0052%29)
- Guerreiro, J., & Gonçalves, D. (2015). *Faster text-to-speeches: enhancing blind
  people's information scanning with faster concurrent speech.*
  [DOI](https://doi.org/10.1145/2700648.2809840)
- Guerreiro, J., & Gonçalves, D. (2016). *Scanning for Digital Content: How Blind
  and Sighted People Perceive Concurrent Speech.*
  [DOI](https://doi.org/10.1145/2822910)
- Hochheiser, H., & Lazar, J. (2010). *Revisiting breadth vs. depth in menu
  structures for blind users of screen readers.*
  [DOI](https://doi.org/10.1016/j.intcom.2010.02.003)
- Hoskin, E. R. et al. (2024; online 2022). *Effectiveness of technology for
  braille literacy education for children: a systematic review.*
  [DOI](https://doi.org/10.1080/17483107.2022.2070676)
- Lazar, J. et al. (2007). *What Frustrates Screen Reader Users on the Web: A Study
  of 100 Blind Users.* [DOI](https://doi.org/10.1080/10447310709336964)
- Power, C. et al. (2012). *Guidelines are only half of the story: accessibility
  problems encountered by blind users on the web.*
  [DOI](https://doi.org/10.1145/2207676.2207736)
- Russomanno, A., O'Modhrain, S., Gillespie, R. B., & Rodger, M. W. M. (2015).
  *Refreshing Refreshable Braille Displays.*
  [DOI](https://doi.org/10.1109/TOH.2015.2423492)
- Stepien-Bernabe, N. N. et al. (2019). *Impact of presentation mode and technology
  on reading comprehension among blind and sighted individuals.*
  [Open full text](https://pmc.ncbi.nlm.nih.gov/articles/PMC6493670/)
- Valentini-Botinhao, C. et al. (2015). *Intelligibility of time-compressed
  synthetic speech: Compression method and speaking style.*
  [DOI](https://doi.org/10.1016/j.specom.2015.09.002)
- Watanabe, T. (2009). *Experimental evaluation of usability and accessibility of
  heading elements.* [DOI](https://doi.org/10.1080/17483100902903283)
- WebAIM (2024). *Screen Reader User Survey #10.*
  [Survey results](https://webaim.org/projects/screenreadersurvey10/)

### Structure, complex content, and standards

- Granquist, C. et al. (2018). *How People with Low Vision Achieve Magnification
  in Digital Reading.*
  [DOI](https://doi.org/10.1097/OPX.0000000000001261)
- Frankel, L. et al. (2017). *Expanding Audio Access to Mathematics Expressions by
  Students With Visual Impairments via MathML.*
  [DOI](https://doi.org/10.1002/ets2.12132)
- Klingenberg, O. G. et al. (2020). *Digital learning in mathematics for students
  with severe visual impairment: A systematic review.*
  [DOI](https://doi.org/10.1177/0264619619876975)
- Kim, N. W. et al. (2023). *Beyond Alternative Text and Tables: Comparative
  Analysis of Visualization Tools and Accessibility Methods.*
  [DOI](https://doi.org/10.1111/cgf.14833)
- Loman, N. L., & Mayer, R. E. (1983). *Signaling techniques that increase the
  understandability of expository prose.*
  [DOI](https://doi.org/10.1037/0022-0663.75.3.402)
- Bogaerds-Hazenberg, S. T. M. et al. (2021). *A meta-analysis on the effects of
  text structure instruction on reading comprehension in the upper elementary
  grades.*
  [DOI](https://doi.org/10.1002/rrq.311)
- Tang, M., Manduchi, R., Chung, S., & Prado, R. (2023). *Screen Magnification for
  Readers with Low Vision: A Study on Usability and Performance.*
  [DOI](https://doi.org/10.1145/3597638.3608383)
- Williams, K. et al. (2019). *Find and Seek: Assessing the Impact of Table
  Navigation on Information Look-up with a Screen Reader.*
  [DOI](https://doi.org/10.1145/3342282)
- World Wide Web Consortium. [WCAG 2.2](https://www.w3.org/TR/WCAG22/),
  [page structure](https://www.w3.org/WAI/tutorials/page-structure/),
  [tables](https://www.w3.org/WAI/tutorials/tables/),
  [MathML Core](https://www.w3.org/TR/mathml-core/), and
  [MathML 4 Working Draft](https://www.w3.org/TR/mathml4/), and
  [SSML 1.1](https://www.w3.org/TR/speech-synthesis11/).
- Zong, J. et al. (2022). *Rich Screen Reader Experiences for Accessible Data
  Visualization.* [DOI](https://doi.org/10.1111/cgf.14519)

### Broader information-rate context

- Coupé, C. et al. (2019). *Different languages, similar encoding efficiency:
  Comparable information rates across the human communicative niche.*
  [DOI](https://doi.org/10.1126/sciadv.aaw2594)
- Zheng, J., & Meister, M. (2025). *The unbearable slowness of being: Why do we
  live at 10 bits/s?* [Open full text](https://pmc.ncbi.nlm.nih.gov/articles/PMC11758279/)

---

## 19. Final synthesis

Skim began from a powerful experiential observation: on a distracting device,
moving oneself through text is work in addition to understanding it. A machine can
carry the cadence. The literature does not invalidate that observation. It defines
the conditions under which the gift remains a gift.

The machine cannot carry semantic integration at arbitrary speed. It cannot know
from WPM whether attention was present. It cannot replace the eye's preview and
regressions without providing another recovery system. It cannot turn a linear
voice into accessible reading while discarding headings, tables, equations, and
Braille. It cannot make an immediate generated question prove durable
understanding.

But the current product is unusually well positioned to respond. It already has a
canonical word ledger, deterministic linguistic pacing, conservative phrase
projection, semantic sentence navigation, Threadline, eased resume, synchronized
narration, audio/text cursor separation, local persistence, and a newly implemented
PDF model that can type complex blocks and retain best available provenance, often
through explicit placeholders. The next architectural decision is how to connect
those pieces through a source-neutral approved-reading projection above
source-specific import and proofing, then make all three transports equally
controllable and accessible.

The durable product doctrine should therefore become:

> **The instrument supplies cadence; the semantic spine preserves agency.**

In the target architecture, Focus can remain radical and minimal because Inspect
is one action away. Follow can remain fluid because every spoken moment maps back
to a stable reading coordinate and the best available provenance; aligned Source
Lens access during Follow still has to be built. VoiceOver and Braille can remain
expert tools because the app exposes real structure instead of competing with
them. Scan can be fast because its omissions are explicit. A check can build
calibration because it no longer pretends to be proof.

The research program should now stop asking whether RSVP “works” in the abstract.
It should ask:

1. for this reader,
2. with this source and goal,
3. at this delivered pace,
4. with this amount of structure and recovery,
5. which transport produces the best combination of completion, understanding,
   retention, comfort, and control?

That is a harder question than “how many WPM?” It is also a much more valuable
product.
