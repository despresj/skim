# Reading-state usability audit

**Audit date:** 2026-07-04  
**Scope:** interruption handling, screen wake, progress durability, restoration,
input replacement, overlays, export isolation, and pipeline-change safety.  
**Method:** static inspection of shipped code and existing CoreChecks. Device-only
behaviors are marked unverified until the interruption matrix is run on iPhone.

## Trust rule

Whenever attention is interrupted, Skim pauses, saves the current reading
position, and returns the reader to the same place without silently changing the
document or continuing behind another surface.

This is a release-level usability requirement. A reading instrument that cannot
protect attention and position is not trustworthy, even when its controls are
easy to learn.

## Executive finding

The most visible protections already exist:

- active held reading and Cruise disable the idle timer;
- every inactive/background scene transition pauses active playback and saves;
- foreground return does not automatically resume playback;
- clipboard changes are offered rather than silently loaded;
- export and covering app overlays stop Cruise before covering the reader;
- the app does not configure or take ownership of an audio session.

The implementation is not yet restoration-safe across model changes. Persistence
stores the raw body, a raw-text hash, token index, speed, hand, and timestamp, but
does not store a cleaned-text hash, tokenizer/chunker version, phrase index, or
canonical word-to-phrase mapping. A foreground crash can also lose as many as 49
token advances because playback checkpoints only every 50 tokens. Finally, a
deep-link or file import replaces an active session immediately without first
flushing its exact position or asking the reader.

Static result: **7 pass, 6 partial, 3 gap, 1 not applicable under the current
portrait-only contract.** Passing static inspection is not a substitute for the
device matrix below.

## Failure map

Status meanings:

- **Pass:** the required behavior has a direct shipped path.
- **Partial:** the main behavior exists but exactness, degradation, or validation
  is incomplete.
- **Gap:** the required protection is absent or contradicted by shipped behavior.
- **N/A:** excluded by the current product configuration.

| Event | Status | Shipped behavior and evidence | Remaining risk |
|---|---|---|---|
| Screen auto-locks during Cruise | **Pass** | `ReaderViewModel.state` calls `applyScreenWake()` on every transition. `ScreenWake.shouldStayAwake` returns true only for `.precisionHeld` and `.cruisePlaying`; CoreChecks covers every state. | Must still pass a long-Cruise device test. |
| User gets a call | **Partial** | Any scene phase other than `.active` calls `pauseForBackground()`, which cancels playback, enters `.paused`, restores the idle timer through the state transition, and saves the current token. Returning active only checks the clipboard; it does not resume playback. | Phone-call behavior remains device-unverified. After a pause of at least two seconds, `ResumeGlide` deliberately restarts three words earlier, so resumed playback is not the exact saved token. |
| Notification banner appears | **Pass** | A non-interrupting banner may leave playback running. Any notification interaction that makes the scene inactive uses the same pause/save path. | Confirm both banner-only and notification-tap cases on device. |
| User locks phone | **Partial** | Scene deactivation pauses and writes the current token, speed, and hand to SQLite. A later resume retokenizes the stored body and restores the saved token. | Exactness assumes the lifecycle callback finishes its synchronous SQLite update, and playback intentionally backs up three words after a pause of at least two seconds. Phrase-exact restoration does not exist yet. |
| User switches apps | **Partial** | The app pauses and saves on inactive/background and stays paused on return. Playback cannot continue invisibly through the normal scene lifecycle. | Multi-scene behavior is not relevant to the current single-window iPhone target. The resume glide intentionally starts three words before the parked token after a two-second pause. |
| App is killed by iOS or crashes | **Partial** | Reads are durable and playback checkpoints every 50 tokens, so a recent item normally resumes near the prior position rather than at the beginning. Normal backgrounding flushes the exact current token first. | Sudden foreground termination can lose up to 49 token advances. Mode, phrase position, and pipeline version are not durable. |
| Low-memory termination | **Partial** | Restoration uses the SQLite record and stored body rather than relying only on the live view model. | It has the same checkpoint and versioning gaps as sudden termination; no relaunch test simulates memory-pressure termination. |
| Battery saver or thermal pressure | **Partial** | Playback uses one simple task and advances one token only after its delay; scheduler stalls slow playback instead of skipping token indices, so displayed progress should not race ahead. | There is no low-power/thermal observation, animation degradation policy, performance budget, or device test proving smooth recovery. |
| Other audio is playing | **Pass** | The repository contains no `AVAudioSession` activation or category changes. Video export has no audio track. | Re-audit if audible cues or narrated export are added. |
| User rotates device | **N/A** | The iPhone target declares portrait as its only supported orientation. | If rotation is enabled later, re-render-in-place without index advancement needs explicit coverage. |
| Imported text is cleaned differently | **Gap** | The stored `textHash` covers the raw body. Resume retokenizes that body with the current pipeline. No cleaned-text hash or pipeline version is stored. | Wiring cleanup or changing cleanup rules can shift every later index silently. |
| App update changes tokenizer/chunker | **Gap** | Resume clamps `lastTokenIndex` into the new token array. There is no tokenizer/chunker version and no mapping from a saved phrase back to a canonical word ordinal. | A valid in-range index can still point to the wrong word, which clamping cannot detect. |
| Deep link or file arrives while reading | **Gap** | `handleDeepLink` and `handleFileURL` call `loadAndCruise`, which immediately replaces the loaded session. `load` cancels playback but does not save the outgoing current position first. | The current document is silently displaced and its persisted cursor may lag by up to 49 tokens. |
| Clipboard changes | **Pass** | With a document loaded, `loadClipboard` sets `hasPendingClipboard` without reading or replacing the current body. The reader explicitly accepts or dismisses the new-text chip. Stored read bodies are immutable during the session. | The explicit `Check Clipboard` action is intentionally replacement authority and should remain clearly labeled. |
| Export begins during reading | **Pass** | `openExport` pauses Cruise through `pauseCruise()`, which saves position. Export receives a text snapshot and tokenizes independently. Dismissal stays paused. | Validate that a long export does not trigger memory pressure that destabilizes the reader process. |
| Comprehension check or covering overlay opens | **Pass** | Ideas and Settings use `overlayPresented()` to pause and save Cruise. Export pauses separately. Comprehension checks are launched from the completed review state, where playback is already stopped. | Any future mid-read check entry point must adopt the same pause-before-present contract. |
| Hands-free Cruise runs without touches | **Pass** | This is the explicit `.cruisePlaying` screen-wake case and is covered by the exhaustive `ScreenWake` decision check. | The real-device long-Cruise test remains mandatory because this is the highest-impact demo failure. |

## Persistence contract audit

| Required field | Current state | Finding |
|---|---|---|
| Source/session ID | `ReadItem.id`, source, and optional source path | **Pass.** Each load creates a durable read record. |
| Document hash | `textHash` over the stored raw body | **Partial.** Stable, but it does not identify the cleaned/tokenized representation. |
| Cleaned-text hash | Not stored | **Gap.** Required before cleanup is wired into production loading. |
| Pipeline version | Not stored | **Gap.** Tokenizer and future chunker changes cannot be detected during restoration. |
| Word index | `lastTokenIndex` | **Pass for current word mode.** It is the only durable position anchor. |
| Phrase index | Not stored; phrase reading is not shipped | **Gap before phrase reading ships.** Phrase index should be advisory, with word ordinal canonical. |
| Speed | `lastWpm` | **Pass.** Ramp persistence intentionally stores the target cruising speed. |
| Playback mode | Not stored | **Gap against the requested record.** Restoration safely returns parked, but cannot describe whether the interrupted session was Cruise or held. Playback must never auto-resume solely because this field says Cruise. |
| Theme | Global `UserDefaults`, not part of the read record | **Partial.** The visual choice survives relaunch globally; it is not a session snapshot. |
| Timestamp | `updatedAt` | **Pass.** Position updates refresh it. |
| Reading hand | `readingHand` | **Pass.** Already persisted in addition to the requested fields. |

## Required restoration model

The durable canonical position should be a **word ordinal**, not a phrase index.
Phrases are derived presentation units and will change when chunking rules change.
Persist both when phrase reading ships:

```text
raw body
raw body hash
cleaned text hash
pipeline version = cleanup + tokenizer + chunker versions
canonical word ordinal
derived phrase index
phrase start/end word ordinals
speed
interrupted playback mode
theme (or an explicit global-theme policy)
updated timestamp
```

Restoration order:

1. Rebuild the current pipeline from the immutable stored body.
2. If pipeline version and cleaned hash match, restore the saved phrase exactly.
3. If the phrase model changed but the cleaned word stream is compatible, choose
   the new phrase containing the saved canonical word ordinal.
4. If the cleaned hash changed, attempt a bounded nearby-word match using stored
   word context; never trust an in-range integer by itself.
5. If mapping is ambiguous, park at the nearest safe location and explain that
   processing changed. Never silently jump to unrelated prose.
6. Always restore paused. Stored mode is context for the UI and diagnostics, not
   authority to restart invisible playback.

## Priority and corrective scope

### P0 — retain and device-verify screen wake

The implementation exists. Treat regression as release-blocking.

- Run Cruise for at least 15 minutes with auto-lock set to the shortest interval.
- Verify the screen remains awake throughout playback.
- Pause, background, finish, and exit; verify normal auto-lock returns immediately.

### P0 — make interruption persistence exact enough to trust

- Keep the current synchronous flush on inactive/background, pause, scrub release,
  overlay presentation, and explicit navigation.
- Replace the 50-token checkpoint with a short time-based dirty-position flush or
  a lightweight per-advance cursor journal. Define and test a maximum recoverable
  loss; target no more than one displayed token after sudden termination.
- Surface persistence failures in diagnostics instead of discarding every store
  error with `try?`.
- Add a teardown safety reset for the idle timer even though iOS normally resets
  process-owned state at termination.

### P0 — prevent inbound content from destroying session context

- On deep-link or file arrival with a document loaded: pause, synchronously flush
  progress, and stage the inbound content.
- Present an explicit `Read new text` / `Keep current read` choice, or navigate to
  the already-saved current read before replacement. Do not auto-start the inbound
  document behind a prompt.
- Keep the clipboard chip behavior as the reference interaction.

### P1 — version restoration before cleanup/chunking adoption

- Add schema fields for cleaned hash, pipeline version, canonical word ordinal,
  and optional phrase metadata.
- Give cleanup, tokenizer, and chunker independently bumpable versions and compose
  them into one stored pipeline identity.
- Implement migration and nearby-word fallback before production loading changes
  token boundaries.
- Make phrase reading and exporters consume the same canonical word mapping.

### P1 — prove graceful degradation

- Measure playback under Low Power Mode, thermal load, active export, and memory
  pressure on a physical device.
- Prefer slower presentation to skipped words. Progress, context, and persisted
  position must always describe the word actually shown.
- Disable nonessential animation if measurements show it competes with cadence;
  do not add speculative power-state branches without evidence.

## Device interruption matrix

Run every case with a document long enough to identify the exact word before and
after interruption. Record build, device, iOS version, pipeline version, starting
word ordinal, restored word ordinal, and whether playback remained paused.

| Test | Procedure | Required result |
|---|---|---|
| Long Cruise / auto-lock | Set the shortest auto-lock interval; Cruise for 15 minutes. | Screen stays awake; after pause it becomes eligible to lock normally. |
| Incoming call | Cruise, receive and answer/decline a call, return. | Immediate pause/save; same word or defined one-word tolerance; remains paused. |
| Lock screen | Cruise, press Side button, wait, unlock. | No hidden advancement; same durable position; remains paused. |
| App switch | Cruise, go Home, use another app, return. | Paused on departure; no invisible advancement; exact restoration. |
| Notification banner | Let a banner appear without opening it, then repeat and open it. | Banner-only behavior is stable; opening it pauses/saves through scene deactivation. |
| Force quit after background | Cruise, go Home, kill Skim, relaunch. | Exact saved document and position; remains paused. |
| Sudden termination simulation | Advance beyond a checkpoint, terminate without a graceful pause, relaunch. | Position loss stays within the documented maximum and never maps to unrelated text. |
| Memory-pressure relaunch | Background under simulated pressure, terminate, relaunch. | Restoration depends only on durable state and matches the saved document. |
| New clipboard text | Copy new text while a read is loaded, return. | Existing session remains; explicit chip offers replacement. |
| Deep link/file collision | Open inbound text while paused and while cruising. | Current progress flushes; replacement requires an explicit decision. |
| Export isolation | Cruise, open export, render a long MP4, cancel and repeat. | Reader stays paused at the same word; export progress cannot advance it. |
| Comprehension/overlay | Open every covering surface from each reachable reader state. | Playback is stopped before coverage and resumes only under the surface's documented policy. |
| Pipeline migration | Resume fixtures created with the previous pipeline version. | Exact phrase when compatible; nearest canonical word when phrase rules changed; safe explanation when mapping fails. |

## Release gate

Do not ship phrase reading, cleanup integration, or the first-read lesson until:

1. inbound deep-link/file replacement is session-safe;
2. persisted records carry pipeline identity and a canonical word anchor;
3. previous-version restoration fixtures pass;
4. the device interruption matrix passes for the supported iPhone/iOS baseline;
5. long Cruise proves both sides of the idle-timer contract.

The first-read lesson follows this work. Teaching controls cannot compensate for
lost position or playback that continues after attention leaves the reader.
