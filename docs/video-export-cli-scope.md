# Video export CLI scope

**Status:** implemented.  
**Target:** macOS command-line executable producing Skim MP4 videos from UTF-8
text.  
**Primary constraint:** the CLI and iPhone app must use the same tokenizer,
timeline, renderer, and encoder implementation. Visual or cadence forks are not
acceptable.

## Outcome

`skim-video` accepts a text file or standard input and
writes the same vertical, silent H.264 MP4 the iPhone app produces:

```sh
skim-video article.txt --output article.mp4 --wpm 400
cat article.txt | skim-video -o article.mp4 --wpm 500
pbpaste | skim-video -o clipboard.mp4 --title "Reading demo"
```

The processing path is:

```text
UTF-8 text
  -> Markdown.strip (inside Tokenizer)
  -> Tokenizer.tokenize
  -> ReadingToken.delayMultiplier
  -> ExportTimeline / Pacing
  -> shared ORP frame renderer
  -> AVAssetWriter sparse samples
  -> silent H.264 MP4
```

This is not a screen recording and does not simulate app gestures. It renders a
deterministic reading artifact from the canonical reading pipeline.

## Shipped foundation

The implementation shares these components:

- `SkimCore.Tokenizer` produces the displayed words and punctuation-aware delay
  multipliers.
- `ExportTimeline` converts those multipliers and WPM into token start times,
  card timing, total duration, and frame-quantized visual changes.
- `ORP` and `PivotFitSolver` provide the locked recognition point and long-word
  fit behavior.
- `VideoExporter` already writes sparse H.264 samples with explicit presentation
  timestamps, back-pressure handling, cancellation, and partial-file cleanup.
- `FrameRenderer` owns the visual identity used by MP4 and GIF export.

`FrameRenderer` and `VideoExporter` now live in `Sources/SkimVideo` and use
CoreGraphics, CoreText, and AVFoundation. The iOS MP4 and GIF paths compile that
same renderer, while the command imports it as the `SkimVideo` package product.

## V1 product contract

### Supported

- macOS 13 or newer;
- UTF-8 file input or stdin;
- MP4 with H.264 video and no audio track;
- the current 9:16 export contract: 1080 x 1920 at 30 fps;
- Skim word tokenization and punctuation/paragraph/number cadence;
- 300–1000 WPM on the existing 25-WPM detents;
- optional title and source credit;
- optional title card, end card, progress bar, and watermark;
- safe overwrite behavior;
- progress on stderr and meaningful process exit status;
- cancellation with partial-output cleanup.

### Deferred

- GIF output;
- Linux or Windows support;
- `ffmpeg` integration;
- alternate codecs, bitrates, frame rates, aspect ratios, or arbitrary sizes;
- audio, narration, music, and audio-session behavior;
- URL fetching, article extraction, PDF parsing, and clipboard polling;
- phrase-mode flags before phrase reading becomes the canonical app pipeline;
- themed export;
- writing MP4 bytes to stdout;
- batch manifests, directories, or parallel render queues;
- a stable JSON automation API.

The shared renderer may continue supporting the app's existing 720p and 540p
internal dimensions. V1 deliberately does not expose them as CLI surface area.

## Command contract

```text
USAGE:
  skim-video [input|-] --output <file.mp4> [options]

ARGUMENTS:
  input                       UTF-8 text file; omit or pass - to read stdin

REQUIRED:
  -o, --output <file.mp4>     Destination MP4

READING:
  --wpm <300...1000>          Reading speed; must be a 25-WPM detent (default 400)

CARDS AND BRANDING:
  --title <text>              Optional title; enables the title card
  --source-credit <text>      Optional title-card source line
  --no-title-card             Suppress the title card even when title is set
  --no-end-card               Suppress the default closing card
  --end-card-text <text>      Override closing copy; \n produces a line break
  --no-progress-bar           Hide reading progress
  --no-watermark              Hide SKIM branding

FILES AND OUTPUT:
  -f, --force                 Atomically replace an existing destination
  -q, --quiet                 Suppress progress and success output
  -h, --help                  Show usage
  --version                   Show CLI version
```

Input defaults to stdin when the positional argument is absent. If stdin is a
terminal and no input file was provided, fail with usage instead of waiting
indefinitely. Literal text belongs on stdin; a separate `--text` flag is omitted
to avoid shell-quoting and argument-length problems.

The command calls `Tokenizer.tokenize` directly, matching the shipped app
exporter. It therefore strips supported Markdown but does not independently run
`TextCleanup`. When the app adopts a canonical cleanup/tokenize/chunk pipeline,
the shared export API and CLI must move to it in the same change.

Titles, credits, and cards do not count toward the minimum. Input must produce at
least `ExportSpec.minimumTokens` reading tokens.

### Output streams and exit status

- Help and version text go to stdout.
- Progress and diagnostics go to stderr so stdout remains automation-safe.
- On success, print the resolved output path to stdout unless `--quiet` is set.
- Exit `0` on success, `2` for usage/validation errors, `1` for input/render/I/O
  failures, and `130` for user cancellation.
- Never emit progress escape sequences when stderr is not a terminal; use sparse
  newline-delimited updates or no progress in that case.

## Architecture

The package adds two targets while preserving `SkimCore` as the pure reading
library:

```text
SkimCore
  Tokenizer, Pacing, ExportTimeline, ORP, PivotFitSolver
      |
      v
SkimVideo
  VideoExportOptions, FrameRenderer, VideoExporter
  CoreGraphics + CoreText + AVFoundation
      |
      +------------------+
      |                  |
      v                  v
iOS app adapter       SkimVideoCLI
ExportSettings        skim-video command
```

Package products and targets:

```swift
.library(name: "SkimVideo", targets: ["SkimVideo"])
.executable(name: "skim-video", targets: ["SkimVideoCLI"])

.target(name: "SkimVideo", dependencies: ["SkimCore"])
.executableTarget(name: "SkimVideoCLI", dependencies: ["SkimVideo"])
```

Package platforms are iOS 17 and macOS 13. The iOS Xcode target compiles source
directories directly rather than linking the package, so `project.yml` includes
`Sources/SkimVideo` alongside `Sources/SkimCore`.

### Shared options

The shared public, UI-free value type is:

```swift
public struct VideoExportOptions: Sendable, Equatable {
    public var wpm: Int
    public var width: Int
    public var height: Int
    public var fps: Int
    public var title: String
    public var sourceCredit: String
    public var endCardText: String
    public var includeTitleCard: Bool
    public var includeEndCard: Bool
    public var includeProgressBar: Bool
    public var includeWatermark: Bool
}
```

Defaults must reproduce the current app export. Validation belongs in
`SkimVideo`, not only in argument parsing, so all callers reject nonpositive
dimensions/FPS, unsupported WPM, empty destinations, and fewer than five tokens.

The iOS-only `ExportSettings` remains the sheet's format/UI model and maps its MP4
fields into `VideoExportOptions`. GIF settings stay in the app for V1.

### Shared renderer

`FrameRenderer` uses CoreGraphics and CoreText to:

- accept an explicit `CGContext`; do not depend on a process-global UIKit context;
- represent colors as `CGColor`;
- use CoreText for run measurement, system-font selection, kerning, line layout,
  and drawing;
- use `CGPath` for rounded progress geometry;
- retain the 1080-wide reference layout and uniform scale;
- retain the current palette, ORP split, pivot lock, fit solver, title/source/end
  card layout, progress, and watermark;
- keep one coordinate convention and make callers responsible only for creating
  correctly oriented buffers.

Do not maintain separate UIKit and AppKit renderers. Two renderers would make the
CLI visually similar but not equivalent and would double every future export
change. The iOS MP4 and GIF paths must adopt the shared renderer in the same
change.

System font rasterization may vary slightly by OS release, so byte-identical MP4
files across OS versions are not a contract. Token sequence, timing, geometry,
palette values, and same-host rendering are the contract.

### Shared exporter

Expose one public asynchronous API:

```swift
public enum VideoExporter {
    public static func export(
        text: String,
        options: VideoExportOptions,
        to destination: URL,
        overwrite: Bool = false,
        onProgress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> VideoExportResult
}
```

`VideoExportResult` reports the final URL, token count, and timeline
duration. The exporter owns tokenization, timeline creation, rendering, encoding,
and output transaction semantics. This prevents the CLI and app from assembling
slightly different pipelines.

Write to a unique sibling partial file and move it into place only after
`AVAssetWriter` finishes successfully. With `overwrite == true`, preserve the old
destination until the replacement is complete. Cancellation or failure removes
only the partial file. Never remove an existing destination at render start.

Retain the current sparse-sample design: render only frames where
`ExportPhase` changes and use presentation timestamps plus an explicit session end
time to hold static images. This is the mechanism that preserves Skim cadence
without encoding a duplicate 1080p buffer for every nominal frame.

### Argument parsing

The command uses Swift Argument Parser for conventional help, validation,
stdin/file handling, and exit behavior. The package pins version 1.8.2 exactly;
the iOS app target does not depend on it.

If zero external dependencies becomes a hard constraint, a hand-written parser
is acceptable only with equivalent parsing and error fixtures. That alternative
does not change the `SkimVideo` API.

## Failure behavior

| Condition | Required result |
|---|---|
| Missing input in an interactive terminal | Usage error; do not wait forever |
| Unreadable file or invalid UTF-8 | Clear input error; no output created |
| Empty/Markdown-only/fewer than five tokens | Report actual token count; no output created |
| WPM outside range or off the 25-WPM grid | Validation error before rendering |
| Destination exists without `--force` | Refuse without touching it |
| Destination exists with `--force` | Keep it intact until the new MP4 succeeds, then replace atomically |
| Destination directory missing/unwritable | Fail before expensive rendering |
| Encoder setup or append failure | Remove partial file; keep prior destination |
| Ctrl-C | Cancel the task, stop the writer, remove partial output, exit 130 |
| Broken progress consumer | Rendering must not fail merely because stderr output fails |

Invalid UTF-8 must fail rather than use replacement characters. A CLI is commonly
used in automation, where silent input mutation is harder to discover than an
explicit failure. This is intentionally stricter than the current lenient iOS
file-import path.

## Verification

### Pure contract checks

Extend `CoreChecks` for any new option-to-timeline logic that remains in
`SkimCore`. For identical text and WPM, app and CLI preparation must produce:

- identical token text, indices, boundaries, and delay multipliers;
- identical token starts and durations;
- identical title/reading/end phase boundaries;
- identical `visualChangeFrames`;
- a total duration within one nominal frame of the written asset.

### Apple-framework export checks

The macOS `VideoChecks` executable verifies `SkimVideo` by:

- render a fixed five-word fixture to a temporary destination;
- inspect the asset with AVFoundation;
- assert H.264 video, 1080 x 1920 display dimensions, 30 fps contract, and no
  audio track;
- assert duration within `1 / fps` of `ExportTimeline.totalDuration`;
- assert the sparse sample timestamps match phase-change frames;
- verify title-card on/off and end-card on/off durations;
- verify cancellation and encoder failures remove partial files;
- verify overwrite success and failure preserve the correct destination;
- render representative short, long, punctuation-heavy, numeric, Unicode, and
  extremely long-token fixtures.

### CLI integration checks

- file input and equivalent stdin produce matching timelines and valid assets;
- default WPM is 400;
- all flags map to the shared options exactly;
- help/version and stdout/stderr separation are stable;
- invalid input, token minimum, WPM validation, collisions, `--force`, quiet
  output, and Ctrl-C return the documented status;
- paths containing spaces and Unicode work;
- a failed render never leaves a destination that looks complete.

### Visual parity gate

Before deleting the UIKit renderer, capture reference frames for title, ordinary
word, long word, punctuation, maximum progress, and end card. Compare the shared
renderer at 1080p and the GIF sizes. Allow a small rasterization tolerance but no
layout, pivot, palette, copy, or visibility drift. Perform one real app MP4 and
GIF export after the migration.

Required verification commands:

```sh
swift build
swift run CoreChecks
swift run VideoChecks
swift run skim-video --help
xcodebuild -project Skim.xcodeproj -scheme Skim \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' build
```

## Implemented sequence

1. Added `VideoExportOptions` without changing app-facing settings.
2. Ported `FrameRenderer` to CoreGraphics/CoreText and switched iOS MP4/GIF
   callers to it.
3. Moved `VideoExporter` into `Sources/SkimVideo`, added explicit destinations and
   transactional replacement semantics, and added asset-level checks.
4. Mapped app `ExportSettings` to shared MP4 options.
5. Added the `skim-video` executable, parser, stdin/file handling, progress,
   signal cancellation, and command verification.
6. Added build and usage examples to the root README.

The migration kept app export usable without landing a duplicated macOS renderer
or encoder as an intermediate public path.

## Remaining risks

- CoreText measurement can differ slightly from UIKit; renderer migration and
  visual comparison are the largest uncertainty.
- Swift concurrency and `AVAssetWriter` cancellation must not race finalization or
  remove a previously valid destination.
- The iOS project and Swift Package compile shared sources differently today;
  both build paths must remain green.
- Phrase reading and production cleanup will change the canonical pipeline. The
  CLI must consume that shared pipeline rather than freeze today's word-only path.

The smallest credible release is therefore not “wrap `VideoExporter` in `main`.”
It is one shared Apple-platform video library plus a thin macOS command. That is
the boundary that guarantees the CLI actually means “Skim tokenizer and Skim
cadence.”
