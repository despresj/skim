import XCTest

/// The reading-surface gesture contract on a real gesture stack: a single or
/// double tap toggles Cruise, a hold reads only while held (release pauses and
/// never starts Cruise), and a held slide steers — vertical speed, sideways
/// position.
///
/// Oracles: the `SKIM_GESTURE_DEBUG` overlay prints each resolved gesture as
/// on-screen text, and `reader.active-word` exposes the current word, so the
/// test can tell "a read started" from "nothing happened" without timing guesses.
@MainActor
final class TapGestureUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["-skim.startInCruise", "NO", "-skim.hasSeenGestureHints", "YES"]
        app.launchEnvironment["SKIM_GESTURE_DEBUG"] = "1"
        app.launchEnvironment["SKIM_SAMPLE"] = Array(repeating: """
        Skim carries attention through a passage one word at a time. The reader \
        holds to read, taps twice to cruise, and taps once to stop. Every gesture \
        should do exactly one thing, and a stray touch should do nothing at all.
        """, count: 12).joined(separator: " ")
        app.launch()
        let gotIt = app.buttons["Got it"]
        if gotIt.waitForExistence(timeout: 0.7) { gotIt.tap() }
        XCTAssertTrue(activeWord.waitForExistence(timeout: 4))
    }

    private var activeWord: XCUIElement { app.descendants(matching: .any)["reader.active-word"] }

    /// Open reading surface: on the focal word row, away from the gauge rail,
    /// the utility controls, and the paused Threadline band.
    private var surface: XCUICoordinate {
        activeWord.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5))
    }

    private func logged(_ fragment: String) -> XCUIElement {
        app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", fragment)).firstMatch
    }

    /// True when the focal word keeps changing over `window` — i.e. playback runs.
    private func isAdvancing(over window: TimeInterval = 1.2) -> Bool {
        let before = activeWord.label
        let deadline = Date().addingTimeInterval(window)
        while Date() < deadline {
            if activeWord.label != before { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return false
    }

    func testQuickSingleTapAtRestStartsCruise() {
        surface.tap()
        XCTAssertTrue(isAdvancing(over: 2.0), "A single tap at rest should start Cruise")
        XCTAssertTrue(isAdvancing(), "Cruise keeps reading after the finger lifts")
    }

    /// A deliberate, unhurried tap lasts ~150–200 ms on glass. It is still a tap.
    func testUnhurriedSingleTapAtRestStartsCruise() {
        surface.press(forDuration: 0.18)
        XCTAssertTrue(isAdvancing(over: 2.0), "An unhurried 180 ms tap should start Cruise")
        XCTAssertFalse(logged("hold → read").exists, "A 180 ms tap is not a hold")
    }

    func testSingleTapWhileCruisingPauses() {
        surface.tap()
        XCTAssertTrue(isAdvancing(over: 2.0), "Tap starts Cruise")
        surface.tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        XCTAssertFalse(isAdvancing(), "A second tap should pause Cruise")
    }

    /// The other side of the tap/hold boundary: a short but deliberate hold reads,
    /// and releasing it pauses — it must never also count as a tap (Cruise).
    func testShortDeliberateHoldReadsAndNeverStartsCruise() {
        surface.press(forDuration: 0.45)
        XCTAssertTrue(logged("hold → read").waitForExistence(timeout: 1),
                      "A 450 ms hold should start a precision read")
        XCTAssertTrue(logged("release → pause").waitForExistence(timeout: 1),
                      "Releasing that hold should pause")
        XCTAssertFalse(isAdvancing(), "Releasing a hold must not start Cruise")
    }

    func testDoubleTapStartsCruiseAndSingleTapBrakes() {
        surface.doubleTap()
        XCTAssertTrue(isAdvancing(over: 2.0), "Double tap at rest should start Cruise")
        surface.tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        XCTAssertFalse(isAdvancing(), "A single tap while cruising should brake")
    }

    func testHoldReadsAndReleasePauses() {
        let before = activeWord.label
        surface.press(forDuration: 1.5)
        XCTAssertNotEqual(activeWord.label, before, "A 1.5 s hold should advance the text")
        XCTAssertFalse(isAdvancing(), "Releasing a hold should pause, not cruise")
    }

    // MARK: Hold + slide

    /// Press and immediately slide up: the hold still reads, and the speed changes
    /// while the words stream. Lifting pauses.
    func testPressAndSlideUpReadsWhileChangingSpeed() {
        let before = activeWord.label
        surface.press(forDuration: 0.05,
                      thenDragTo: surface.withOffset(CGVector(dx: 0, dy: -140)),
                      withVelocity: 120, thenHoldForDuration: 0.6)
        // (The debug tail keeps 7 lines and the slide logs one per speed step, so
        // the hold-read line scrolls away: the moving word is the read oracle.)
        XCTAssertTrue(logged("surface slide →").exists, "Sliding up should change speed")
        XCTAssertNotEqual(activeWord.label, before, "A press that slides should still read")
        XCTAssertFalse(isAdvancing(), "Lifting should pause")
    }

    /// Hold, then slide sideways: the reading position moves; resting still reads
    /// again from the new spot; lifting pauses.
    func testHoldAndSlideSidewaysScrubsPosition() {
        surface.press(forDuration: 0.6,
                      thenDragTo: surface.withOffset(CGVector(dx: 110, dy: 0)),
                      withVelocity: 300, thenHoldForDuration: 0.8)
        XCTAssertTrue(logged("surface scrub begin").exists, "A sideways slide should scrub")
        XCTAssertTrue(logged("surface scrub rest → read").exists,
                      "Resting after a scrub (still held) should read again")
        XCTAssertFalse(isAdvancing(), "Lifting should pause")
    }

    func testQuickSidewaysScrubLandsPaused() {
        let before = activeWord.label
        surface.press(forDuration: 0.05,
                      thenDragTo: surface.withOffset(CGVector(dx: 110, dy: 0)),
                      withVelocity: 400, thenHoldForDuration: 0)
        XCTAssertTrue(logged("surface scrub release → pause").waitForExistence(timeout: 1))
        XCTAssertNotEqual(activeWord.label, before, "The scrub should move the reading position")
        XCTAssertFalse(isAdvancing(), "A scrub from rest lands paused, never in Cruise")
    }

    // MARK: Paused Threadline band (UIKit recognizers, separate from the surface)

    private func pauseIntoThreadline() -> XCUIElement {
        surface.press(forDuration: 0.8)
        let band = app.descendants(matching: .any)["reader.threadline"]
        XCTAssertTrue(band.waitForExistence(timeout: 2), "Pausing should show the Threadline band")
        XCTAssertFalse(isAdvancing(over: 0.6), "Paused after the hold")
        return band
    }

    func testPausedBandSingleTapStartsCruise() {
        let band = pauseIntoThreadline()
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))   // let the band settle
        band.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(isAdvancing(over: 2.0), "A single tap on the paused band should start Cruise")
    }

    func testPausedBandHoldReadsAndNeverStartsCruise() {
        let band = pauseIntoThreadline()
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        band.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.8)
        XCTAssertTrue(logged("threadline hold → read").waitForExistence(timeout: 1))
        XCTAssertTrue(logged("threadline release → pause").waitForExistence(timeout: 1),
                      "Lifting a band hold must reach the band's release handler")
        XCTAssertFalse(isAdvancing(), "Releasing a band hold must pause, not cruise")
    }

    func testPausedBandDoubleTapStartsCruise() {
        let band = pauseIntoThreadline()
        band.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).doubleTap()
        XCTAssertTrue(isAdvancing(over: 2.0), "Double tap on the paused band should start Cruise")
    }
}
