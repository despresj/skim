import XCTest
@testable import Skim

final class PDFProofSelectionTests: XCTestCase {
    func testSelectionSurvivesWhenItRemainsVisible() {
        XCTAssertEqual(
            PDFProofView.reconciledSelection(
                "selected",
                visibleBlockIDs: ["first", "selected", "last"]),
            "selected")
    }

    func testSelectionMovesToFirstVisibleBlockWhenEditRemovesIt() {
        XCTAssertEqual(
            PDFProofView.reconciledSelection(
                "removed-by-edit",
                visibleBlockIDs: ["next-review", "later-review"]),
            "next-review")
    }

    func testSelectionClearsWhenFlagResolutionEmptiesFilter() {
        XCTAssertNil(
            PDFProofView.reconciledSelection(
                "last-flagged-block",
                visibleBlockIDs: []))
    }
}
