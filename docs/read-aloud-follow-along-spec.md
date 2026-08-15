# Read Aloud follow-along and forgiving seek

**Date:** 2026-08-04  
**Status:** Implemented and verified  
**Area:** `App/ReadingView.swift`, `App/Threadline.swift`,
`App/ReaderViewModel.swift`, `Sources/SkimCore/SpeechTiming.swift`

## Outcome

Read Aloud becomes a focused follow-along mode. The full prose is the primary
surface, the currently narrated word lights up in place, and the oversized RSVP
word is removed for the entire narration session. The reclaimed upper half of the
screen lets the reader see substantially more text without losing playback
controls or progress.

Seeking is forgiving rather than immediate. Dragging progress previews another
place in the document without unexpectedly moving the audio. After the drag, the
reader chooses either **Jump audio here** or **Back to current**.

## Product rules

1. **One spoken word, one visible highlight.** The highlighted word always
   represents the actual audio timestamp, never merely the scrub preview.
2. **Text is the hero in narration.** Do not show the large pivot/RSVP word,
   phrase hero, speed gauge, or RSVP surface gestures while Read Aloud is active.
3. **Browsing must not silently seek.** A progress drag or manual prose scroll
   never changes audio until the reader explicitly asks it to.
4. **Audio remains the durable position.** A discarded preview cannot overwrite
   saved reading progress.
5. **Recovery is always one tap.** Any detached view offers a clear route back to
   the live narrated word.

## Read Aloud layout

### Follow-along surface

While narration is preparing, speaking, or paused:

- Remove `topContent` entirely, including `PivotWord` and `LatexHero`.
- Expand Threadline upward from its current `~0.41 × screen height` start to the
  top safe reading margin below navigation, approximately 88–104 points from the
  screen top depending on safe-area inset.
- Keep the full document in the native scroll view. Preserve paragraphs, math
  attachments, type scale, line spacing, and current-word highlighting.
- Keep the active narrated word slightly above vertical center when auto-following
  so the eye can see more upcoming prose than completed prose.
- Keep the compact narration dock and progress line at the bottom. The prose must
  end above these controls and never render underneath them.
- Keep `Reads` and `More` available, but visually quiet. These and the narration
  dock are functional chrome; prose is the only content occupying the canvas.
- Suppress the reading-hand speed gauge and hold/Cruise/flick gesture layer.
  Narration owns playback, rate, and navigation for this mode.

The normal RSVP surface returns immediately when Read Aloud stops or fails. It
returns at the last real audio word, not at an uncommitted preview.

### Word highlight

- Light exactly the word whose `SpeechCue` contains the player's current time.
- Use the existing reading accent with enough contrast in every theme. Do not use
  a second oversized copy of the word.
- Highlight updates must not force a scroll while the reader is previewing or
  manually browsing.
- When following live audio, scroll only when the highlight leaves Threadline's
  comfort band; do not recenter on every word.
- A displayed equation remains one rendered unit and lights when its canonical
  narration token becomes current.

## Position model

Read Aloud needs two explicit positions instead of overloading `currentIndex`:

- `audioCursorIndex`: canonical token matching the real player timestamp. This is
  the only position persisted during narration.
- `previewCursorIndex`: optional token selected by the progress scrubber. It is
  visual and temporary until committed.

The follow state is one of:

```text
followingAudio(audioCursorIndex)
previewing(audioCursorIndex, previewCursorIndex)
committingSeek(targetIndex, priorTransportState)
```

`currentIndex` may continue to mirror `audioCursorIndex` for the rest of the
reader, but the preview must not mutate it. Threadline therefore needs separate
inputs for its highlighted token and its requested preview/recenter target.

## Progress scrubbing in Read Aloud

### Begin and drag

1. Touching the progress line enters `previewing`.
2. The scrubber thumb, percentage, and time readout follow the finger.
3. Threadline scrolls to show the preview target, with a quiet location marker.
   The preview marker must be visually different from the narrated-word highlight.
4. If narration was playing, it continues playing. If it was paused, it remains
   paused. Scrubbing never changes transport state.
5. The live audio cursor continues advancing in the model, but auto-follow is
   suspended so it cannot fight the user's drag.

Keeping audio running is intentional: a curious drag does not interrupt listening,
and **Back to current** instantly rejoins it. The user can pause first when they
want a stationary comparison.

### Release

After a meaningful drag, show a compact decision bar directly above the narration
dock:

- **Jump audio here** — primary/accent action. Move narration to the previewed
  word.
- **Back to current** — secondary action. Discard the preview and return the prose
  to the real audio word without touching playback.

The choice bar is transient screen chrome, not a modal. It remains until the user
chooses, scrubs again, stops narration, or the read completes. It must not cover
prose; Threadline's bottom inset temporarily grows to clear it.

If the released preview is within one token of the current audio position, treat
it as no detachment: return directly to `followingAudio` and show no choice bar.

### Jump audio here

- Preserve transport state: playing stays playing; paused stays paused.
- If the target has a cue in the loaded audio chunk, seek `AVAudioPlayer` directly
  to that cue's start time and update `audioCursorIndex` in the same main-actor
  transaction.
- If the target belongs to another chunk, prepare the containing stable chunk,
  show **Jumping to audio…**, then atomically replace the player at the target cue.
- Once successful, clear the preview, persist the new real position, and resume
  normal auto-follow.
- If preparation fails, remain paused at the last valid audio position, keep the
  preview visible, and offer **Retry jump** plus **Back to current**. Never claim
  the audio moved when it did not.

### Back to current

- Discard `previewCursorIndex`.
- Recenter Threadline on the latest `audioCursorIndex`.
- Do not pause, resume, rewind, seek, regenerate audio, or alter saved progress.
- Use the same calm recenter animation as Threadline's existing locator. Honor
  Reduce Motion with an instant reposition or cross-dissolve.

## Manual prose browsing

Native vertical scrolling remains available during narration:

- Scrolling away suspends auto-follow and shows a single **Back to current** pill.
- Manual scrolling alone does not create a seek target and therefore does not show
  **Jump audio here**.
- A subsequent progress scrub adds the preview marker and upgrades the pill into
  the two-action decision bar.
- Tapping **Back to current** re-enables auto-follow.

This preserves the existing distinction: the highlight follows audio continuously,
while viewport movement respects the reader.

## State exits and interruptions

- **Stop Read Aloud:** discard any preview, retain the last `audioCursorIndex`,
  persist it, and restore the normal RSVP surface there.
- **Narration reaches the end:** clear preview/decision state before entering the
  completion flow.
- **App backgrounds while audio continues:** discard preview and return to
  `followingAudio`; on foreground, show the live audio location.
- **Audio interruption:** preserve the real audio cursor, clear preview, and return
  paused at the same highlighted word.
- **Document replacement/navigation:** cancel narration and any pending chunk
  preparation before replacing reader state.
- **Rate change and 10-second rewind:** operate on the audio cursor and immediately
  return to `followingAudio`; stale previews are discarded.

## Accessibility

- The full-text highlight must not announce every word automatically through
  VoiceOver. Expose the current narrated word as a queryable value without focus
  theft.
- Accessibility labels:
  - `Jump audio here` — hint: “Moves narration to the previewed text.”
  - `Back to current` — hint: “Returns the text to the word currently playing.”
  - Preview marker — value includes word position and percentage.
- Both decision buttons require at least a 44×44-point target.
- Dynamic Type may reduce visible line count but must never reintroduce the hero
  word or place prose beneath the dock.
- Voice Control names must match visible labels exactly.

## Implementation shape

### `ReaderViewModel`

- Add explicit narration follow/preview state and `audioCursorIndex`.
- Make the 30 ms cue loop update only the audio cursor and highlight.
- Branch progress scrubbing into narration-specific preview methods while Read
  Aloud is engaged.
- Add `jumpReadAloud(to:)` and `returnToReadAloudCursor()`.
- Extract chunk playback setup so a cross-chunk seek can prepare before swapping.
- Persist only after a successful seek or real cue advance checkpoint.

### `ReadingView`

- Gate `topContent`, gauge, and RSVP gesture surface off during Read Aloud.
- Give narration Threadline the reclaimed vertical bounds.
- Add the preview decision bar above the existing narration dock.
- Keep the progress scrubber live, but route it to narration preview semantics.

### `Threadline`

- Separate `highlightedIndex` from `scrollTargetIndex`.
- Retain active-word attribute updates without automatic scroll in detached mode.
- Report manual detachment and accept explicit follow/recenter commands.
- Add a non-highlight preview location marker.

## Acceptance criteria

1. Starting Read Aloud removes `reader.active-word` (the oversized hero) and makes
   the full prose viewport materially taller.
2. The word matching the actual audio timestamp lights in the prose throughout
   playback, pause/resume, rate changes, rewinds, and chunk boundaries.
3. No RSVP gauge, hold-to-read, Cruise, or sentence-flick behavior is active while
   narration is engaged.
4. Scrubbing while narration plays does not pause or seek the audio and is not
   overwritten by the cue-update loop.
5. Releasing a meaningful scrub shows **Jump audio here** and **Back to current**.
6. **Back to current** recenters on live audio without changing its timestamp or
   transport state.
7. **Jump audio here** aligns audio and highlight to the chosen word, within the
   current chunk and across chunk boundaries, while preserving play/pause state.
8. An uncommitted preview is never persisted and is discarded safely on stop,
   completion, interruption, backgrounding, rewind, or document replacement.
9. Manual Threadline browsing shows **Back to current** but does not imply a seek.
10. The expanded layout clears the top safe area, progress line, decision bar,
    narration dock, and home indicator on the smallest supported iPhone and at the
    largest supported Dynamic Type size.

## Required verification

- Unit tests for narration follow-state transitions and preview persistence rules.
- Cue-time seek tests for exact, repeated, punctuation-adjacent, and equation tokens.
- UI tests proving hero removal, increased prose height, live highlight, scrub
  choice presentation, both recovery actions, pause-state preservation, and
  cross-chunk seek preparation.
- Device tests for thumb reach, long-document auto-follow, background audio,
  interruptions, Reduce Motion, VoiceOver, and Dynamic Type.

## Out of scope

- Sentence or paragraph selection from the prose itself.
- A second mini-map, waveform, karaoke trail, or persistent dual highlight.
- Changing OpenAI voice, narration caching policy, chunk size, or rate detents.
- Replacing the existing Back 10 Seconds control.
