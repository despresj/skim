# Skim 1.0 — release readiness

Status record for the first App Store release of the iPhone/iPad app. It
inventories what ships, the user stories each feature must satisfy, the bugs
found in the pre-release pass, and the remaining release checklist. It adds no
backlog: commitments stay in [`ROADMAP.md`](ROADMAP.md).

Branch: `release/1.0` (integrates `feature/pdf-import-proofing` and reconciles
`origin/main`; every other local branch was already merged into `main`).

## Features and user stories

Status key: **T** covered by an automated check (CoreChecks / XCTest / XCUITest),
**D** needs the physical-device pass, **—** not verified in this pass.

### 1. Getting text in

| Story | Status |
| --- | --- |
| As a reader, I copy text anywhere, open Skim, and it offers that text so I can start in one gesture. | D |
| As a reader, I paste or type text manually when the clipboard holds something else. | D |
| As a Shortcuts user, I send text with a `skim://read?text=` link and it opens ready to read. | T (deep-link parsing) / D |
| As a reader, I open a `.txt` file from Files or the share sheet and read it. | T / D |
| As a reader, pasted Markdown, URLs, citations, and boilerplate are cleaned before I read, and what I resume is the cleaned text. | T (CoreChecks: TextCleanup, Markdown, Tokenizer) |
| As a reader with an active read, new inbound content never silently replaces it. | **Open** — roadmap item 1; see B4 |

### 2. Reading (the instrument)

| Story | Status |
| --- | --- |
| As a reader, I press and hold anywhere to read; releasing pauses immediately and never starts Cruise. | T (`TapGestureUITests`) / D |
| As a reader, a single or double tap starts hands-free Cruise, and a tap while cruising pauses it. | T (`TapGestureUITests`) / D — see G1 |
| As a reader, while holding I slide up/down to change speed (300–1000 WPM in one stroke) and keep reading. | T (`testPressAndSlideUpReadsWhileChangingSpeed`) / D |
| As a reader, while holding I slide sideways to move my place word by word; resting reads again, lifting pauses. | T (`testHoldAndSlideSidewaysScrubsPosition`) / D |
| As a reader, each word is anchored at its optimal recognition point, with natural pauses at punctuation, long words, numbers, and paragraphs. | T (ORP, Pacing) |
| As a reader of technical text, inline and display LaTeX is typeset, not spelled out. | T / D |
| As a reader, I can opt into phrase reading without changing total time or progress semantics. | T (PhraseChunker) / D |

### 3. Pausing, context, and returning

| Story | Status |
| --- | --- |
| As a paused reader, I see the surrounding prose (Threadline) with my place marked, and can scroll it natively. | T (iPad layout UI test) / D |
| As a reader, I scrub progress and see time remaining. | D |
| As a returning reader, I resume where I left off, re-entering at the sentence start with an eased ramp. | T (ResumeGlide, SentenceNavigation) |
| As a reader, recents and pinned reads are kept locally and survive relaunch. | T (`ReadPinningUITests`) |
| As a reader finishing a text, I get a calm completion review and an ideas scratchpad. | D |

### 4. PDF import (local-first)

| Story | Status |
| --- | --- |
| As a reader, I import a PDF from Files or a public HTTPS link; nothing leaves the device for extraction. | T (PDFImportService, download-security suites) |
| As a reader of scanned PDFs, on-device OCR recovers text without an account or key. | T (image-only/mixed fixtures) |
| As a reader, I proof the extracted text side by side with the source, edit it, and the edit is durable. | T / D — see B6 |
| As a reader, I review, rename, merge, or exclude sections before reading. | T / D |
| As a paused PDF reader, Source Lens shows the page my word came from. | T / D — see B5 |
| As a reader, an interrupted import offers recovery instead of losing work. | T |

### 5. Listening

| Story | Status |
| --- | --- |
| As a reader with my own OpenAI key, Read Aloud narrates the full text with a synchronized word tracker and Lock Screen controls. | T (provider + UI fixtures) / D (real narration) |
| As a PDF reader, I can generate a document audiobook once and play it offline. | **Hidden in Release** unless a speech proxy is configured — see Decision D1 |

### 6. Comprehension and export

| Story | Status |
| --- | --- |
| As a reader with my own key, I can take a short grounded comprehension check after a read; it is never punitive. | T (Comprehension core) / D |
| As a reader, I export a read as MP4 or GIF that matches on-device pacing. | T (VideoChecks) / D |
| As a Mac user, `skim-video` renders Markdown or text into the same paced MP4. | T |

### 7. Appearance and comfort

| Story | Status |
| --- | --- |
| As a reader, I choose one of five system-aware themes. | D |
| As a reader, I adjust focus word size, text size, and line spacing. | D |
| As a left-handed reader, the gauge and steering mirror to my hand. | T (ReaderGestures both hands) / D |
| As an iPad reader, the layout stays readable in every orientation and multitasking size. | T (iPad UI tests, iPad destination) |

### Out of scope for 1.0

macOS summon panel (separate target, separate release), Share extension,
Safari extraction, accounts, sync, streaks, or speed gamification.

## Pre-release bug pass

"Reproduced" means a failing automated check was observed before the fix.

| # | Bug | Evidence | Status |
| --- | --- | --- | --- |
| B1 | An unhurried single tap (~180 ms) at rest starts a precision read: start haptic, state flips to paused. | Failing XCUITest at the old 0.12 s boundary. | **Fixed** — shared `ReaderGestures.holdToReadDelay` = 0.22 s. Since G1 such a tap starts Cruise (`testUnhurriedSingleTapAtRestStartsCruise`). |
| B2 | Same on the paused Threadline band (UIKit long-press at 0.12 s). | Failing XCUITest with the old value restored. | **Fixed** — band uses the shared boundary. |
| B9 | A hold on the paused Threadline band never paused on release: the hold left `.paused`, the band unmounted mid-press, and its long-press `.ended` never arrived, so words streamed with no finger down. | `testPausedBandHoldReadsAndNeverStartsCruise` failed on `main` (7186cf4); simulator log showed `.began` with no `.ended`. | **Fixed** — the band stays mounted until a hold that began in it lifts. |
| B3 | A double tap whose second tap runs long can fail to start Cruise: the hold fires first, `toggleCruise` sees `.precisionHeld` (no-op), release pauses. | Code path confirmed; XCUITest cannot synthesize a slow double tap on iOS. | **Fixed** — surface and band both end the accidental hold before toggling. Confirm on device. |
| B4 | With a read paused behind the PDF cover, a `skim://read` link replaces that read and starts cruising unseen. | Code review #4 (not re-run here). | **Open** — roadmap item 1. |
| B5 | Source Lens / "read from here" resolves the first words after a stripped Markdown marker (e.g. "1. Introduction") to the previous block. | `PDFSourceLensOffsetTests` (XCTExpectFailure). | **Known issue for 1.0** — needs a stripped-to-raw offset map; see the test's header. |
| B6 | Proof text edits publish before the 280 ms debounced save; `beginNewSession` drops a pending save. | Code review #11 (not re-run here). | **Open**. |
| B7 | One duplicate `read_items.section_id` row crashes every launch (`Dictionary(uniqueKeysWithValues:)`). | CoreChecks trapped: `Fatal error: Duplicate values for key: 'dup-section'`. | **Fixed** — newest read wins at all three call sites; CoreChecks guard. |
| B8 | Document audio: lock-screen controls shared with Read Aloud, no interruption handling, remove/generate race (review #8–#10). | Code review. | **Not reachable in Release** (D1); fix before enabling. |

### Test-suite maintenance in this pass

- `ReadAloudUITests.testReadAloudIsKeyGatedAndTracksTimedAudio` raced XCUI's
  ~1 s polling against a 2 s fixture word; fixture words now last 3 s.
- `ReadAloudUITests.testThreadlineViewportFollowsNarratedCursor` failed on iPad
  before this pass too (the 160-word sample fits the iPad viewport, so nothing
  scrolls); it now runs on iPhone only. Follow-up: idiom-sized iPad sample.
- Adding any `@State` to `ReadingView` measurably kept the app from idling
  during narration (bisected); gesture bookkeeping lives on the view model as
  `@ObservationIgnored` instead.

### Decisions

- **G1 — Gesture contract (Joe, 2026-12-05).** Tap or double tap toggles Cruise;
  hold reads only while held; a held slide steers speed (vertical) and position
  (horizontal, word-by-word scrub, replacing the sentence flick). A press that
  read or steered never also resolves as a tap. Note: `skim-product-philosophy.md`
  §1 and §3 still describe the sideways *flick* as the recovery gesture; that
  text needs Joe's update or the scrub needs a sentence snap.

- **D1 — Document audio in Release.** `offline-document-audio.md` requires a
  developer-run speech proxy, which `CLAUDE.md` rules out. Release builds now
  hide "Generate Audio" unless `SKIM_SPEECH_PROXY_URL` is configured; Debug keeps
  the BYOK path. To ship it later, either make Release BYOK like Read Aloud
  (recommended; consistent with the product fence) or deploy the proxy.

## Verification (2026-12-05, `release/1.0`)

| Check | Result |
| --- | --- |
| `swift build` + `swift run CoreChecks` | all checks passed |
| `xcodebuild -scheme SkimMac build` | succeeded |
| iOS Release build (`generic/platform=iOS`, unsigned) | succeeded |
| iPhone 17 Pro simulator, iOS 26.1 — unit | 88 run, 6 skipped (local-only corpus), 0 failed |
| iPhone 17 Pro simulator — UI | 29 run, 8 skipped (iPad-only / device-only), 0 failed (after G1/B9) |
| iPad Air 13" simulator — UI | 29 run, 3 skipped, 0 failed (after G1/B9) |
| Physical iPhone / iPad | **not yet** — required before submission |

## Release checklist

- [x] Version 1.0 (build 1) driven from `project.yml`; Info.plist no longer
      hard-codes a mismatched version.
- [x] `ITSAppUsesNonExemptEncryption = NO` (HTTPS via URLSession only).
- [x] Privacy manifest declares required-reason APIs: UserDefaults (CA92.1),
      file timestamps (C617.1, Read Aloud cache LRU), system boot time
      (35F9.1, Threadline scroll settle).
- [x] Third-party PDF corpus kept out of the public repo; parse suite skips
      without it.
- [x] Release build offers no control that needs a developer-owned backend.
- [ ] Physical-device pass on iPhone and iPad (gesture, pacing, haptics,
      PDF import, Read Aloud) — required by the shipping rule.
- [ ] App Store Connect: app record, screenshots (6.9" iPhone, 13" iPad),
      description, keywords, support URL, privacy policy URL, age rating.
- [ ] App Privacy questionnaire: "Other user content", not linked, not
      tracking, app functionality (BYOK requests go from the device to OpenAI
      only when the reader adds their own key).
- [ ] Archive with the Release configuration and upload via Xcode Organizer or
      `xcodebuild -exportArchive`; TestFlight internal round before review.
