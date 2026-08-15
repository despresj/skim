# Skim documentation

Start with these documents:

- [`ROADMAP.md`](ROADMAP.md) — the only product backlog and delivery sequence;
- [`skim-product-philosophy.md`](skim-product-philosophy.md) — the product
  principles used to accept or reject work;
- [`../README.md`](../README.md) — current capabilities, architecture, and build
  instructions.

## Implementation references

- [`reading-state-usability-audit.md`](reading-state-usability-audit.md) —
  interruption, persistence, restoration, and session-replacement audit;
- [`text-cleanup-spec.md`](text-cleanup-spec.md) — deterministic cleanup rules
  and the remaining reader-pipeline integration;
- [`tokenizer-spec.md`](tokenizer-spec.md) — shipped tokenizer and boundary
  contract;
- [`phrase-chunking-spec.md`](phrase-chunking-spec.md) — deterministic phrase
  grouping over word tokens (core shipped; reader adoption pending);
- [`video-export-cli-scope.md`](video-export-cli-scope.md) — shipped macOS CLI
  and shared video-export architecture;
- [`shortcuts.md`](shortcuts.md) — iOS Shortcut and deep-link setup.

These documents define how committed work behaves. They do not add backlog.

## Proposed interaction specs

- [`read-aloud-follow-along-spec.md`](read-aloud-follow-along-spec.md) — focused
  full-text narration mode and forgiving progress seek behavior.

## Historical context

- [`trance-pass-spec.md`](trance-pass-spec.md) — the roadmap that led to the
  current reading-pipeline work;
- [`superpowers/`](superpowers/README.md) — shipped and superseded design plans;
- [`../rsvp_casual_reader_spec.md`](../rsvp_casual_reader_spec.md) — original
  iPhone product brief;
- [`full-surface-and-themes-spec.md`](full-surface-and-themes-spec.md) — shipped
  surface and theme rationale.

When documents disagree, shipped code and checks win, followed by `ROADMAP.md`,
the relevant implementation spec, and the product philosophy.

Keep planning simple: add commitments only to `ROADMAP.md`, link a focused spec
when implementation needs one, and move completed plans into historical context.
