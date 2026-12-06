import Foundation

/// Pure, UI-free resolution of the reading surface's gesture model — extracted
/// from `ReadingView` so the "what does this touch mean?" decision is one
/// deterministic place that `CoreChecks` can exercise without a device.
///
/// The mental model is one large reading surface, no hidden left/right zones:
///
///   • Hold anywhere — press and hold on the open surface reads only while the
///     finger is down; releasing pauses. Global: the same from the far left, the
///     center, the right, the active word, or the context strip.
///   • Tap anywhere — a single or double tap toggles Cruise: at rest it starts
///     hands-free reading, while cruising it pauses. A press that became a hold
///     or a steer is never also a tap. Also global, no carve-out by side.
///   • Steer anywhere — while held, a vertical slide changes speed and a
///     horizontal slide scrubs the reading position word by word. Steering is
///     as global as hold/tap: the whole surface is the joystick, so the thumb
///     never has to find an invisible rail. The deadzone + axis-dominance
///     rules in the view are what keep a steady hold from drifting.
///
/// Explicit controls (settings/export/ideas, back chevron, scrubber, new-text
/// chip) sit *above* this surface layer and consume their own taps, so they
/// never reach here. `ReadingView` routes its handlers through these functions
/// so the behavior on device is exactly what the assertions below check.
public enum GestureZone: Equatable, Sendable {
    case canvas
    case rail
}

/// A discrete tap the surface can resolve to a reader action. Both fire from
/// anywhere on the open surface — there is no per-side semantics.
public enum SurfaceTap: Equatable, Sendable {
    case single
    case double
}

/// The surface's steering gestures — global, like hold and tap. The name keeps
/// the rail's heritage (the gauge still lives on the reading-hand edge) but a
/// steer now fires from a press that began anywhere on the open surface.
public enum RailSteer: Equatable, Sendable {
    case slide   // vertical: speed
    case scrub   // horizontal: reading position
}

/// The action a resolved gesture asks the view model to take. Each maps to one
/// `ReaderViewModel` entry point; `none` means the gesture is intentionally inert.
public enum ReaderIntent: Equatable, Sendable {
    case none
    case toggleCruise        // ReaderViewModel.toggleCruise()
    case pauseCruise         // ReaderViewModel.pauseCruise()
    case beginPrecisionRead  // ReaderViewModel.startHolding()
    case changeSpeed         // ReaderViewModel.setBandIndex(_:)
    case scrubPosition       // ReaderViewModel.beginScrub() / scrub(toProgress:)
}

public enum ReaderGestures {

    /// The tap/hold boundary, shared by the open surface and the paused
    /// Threadline band: a press must rest this long before a precision read
    /// starts. Unhurried taps on glass routinely last 150–200 ms; at the old
    /// 0.12 s such a tap started a read (haptic, state flip) and could swallow the
    /// second tap of a double tap, so Cruise failed to start. Tune on device.
    public static let holdToReadDelay: Double = 0.22

    /// Which zone a touch at horizontal position `touchX` falls in, given the rail
    /// occupies `controlFraction` of `width` on the reading-hand edge. The zone
    /// changes nothing anymore — hold, tap, *and* steering are all global — it
    /// survives purely for the gesture-debug overlay's logging: right-handers'
    /// rail hugs the trailing edge, left-handers' the leading edge, mirror-symmetric.
    public static func zone(touchX: Double,
                            width: Double,
                            controlFraction: Double,
                            leftHanded: Bool) -> GestureZone {
        guard width > 0 else { return .canvas }
        let railWidth = width * controlFraction
        let inRail = leftHanded ? (touchX <= railWidth)
                                : (touchX >= width - railWidth)
        return inRail ? .rail : .canvas
    }

    /// What a press-and-hold means, by the state the press began in. From a resting
    /// state (ready/paused) a hold grabs the engine and reads; mid-cruise the words
    /// already stream hands-free so a hold takes no precision read, and mid-hold or
    /// on the idle/completed surfaces it's inert. Global — the same anywhere on the
    /// open surface, rail or bare canvas.
    public static func holdIntent(startState: ReaderState) -> ReaderIntent {
        switch startState {
        case .ready, .paused: return .beginPrecisionRead
        case .idle, .precisionHeld, .cruisePlaying, .completed: return .none
        }
    }

    /// What a surface tap means in the current state. Single and double taps both
    /// toggle Cruise: at rest (ready/paused) a tap starts hands-free reading, while
    /// cruising it brakes. Mid-hold, idle, and review surfaces ignore taps. The
    /// view guarantees a press that became a hold or steer never resolves here as
    /// a single tap, so releasing a hold can't start Cruise. Global — identical
    /// from any patch of the open surface, either hand.
    public static func tapIntent(_ tap: SurfaceTap, state: ReaderState) -> ReaderIntent {
        switch tap {
        case .double:
            switch state {
            case .ready, .paused, .cruisePlaying: return .toggleCruise
            case .idle, .precisionHeld, .completed: return .none
            }
        case .single:
            switch state {
            case .ready, .paused: return .toggleCruise
            case .cruisePlaying: return .pauseCruise
            case .idle, .precisionHeld, .completed: return .none
            }
        }
    }

    /// What a steer means. Global, like hold and tap: it fires for a gesture that
    /// began *anywhere* on the open surface, in any live session — a vertical
    /// slide changes speed, a horizontal slide scrubs the reading position. Only
    /// the idle/completed surfaces are inert. (The view's
    /// deadzone and axis-dominance rules are what keep a resting hold from
    /// drifting the speed; the paused Threadline band still owns its own touches.)
    public static func steerIntent(_ steer: RailSteer,
                                   startState: ReaderState) -> ReaderIntent {
        guard startState != .idle, startState != .completed else {
            return .none
        }
        switch steer {
        case .slide: return .changeSpeed
        case .scrub: return .scrubPosition
        }
    }
}
