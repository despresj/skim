import UIKit
import XCTest

@MainActor
final class IPadLayoutUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testReaderStaysReadableAcrossIPadRotation() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("iPad layout coverage runs only on an iPad destination")
        }

        XCUIDevice.shared.orientation = .portrait
        addTeardownBlock { XCUIDevice.shared.orientation = .portrait }

        let app = XCUIApplication()
        app.launchArguments += ["-skim.startInCruise", "NO"]
        app.launchEnvironment["SKIM_SAMPLE"] = """
        Skim carries your attention through a passage one word at a time. On iPad,
        the focal word stays anchored while the surrounding context remains
        comfortably readable in portrait, landscape, Split View, and Stage Manager.
        """
        app.launch()
        dismissGestureCoachIfNeeded(in: app)

        assertReaderLayout(in: app, orientation: "portrait")
        keepScreenshot(of: app, named: "iPad reader — portrait")

        XCUIDevice.shared.orientation = .landscapeRight
        let rotated = NSPredicate { object, _ in
            guard let app = object as? XCUIApplication else { return false }
            return app.frame.width > app.frame.height
        }
        XCTAssertEqual(
            XCTWaiter.wait(
                for: [XCTNSPredicateExpectation(predicate: rotated, object: app)],
                timeout: 4),
            .completed,
            "The app did not adopt iPad landscape")

        assertReaderLayout(in: app, orientation: "landscape")
        keepScreenshot(of: app, named: "iPad reader — landscape")
    }

    private func assertReaderLayout(in app: XCUIApplication, orientation: String) {
        let hero = app.descendants(matching: .any)["reader.active-word"]
        let threadline = app.descendants(matching: .any)["reader.threadline"]
        let scrubber = app.descendants(matching: .any)["reader.progress-scrubber"]

        XCTAssertTrue(hero.waitForExistence(timeout: 3))
        XCTAssertTrue(threadline.waitForExistence(timeout: 3))
        XCTAssertTrue(scrubber.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["More"].exists)
        XCTAssertTrue(app.buttons["Back to Reads"].exists)

        XCTAssertLessThan(hero.frame.midX, app.frame.midX,
                          "The focal word should stay in the left reading column in \(orientation)")
        XCTAssertLessThanOrEqual(threadline.frame.width, 724,
                                 "Threadline prose should keep a readable measure in \(orientation)")
        XCTAssertLessThanOrEqual(scrubber.frame.width, 764,
                                 "The progress control should stay reachable in \(orientation)")
        XCTAssertGreaterThanOrEqual(threadline.frame.minX, 0)
        XCTAssertLessThanOrEqual(threadline.frame.maxX, app.frame.maxX)
        XCTAssertGreaterThanOrEqual(scrubber.frame.minX, 0)
        XCTAssertLessThanOrEqual(scrubber.frame.maxX, app.frame.maxX)
    }

    private func dismissGestureCoachIfNeeded(in app: XCUIApplication) {
        let gotIt = app.buttons["Got it"]
        if gotIt.waitForExistence(timeout: 0.7) { gotIt.tap() }
    }

    private func keepScreenshot(of app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
