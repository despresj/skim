import UIKit
import XCTest

@MainActor
final class PDFImportUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testIPadSampleImportOpensSideBySideProof() throws {
        let app = try launchSampleImport()
        let sourcePDF = sourcePDF(in: app)
        let parsedText = parsedText(in: app)

        XCTAssertTrue(sourcePDF.waitForExistence(timeout: 5), "The source PDF pane must be visible")
        XCTAssertTrue(parsedHeading(in: app).waitForExistence(timeout: 5), "The parsed-text pane must be visible")
        XCTAssertTrue(parsedText.waitForExistence(timeout: 5), "Extracted text should appear in Proof")
        XCTAssertTrue(reviewFilter(in: app).exists, "Parsed-text review filters should be available")
        XCTAssertTrue(linkedSyncButton(in: app).exists, "Source/text synchronization should be controllable")
        XCTAssertTrue(sectionsButton(in: app).exists, "The approved proof should lead into section review")

        assertSideBySide(sourcePDF: sourcePDF, parsedText: parsedText, context: "portrait")
        keepScreenshot(of: app, named: "PDF Proof — iPad side by side")
    }

    func testIPadProofSurvivesPortraitLandscapePortraitRotation() throws {
        let app = try launchSampleImport()

        assertSideBySide(
            sourcePDF: sourcePDF(in: app),
            parsedText: parsedText(in: app),
            context: "initial portrait")
        keepScreenshot(of: app, named: "PDF Proof rotation — portrait before")

        rotate(app, to: .landscapeRight, expectingLandscape: true)
        XCTAssertTrue(proofTitle(in: app).exists, "Proof should remain mounted after rotating to landscape")
        assertSideBySide(
            sourcePDF: sourcePDF(in: app),
            parsedText: parsedText(in: app),
            context: "landscape")
        keepScreenshot(of: app, named: "PDF Proof rotation — landscape")

        rotate(app, to: .portrait, expectingLandscape: false)
        XCTAssertTrue(proofTitle(in: app).exists, "Proof should remain mounted after returning to portrait")
        assertSideBySide(
            sourcePDF: sourcePDF(in: app),
            parsedText: parsedText(in: app),
            context: "returned portrait")
        keepScreenshot(of: app, named: "PDF Proof rotation — portrait after")
    }

    func testIPadProofControlsAndSectionsRoundTrip() throws {
        let app = try launchSampleImport()

        let review = reviewFilter(in: app)
        XCTAssertTrue(review.waitForExistence(timeout: 3))
        review.tap()
        XCTAssertTrue(review.isSelected, "Needs review should expose its selected state")

        let flagged = button(in: app, label: "Show flagged blocks")
        XCTAssertTrue(flagged.waitForExistence(timeout: 3))
        flagged.tap()
        XCTAssertTrue(flagged.isSelected, "Flagged should expose its selected state")

        let all = button(in: app, label: "Show all blocks")
        XCTAssertTrue(all.waitForExistence(timeout: 3))
        all.tap()
        XCTAssertTrue(all.isSelected, "All should expose its selected state")

        let linked = linkedSyncButton(in: app)
        XCTAssertTrue(linked.waitForExistence(timeout: 3))
        linked.tap()

        let unlinked = button(in: app, label: "Link source and text")
        XCTAssertTrue(unlinked.waitForExistence(timeout: 3), "The sync control should announce its unlinked state")
        unlinked.tap()
        XCTAssertTrue(
            linkedSyncButton(in: app).waitForExistence(timeout: 3),
            "The sync control should return to its linked state")
        keepScreenshot(of: app, named: "PDF Proof — filters and synchronization")

        let sections = sectionsButton(in: app)
        XCTAssertTrue(sections.waitForExistence(timeout: 3))
        sections.tap()

        let sectionReview = app.descendants(matching: .any)["pdf-sections"]
        XCTAssertTrue(sectionReview.waitForExistence(timeout: 5), "Sections should open from an approved Proof")
        XCTAssertTrue(
            button(in: app, label: "Add to Reads").exists,
            "Section Review should offer Add to Reads")
        keepScreenshot(of: app, named: "PDF Proof — section review")

        let backToProof = button(in: app, label: "Proof")
        XCTAssertTrue(backToProof.waitForExistence(timeout: 3))
        backToProof.tap()

        XCTAssertTrue(proofTitle(in: app).waitForExistence(timeout: 5), "Back should restore the Proof workspace")
        XCTAssertTrue(sourcePDF(in: app).waitForExistence(timeout: 5), "The restored Proof should reopen its PDF pane")
        XCTAssertTrue(parsedText(in: app).waitForExistence(timeout: 5), "The restored Proof should reopen parsed text")
        keepScreenshot(of: app, named: "PDF Proof — returned from sections")
    }

    func testLinkedAndUnlinkedSourceNavigationKeepsTheExpectedReadingPassage() throws {
        let app = try launchSampleImport()

        XCTAssertTrue(pageIndicator(in: app, page: 1).waitForExistence(timeout: 3))
        XCTAssertTrue(readingText(in: app, page: 1).waitForExistence(timeout: 3))
        XCTAssertTrue(selectedReadingBlock(in: app, page: 1).waitForExistence(timeout: 3))

        let nextPage = button(in: app, label: "Next page")
        XCTAssertTrue(nextPage.waitForExistence(timeout: 3))
        nextPage.tap()

        XCTAssertTrue(
            pageIndicator(in: app, page: 2).waitForExistence(timeout: 3),
            "Source navigation should move the PDF to page 2")
        XCTAssertTrue(
            readingText(in: app, page: 2).waitForExistence(timeout: 3),
            "A linked source change should reveal the page-2 reading passage")
        XCTAssertTrue(
            selectedReadingBlock(in: app, page: 2).waitForExistence(timeout: 3),
            "A linked source change should select a page-2 reading block")

        linkedSyncButton(in: app).tap()
        XCTAssertTrue(
            button(in: app, label: "Link source and text").waitForExistence(timeout: 3),
            "The synchronization control should expose its unlinked state")

        let previousPage = button(in: app, label: "Previous page")
        XCTAssertTrue(previousPage.waitForExistence(timeout: 3))
        previousPage.tap()

        XCTAssertTrue(
            pageIndicator(in: app, page: 1).waitForExistence(timeout: 3),
            "The source should move independently while synchronization is unlocked")
        XCTAssertTrue(
            selectedReadingBlock(in: app, page: 2).exists,
            "Unlocked source navigation must keep the page-2 reading passage selected")

        button(in: app, label: "Link source and text").tap()
        XCTAssertTrue(
            pageIndicator(in: app, page: 2).waitForExistence(timeout: 3),
            "Relinking should bring the source back to the selected page-2 passage")
        XCTAssertTrue(selectedReadingBlock(in: app, page: 2).exists)
        XCTAssertTrue(linkedSyncButton(in: app).exists)
        keepScreenshot(of: app, named: "PDF Proof — linked and unlinked navigation")
    }

    func testNonDefaultProofWorkspaceSurvivesRotationAndSectionsRoundTrip() throws {
        let app = try launchSampleImport()

        let markdown = button(in: app, label: "Markdown")
        XCTAssertTrue(markdown.waitForExistence(timeout: 3))
        markdown.tap()
        XCTAssertTrue(markdown.isSelected)

        linkedSyncButton(in: app).tap()
        XCTAssertTrue(button(in: app, label: "Link source and text").waitForExistence(timeout: 3))

        let nextPage = button(in: app, label: "Next page")
        XCTAssertTrue(nextPage.waitForExistence(timeout: 3))
        nextPage.tap()
        XCTAssertTrue(pageIndicator(in: app, page: 2).waitForExistence(timeout: 3))

        rotate(app, to: .landscapeRight, expectingLandscape: true)
        assertNonDefaultWorkspace(in: app, context: "after rotation")

        let sections = sectionsButton(in: app)
        XCTAssertTrue(sections.waitForExistence(timeout: 3))
        sections.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["pdf-sections"].waitForExistence(timeout: 5),
            "Sections should open from the configured Proof workspace")

        let backToProof = button(in: app, label: "Proof")
        XCTAssertTrue(backToProof.waitForExistence(timeout: 3))
        backToProof.tap()
        XCTAssertTrue(proofTitle(in: app).waitForExistence(timeout: 5))

        assertNonDefaultWorkspace(in: app, context: "after returning from Sections")
        keepScreenshot(of: app, named: "PDF Proof — persisted workspace state")
    }

    func testCompactProofCanSwitchBetweenSourceAndReadingText() throws {
        let app = try launchSampleImport()
        // SwiftUI can flatten a segmented Picker into its buttons at large
        // accessibility sizes, so locate the stable segment labels directly.
        let sourceSegment = button(in: app, label: "Source")
        let readingSegment = button(in: app, label: "Reading text")
        guard sourceSegment.waitForExistence(timeout: 2), readingSegment.exists else {
            throw XCTSkip(
                "This full-width iPad destination uses side-by-side Proof. Run on an iPad mini or multitasking-sized window to exercise compact pane switching.")
        }

        sourceSegment.tap()
        XCTAssertTrue(sourcePDF(in: app).waitForExistence(timeout: 5), "Source should mount from the compact pane picker")
        XCTAssertTrue(sourceSegment.isSelected)
        keepScreenshot(of: app, named: "PDF Proof compact — source")

        readingSegment.tap()
        XCTAssertTrue(parsedHeading(in: app).waitForExistence(timeout: 5), "Reading text should remount from the compact pane picker")
        XCTAssertTrue(parsedText(in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(readingSegment.isSelected)
        keepScreenshot(of: app, named: "PDF Proof compact — reading text")
    }

    private func launchSampleImport() throws -> XCUIApplication {
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("PDF Proof iPad coverage runs only on an iPad destination")
        }

        XCUIDevice.shared.orientation = .portrait
        addTeardownBlock { XCUIDevice.shared.orientation = .portrait }

        let app = XCUIApplication()
        app.launchEnvironment["SKIM_PDF_SAMPLE"] = "1"
        app.launch()

        XCTAssertTrue(
            proofTitle(in: app).waitForExistence(timeout: 30),
            "The local two-page fixture should finish extraction and open Proof")
        return app
    }

    private func rotate(
        _ app: XCUIApplication,
        to orientation: UIDeviceOrientation,
        expectingLandscape: Bool
    ) {
        XCUIDevice.shared.orientation = orientation
        let adoptedOrientation = NSPredicate { object, _ in
            guard let app = object as? XCUIApplication else { return false }
            return expectingLandscape
                ? app.frame.width > app.frame.height
                : app.frame.height > app.frame.width
        }
        XCTAssertEqual(
            XCTWaiter.wait(
                for: [XCTNSPredicateExpectation(predicate: adoptedOrientation, object: app)],
                timeout: 5),
            .completed,
            "The app did not adopt the requested iPad orientation")
    }

    private func assertSideBySide(
        sourcePDF: XCUIElement,
        parsedText: XCUIElement,
        context: String
    ) {
        XCTAssertTrue(sourcePDF.waitForExistence(timeout: 5), "The PDF pane is missing in \(context)")
        XCTAssertTrue(parsedText.waitForExistence(timeout: 5), "Parsed text is missing in \(context)")
        XCTAssertGreaterThan(sourcePDF.frame.width, 180)
        XCTAssertGreaterThan(parsedText.frame.width, 180)
        XCTAssertLessThan(
            sourcePDF.frame.midX,
            parsedText.frame.midX,
            "A full-width iPad should keep the source and parsed text side by side in \(context)")
    }

    private func proofTitle(in app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label == %@", "PROOF")).firstMatch
    }

    private func sourcePDF(in app: XCUIApplication) -> XCUIElement {
        app.otherElements.matching(NSPredicate(format: "label == %@", "PDF source")).firstMatch
    }

    private func parsedHeading(in app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label == %@", "READING TEXT")).firstMatch
    }

    private func parsedText(in app: XCUIApplication) -> XCUIElement {
        readingText(in: app, page: 1)
    }

    private func readingText(in app: XCUIApplication, page: Int) -> XCUIElement {
        app.textViews.matching(
            NSPredicate(format: "label == %@", "Reading text on page \(page)")
        ).firstMatch
    }

    private func pageIndicator(in app: XCUIApplication, page: Int) -> XCUIElement {
        app.staticTexts.matching(
            NSPredicate(format: "label == %@", "Page \(page) of 2")
        ).firstMatch
    }

    private func selectedReadingBlock(in app: XCUIApplication, page: Int) -> XCUIElement {
        app.otherElements.matching(
            NSPredicate(
                format: "label CONTAINS %@ AND value CONTAINS %@",
                "block, page \(page)",
                "Selected")
        ).firstMatch
    }

    private func button(in app: XCUIApplication, label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    private func reviewFilter(in app: XCUIApplication) -> XCUIElement {
        button(in: app, label: "Show needs review blocks")
    }

    private func linkedSyncButton(in app: XCUIApplication) -> XCUIElement {
        button(in: app, label: "Unlock source synchronization")
    }

    private func sectionsButton(in app: XCUIApplication) -> XCUIElement {
        button(in: app, label: "Approve proof and review sections")
    }

    private func assertNonDefaultWorkspace(in app: XCUIApplication, context: String) {
        let markdown = button(in: app, label: "Markdown")
        XCTAssertTrue(markdown.waitForExistence(timeout: 3), "Markdown mode is missing \(context)")
        XCTAssertTrue(
            markdown.isSelected,
            "Markdown mode should survive \(context)")
        XCTAssertTrue(
            button(in: app, label: "Link source and text").waitForExistence(timeout: 3),
            "The unlocked synchronization state should survive \(context)")
        XCTAssertTrue(
            pageIndicator(in: app, page: 2).waitForExistence(timeout: 3),
            "The source page should survive \(context)")
    }

    private func keepScreenshot(of app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
