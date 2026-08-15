import XCTest

@MainActor
final class ReadPinningUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testPinPersistsAcrossRelaunchAndCanBeRemovedFromPinnedTab() throws {
        let app = XCUIApplication()
        app.launchEnvironment["SKIM_PINNED_TABS_FIXTURE"] = "1"
        app.launch()

        XCTAssertTrue(app.staticTexts["Pick up where you left off"]
            .waitForExistence(timeout: 4))
        let recentTab = app.buttons["resume.tab.recent"]
        let pinnedTab = app.buttons["resume.tab.pinned"]
        let newTextButton = app.buttons["resume.new-text"]
        XCTAssertTrue(recentTab.exists)
        XCTAssertTrue(pinnedTab.exists)
        XCTAssertTrue(newTextButton.exists)
        XCTAssertLessThanOrEqual(pinnedTab.frame.maxY, newTextButton.frame.minY,
                                 "The tabs should sit immediately above New Text")
        XCTAssertGreaterThan(pinnedTab.frame.midY, app.frame.midY,
                             "The tabs should remain in the lower thumb-reach area")

        pinnedTab.tap()
        XCTAssertTrue(app.staticTexts["No pinned notes yet"].waitForExistence(timeout: 2))

        recentTab.tap()
        let pin = app.buttons["resume.pin.ui-pin-active"]
        XCTAssertTrue(pin.waitForExistence(timeout: 2))
        XCTAssertTrue(pin.label.hasPrefix("Pin Quarterly planning notes"))
        pin.tap()

        pinnedTab.tap()
        let persistedPin = app.buttons["resume.pin.ui-pin-active"]
        XCTAssertTrue(persistedPin.waitForExistence(timeout: 2))
        XCTAssertTrue(persistedPin.label.hasPrefix("Unpin Quarterly planning notes"))

        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["Pick up where you left off"]
            .waitForExistence(timeout: 4))
        app.buttons["resume.tab.pinned"].tap()
        XCTAssertTrue(app.buttons["resume.pin.ui-pin-active"].waitForExistence(timeout: 2),
                      "The pinned note must survive a full process relaunch")

        app.buttons["resume.pin.ui-pin-active"].tap()
        XCTAssertTrue(app.staticTexts["No pinned notes yet"].waitForExistence(timeout: 2))
    }
}
