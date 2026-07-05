# Gentle Start Speed Ramp

**Date:** 2026-07-04  
**Status:** Implemented

Skim should not drop a reader directly into moving traffic. A fresh hands-free
read opens at a calm pace and reaches the chosen cruising speed in about one
second. The warm-up is felt through word timing, the speed gauge, and the
existing heat color ramp. It adds no countdown, message, or new control.

Design dials for this change: `DESIGN_VARIANCE: 5`, `MOTION_INTENSITY: 3`,
`VISUAL_DENSITY: 2`. This is a restrained state transition, not a new visual
effect.

---

## Current-state review

The underlying mechanism already exists:

- `SpeedRamp` provides a clamped smoothstep curve with zero slope at both ends.
- `ReaderViewModel.startReadingWithRamp` samples that curve every 40 ms, snaps
  it to real 25-WPM `SpeedBand` detents, and lets pacing and color follow the
  live band.
- Manual speed input, pause, scrub, backgrounding, completion, and a new load
  already cancel the ramp. The intended cruising speed is persisted rather
  than the temporary opening speed.

The warm-up is not active in production. Every call to
`startReadingWithRamp(targetWpm:)` omits `fromWpm`. The helper resolves the
missing value to the target itself, `SpeedRamp.isClimbing` is false, and the
read starts immediately at full cruising speed. Its default 2-second duration
is therefore unused.

The smoothstep curve and cancellation model are sound. The required change is
to define one startup policy and route every fresh hands-free start through it.

---

## Experience contract

### Trigger

Apply the gentle start when a read begins hands-free from the top in `.ready`:

- text auto-started from a deep link, file import, Shortcut, Share Sheet, or
  Action Button;
- a fresh manual load when **Start in Cruise** is enabled;
- a double-tap into Cruise on a fresh read at token 0;
- **Read Again** from the completion screen;
- a completed library item reopened at token 0 when it auto-starts or the user
  double-taps into Cruise.

The policy is based on fresh playback intent, not the text's source.

### Do not trigger

- Resume of an unfinished read at a saved position. Existing `ResumeGlide`
  owns re-entry pacing.
- Cruise resumed from `.paused`, including a pause at token 0.
- Hold-to-read precision mode. A held thumb is direct control and should honor
  the selected speed immediately.
- Playback restarted after replay, skip, or scrub.
- Targets at the 300-WPM floor, where there is no speed to climb.

### Timing

Use these fixed values:

| Parameter | Value |
|---|---:|
| Opening speed | `SpeedBand.minWPM` (300 WPM) |
| Target speed | configured cruising speed, snapped and clamped by `SpeedBand.nearest` |
| Nominal duration | `1.15 s` |
| Curve | smoothstep, `t²(3 - 2t)` |
| Sampling cadence | `40 ms` |
| Display and pacing steps | existing 25-WPM detents |

The first word appears immediately at 300 WPM. There is no pre-roll delay. Its
normal 300-WPM dwell begins at once while the ramp task advances concurrently.

At the default 400-WPM target, nearest-detent snapping produces this expected
feel:

| Elapsed | Effective band |
|---:|---:|
| `0.00 s` | 300 WPM |
| `~0.25 s` | 325 WPM |
| `~0.48 s` | 350 WPM |
| `~0.67 s` | 375 WPM |
| `~0.90 s` | 400 WPM |
| `1.15 s` | target is guaranteed settled |

The nominal envelope remains fixed for every configured target. A higher target
crosses more 25-WPM detents during the same interval, communicating a stronger
build without making startup linger.

### Sensory behavior

- The speed gauge and WPM readout reflect the live ramping band.
- The pivot, progress thread, and instrument warmth follow the existing
  `speedWarmth` mapping as the band rises.
- Do not add haptics for intermediate detents. Automatic ticks would feel busy
  and could be mistaken for user input.
- Do not add a "warming up" label, progress indicator, countdown, blur, scale,
  or opacity animation. The changing reading rhythm is the feedback.
- Reduce Motion does not disable pacing acceleration because the ramp prevents
  an abrupt cognitive transition. Existing visual interpolation may remain
  disabled while the discrete band and word timing still advance.

### Interruption and ownership

User intent always wins:

- A manual speed change cancels the ramp and holds the newly selected band.
- Pause, scrub, backgrounding, completion, loading different text, or leaving
  playback cancels the ramp.
- Replay or skip while playback continues may leave the ramp running, matching
  the current cancellation contract.
- Persistence continues to store the target cruising WPM during the ramp, never
  the temporary opening band.

---

## Implementation shape

Keep `SpeedRamp` as the pure curve type. Centralize the product values on that
type so the app and `CoreChecks` share one contract:

```swift
public static let gentleStartWPM = SpeedBand.minWPM
public static let gentleStartDuration = 1.15
```

Replace the optional-floor behavior in the fresh-start path with an explicit
policy. A helper such as `startFreshCruise()` should call:

```swift
startReadingWithRamp(
    targetWpm: defaultCruisingWpm,
    fromWpm: Self.gentleStartWPM,
    duration: Self.gentleStartDuration
)
```

Route all fresh Cruise transitions listed above through that helper. Keep
`enterCruise()` as the immediate path for paused resumes, or give it an
explicit fresh-start flag rather than inferring from `currentIndex == 0` alone.
Token position is insufficient because a user can pause on the first token and
resume without requesting another warm-up.

Do not duplicate the timing constants at individual import, preference,
library, or review call sites.

---

## Acceptance criteria

1. A fresh 400-WPM Cruise starts with the first token immediately visible at
   300 WPM and reaches 400 WPM in about one second.
2. The band rises monotonically through real detents and never exceeds the
   configured target.
3. A 300-WPM target performs no ramp and starts normally.
4. Deep links, file imports, Start in Cruise, fresh double-tap, Read Again, and
   completed-item replay share the same startup behavior.
5. Resuming an unfinished or paused read does not reset to 300 WPM.
6. Hold-to-read starts at the selected band without a warm-up.
7. Sliding the speed control during warm-up cancels the ramp immediately and
   preserves the selected speed.
8. Pausing or backgrounding during warm-up cannot leave a detached ramp task
   changing the band later.
9. The saved WPM during warm-up is the intended cruising target.
10. No new visible label, countdown, haptic sequence, or accessibility motion
    regression is introduced.

---

## Verification

Extend `CoreChecks` to pin:

- the 1.15-second duration contract;
- monotonic samples and exact settlement on the target;
- no-op behavior at a 300-WPM target;
- expected default-target detents at representative timestamps;
- clamping for configured targets outside the supported range.

Add `ReaderViewModel` coverage where practical for fresh-start routing and
cancellation. On device, test 300, 400, 650, and 1000 WPM in both appearances,
with Reduce Motion on and off. The 400-WPM case is the calibration reference:
it should feel like a calm inhale, not a launch animation or a delay.
