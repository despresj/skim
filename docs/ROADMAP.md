# Skim roadmap

This is the only product backlog for Skim. Detailed specs explain implementation;
historical plans record decisions; neither creates roadmap commitments.

## Direction

Skim is a calm reading instrument that supplies cadence so the reader can focus
on comprehension. Work is prioritized by one test: does it hand attention back
to the reader without adding configuration or performance anxiety?

## Shipped foundation

- iPhone reading from clipboard, pasted text, deep links, and text files;
- hold-to-read and hands-free Cruise with gesture-driven speed and navigation;
- paused context, progress, time remaining, recents, resume, and review;
- local themes, MP4/GIF export, native LaTeX typesetting, optional BYOK
  comprehension checks, and BYOK read-aloud narration with a synchronized
  paused word tracker, slim play/pause/rate/10-second-replay controls, and
  interruption-safe system playback through the Lock Screen and Control Center;
- macOS `skim-video` Markdown/text-to-MP4 command using the shared exporter;
- deterministic tokenizer boundaries and the core text-cleanup engine;
- local-first PDF import on iPhone and iPad: Files or direct HTTPS input,
  PDFKit-first extraction with on-device Vision OCR fallback, source-linked
  reopenable Proof, editable sections, revision-safe progress, recovery, and
  reader Source Lens
  ([implementation contract](pdf-import-proofing-spec.md));
- the macOS summon panel (⌥Space): clipboard and Services import through the
  cleanup engine, hold-space reading, sentence capture to plain Markdown,
  recents/resume, and themes on the shared core
  ([design](superpowers/specs/2026-07-06-macos-summon-panel-design.md)).

## Now — finish the reading pipeline

1. **Protect reading state across interruption and migration.** Close the gaps in
   the [reading-state usability audit](reading-state-usability-audit.md): prevent
   inbound content from silently replacing an active session, persist a canonical
   word anchor plus pipeline identity, add version-safe restoration, and pass the
   physical-device interruption matrix. Preserve the shipped idle-timer and
   background pause/save behavior.
2. **Wire text cleanup into imports.** ✅ Shipped 2026-07-11: both import paths
   (iPhone and Mac) now run Markdown stripping, then the cleanup engine, then
   tokenization; the cleaned text is what's stored and resumed. Remaining: verify
   real pasted content on device.
3. **Ship phrase reading.** ✅ Shipped 2026-07-11 as an *opt-in* toggle on iPhone
   (off by default; see the updated note in
   [`phrase-chunking-spec.md`](phrase-chunking-spec.md)). Display-only grouping
   over the canonical word stream: identical total time, word-based progress and
   persistence untouched, exporters stay word-mode. The default-on decision waits
   for the word-vs-phrase comparison in the literature review's experiment E2.
4. **Validate the feel on iPhone.** Test news, email, fiction, and code-adjacent
   text on a physical device; tune rhythm and phrase fallback without adding
   user-facing knobs. Now also covers: phrase-mode feel, the high-band boundary
   pause floors, and sentence-start re-entry on resume (all shipped 2026-07-11,
   all pending the device pass).

## Next — teach and expand the instrument

5. **First-read lesson.** Offer a short bundled sample that teaches hold, slide,
   replay, and paused context through the reading experience itself.
6. **Finish the macOS app.** The summon panel shipped ahead of schedule on the
   shared word-token pipeline (it inherits phrase reading when core ships it).
   Remaining from the original scope: text-file input, comprehension checks on
   Mac, and a physical feel pass across real reading material. Still no
   accounts, cloud sync, Catalyst, or web wrapper.

## Later — evaluate after the Mac release

- native iOS Share extension;
- Safari article extraction;
- themed MP4/GIF export;
- alternate themed app icons.

## Not planned

Accounts, cloud sync, streaks, leaderboards, reading goals, AI summaries, social
feeds, and broad settings expansion conflict with the product direction.

## Shipping rule

Each phase must keep `swift build` and `swift run CoreChecks` green, pass the
relevant platform build, and receive real-device interaction testing before the
next phase starts.
