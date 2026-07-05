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
- local themes, MP4/GIF export, and optional BYOK comprehension checks;
- deterministic tokenizer boundaries and the core text-cleanup engine.

## Now — finish the reading pipeline

1. **Wire text cleanup into imports.** Run the shipped cleanup engine after
   Markdown stripping and before tokenization, then verify real pasted content.
2. **Ship phrase reading.** Specify deterministic phrase chunking, implement it
   in core, preserve word-based progress and persistence, and adopt it in the
   reader and exporters.
3. **Validate the feel on iPhone.** Test news, email, fiction, and code-adjacent
   text on a physical device; tune rhythm and phrase fallback without adding
   user-facing knobs.

## Next — teach and expand the instrument

4. **First-read lesson.** Offer a short bundled sample that teaches hold, slide,
   replay, and paused context through the reading experience itself.
5. **Native macOS app.** Build a first-class SwiftUI macOS target on the shared
   `SkimCore` pipeline. The first release should support clipboard/paste and text
   file input, keyboard-first playback and navigation, native menus and windows,
   local recents/resume, themes, and comprehension checks. It should not depend
   on accounts or cloud sync, and it should not be a Catalyst or web wrapper.

The macOS target begins after the shared phrase-reading pipeline settles, so the
iPhone and Mac do not fork the core reading model.

## Later — evaluate after the Mac release

- native iOS Share extension;
- PDF and Safari article extraction;
- themed MP4/GIF export;
- alternate themed app icons.

## Not planned

Accounts, cloud sync, streaks, leaderboards, reading goals, AI summaries, social
feeds, and broad settings expansion conflict with the product direction.

## Shipping rule

Each phase must keep `swift build` and `swift run CoreChecks` green, pass the
relevant platform build, and receive real-device interaction testing before the
next phase starts.
