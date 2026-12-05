import CryptoKit
import XCTest
@testable import Skim

@MainActor
final class PDFSourceIdentityTests: XCTestCase {
    func testOpenProofRejectsAReplacedRetainedPDF() async throws {
        let fixture = try fixtureURL(named: "single_column_outline")
        let replacement = try fixtureURL(named: "two_column")
        let store = try SkimStore(path: ":memory:")
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let documentID = UUID().uuidString
        let documentDirectory = root.appendingPathComponent(documentID, isDirectory: true)
        try FileManager.default.createDirectory(
            at: documentDirectory,
            withIntermediateDirectories: true)
        let retained = documentDirectory.appendingPathComponent("source.pdf")
        try FileManager.default.copyItem(at: fixture, to: retained)
        let expectedHash = try sha256(retained)
        try FileManager.default.removeItem(at: retained)
        try FileManager.default.copyItem(at: replacement, to: retained)

        let now = Date()
        try store.upsertDocument(ImportedDocument(
            id: documentID,
            title: "Replaced source",
            sourceFilename: fixture.lastPathComponent,
            localSourcePath: retained.path,
            sourceFileHash: expectedHash,
            pageCount: 2,
            importState: .ready,
            checkpointPage: 1,
            createdAt: now,
            updatedAt: now,
            approvedAt: now))

        let coordinator = PDFImportCoordinator(store: store, documentsDirectory: root)
        coordinator.openProof(documentID: documentID)
        await waitUntil { coordinator.stage.isFailure }

        let stored = try XCTUnwrap(store.document(id: documentID))
        XCTAssertEqual(stored.sourceAvailability, .missing)
        XCTAssertTrue(stored.failureMessage?.contains("replaced") == true)
        guard case .failure(let failure) = coordinator.stage else {
            return XCTFail("Expected a clear source identity failure")
        }
        XCTAssertEqual(failure.title, "The PDF source changed")
    }

    func testOpenProofPersistsMissingRetainedSource() throws {
        let store = try SkimStore(path: ":memory:")
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let now = Date()
        let document = ImportedDocument(
            id: UUID().uuidString,
            title: "Missing source",
            sourceFilename: "missing.pdf",
            localSourcePath: "/stale/location/source.pdf",
            sourceFileHash: String(repeating: "a", count: 64),
            pageCount: 1,
            importState: .ready,
            checkpointPage: 0,
            createdAt: now,
            updatedAt: now,
            approvedAt: now)
        try store.upsertDocument(document)

        let coordinator = PDFImportCoordinator(store: store, documentsDirectory: root)
        coordinator.openProof(documentID: document.id)

        guard case .failure(let failure) = coordinator.stage else {
            return XCTFail("Expected a visible missing-source failure")
        }
        XCTAssertEqual(failure.title, "The PDF source is unavailable")
        XCTAssertEqual(try store.document(id: document.id)?.sourceAvailability, .missing)
    }

    func testRecoveryRejectsAReplacedRetainedPDFBeforeRestoringGeometry() async throws {
        let fixture = try fixtureURL(named: "single_column_outline")
        let replacement = try fixtureURL(named: "two_column")
        let store = try SkimStore(path: ":memory:")
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let documentID = UUID().uuidString
        let documentDirectory = root.appendingPathComponent(documentID, isDirectory: true)
        try FileManager.default.createDirectory(at: documentDirectory, withIntermediateDirectories: true)
        let retained = documentDirectory.appendingPathComponent("source.pdf")
        try FileManager.default.copyItem(at: fixture, to: retained)
        let expectedHash = try sha256(retained)
        try FileManager.default.removeItem(at: retained)
        try FileManager.default.copyItem(at: replacement, to: retained)
        let now = Date()
        try store.upsertDocument(ImportedDocument(
            id: documentID,
            title: "Interrupted proof",
            sourceFilename: fixture.lastPathComponent,
            localSourcePath: retained.path,
            sourceFileHash: expectedHash,
            pageCount: 2,
            importState: .proofing,
            checkpointPage: 1,
            createdAt: now,
            updatedAt: now))

        let coordinator = PDFImportCoordinator(store: store, documentsDirectory: root)
        coordinator.offerRecoveryIfNeeded()
        coordinator.resumeRecovery()
        await waitUntil { coordinator.stage.isFailure }

        XCTAssertTrue(coordinator.blocks.isEmpty)
        XCTAssertNil(coordinator.sourceURL)
        XCTAssertEqual(try store.document(id: documentID)?.sourceAvailability, .missing)
        guard case .failure(let failure) = coordinator.stage else {
            return XCTFail("Expected recovery to stop on source replacement")
        }
        XCTAssertEqual(failure.title, "The PDF source changed")
    }

    func testDedupeKeepsNewImportWhenReadyDuplicateSourceDoesNotVerify() async throws {
        let incoming = try fixtureURL(named: "single_column_outline")
        let wrongRetainedFile = try fixtureURL(named: "two_column")
        let incomingHash = try sha256(incoming)
        let store = try SkimStore(path: ":memory:")
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let staleID = UUID().uuidString
        let staleDirectory = root.appendingPathComponent(staleID, isDirectory: true)
        try FileManager.default.createDirectory(at: staleDirectory, withIntermediateDirectories: true)
        let staleSource = staleDirectory.appendingPathComponent("source.pdf")
        try FileManager.default.copyItem(at: wrongRetainedFile, to: staleSource)
        let now = Date()
        try store.upsertDocument(ImportedDocument(
            id: staleID,
            title: "Stale duplicate",
            sourceFilename: incoming.lastPathComponent,
            localSourcePath: staleSource.path,
            sourceFileHash: incomingHash,
            pageCount: 2,
            importState: .ready,
            checkpointPage: 1,
            createdAt: now,
            updatedAt: now,
            approvedAt: now))

        let coordinator = PDFImportCoordinator(store: store, documentsDirectory: root)
        coordinator.importFile(incoming)
        await waitUntil(timeout: 30) {
            coordinator.stage == .proof || coordinator.stage.isFailure
        }

        if case .failure(let failure) = coordinator.stage {
            XCTFail("Import failed unexpectedly: \(failure.message)")
        }
        let newDocument = try XCTUnwrap(coordinator.document)
        XCTAssertNotEqual(newDocument.id, staleID)
        XCTAssertEqual(newDocument.sourceFileHash, incomingHash)
        XCTAssertEqual(newDocument.sourceAvailability, .retained)
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: root.appendingPathComponent(newDocument.id)
                .appendingPathComponent("source.pdf").path))
        XCTAssertEqual(try store.document(id: staleID)?.sourceAvailability, .missing)
        XCTAssertEqual(try store.document(id: newDocument.id)?.importState, .proofing)
    }

    func testRecoveryIgnoresCheckpointArtifactBeyondCommittedDatabasePage() async throws {
        let fixture = try fixtureURL(named: "single_column_outline")
        let extracted = try await PDFImportService().extract(from: fixture)
        XCTAssertGreaterThanOrEqual(extracted.pages.count, 2)
        let store = try SkimStore(path: ":memory:")
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let documentID = UUID().uuidString
        let directory = root.appendingPathComponent(documentID, isDirectory: true)
        let checkpoints = directory.appendingPathComponent("checkpoint-pages", isDirectory: true)
        try FileManager.default.createDirectory(at: checkpoints, withIntermediateDirectories: true)
        let retained = directory.appendingPathComponent("source.pdf")
        try FileManager.default.copyItem(at: fixture, to: retained)
        let hash = try sha256(retained)
        let now = Date()
        try store.upsertDocument(ImportedDocument(
            id: documentID,
            title: "Torn checkpoint",
            sourceFilename: fixture.lastPathComponent,
            localSourcePath: retained.path,
            sourceFileHash: hash,
            pageCount: extracted.metadata.pageCount,
            importState: .extracting,
            checkpointPage: 0,
            createdAt: now,
            updatedAt: now))

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(PDFImportCheckpoint(
            sourceSHA256: hash,
            completedPage: extracted.pages[0],
            nextPageIndex: 1,
            totalPages: extracted.metadata.pageCount))
            .write(to: checkpoints.appendingPathComponent("000000.json"), options: .atomic)
        var uncommitted = extracted.pages[1]
        uncommitted.orderedBlocks[0].rawText = "UNCOMMITTED CHECKPOINT POISON"
        uncommitted.orderedBlocks[0].readingText = "UNCOMMITTED CHECKPOINT POISON"
        try encoder.encode(PDFImportCheckpoint(
            sourceSHA256: hash,
            completedPage: uncommitted,
            nextPageIndex: 2,
            totalPages: extracted.metadata.pageCount))
            .write(to: checkpoints.appendingPathComponent("000001.json"), options: .atomic)

        let coordinator = PDFImportCoordinator(store: store, documentsDirectory: root)
        coordinator.offerRecoveryIfNeeded()
        coordinator.resumeRecovery()
        await waitUntil(timeout: 30) {
            coordinator.stage == .proof || coordinator.stage.isFailure
        }

        if case .failure(let failure) = coordinator.stage {
            XCTFail("Recovery failed unexpectedly: \(failure.message)")
        }
        XCTAssertFalse(coordinator.blocks.contains {
            $0.readingText.contains("UNCOMMITTED CHECKPOINT POISON")
        })
    }

    private func temporaryRoot() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("skim-source-identity-\(UUID().uuidString)", isDirectory: true)
    }

    private func fixtureURL(named name: String) throws -> URL {
        let bundle = Bundle(for: PDFSourceIdentityTests.self)
        return try XCTUnwrap([
            bundle.url(forResource: name, withExtension: "pdf", subdirectory: "Fixtures/PDFs"),
            bundle.url(forResource: name, withExtension: "pdf", subdirectory: "PDFs"),
            bundle.url(forResource: name, withExtension: "pdf"),
        ].compactMap { $0 }.first, "Missing bundled fixture \(name).pdf")
    }

    private func sha256(_ url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func waitUntil(
        timeout: TimeInterval = 10,
        condition: @escaping @MainActor () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(50))
        }
        XCTFail("Timed out waiting for PDF coordinator state")
    }
}

private extension PDFImportCoordinator.Stage {
    var isFailure: Bool {
        if case .failure = self { return true }
        return false
    }
}
