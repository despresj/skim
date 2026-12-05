import XCTest
@testable import Skim

@MainActor
final class ReaderPDFLibraryTests: XCTestCase {
    func testDocumentOnlyLibraryOpensAndResumesActiveSectionWithWordSource() throws {
        let store = try SkimStore(path: ":memory:")
        let fixture = try makeDocument(in: store)
        defer { try? FileManager.default.removeItem(at: fixture.directory) }

        let viewModel = ReaderViewModel(store: store)
        viewModel.openRecents()

        XCTAssertTrue(viewModel.isLibraryPresented)
        XCTAssertNil(viewModel.pendingResume, "PDF child reads must not leak into legacy recents")
        XCTAssertEqual(viewModel.documentSummaries.map(\.document.id), [fixture.document.id])

        let summary = try XCTUnwrap(viewModel.documentSummaries.first)
        viewModel.resumeDocument(summary)

        XCTAssertEqual(viewModel.currentReadId, fixture.reads[0].id)
        XCTAssertEqual(viewModel.currentDocumentSection?.id, fixture.sections[0].id)
        XCTAssertEqual(viewModel.nextDocumentSection?.id, fixture.sections[1].id)
        let source = try XCTUnwrap(viewModel.pdfSourceContext)
        XCTAssertEqual(source.pageIndex, 0)
        XCTAssertEqual(source.granularity, .word)
        XCTAssertEqual(source.region.x, 0.10, accuracy: 0.0001)
    }

    func testCompletedImportPreservesLoadedReadAndCanContinueToNextSection() throws {
        let store = try SkimStore(path: ":memory:")
        let fixture = try makeDocument(in: store)
        defer { try? FileManager.default.removeItem(at: fixture.directory) }

        let viewModel = ReaderViewModel(store: store)
        viewModel.load("A note already being read.")
        let existingReadID = try XCTUnwrap(viewModel.currentReadId)

        viewModel.pdfImportFinished(documentID: fixture.document.id)

        XCTAssertEqual(viewModel.currentReadId, existingReadID)
        XCTAssertEqual(viewModel.documentSummaries.count, 1)

        let summary = try XCTUnwrap(viewModel.documentSummaries.first)
        viewModel.clearText()
        viewModel.resumeDocument(summary)
        viewModel.continueToNextDocumentSection()
        XCTAssertEqual(viewModel.currentReadId, fixture.reads[1].id)
        XCTAssertEqual(try store.document(id: fixture.document.id)?.activeSectionId,
                       fixture.sections[1].id)
    }

    func testDeletingRetainedSourceKeepsParsedDocumentAndReads() throws {
        let store = try SkimStore(path: ":memory:")
        let fixture = try makeDocument(in: store)
        defer { try? FileManager.default.removeItem(at: fixture.directory) }

        let viewModel = ReaderViewModel(store: store)
        viewModel.refreshRecents()
        let summary = try XCTUnwrap(viewModel.documentSummaries.first)
        XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.sourceURL.path))

        viewModel.deleteDocumentSource(summary)

        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.sourceURL.path))
        XCTAssertEqual(try store.document(id: fixture.document.id)?.sourceAvailability, .deleted)
        XCTAssertEqual(try store.readItems(documentId: fixture.document.id).count, 2)
        XCTAssertEqual(try store.sections(documentId: fixture.document.id).count, 2)
    }

    func testDeletingWholeDocumentRemovesDatabaseGraphAndLiveDirectory() throws {
        let store = try SkimStore(path: ":memory:")
        let fixture = try makeDocument(in: store)
        defer { try? FileManager.default.removeItem(at: fixture.directory) }

        let viewModel = ReaderViewModel(store: store)
        viewModel.refreshRecents()
        let summary = try XCTUnwrap(viewModel.documentSummaries.first)

        viewModel.deleteDocument(summary)

        XCTAssertNil(try store.document(id: fixture.document.id))
        XCTAssertTrue(try store.readItems(documentId: fixture.document.id).isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.directory.path))
    }

    func testStartupReconciliationRestoresOrReapsWholeDocumentQuarantine() throws {
        let store = try SkimStore(path: ":memory:")
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("skim-quarantine-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let fixture = try makeDocument(in: store, root: root)

        let rollbackQuarantine = root.appendingPathComponent(
            ".quarantine-\(fixture.document.id)-\(UUID().uuidString)",
            isDirectory: true)
        try FileManager.default.moveItem(at: fixture.directory, to: rollbackQuarantine)
        AppStore.reconcilePDFQuarantines(in: root, store: store)

        XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.directory.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: rollbackQuarantine.path))

        let committedQuarantine = root.appendingPathComponent(
            ".quarantine-\(fixture.document.id)-\(UUID().uuidString)",
            isDirectory: true)
        try FileManager.default.moveItem(at: fixture.directory, to: committedQuarantine)
        try store.deleteDocument(id: fixture.document.id)
        AppStore.reconcilePDFQuarantines(in: root, store: store)

        XCTAssertFalse(FileManager.default.fileExists(atPath: committedQuarantine.path))
    }

    func testStartupReconciliationRestoresOrReapsSourceQuarantineAndPartial() throws {
        let store = try SkimStore(path: ":memory:")
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("skim-source-quarantine-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let fixture = try makeDocument(in: store, root: root)

        let rollbackQuarantine = fixture.directory.appendingPathComponent(
            ".source-quarantine-\(UUID().uuidString)")
        let stalePartial = fixture.directory.appendingPathComponent(
            ".source-\(UUID().uuidString).partial")
        try FileManager.default.moveItem(at: fixture.sourceURL, to: rollbackQuarantine)
        try Data("incomplete".utf8).write(to: stalePartial)
        AppStore.reconcilePDFQuarantines(in: root, store: store)

        XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.sourceURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: rollbackQuarantine.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: stalePartial.path))

        let committedQuarantine = fixture.directory.appendingPathComponent(
            ".source-quarantine-\(UUID().uuidString)")
        try FileManager.default.moveItem(at: fixture.sourceURL, to: committedQuarantine)
        try store.markDocumentSourceDeleted(id: fixture.document.id, updatedAt: Date())
        AppStore.reconcilePDFQuarantines(in: root, store: store)

        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.sourceURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: committedQuarantine.path))
    }

    func testSourceLensFlagResultDistinguishesCommittedDuplicateAndFailure() throws {
        let store = try SkimStore(path: ":memory:")
        let fixture = try makeDocument(in: store)
        defer { try? FileManager.default.removeItem(at: fixture.directory) }

        let viewModel = ReaderViewModel(store: store)
        viewModel.refreshRecents()
        let summary = try XCTUnwrap(viewModel.documentSummaries.first)
        viewModel.resumeDocument(summary)
        let context = try XCTUnwrap(viewModel.pdfSourceContext)

        XCTAssertEqual(viewModel.flagPDFSource(context), .inserted)
        XCTAssertEqual(
            try store.flags(documentId: context.documentID, status: .unresolved).count,
            1)
        XCTAssertEqual(viewModel.documentLibraryMessage, "Source issue flagged for Proof.")

        XCTAssertEqual(viewModel.flagPDFSource(context), .alreadyFlagged)
        XCTAssertEqual(
            try store.flags(documentId: context.documentID, status: .unresolved).count,
            1,
            "A duplicate action must not create a second unresolved flag")
        XCTAssertEqual(viewModel.documentLibraryMessage, "This source passage is already flagged.")

        var invalidContext = context
        invalidContext.documentID = UUID().uuidString
        XCTAssertEqual(viewModel.flagPDFSource(invalidContext), .failed)
        XCTAssertEqual(viewModel.documentLibraryMessage, "Couldn’t flag this source passage.")
        XCTAssertTrue(try store.flags(documentId: invalidContext.documentID).isEmpty)
    }

    private struct Fixture {
        let document: ImportedDocument
        let sections: [DocumentSection]
        let reads: [ReadItem]
        let directory: URL
        let sourceURL: URL
    }

    private func makeDocument(in store: SkimStore, root: URL? = nil) throws -> Fixture {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let documentID = UUID().uuidString
        let directory = try (root ?? AppStore.documentsDirectory())
            .appendingPathComponent(documentID, isDirectory: true)
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true)
        let sourceURL = directory.appendingPathComponent("source.pdf")
        try Data("%PDF-test".utf8).write(to: sourceURL)

        let sectionIDs = [UUID().uuidString, UUID().uuidString]
        let readIDs = [UUID().uuidString, UUID().uuidString]
        let blockIDs = [UUID().uuidString, UUID().uuidString]
        let bodies = ["Alpha beta.", "Gamma delta."]
        let sections = (0..<2).map { index in
            DocumentSection(
                id: sectionIDs[index],
                documentId: documentID,
                readItemId: readIDs[index],
                title: "Section \(index + 1)",
                ordinal: index,
                origin: .automatic,
                blockIds: [blockIDs[index]],
                pageStart: index,
                pageEnd: index,
                wordCount: 2,
                createdAt: now,
                updatedAt: now)
        }
        let reads = (0..<2).map { index in
            ReadItem(
                id: readIDs[index],
                title: sections[index].title,
                body: bodies[index],
                source: .pdfDocument,
                sourcePath: sourceURL.path,
                textHash: TextHash.of(bodies[index]),
                wordCount: 2,
                createdAt: now,
                updatedAt: now,
                lastWpm: 400,
                status: .active,
                tokenizerVersion: Ledger.segmentationVersion,
                documentId: documentID,
                sectionId: sectionIDs[index],
                sectionOrdinal: index)
        }
        let blocks = (0..<2).map { index in
            DocumentBlock(
                id: blockIDs[index],
                documentId: documentID,
                kind: .paragraph,
                extractedText: bodies[index],
                originalOrdinal: index,
                pageStart: index,
                extractionConfidence: 0.96,
                sourceRegions: [SourceRegion(
                    pageIndex: index,
                    rects: [.init(x: 0.1, y: 0.7, width: 0.7, height: 0.08)],
                    extractionMethod: .embeddedText,
                    granularity: .word,
                    confidence: 0.96,
                    sourceText: bodies[index],
                    wordAlignments: [.init(
                        readingRange: .init(location: 0, length: 5),
                        rect: .init(x: 0.1, y: 0.7, width: 0.18, height: 0.08),
                        confidence: 0.98)])],
                sectionId: sectionIDs[index],
                canonicalRange: .init(location: 0, length: bodies[index].utf16.count),
                createdAt: now,
                updatedAt: now)
        }
        let document = ImportedDocument(
            id: documentID,
            title: "Test PDF",
            sourceFilename: "test.pdf",
            localSourcePath: sourceURL.path,
            pageCount: 2,
            importState: .ready,
            checkpointPage: 1,
            sourceAvailability: .retained,
            createdAt: now,
            updatedAt: now,
            approvedAt: now,
            activeSectionId: sectionIDs[0])
        try store.finalizeDocument(
            document,
            sections: sections,
            readItems: reads,
            assembledBlocks: blocks)
        return Fixture(
            document: document,
            sections: sections,
            reads: reads,
            directory: directory,
            sourceURL: sourceURL)
    }
}
