import CryptoKit
import Foundation
import XCTest
@testable import Skim

@MainActor
final class PDFProofEditingTests: XCTestCase {
    func testSplitAndMergePersistHonestRegionalReadingRanges() async throws {
        let store = try SkimStore(path: ":memory:")
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("skim-pdf-proof-edit-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let documentID = UUID().uuidString
        let blockID = UUID().uuidString
        let sectionID = UUID().uuidString
        let readID = UUID().uuidString
        let directory = root.appendingPathComponent(documentID, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let source = directory.appendingPathComponent("source.pdf")
        try FileManager.default.copyItem(at: try fixtureURL(), to: source)

        let firstText = "Alpha beta gamma."
        let secondText = "Delta epsilon zeta."
        let body = "\(firstText) \(secondText)"
        let secondLocation = ("\(firstText) " as NSString).length
        let now = Date(timeIntervalSince1970: 1_800_000_100)
        let regions = [
            SourceRegion(
                pageIndex: 0,
                rects: [.init(x: 0.1, y: 0.7, width: 0.7, height: 0.08)],
                extractionMethod: .embeddedText,
                confidence: 0.95,
                readingRange: .init(location: 0, length: (firstText as NSString).length)),
            SourceRegion(
                pageIndex: 1,
                rects: [.init(x: 0.1, y: 0.6, width: 0.7, height: 0.08)],
                extractionMethod: .embeddedText,
                confidence: 0.94,
                readingRange: .init(
                    location: secondLocation,
                    length: (secondText as NSString).length)),
        ]
        let block = DocumentBlock(
            id: blockID,
            documentId: documentID,
            kind: .paragraph,
            extractedText: body,
            originalOrdinal: 0,
            pageStart: 0,
            pageEnd: 1,
            extractionConfidence: 0.94,
            sourceRegions: regions,
            createdAt: now,
            updatedAt: now)
        var section = DocumentSection(
            id: sectionID,
            documentId: documentID,
            readItemId: readID,
            title: "Opening",
            ordinal: 0,
            origin: .automatic,
            blockIds: [blockID],
            pageStart: 0,
            pageEnd: 1,
            wordCount: block.wordCount,
            createdAt: now,
            updatedAt: now)
        let assembly = PDFSectionAssembler.assemble(section: section, blocks: [block])
        section.wordCount = Ledger.tokenize(assembly.text).readingTokens.count
        let read = ReadItem(
            id: readID,
            title: section.title,
            body: assembly.text,
            source: .pdfDocument,
            sourcePath: source.path,
            textHash: TextHash.of(assembly.text),
            wordCount: section.wordCount,
            createdAt: now,
            updatedAt: now,
            documentId: documentID,
            sectionId: sectionID,
            sectionOrdinal: 0)
        let document = ImportedDocument(
            id: documentID,
            title: "Proof Edit Fixture",
            sourceFilename: source.lastPathComponent,
            localSourcePath: source.path,
            sourceFileHash: try sha256(source),
            pageCount: 2,
            importState: .ready,
            checkpointPage: 1,
            createdAt: now,
            updatedAt: now,
            approvedAt: now,
            activeSectionId: sectionID)
        try store.finalizeDocument(
            document,
            sections: [section],
            readItems: [read],
            assembledBlocks: assembly.blocks)

        let coordinator = PDFImportCoordinator(store: store, documentsDirectory: root)
        coordinator.openProof(documentID: documentID)
        try await waitForProof(coordinator)

        let original = try XCTUnwrap(coordinator.blocks.first)
        coordinator.splitBlock(original)
        XCTAssertEqual(coordinator.blocks.count, 2)
        let first = coordinator.blocks[0]
        let second = coordinator.blocks[1]
        XCTAssertEqual(first.readingText, firstText)
        XCTAssertEqual(second.readingText, secondText)
        XCTAssertEqual(first.extractedText, firstText)
        XCTAssertEqual(second.extractedText, secondText)
        XCTAssertEqual(first.sourceRegions.map(\.pageIndex), [0])
        XCTAssertEqual(second.sourceRegions.map(\.pageIndex), [1])
        XCTAssertEqual(first.sourceRegions.first?.readingRange, .init(
            location: 0,
            length: (firstText as NSString).length))
        XCTAssertEqual(second.sourceRegions.first?.readingRange, .init(
            location: 0,
            length: (secondText as NSString).length))

        coordinator.mergeBlockWithNext(first)
        let merged = try XCTUnwrap(coordinator.blocks.first)
        XCTAssertEqual(coordinator.blocks.count, 1)
        XCTAssertEqual(merged.readingText, "\(firstText)\n\n\(secondText)")
        XCTAssertEqual(merged.sourceRegions.map(\.pageIndex), [0, 1])
        XCTAssertEqual(merged.sourceRegions[0].readingRange?.location, 0)
        XCTAssertEqual(
            merged.sourceRegions[1].readingRange?.location,
            ("\(firstText)\n\n" as NSString).length)

        var corrected = merged
        corrected.readingText += " Manual correction."
        coordinator.updateBlock(corrected)
        let inMemoryCorrection = try XCTUnwrap(coordinator.blocks.first)
        XCTAssertEqual(
            try store.blocks(documentId: documentID).first?.readingText,
            body,
            "A ready document's approved proof must remain unchanged while the revision is still a draft")
        XCTAssertTrue(inMemoryCorrection.sourceRegions.allSatisfy {
            $0.readingRange == nil && $0.granularity == .block
        })
        XCTAssertEqual(inMemoryCorrection.sourceRegions[0].originalReadingRange, .init(
            location: 0,
            length: (firstText as NSString).length))
        XCTAssertEqual(inMemoryCorrection.sourceRegions[1].originalReadingRange, .init(
            location: ("\(firstText)\n\n" as NSString).length,
            length: (secondText as NSString).length))

        // The dormant extractor ranges must survive closing/reopening Proof, not
        // merely live in coordinator memory for the current sheet.
        coordinator.prepareSections()
        XCTAssertEqual(coordinator.stage, .sectionReview)
        coordinator.finalizeDocument()
        XCTAssertEqual(coordinator.stage, .idle)
        let reopened = PDFImportCoordinator(store: store, documentsDirectory: root)
        reopened.openProof(documentID: documentID)
        try await waitForProof(reopened)
        var reset = try XCTUnwrap(reopened.blocks.first)
        reset.readingText = reset.extractedText
        reopened.updateBlock(reset)
        let restored = try XCTUnwrap(reopened.blocks.first)
        XCTAssertEqual(restored.readingText, "\(firstText)\n\n\(secondText)")
        XCTAssertEqual(restored.sourceRegions[0].readingRange, .init(
            location: 0,
            length: (firstText as NSString).length))
        XCTAssertEqual(restored.sourceRegions[1].readingRange, .init(
            location: ("\(firstText)\n\n" as NSString).length,
            length: (secondText as NSString).length))
        XCTAssertTrue(restored.sourceRegions.allSatisfy { $0.originalReadingRange == nil })
        XCTAssertTrue(restored.sourceRegions.allSatisfy(\.wordAlignments.isEmpty))

        reopened.prepareSections()
        XCTAssertEqual(reopened.stage, .sectionReview)
        reopened.finalizeDocument()
        XCTAssertEqual(reopened.stage, .idle)
        let persisted = try store.blocks(documentId: documentID)
        XCTAssertEqual(persisted.count, 1)
        XCTAssertEqual(persisted.first?.sourceRegions, restored.sourceRegions)
    }

    func testManualSingleRegionEditExpandsCoarseSourceRangeAndCannotReplaceResetBaseline() async throws {
        let store = try SkimStore(path: ":memory:")
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("skim-pdf-proof-baseline-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let documentID = UUID().uuidString
        let directory = root.appendingPathComponent(documentID, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let source = directory.appendingPathComponent("source.pdf")
        try FileManager.default.copyItem(at: try fixtureURL(), to: source)
        let now = Date(timeIntervalSince1970: 1_800_000_150)
        let originalText = "Alpha beta. Gamma delta."
        let block = DocumentBlock(
            documentId: documentID,
            kind: .paragraph,
            extractedText: originalText,
            originalOrdinal: 0,
            pageStart: 0,
            extractionConfidence: 0.95,
            reviewStatus: .needsReview,
            sourceRegions: [SourceRegion(
                pageIndex: 0,
                rects: [.init(x: 0.1, y: 0.7, width: 0.7, height: 0.08)],
                extractionMethod: .embeddedText,
                confidence: 0.95,
                readingRange: .init(location: 0, length: (originalText as NSString).length))],
            createdAt: now,
            updatedAt: now)
        let section = DocumentSection(
            documentId: documentID,
            title: "Opening",
            ordinal: 0,
            origin: .automatic,
            blockIds: [block.id],
            pageStart: 0,
            pageEnd: 0,
            wordCount: block.wordCount,
            createdAt: now,
            updatedAt: now)
        let assembly = PDFSectionAssembler.assemble(section: section, blocks: [block])
        var finalizedSection = section
        finalizedSection.readItemId = UUID().uuidString
        let read = ReadItem(
            id: finalizedSection.readItemId!,
            title: section.title,
            body: assembly.text,
            source: .pdfDocument,
            sourcePath: source.path,
            textHash: TextHash.of(assembly.text),
            wordCount: block.wordCount,
            createdAt: now,
            updatedAt: now,
            documentId: documentID,
            sectionId: section.id,
            sectionOrdinal: 0)
        let document = ImportedDocument(
            id: documentID,
            title: "Baseline Fixture",
            sourceFilename: source.lastPathComponent,
            localSourcePath: source.path,
            sourceFileHash: try sha256(source),
            pageCount: 2,
            importState: .ready,
            checkpointPage: 1,
            createdAt: now,
            updatedAt: now,
            approvedAt: now,
            activeSectionId: section.id)
        try store.finalizeDocument(
            document,
            sections: [finalizedSection],
            readItems: [read],
            assembledBlocks: assembly.blocks)

        let coordinator = PDFImportCoordinator(store: store, documentsDirectory: root)
        coordinator.openProof(documentID: documentID)
        try await waitForProof(coordinator)
        var edited = try XCTUnwrap(coordinator.blocks.first)
        edited.readingText += " Appended correction."
        coordinator.updateBlock(edited)

        let durableEdit = try XCTUnwrap(coordinator.blocks.first)
        XCTAssertEqual(
            durableEdit.reviewStatus,
            .needsReview,
            "Typing a correction must not dismiss the active Needs Review editor before explicit approval")
        XCTAssertEqual(
            durableEdit.sourceRegions.first?.readingRange,
            .init(location: 0, length: (durableEdit.readingText as NSString).length))
        XCTAssertEqual(durableEdit.extractedText, originalText)
        coordinator.splitBlock(durableEdit)
        XCTAssertEqual(coordinator.blocks.count, 1)
        XCTAssertEqual(coordinator.blocks.first?.extractedText, originalText)
        XCTAssertEqual(coordinator.proofNotice?.title, "Reset before splitting")
        XCTAssertEqual(try store.block(id: block.id)?.extractedText, originalText)
    }

    private func waitForProof(_ coordinator: PDFImportCoordinator) async throws {
        for _ in 0..<200 {
            if coordinator.stage == .proof { return }
            if case .failure(let failure) = coordinator.stage {
                XCTFail("Proof failed: \(failure.message)")
                return
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Timed out waiting for retained-source verification")
    }

    private func sha256(_ url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func fixtureURL(
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws -> URL {
        let bundle = Bundle(for: PDFProofEditingTests.self)
        let candidates = [
            bundle.url(
                forResource: "single_column_outline",
                withExtension: "pdf",
                subdirectory: "Fixtures/PDFs"),
            bundle.url(
                forResource: "single_column_outline",
                withExtension: "pdf",
                subdirectory: "PDFs"),
            bundle.url(forResource: "single_column_outline", withExtension: "pdf"),
        ]
        return try XCTUnwrap(
            candidates.compactMap { $0 }.first,
            "Missing bundled PDF fixture",
            file: file,
            line: line)
    }
}
