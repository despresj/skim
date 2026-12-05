import Foundation
import XCTest
@testable import Skim

/// Known issue for 1.0 (code review 2026-12-05, finding #7), reproduced here.
///
/// The reader's word anchors are UTF-16 offsets into the Markdown-stripped text
/// (`Ledger.tokenize`), but `PDFSectionAssembler` stamps block ranges in the raw
/// assembled text. Every stripped marker ("1. ", "## ", "**") shifts later
/// words, so the first words after a numbered heading resolve to the previous
/// block and Source Lens / "read from here" land one passage early.
///
/// A correct fix needs a stripped-to-raw offset map threaded through proof
/// split/merge, revision progress mapping, and word-alignment lookup, so it is
/// deferred past 1.0. `XCTExpectFailure` keeps the suite green and turns into an
/// unexpected pass the moment the mapping is fixed — then delete the wrapper.
final class PDFSourceLensOffsetTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    func testFirstWordAfterStrippedMarkerResolvesToItsOwnBlock() {
        let blocks = [
            block("heading", "1. Introduction", 0),
            block("body", "Deep **learning** works - mostly.", 1),
            block("next", "## Second part begins here.", 2),
        ]
        let section = DocumentSection(
            id: "lens-section", documentId: "lens", title: "Intro", ordinal: 0,
            origin: .automatic, blockIds: blocks.map(\.id), pageStart: 0, pageEnd: 2,
            wordCount: 10, createdAt: now, updatedAt: now)
        let assembly = PDFSectionAssembler.assemble(section: section, blocks: blocks)
        let ledger = Ledger.tokenize(assembly.text)

        // Same rule as SkimStore.sourceBlock: start <= offset < end, latest start wins.
        func owner(_ offset: Int) -> String? {
            assembly.blocks
                .filter { block in
                    block.canonicalRange.map { $0.location <= offset && offset < $0.upperBound } ?? false
                }
                .max { ($0.canonicalRange?.location ?? 0) < ($1.canonicalRange?.location ?? 0) }?
                .id
        }
        let anchorsByWord = Dictionary(
            zip(ledger.tokens.map(\.word.text), ledger.anchors),
            uniquingKeysWith: { first, _ in first })

        // Unaffected: words before any stripped marker, and words deep in a block.
        XCTAssertEqual(anchorsByWord["Introduction"].flatMap(owner), "heading")
        XCTAssertEqual(anchorsByWord["mostly."].flatMap(owner), "body")

        XCTExpectFailure("Known issue #7: block ranges are raw offsets, reader anchors are stripped offsets") {
            XCTAssertEqual(anchorsByWord["Deep"].flatMap(owner), "body")
            XCTAssertEqual(anchorsByWord["Second"].flatMap(owner), "next")
        }
    }

    private func block(_ id: String, _ text: String, _ ordinal: Int) -> DocumentBlock {
        DocumentBlock(
            id: id, documentId: "lens", kind: .paragraph, extractedText: text,
            originalOrdinal: ordinal, pageStart: ordinal, extractionConfidence: 0.95,
            sourceRegions: [], createdAt: now, updatedAt: now)
    }
}
