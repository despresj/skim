import UIKit
import XCTest

@MainActor
final class ReadAloudUITests: XCTestCase {
    private let sample = "Alpha beta gamma delta epsilon zeta."

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testReadAloudIsKeyGatedAndTracksTimedAudio() throws {
        let app = XCUIApplication()
        app.launchEnvironment["SKIM_SAMPLE"] = sample
        app.launchEnvironment["SKIM_READ_ALOUD_FIXTURE"] = "1"
        app.launchEnvironment["SKIM_READ_ALOUD_FIXTURE_KEY"] = "0"
        // Keep each cue visible through the hero→Threadline transition and XCUI's
        // coarse accessibility polling on a busy aggregate-suite simulator.
        // 3 s per word: XCUITest polls ~1 s apart and the first poll can land ~4 s
        // after narration starts, so a 2 s "beta" window was intermittently missed.
        app.launchEnvironment["SKIM_READ_ALOUD_FIXTURE_WORD_SECONDS"] = "3"
        app.launch()
        dismissGestureCoachIfNeeded(in: app)

        let more = app.buttons["More"]
        XCTAssertTrue(more.waitForExistence(timeout: 3))
        more.tap()
        XCTAssertFalse(app.buttons["Read aloud (AI voice)"].exists,
                       "Read aloud must stay hidden without a stored API key")

        app.terminate()
        app.launchEnvironment["SKIM_READ_ALOUD_FIXTURE_KEY"] = "1"
        app.launch()
        dismissGestureCoachIfNeeded(in: app)

        let activeWord = app.descendants(matching: .any)["reader.active-word"]
        XCTAssertTrue(activeWord.waitForExistence(timeout: 3))
        XCTAssertEqual(activeWord.label.lowercased(), "alpha")

        app.buttons["More"].tap()
        let readAloud = app.buttons["Read aloud (AI voice)"]
        XCTAssertTrue(readAloud.waitForExistence(timeout: 2),
                      "Read aloud must appear when the API key exists")
        readAloud.tap()

        XCTAssertTrue(activeWord.waitForNonExistence(timeout: 2),
                      "Narration must remove the oversized RSVP word")
        let threadline = app.descendants(matching: .any)["reader.threadline"]
        XCTAssertTrue(threadline.waitForExistence(timeout: 2))
        waitForNarratedWord("beta", on: threadline, timeout: 5)
        waitForNarratedWord("gamma", on: threadline, timeout: 5)

        app.buttons["More"].tap()
        let stop = app.buttons["Stop read aloud"]
        XCTAssertTrue(stop.waitForExistence(timeout: 2))
        stop.tap()

        let stoppedWord = narratedWord(on: threadline)
        Thread.sleep(forTimeInterval: 0.9)
        XCTAssertEqual(narratedWord(on: threadline), stoppedWord,
                       "Stopping narration must stop the synchronized tracker")
    }

    func testExpandedFollowAlongAndForgivingProgressPreview() throws {
        let app = XCUIApplication()
        let words = (0..<120).map { String(format: "word%03d", $0) }
        app.launchArguments += ["-skim.startInCruise", "NO"]
        app.launchEnvironment["SKIM_SAMPLE"] = words.joined(separator: " ") + "."
        app.launchEnvironment["SKIM_READ_ALOUD_FIXTURE"] = "1"
        app.launchEnvironment["SKIM_READ_ALOUD_FIXTURE_KEY"] = "1"
        app.launchEnvironment["SKIM_READ_ALOUD_FIXTURE_WORD_SECONDS"] = "0.2"
        app.launch()
        dismissGestureCoachIfNeeded(in: app)

        let hero = app.descendants(matching: .any)["reader.active-word"]
        XCTAssertTrue(hero.waitForExistence(timeout: 3))
        app.buttons["More"].tap()
        app.buttons["Read aloud (AI voice)"].tap()

        XCTAssertTrue(hero.waitForNonExistence(timeout: 2))
        let threadline = app.descendants(matching: .any)["reader.threadline"]
        XCTAssertTrue(threadline.waitForExistence(timeout: 3))
        XCTAssertLessThan(threadline.frame.minY, app.frame.height * 0.2,
                          "Follow-along prose must reclaim the hero's upper canvas")
        XCTAssertGreaterThan(threadline.frame.height, app.frame.height * 0.5,
                             "Narration should expose a materially taller text viewport")

        let scrubber = app.descendants(matching: .any)["reader.progress-scrubber"]
        XCTAssertTrue(scrubber.waitForExistence(timeout: 2))
        scrub(scrubber, from: 0.12, to: 0.82)

        let jump = app.buttons["reader.read-aloud-jump"]
        let back = app.buttons["reader.read-aloud-back-current"]
        XCTAssertTrue(jump.waitForExistence(timeout: 2))
        XCTAssertTrue(back.exists)
        XCTAssertEqual(jump.label, "Jump audio here")
        XCTAssertEqual(back.label, "Back to current")

        let audioBefore = narratedWord(on: threadline)
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertNotEqual(narratedWord(on: threadline), audioBefore,
                          "Audio must keep advancing while text preview stays detached")

        back.tap()
        XCTAssertTrue(jump.waitForNonExistence(timeout: 2))
        XCTAssertEqual(app.buttons["reader.read-aloud-toggle"].label, "Pause narration")

        threadline.swipeUp()
        XCTAssertTrue(back.waitForExistence(timeout: 2),
                      "Manual prose browsing needs a one-tap return to live audio")
        XCTAssertFalse(jump.exists,
                       "A prose scroll alone must not imply an audio seek target")
        back.tap()

        app.buttons["reader.read-aloud-toggle"].tap()
        XCTAssertEqual(app.buttons["reader.read-aloud-toggle"].label, "Resume narration")
        scrub(scrubber, from: 0.2, to: 0.74)
        XCTAssertTrue(jump.waitForExistence(timeout: 2))
        jump.tap()
        XCTAssertTrue(jump.waitForNonExistence(timeout: 3))
        XCTAssertEqual(app.buttons["reader.read-aloud-toggle"].label, "Resume narration",
                       "A committed jump must preserve paused transport")
        let landedNearTarget = NSPredicate { object, _ in
            guard let element = object as? XCUIElement else { return false }
            let digits = self.narratedWord(on: element).filter(\.isNumber)
            return Int(digits).map { $0 >= 80 } ?? false
        }
        XCTAssertEqual(
            XCTWaiter.wait(
                for: [XCTNSPredicateExpectation(
                    predicate: landedNearTarget, object: threadline)],
                timeout: 3),
            .completed,
            "Jump audio here must align the media clock and prose highlight")
    }

    func testFollowAlongClearsControlsAtLargestAccessibilityText() throws {
        let app = XCUIApplication()
        let words = (0..<90).map { String(format: "word%03d", $0) }
        app.launchArguments += [
            "-skim.startInCruise", "NO",
            "-UIPreferredContentSizeCategoryName",
            "UICTContentSizeCategoryAccessibilityExtraExtraExtraLarge",
        ]
        app.launchEnvironment["SKIM_SAMPLE"] = words.joined(separator: " ") + "."
        app.launchEnvironment["SKIM_READ_ALOUD_FIXTURE"] = "1"
        app.launchEnvironment["SKIM_READ_ALOUD_FIXTURE_KEY"] = "1"
        app.launchEnvironment["SKIM_READ_ALOUD_FIXTURE_WORD_SECONDS"] = "0.35"
        app.launch()
        dismissGestureCoachIfNeeded(in: app)

        app.buttons["More"].tap()
        app.buttons["Read aloud (AI voice)"].tap()
        let threadline = app.descendants(matching: .any)["reader.threadline"]
        let transport = app.buttons["reader.read-aloud-toggle"]
        let scrubber = app.descendants(matching: .any)["reader.progress-scrubber"]
        XCTAssertTrue(threadline.waitForExistence(timeout: 3))
        XCTAssertTrue(transport.waitForExistence(timeout: 3))
        XCTAssertTrue(scrubber.waitForExistence(timeout: 2))
        XCTAssertLessThan(threadline.frame.maxY, transport.frame.minY,
                          "Expanded prose must clear the narration dock")
        XCTAssertLessThan(transport.frame.maxY, scrubber.frame.minY,
                          "The dock must clear the progress control and home area")

        scrub(scrubber, from: 0.15, to: 0.8)
        let jump = app.buttons["reader.read-aloud-jump"]
        XCTAssertTrue(jump.waitForExistence(timeout: 2))
        XCTAssertLessThan(threadline.frame.maxY, jump.frame.minY,
                          "Preview decisions must never cover enlarged prose")
    }

    func testThreadlineViewportFollowsNarratedCursor() throws {
        // On iPad the whole 160-word sample fits inside the Threadline viewport,
        // so there is nothing to scroll and "0%" is correct. Needs a longer,
        // idiom-sized sample to cover iPad; until then this runs on iPhone only.
        guard UIDevice.current.userInterfaceIdiom == .phone else {
            throw XCTSkip("160-word sample fits the iPad Threadline; viewport-follow runs on iPhone")
        }
        let app = XCUIApplication()
        let words = (0..<160).map { String(format: "word%03d", $0) }
        app.launchEnvironment["SKIM_SAMPLE"] = words.joined(separator: " ") + "."
        app.launchEnvironment["SKIM_READ_ALOUD_FIXTURE"] = "1"
        app.launchEnvironment["SKIM_READ_ALOUD_FIXTURE_KEY"] = "1"
        app.launchEnvironment["SKIM_READ_ALOUD_FIXTURE_WORD_SECONDS"] = "0.08"
        app.launch()
        dismissGestureCoachIfNeeded(in: app)

        app.buttons["More"].tap()
        app.buttons["Read aloud (AI voice)"].tap()
        let threadline = app.descendants(matching: .any)["reader.threadline"]
        XCTAssertTrue(threadline.waitForExistence(timeout: 3))

        let reachedDeepCursor = NSPredicate { object, _ in
            guard let element = object as? XCUIElement else { return false }
            let digits = self.narratedWord(on: element).filter(\.isNumber)
            return Int(digits).map { $0 >= 80 } ?? false
        }
        let result = XCTWaiter.wait(
            for: [XCTNSPredicateExpectation(predicate: reachedDeepCursor, object: threadline)],
            timeout: 12)
        XCTAssertEqual(result, .completed, "Narration did not reach the deep-text cue")

        let verticalBar = app.otherElements.matching(
            NSPredicate(format: "label BEGINSWITH 'Vertical scroll bar'")).firstMatch
        XCTAssertTrue(verticalBar.waitForExistence(timeout: 2))
        let scrollValue = verticalBar.value as? String
        XCTAssertNotEqual(scrollValue, "0%",
                          "Threadline must scroll to keep the narrated word in view")

        app.buttons["More"].tap()
        app.buttons["Stop read aloud"].tap()
    }

    func testNarrationDockPausesResumesAndChangesRate() throws {
        let app = XCUIApplication()
        app.launchEnvironment["SKIM_SAMPLE"] =
            "Alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu."
        app.launchEnvironment["SKIM_READ_ALOUD_FIXTURE"] = "1"
        app.launchEnvironment["SKIM_READ_ALOUD_FIXTURE_KEY"] = "1"
        app.launchEnvironment["SKIM_READ_ALOUD_FIXTURE_WORD_SECONDS"] = "0.45"
        app.launchEnvironment["SKIM_READ_ALOUD_FIXTURE_RATE"] = "1"
        app.launch()
        dismissGestureCoachIfNeeded(in: app)

        app.buttons["More"].tap()
        app.buttons["Read aloud (AI voice)"].tap()
        let threadline = app.descendants(matching: .any)["reader.threadline"]
        XCTAssertTrue(threadline.waitForExistence(timeout: 3))

        let transport = app.buttons["reader.read-aloud-toggle"]
        let slower = app.buttons["reader.read-aloud-slower"]
        let faster = app.buttons["reader.read-aloud-faster"]
        let rate = app.buttons["reader.read-aloud-rate"]
        XCTAssertTrue(transport.waitForExistence(timeout: 3))
        XCTAssertTrue(slower.exists)
        XCTAssertTrue(faster.exists)
        XCTAssertTrue(rate.exists)

        let pauseReady = NSPredicate(format: "label == 'Pause narration'")
        XCTAssertEqual(
            XCTWaiter.wait(
                for: [XCTNSPredicateExpectation(predicate: pauseReady, object: transport)],
                timeout: 3),
            .completed)
        transport.tap()

        let parkedWord = narratedWord(on: threadline)
        Thread.sleep(forTimeInterval: 0.9)
        XCTAssertEqual(narratedWord(on: threadline), parkedWord,
                       "The timestamp cursor must remain still while narration is paused")
        XCTAssertEqual(transport.label, "Resume narration")

        let oldRate = faster.value as? String
        faster.tap()
        XCTAssertNotEqual(faster.value as? String, oldRate,
                          "The faster detent must update the visible narration rate")
        XCTAssertEqual(rate.value as? String, "1.25×")
        rate.tap()
        XCTAssertEqual(rate.value as? String, "1×",
                       "Tapping the compact rate readout must restore natural speed")

        transport.tap()
        XCTAssertEqual(transport.label, "Pause narration")
        let cursorMoves = NSPredicate { object, _ in
            guard let element = object as? XCUIElement else { return false }
            return self.narratedWord(on: element) != parkedWord
        }
        XCTAssertEqual(
            XCTWaiter.wait(
                for: [XCTNSPredicateExpectation(predicate: cursorMoves, object: threadline)],
                timeout: 3),
            .completed,
            "Resuming must continue the same synchronized chunk")
    }

    func testNarrationBackTenSecondsRewindsAudioAndCursorTogether() throws {
        let app = XCUIApplication()
        let words = (0..<80).map { String(format: "word%03d", $0) }
        app.launchArguments += ["-skim.startInCruise", "NO"]
        app.launchEnvironment["SKIM_SAMPLE"] = words.joined(separator: " ") + "."
        app.launchEnvironment["SKIM_READ_ALOUD_FIXTURE"] = "1"
        app.launchEnvironment["SKIM_READ_ALOUD_FIXTURE_KEY"] = "1"
        app.launchEnvironment["SKIM_READ_ALOUD_FIXTURE_WORD_SECONDS"] = "0.2"
        app.launchEnvironment["SKIM_READ_ALOUD_FIXTURE_RATE"] = "2"
        app.launch()
        dismissGestureCoachIfNeeded(in: app)

        app.buttons["More"].tap()
        app.buttons["Read aloud (AI voice)"].tap()
        let threadline = app.descendants(matching: .any)["reader.threadline"]
        XCTAssertTrue(threadline.waitForExistence(timeout: 3))

        let rewind = app.buttons["reader.read-aloud-back-10"]
        XCTAssertTrue(rewind.waitForExistence(timeout: 3))
        let reachedTwelveSeconds = NSPredicate { object, _ in
            guard let element = object as? XCUIElement else { return false }
            let digits = self.narratedWord(on: element).filter(\.isNumber)
            return Int(digits).map { $0 >= 60 } ?? false
        }
        XCTAssertEqual(
            XCTWaiter.wait(
                for: [XCTNSPredicateExpectation(
                    predicate: reachedTwelveSeconds, object: threadline)],
                timeout: 10),
            .completed,
            "Narration never reached a point where a full ten-second replay was possible")

        let beforeIndex = Int(narratedWord(on: threadline).filter(\.isNumber)) ?? 0
        rewind.tap()
        // Park immediately so XCUI's one-second predicate polling cannot consume
        // several seconds of intentionally accelerated fixture audio after seek.
        app.buttons["reader.read-aloud-toggle"].tap()
        let afterIndex = Int(narratedWord(on: threadline).filter(\.isNumber)) ?? beforeIndex
        XCTAssertLessThanOrEqual(
            afterIndex, beforeIndex - 30,
            "Ten-second replay must seek the sound and timestamp cursor as one operation")
    }

    func testNarrationContinuesAcrossAppSwitch() throws {
        let app = XCUIApplication()
        // User preferences persist on a physical test device. Override Cruise in
        // the volatile argument domain so the fixture waits for the test instead
        // of racing to the completion screen at the owner's saved reading speed.
        app.launchArguments += ["-skim.startInCruise", "NO"]
        app.launchEnvironment["SKIM_SAMPLE"] =
            "Alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu nu xi omicron pi rho sigma tau upsilon."
        app.launchEnvironment["SKIM_READ_ALOUD_FIXTURE"] = "1"
        app.launchEnvironment["SKIM_READ_ALOUD_FIXTURE_KEY"] = "1"
        app.launchEnvironment["SKIM_READ_ALOUD_FIXTURE_WORD_SECONDS"] = "0.5"
        app.launchEnvironment["SKIM_READ_ALOUD_FIXTURE_RATE"] = "1"
        app.launch()
        dismissGestureCoachIfNeeded(in: app)

        let more = app.buttons["More"]
        XCTAssertTrue(more.waitForExistence(timeout: 3))
        more.tap()
        app.buttons["Read aloud (AI voice)"].tap()
        let threadline = app.descendants(matching: .any)["reader.threadline"]
        XCTAssertTrue(threadline.waitForExistence(timeout: 3))

        let transport = app.buttons["reader.read-aloud-toggle"]
        let pauseReady = NSPredicate(format: "label == 'Pause narration'")
        XCTAssertEqual(
            XCTWaiter.wait(
                for: [XCTNSPredicateExpectation(predicate: pauseReady, object: transport)],
                timeout: 3),
            .completed)

        let foregroundWord = narratedWord(on: threadline)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 1.5)
        app.activate()

        XCTAssertTrue(threadline.waitForExistence(timeout: 3))
        XCTAssertNotEqual(narratedWord(on: threadline), foregroundWord,
                          "Narration must keep advancing while another app is foreground")
        XCTAssertEqual(transport.label, "Pause narration",
                       "Returning to Skim must preserve the active background session")
    }

    func testLatexExpressionIsExposedAsTypesetMath() throws {
        let app = XCUIApplication()
        app.launchEnvironment["SKIM_SAMPLE"] = #"\epsilon then $x + y$ and \[\frac{a}{b} + c\]."#
        app.launchEnvironment["SKIM_READ_ALOUD_FIXTURE"] = "1"
        app.launchEnvironment["SKIM_READ_ALOUD_FIXTURE_KEY"] = "1"
        // Long enough for XCUI's coarse accessibility polling to observe each
        // rendered equation without changing the production timing path.
        app.launchEnvironment["SKIM_READ_ALOUD_FIXTURE_WORD_SECONDS"] = "0.7"
        app.launchEnvironment["SKIM_READ_ALOUD_FIXTURE_RATE"] = "1"
        app.launch()
        dismissGestureCoachIfNeeded(in: app)

        let activeWord = app.descendants(matching: .any)["reader.active-word"]
        XCTAssertTrue(activeWord.waitForExistence(timeout: 3))
        XCTAssertEqual(activeWord.label, #"\epsilon"#)
        XCTAssertEqual(activeWord.value as? String, "Typeset math",
                       "A LaTeX command must use the native math rendering path")

        app.buttons["More"].tap()
        app.buttons["Read aloud (AI voice)"].tap()
        let threadline = app.descendants(matching: .any)["reader.threadline"]
        XCTAssertTrue(threadline.waitForExistence(timeout: 3))
        waitForNarratedWord("x + y", on: threadline, timeout: 3)
        waitForNarratedWord(#"\frac{a}{b} + c"#, on: threadline, timeout: 4)
    }

    /// The final feel/timing gate: this runs only on a physical iPhone and uses
    /// the real Keychain-backed API key plus the shipping OpenAI provider. The
    /// simulator suite exercises the same UI deterministically with local audio.
    func testLiveOpenAINarrationOnPhysicalDevice() throws {
#if targetEnvironment(simulator)
        throw XCTSkip("Real OpenAI narration is a physical-device-only verification")
#else
        let app = XCUIApplication()
        // A persisted Cruise preference would begin the visual reader before
        // this test can open the narration menu. Keep the live provider gate
        // parked and deterministic without changing the owner's saved setting.
        app.launchArguments += ["-skim.startInCruise", "NO"]
        let prose = """
        Aurora opened the workshop before sunrise. Copper tools rested beside cedar boxes while rain tapped the windows. She lifted a weathered notebook and followed its careful directions. Beyond the doorway, neighbors carried lanterns toward the river path. Each page described a different landmark: the old bridge, the saffron garden, the quiet mill, and the bell tower above the square. By morning, the scattered clues formed one clear route through town. Aurora closed the notebook, packed the tools, and joined the waiting group outside.
        """
        app.launchEnvironment["SKIM_SAMPLE"] = prose
        app.launch()
        dismissGestureCoachIfNeeded(in: app)

        let activeWord = app.descendants(matching: .any)["reader.active-word"]
        XCTAssertTrue(activeWord.waitForExistence(timeout: 5))
        let firstWord = activeWord.label

        app.buttons["More"].tap()
        let readAloud = app.buttons["Read aloud (AI voice)"]
        XCTAssertTrue(readAloud.waitForExistence(timeout: 3),
                      "Store an OpenAI API key in AI Features before this device pass")
        readAloud.tap()
        XCTAssertTrue(activeWord.waitForNonExistence(timeout: 3))
        let threadline = app.descendants(matching: .any)["reader.threadline"]
        XCTAssertTrue(threadline.waitForExistence(timeout: 5))

        let cursorAdvanced = NSPredicate { object, _ in
            guard let element = object as? XCUIElement else { return false }
            let word = self.narratedWord(on: element)
            return element.exists && !word.isEmpty && word != firstWord
        }
        let advanceResult = XCTWaiter.wait(
            for: [XCTNSPredicateExpectation(predicate: cursorAdvanced, object: threadline)],
            timeout: 90)
        XCTAssertEqual(advanceResult, .completed,
                       "Real narration never advanced the timestamp-driven cursor")

        XCTAssertTrue(app.staticTexts["Done"].waitForExistence(timeout: 90),
                      "Real MP3 playback did not finish cleanly")
        XCTAssertFalse(app.staticTexts["OpenAI returned no voice audio."].exists,
                       "Natural MP3 completion was misreported as empty audio")
#endif
    }

    private func dismissGestureCoachIfNeeded(in app: XCUIApplication) {
        let gotIt = app.buttons["Got it"]
        if gotIt.waitForExistence(timeout: 0.7) { gotIt.tap() }
    }

    private func narratedWord(on element: XCUIElement) -> String {
        (element.value as? String) ?? ""
    }

    private func scrub(_ element: XCUIElement, from: CGFloat, to: CGFloat) {
        let start = element.coordinate(withNormalizedOffset: CGVector(dx: from, dy: 0.5))
        let end = element.coordinate(withNormalizedOffset: CGVector(dx: to, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: end)
    }

    private func waitForNarratedWord(
        _ word: String,
        on element: XCUIElement,
        timeout: TimeInterval
    ) {
        let predicate = NSPredicate { object, _ in
            guard let element = object as? XCUIElement else { return false }
            return self.narratedWord(on: element).lowercased() == word.lowercased()
        }
        let result = XCTWaiter.wait(
            for: [XCTNSPredicateExpectation(predicate: predicate, object: element)],
            timeout: timeout)
        XCTAssertEqual(result, .completed, "Expected synchronized narrated word: \(word)")
    }
}
