import XCTest

/// Reproduces the reading-surface tap contract on a real gesture stack:
/// a single tap at rest is a no-op, a double tap hands off to Cruise, a single
/// tap while cruising brakes, and a deliberate hold reads then pauses on release.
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

    func testQuickSingleTapAtRestIsANoOp() {
        let before = activeWord.label
        surface.tap()
        XCTAssertFalse(isAdvancing(), "A quick tap at rest must not start playback")
        XCTAssertFalse(logged("hold → read").exists, "A quick tap must not start a hold-read")
        XCTAssertEqual(activeWord.label, before)
    }

    /// A deliberate, unhurried tap lasts ~150–200 ms on glass. It is still a tap.
    func testUnhurriedSingleTapAtRestIsANoOp() {
        let before = activeWord.label
        surface.press(forDuration: 0.18)
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        XCTAssertFalse(logged("hold → read").exists,
                       "An unhurried 180 ms tap at rest started a hold-read")
        XCTAssertEqual(activeWord.label, before, "An unhurried tap moved the reading position")
    }

    /// The other side of the tap/hold boundary: a short but deliberate hold reads.
    func testShortDeliberateHoldStillReads() {
        surface.press(forDuration: 0.45)
        XCTAssertTrue(logged("hold → read").waitForExistence(timeout: 1),
                      "A 450 ms hold should start a precision read")
        XCTAssertTrue(logged("release → pause").waitForExistence(timeout: 1),
                      "Releasing that hold should pause")
    }

    func testDoubleTapStartsCruiseAndSingleTapBrakes() {
        surface.doubleTap()
        XCTAssertTrue(isAdvancing(over: 2.0), "Double tap at rest should start Cruise")
        surface.tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        XCTAssertFalse(isAdvancing(), "A single tap while cruising should brake")
    }

    // MARK: Paused Threadline band (UIKit recognizers, separate from the surface)

    private func pauseIntoThreadline() -> XCUIElement {
        surface.press(forDuration: 0.8)
        let band = app.descendants(matching: .any)["reader.threadline"]
        XCTAssertTrue(band.waitForExistence(timeout: 2), "Pausing should show the Threadline band")
        XCTAssertFalse(isAdvancing(over: 0.6), "Paused after the hold")
        return band
    }

    func testPausedBandUnhurriedTapIsANoOp() {
        let band = pauseIntoThreadline()
        let before = activeWord.label
        band.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.18)
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        XCTAssertFalse(logged("threadline hold → read").exists,
                       "An unhurried 180 ms tap on the paused band started a hold-read")
        XCTAssertEqual(activeWord.label, before)
    }

    func testPausedBandDoubleTapStartsCruise() {
        let band = pauseIntoThreadline()
        band.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).doubleTap()
        XCTAssertTrue(isAdvancing(over: 2.0), "Double tap on the paused band should start Cruise")
    }

    func testHoldReadsAndReleasePauses() {
        let before = activeWord.label
        surface.press(forDuration: 1.5)
        XCTAssertNotEqual(activeWord.label, before, "A 1.5 s hold should advance the text")
        XCTAssertFalse(isAdvancing(), "Releasing a hold should pause")
    }
}
