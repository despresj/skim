# Skim documentation

Start with these documents:

- [`ROADMAP.md`](ROADMAP.md) — the only product backlog and delivery sequence;
- [`skim-product-philosophy.md`](skim-product-philosophy.md) — the product
  principles used to accept or reject work;
- [`../README.md`](../README.md) — current capabilities, architecture, and build
  instructions.

## Research syntheses

- [`human-information-intake-research-report.md`](human-information-intake-research-report.md)
  — integrated review of RSVP, screen readers, narration, multimodal
  comprehension, accessibility, software implications, and the proposed research
  program;
- [`rsvp-literature-review.md`](rsvp-literature-review.md) — study-by-study RSVP
  review with 50 verified sources and a companion
  [`CSL-JSON bibliography`](rsvp-literature-review.json);
- [`research-review.md`](research-review.md) — earlier internal product-gap audit;
  use the integrated report and shipped code for current evidence and status.

## Implementation references

- [`pdf-import-proofing-spec.md`](pdf-import-proofing-spec.md) — local-first PDF
  extraction, revisable side-by-side Proof, sectioning, recovery, and reader
  Source Lens;
- [`reading-state-usability-audit.md`](reading-state-usability-audit.md) —
  interruption, persistence, restoration, and session-replacement audit;
- [`text-cleanup-spec.md`](text-cleanup-spec.md) — shipped deterministic cleanup
  rules and reader-pipeline integration;
- [`tokenizer-spec.md`](tokenizer-spec.md) — shipped tokenizer and boundary
  contract;
- [`phrase-chunking-spec.md`](phrase-chunking-spec.md) — deterministic phrase
  grouping over word tokens (shipped as an opt-in iPhone reader mode);
- [`read-aloud-follow-along-spec.md`](read-aloud-follow-along-spec.md) — shipped
  full-text narration mode and forgiving progress seek behavior;
- [`video-export-cli-scope.md`](video-export-cli-scope.md) — shipped macOS CLI
  and shared video-export architecture;
- [`shortcuts.md`](shortcuts.md) — iOS Shortcut and deep-link setup.
- [`offline-document-audio.md`](offline-document-audio.md) — persistent
  normalized text, resumable speech chunks, proxy configuration, offline
  playback (hidden in Release builds without a proxy; see the release record);
- [`release-1.0.md`](release-1.0.md) — 1.0 feature inventory, user stories,
  pre-release bug pass, and release checklist.

These documents define how committed work behaves. They do not add backlog.

## Historical context

- [`trance-pass-spec.md`](trance-pass-spec.md) — the roadmap that led to the
  current reading-pipeline work;
- [`superpowers/`](superpowers/README.md) — shipped and superseded design plans;
- [`rsvp_casual_reader_spec.md`](rsvp_casual_reader_spec.md) — original
  iPhone product brief;
- [`full-surface-and-themes-spec.md`](full-surface-and-themes-spec.md) — shipped
  surface and theme rationale.

When documents disagree, shipped code and checks win, followed by `ROADMAP.md`,
the relevant implementation spec, and the product philosophy.

Keep planning simple: add commitments only to `ROADMAP.md`, link a focused spec
when implementation needs one, and move completed plans into historical context.
