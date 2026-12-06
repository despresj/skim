# Skim

Skim is a clipboard-first reading instrument for iPhone, iPad, and Mac. It delivers
text at a controlled cadence so the reader can focus on comprehension instead
of scrolling and self-pacing.

Copy or import text, then hold anywhere to read, or tap for hands-free Cruise
(tap again to pause). While holding, slide vertically to change speed or
sideways to move your place; release to return to the surrounding prose.

## Current capabilities

- Clipboard and manual text input.
- `skim://read` deep links and plain-text file imports.
- Local-first PDF import from Files or a direct public HTTPS link, with
  PDFKit-first extraction, on-device Vision OCR fallback, reopenable side-by-side
  Proof, section review, and source-linked reading. OCR needs no account or API
  key.
- ORP-anchored word display with punctuation, long-word, number, and paragraph
  pacing, plus native TeX-quality rendering for inline/display LaTeX.
- Hold-to-read, Cruise, whole-surface speed steering, and sentence navigation.
- Paused Threadline context, progress scrubbing, remaining-time estimates, and
  eased resume behavior.
- Local recents, resume positions, completion review, and an ideas scratchpad.
- Five system-aware color themes.
- MP4 and GIF export.
- A macOS `skim-video` command for rendering Markdown or plain text as the same
  1080×1920 Skim-paced MP4.
- Optional phrase reading, BYOK OpenAI comprehension checks, and a full-text Read
  Aloud mode with word-synchronized tracking, forgiving browse/seek behavior, a
  slim play/pause/rate/10-second-replay instrument, interruption-safe background
  playback, and matching controls on the Lock Screen or in Control Center.
  Generated MP3s and word timings are cached locally with a 250 MB / 30-day LRU
  policy.
- Imported PDFs can also generate a document-owned offline audiobook once,
  resume interrupted generation at the first missing semantic chunk, and play
  the verified local playlist with podcast-style controls after relaunch or in
  airplane mode. Unlike Read Aloud cache entries, these assets are never evicted
  automatically; the user removes them from the document menu Generation needs
  a configured speech proxy in Release builds, so the control is hidden there
  until one exists ([release record](docs/release-1.0.md)).
- A native macOS summon panel (⌥Space): clipboard and Services-menu import,
  hold-space reading, sentence capture to a plain Markdown file, recents,
  resume, and the same five themes.

The current delivery order is maintained in
[docs/ROADMAP.md](docs/ROADMAP.md).

## Repository layout

```text
App/                  SwiftUI application, UIKit bridges, export, and services
MacApp/               macOS summon-panel app (AppKit shell + SwiftUI surface)
Sources/SkimCore/     Pure reading, persistence, and comprehension logic
Sources/CoreChecks/   Dependency-free core verification executable
Sources/SkimVideo/    Shared CoreText renderer and AVFoundation MP4 exporter
Sources/SkimVideoCLI/ macOS skim-video command
Sources/VideoChecks/  AVFoundation export verification executable
docs/                 Active documentation and historical design records
Package.swift         SwiftPM manifest for core, video library, checks, and CLI
project.yml           XcodeGen definition for the iOS and macOS applications
```

The iOS target compiles `App/`, `Sources/SkimCore/`, and `Sources/SkimVideo/`
into one module; the macOS target compiles `MacApp/` and `Sources/SkimCore/`
the same way, so neither platform imports the core as a framework and the
reading model cannot fork. SwiftPM builds the same core and video
implementation for the macOS CLI.

## Documentation

Start with [docs/README.md](docs/README.md), or go directly to the
[roadmap](docs/ROADMAP.md).

The implemented PDF workflow is documented in
[pdf-import-proofing-spec.md](docs/pdf-import-proofing-spec.md).

The persistent audiobook pipeline, safe production proxy contract, local
configuration, and airplane-mode check are documented in
[offline-document-audio.md](docs/offline-document-audio.md).

The original [rsvp_casual_reader_spec.md](docs/rsvp_casual_reader_spec.md) is retained
as historical product context; it is no longer the implementation authority.

## Verify the core

```sh
swift build
swift run CoreChecks
```

`CoreChecks` is the repository's dependency-free assertion suite. Add matching
checks whenever core behavior changes.

## Render a video from Markdown

Build the command, then give it a Markdown/text file and output path:

```sh
swift build -c release --product skim-video
.build/release/skim-video article.md -o article.mp4 --wpm 400
```

It also accepts stdin:

```sh
pbpaste | .build/release/skim-video -o clipboard.mp4 --title "Reading demo"
```

The output is a silent 1080×1920 H.264 MP4 at 30 fps using Skim's real Markdown
stripping, tokenizer, punctuation-aware cadence, ORP pivot, cards, progress, and
watermark. Run `.build/release/skim-video --help` for card and branding options.

Verify the Apple-framework exporter with:

```sh
swift run VideoChecks
```

## Build the iOS app

Requires Xcode and XcodeGen:

```sh
brew install xcodegen   # if needed
xcodegen generate
xcodebuild -project Skim.xcodeproj -scheme Skim \
  -destination 'generic/platform=iOS Simulator' build
```

Or open the generated project:

```sh
open Skim.xcodeproj
```

`Skim.xcodeproj` is generated and ignored. Edit `project.yml`, not the project
file.

Set `SKIM_SAMPLE` in the launch environment to preload text during development.

## Build and run the Mac app

```sh
xcodegen generate
xcodebuild -project Skim.xcodeproj -scheme SkimMac build
open ~/Library/Developer/Xcode/DerivedData/Skim-*/Build/Products/Debug/Skim.app
```

Skim for Mac is a menu-bar agent (no Dock icon). Copy text anywhere and press
⌥Space; hold space to read, arrows to steer, ⏎ to capture the current sentence
into `~/Documents/Skim Captures.md` (point the `skim.captureFile` default at a
vault note to capture there instead), Esc to dismiss. "Read in Skim" also
appears in every app's Services menu for selected text.

## Deploy to a paired iPhone

After a green build:

```sh
scripts/deploy-device.sh
```

The script regenerates the project, builds, installs, and launches only if the
device build succeeds. Over SSH, the login keychain may need to be unlocked
before code signing:

```sh
security unlock-keychain ~/Library/Keychains/login.keychain-db
```

List paired devices with `xcrun devicectl list devices`.
