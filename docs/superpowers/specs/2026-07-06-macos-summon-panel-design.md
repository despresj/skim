# Skim for Mac — summon panel design

Approved 2026-07-06. Delivers the roadmap's "Native macOS app" item as a
clipboard-first, hotkey-summoned floating panel on the shared `SkimCore`
pipeline. No Catalyst, no web wrapper, no accounts, no sync.

## Form

A background agent app (`LSUIElement`, menu-bar item, no Dock icon). The whole
product is one ritual: **copy anywhere → ⌥Space → hold space → read**.

- **Panel**: a borderless floating `NSPanel` (~680×400) centered on the active
  screen's upper third, Spotlight-style. Appears with a short fade/rise;
  Escape or clicking away dismisses it (position saved). Non-activating so the
  frontmost app keeps its windows; the panel takes key status for the keyboard.
- **Hotkey**: global ⌥Space via Carbon `RegisterEventHotKey` (no Accessibility
  permission). The menu-bar item also summons.
- **Menu bar**: Read Clipboard, Open Captures File, Launch at Login (via
  `SMAppService`), Quit.

## Summon flow (clipboard, zero clicks)

On summon the panel reads `NSPasteboard.general`:

1. Text present, hash matches the loaded session or the most recent active
   read (`TextHash` over cleaned text) → resume where it left off.
2. New text → `ImportedText.sanitize` → `TextCleanup.clean` →
   `Tokenizer.tokenize` → ready state showing title + honest time estimate.
   (This wires the shipped cleanup engine into the Mac import path from day
   one.)
3. Empty / non-text clipboard → calm idle state with up to five recents
   (↑/↓ select, ⏎ load). Text Skim itself copied (copy-sentence) is
   recognized and never re-imported.

## Reading model (keyboard is the body)

Direct port of the hold doctrine — text flows only while the spacebar is
physically held:

| Key | Paused / ready | While held |
|---|---|---|
| space (hold) | read | — release pauses |
| ← | replay sentence (grace window) | same, with `ResumeGlide.landing()` |
| → | skip to next sentence | same |
| ↑ / ↓ | speed band ± (25 WPM grid) | same |
| ⏎ | **capture** current sentence to the captures file | — |
| c | copy current sentence to clipboard | — |
| t | cycle theme | — |
| esc | dismiss panel (position saved) | — |

- Fresh reads open on the `SpeedRamp` gentle curve (300 → configured cruise).
- A real pause resumes through `ResumeGlide` (3 words back, eased pacing).
- Pause reveals a native context strip (`ReadingContext.window`): the prose
  behind in muted ink, the active word on the theme thread, a glimpse ahead.
- The surface stays sacred: pivot-anchored word (`ORP` + `PivotFitSolver`),
  a 2 pt progress hairline, time remaining in the corner, transient speed
  label on change. No permanent chrome, no word counts, no stats.

## Capture — reading that leaves artifacts

The Mac-only goodie: **⏎ while paused appends the current sentence to a plain
Markdown file** (`~/Documents/Skim Captures.md` by default, override via
`skim.captureFile` in defaults):

```markdown
- "The sentence you flicked out." — *First words of the read…*, 2026-07-06
```

Plain text, durable, greppable, Obsidian-ready. Extraction without a
database, a cloud, or a review chore. A quiet "captured" confirmation shows
on the surface; that's all.

The current-sentence string comes from a new pure core helper,
`ReadingContext.sentence(tokens:at:)`, verified in `CoreChecks`.

## Services

The app registers a macOS Service — select text in any app → Services →
**Read in Skim** — for text that was never copied. Same import path as the
clipboard.

## Architecture

New `MacApp/` directory + `SkimMac` target in `project.yml` (macOS 14+),
compiling `Sources/SkimCore` directly like the iPhone target — no forked
reading model, no `import SkimCore`. The iPhone `App/` sources are untouched.

- `main.swift` — `NSApplication` bootstrap, `.accessory` activation policy.
- `AppDelegate` — status item, hotkey, panel lifecycle, services provider,
  launch-at-login.
- `SummonPanel` — key-capable borderless panel; local `NSEvent` monitor while
  key (space repeats filtered; keyUp ends the hold).
- `MacReaderViewModel` — `ReaderState` machine, async playback loop over
  `Pacing`/`SpeedBand`/`SpeedRamp`/`ResumeGlide`, clipboard import, sentence
  nav, capture, persistence.
- `MacReadingView` — SwiftUI surface: idle/ready/reading/paused/completed.
- `MacTheme` — the five palettes (Vermillion, Tide, Moss, Iris, Amber) as
  dark/light pairs following the system appearance; persisted under the same
  `skim.theme` defaults key.
- `CaptureFile` — markdown append.

Persistence is `SkimStore` (unchanged) at
`~/Library/Application Support/Skim/skim.sqlite` — recents, resume cursor,
speed. Position writes on pause, dismiss, quit, and every few seconds while
reading.

## Out of scope (follow-ups)

Comprehension checks on Mac, MP4/GIF export UI, `.txt` file open, settings
surface, App Store packaging. Phrase reading arrives via core when the shared
pipeline ships it.

## Verification

`swift build` + `swift run CoreChecks` green; `xcodegen generate` +
`xcodebuild -scheme SkimMac` green; then a real feel pass: summon over
Safari/Mail, hold-read, flick, capture, dismiss, resume.
