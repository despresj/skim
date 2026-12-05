import CryptoKit
import XCTest
@testable import Skim

@MainActor
final class PDFRevisionTests: XCTestCase {
    func testReadyDocumentCanReopenProofAndPreserveReadIdentityAndProgress() async throws {
        let store = try SkimStore(path: ":memory:")
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("skim-pdf-revision-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let documentID = UUID().uuidString
        let sectionID = UUID().uuidString
        let readID = UUID().uuidString
        let blockID = UUID().uuidString
        let documentDirectory = root.appendingPathComponent(documentID, isDirectory: true)
        try FileManager.default.createDirectory(
            at: documentDirectory,
            withIntermediateDirectories: true)
        let sourceURL = documentDirectory.appendingPathComponent("source.pdf")
        try FileManager.default.copyItem(at: try fixtureURL(), to: sourceURL)

        let text = "Alpha beta gamma delta."
        let sourceRegion = SourceRegion(
            pageIndex: 0,
            rects: [.init(x: 0.1, y: 0.7, width: 0.7, height: 0.08)],
            extractionMethod: .embeddedText,
            granularity: .word,
            confidence: 0.97,
            sourceText: text,
            wordAlignments: [.init(
                readingRange: .init(location: 0, length: 5),
                rect: .init(x: 0.1, y: 0.7, width: 0.15, height: 0.08),
                confidence: 0.99)])
        let block = DocumentBlock(
            id: blockID,
            documentId: documentID,
            kind: .paragraph,
            extractedText: text,
            originalOrdinal: 0,
            pageStart: 0,
            extractionConfidence: 0.97,
            sourceRegions: [sourceRegion],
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
            pageEnd: 0,
            wordCount: 4,
            createdAt: now,
            updatedAt: now)
        let assembly = PDFSectionAssembler.assemble(section: section, blocks: [block])
        section.wordCount = Ledger.tokenize(assembly.text).readingTokens.count
        let read = ReadItem(
            id: readID,
            title: section.title,
            body: assembly.text,
            source: .pdfDocument,
            sourcePath: sourceURL.path,
            textHash: TextHash.of(assembly.text),
            wordCount: section.wordCount,
            createdAt: now,
            updatedAt: now,
            lastTokenIndex: 2,
            lastWpm: 555,
            readingHand: "left",
            status: .active,
            tokenizerVersion: Ledger.segmentationVersion,
            lastCharOffset: 11,
            isPinned: true,
            documentId: documentID,
            sectionId: sectionID,
            sectionOrdinal: 0)
        let document = ImportedDocument(
            id: documentID,
            title: "Revision Fixture",
            sourceFilename: "single_column_outline.pdf",
            localSourcePath: sourceURL.path,
            sourceFileHash: try sha256(sourceURL),
            pageCount: 2,
            importState: .ready,
            checkpointPage: 1,
            createdAt: now,
            updatedAt: now,
            approvedAt: now,
            activeSectionId: sectionID)
        let flag = DocumentFlag(
            documentId: documentID,
            blockId: blockID,
            kind: .garbledText,
            sourceRegion: sourceRegion,
            createdAt: now,
            updatedAt: now)
        try store.finalizeDocument(
            document,
            sections: [section],
            readItems: [read],
            assembledBlocks: assembly.blocks)
        try store.upsertFlag(flag)

        let coordinator = PDFImportCoordinator(store: store, documentsDirectory: root)
        coordinator.openProof(documentID: documentID)
        let deadline = Date().addingTimeInterval(10)
        while coordinator.stage != .proof && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertEqual(coordinator.stage, .proof)
        XCTAssertTrue(coordinator.isRevisingReadyDocument)

        let proofBlock = try XCTUnwrap(coordinator.blocks.first)
        coordinator.resolveFlags(for: proofBlock)
        var correction = proofBlock
        correction.readingText = "Alpha beta revised gamma delta."
        coordinator.updateBlock(correction)
        coordinator.prepareSections()

        XCTAssertEqual(coordinator.stage, .sectionReview)
        XCTAssertEqual(coordinator.sectionPlans.first?.id, sectionID)
        XCTAssertEqual(coordinator.sectionPlans.first?.readItemId, readID)
        coordinator.beginFinalization()
        try await waitForFinalization(coordinator)

        let revisedRead = try XCTUnwrap(store.readItem(id: readID))
        XCTAssertTrue(revisedRead.body.contains("revised"))
        XCTAssertEqual(revisedRead.lastTokenIndex, 2)
        XCTAssertEqual(revisedRead.lastWpm, 555)
        XCTAssertEqual(revisedRead.readingHand, "left")
        XCTAssertTrue(revisedRead.isPinned)
        XCTAssertEqual(revisedRead.tokenizerVersion, Ledger.segmentationVersion)
        XCTAssertEqual(try store.document(id: documentID)?.importState, .ready)
        XCTAssertEqual(try store.document(id: documentID)?.activeSectionId, sectionID)
        XCTAssertEqual(try store.flags(documentId: documentID).first?.status, .resolved)
    }

    func testMergingCompletedAndActiveSectionsPreservesUnreadProgress() async throws {
        let store = try SkimStore(path: ":memory:")
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("skim-pdf-merge-progress-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let now = Date(timeIntervalSince1970: 1_800_000_200)
        let documentID = UUID().uuidString
        let directory = root.appendingPathComponent(documentID, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let sourceURL = directory.appendingPathComponent("source.pdf")
        try FileManager.default.copyItem(at: try fixtureURL(), to: sourceURL)

        let firstText = "First section is fully read."
        let secondText = "Second section still has unread work."
        let firstBlock = revisionBlock(
            documentID: documentID,
            text: firstText,
            ordinal: 0,
            page: 0,
            now: now)
        let secondBlock = revisionBlock(
            documentID: documentID,
            text: secondText,
            ordinal: 1,
            page: 1,
            now: now)
        let firstReadID = UUID().uuidString
        let secondReadID = UUID().uuidString
        var firstSection = revisionSection(
            documentID: documentID,
            readID: firstReadID,
            title: "First",
            ordinal: 0,
            block: firstBlock,
            now: now)
        var secondSection = revisionSection(
            documentID: documentID,
            readID: secondReadID,
            title: "Second",
            ordinal: 1,
            block: secondBlock,
            now: now)
        let firstAssembly = PDFSectionAssembler.assemble(section: firstSection, blocks: [firstBlock])
        let secondAssembly = PDFSectionAssembler.assemble(section: secondSection, blocks: [secondBlock])
        firstSection.wordCount = Ledger.tokenize(firstAssembly.text).readingTokens.count
        secondSection.wordCount = Ledger.tokenize(secondAssembly.text).readingTokens.count
        let secondCursor = (secondText as NSString).range(of: "still").location
        let reads = [
            ReadItem(
                id: firstReadID,
                title: "First",
                body: firstAssembly.text,
                source: .pdfDocument,
                sourcePath: sourceURL.path,
                textHash: TextHash.of(firstAssembly.text),
                wordCount: firstSection.wordCount,
                createdAt: now,
                updatedAt: now,
                completedAt: now,
                lastTokenIndex: max(0, firstSection.wordCount - 1),
                lastWpm: 450,
                status: .completed,
                tokenizerVersion: Ledger.segmentationVersion,
                lastCharOffset: max(0, (firstText as NSString).length - 1),
                documentId: documentID,
                sectionId: firstSection.id,
                sectionOrdinal: 0),
            ReadItem(
                id: secondReadID,
                title: "Second",
                body: secondAssembly.text,
                source: .pdfDocument,
                sourcePath: sourceURL.path,
                textHash: TextHash.of(secondAssembly.text),
                wordCount: secondSection.wordCount,
                createdAt: now,
                updatedAt: now,
                lastTokenIndex: 2,
                lastWpm: 575,
                readingHand: "left",
                status: .active,
                tokenizerVersion: Ledger.segmentationVersion,
                lastCharOffset: secondCursor,
                isPinned: true,
                documentId: documentID,
                sectionId: secondSection.id,
                sectionOrdinal: 1),
        ]
        let document = revisionDocument(
            id: documentID,
            sourceURL: sourceURL,
            activeSectionID: secondSection.id,
            now: now)
        try store.finalizeDocument(
            document,
            sections: [firstSection, secondSection],
            readItems: reads,
            assembledBlocks: firstAssembly.blocks + secondAssembly.blocks)

        let coordinator = PDFImportCoordinator(store: store, documentsDirectory: root)
        coordinator.openProof(documentID: documentID)
        try await waitForProof(coordinator)
        coordinator.prepareSections()
        XCTAssertEqual(coordinator.sectionPlans.count, 2)
        var merged = coordinator.sectionPlans[0]
        let next = coordinator.sectionPlans[1]
        merged.blockIds += next.blockIds
        merged.pageEnd = next.pageEnd
        merged.wordCount += next.wordCount
        merged.origin = .manual
        coordinator.sectionPlans = [merged]
        coordinator.finalizeDocument()

        let mergedRead = try XCTUnwrap(store.readItems(documentId: documentID).first)
        XCTAssertEqual(mergedRead.id, firstReadID, "A merge keeps the first stable read identity")
        XCTAssertEqual(mergedRead.status, .active)
        XCTAssertNil(mergedRead.completedAt)
        XCTAssertTrue(mergedRead.isPinned, "A pin on either merged source survives")
        XCTAssertEqual(mergedRead.lastWpm, 575)
        XCTAssertEqual(mergedRead.readingHand, "left")
        XCTAssertEqual(
            mergedRead.lastCharOffset,
            (firstText as NSString).length + 2 + secondCursor)
    }

    func testSplittingActiveSectionMovesIdentityAndCursorToUnreadHalf() async throws {
        let store = try SkimStore(path: ":memory:")
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("skim-pdf-split-progress-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let now = Date(timeIntervalSince1970: 1_800_000_300)
        let documentID = UUID().uuidString
        let directory = root.appendingPathComponent(documentID, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let sourceURL = directory.appendingPathComponent("source.pdf")
        try FileManager.default.copyItem(at: try fixtureURL(), to: sourceURL)

        let firstText = "Already passed material."
        let secondText = "Current cursor remains here."
        let firstBlock = revisionBlock(
            documentID: documentID,
            text: firstText,
            ordinal: 0,
            page: 0,
            now: now)
        let secondBlock = revisionBlock(
            documentID: documentID,
            text: secondText,
            ordinal: 1,
            page: 1,
            now: now)
        let readID = UUID().uuidString
        var section = DocumentSection(
            documentId: documentID,
            readItemId: readID,
            title: "Whole",
            ordinal: 0,
            origin: .automatic,
            blockIds: [firstBlock.id, secondBlock.id],
            pageStart: 0,
            pageEnd: 1,
            wordCount: firstBlock.wordCount + secondBlock.wordCount,
            createdAt: now,
            updatedAt: now)
        let assembly = PDFSectionAssembler.assemble(section: section, blocks: [firstBlock, secondBlock])
        section.wordCount = Ledger.tokenize(assembly.text).readingTokens.count
        let cursorInSecond = (secondText as NSString).range(of: "cursor").location
        let secondStart = (firstText as NSString).length + 2
        let read = ReadItem(
            id: readID,
            title: "Whole",
            body: assembly.text,
            source: .pdfDocument,
            sourcePath: sourceURL.path,
            textHash: TextHash.of(assembly.text),
            wordCount: section.wordCount,
            createdAt: now,
            updatedAt: now,
            lastTokenIndex: 4,
            lastWpm: 625,
            readingHand: "left",
            status: .active,
            tokenizerVersion: Ledger.segmentationVersion,
            lastCharOffset: secondStart + cursorInSecond,
            isPinned: true,
            documentId: documentID,
            sectionId: section.id,
            sectionOrdinal: 0)
        let document = revisionDocument(
            id: documentID,
            sourceURL: sourceURL,
            activeSectionID: section.id,
            now: now)
        try store.finalizeDocument(
            document,
            sections: [section],
            readItems: [read],
            assembledBlocks: assembly.blocks)

        let coordinator = PDFImportCoordinator(store: store, documentsDirectory: root)
        coordinator.openProof(documentID: documentID)
        try await waitForProof(coordinator)
        coordinator.prepareSections()
        var firstPlan = try XCTUnwrap(coordinator.sectionPlans.first)
        firstPlan.title = "Part 1"
        firstPlan.blockIds = [firstBlock.id]
        firstPlan.pageEnd = 0
        firstPlan.wordCount = firstBlock.wordCount
        let secondDraft = DocumentSectionDraft(
            title: "Part 2",
            ordinal: 1,
            origin: .manual,
            blockIds: [secondBlock.id],
            pageStart: 1,
            pageEnd: 1,
            wordCount: secondBlock.wordCount)
        let secondPlan = PDFSectionPlan(draft: secondDraft)
        coordinator.sectionPlans = [firstPlan, secondPlan]
        coordinator.finalizeDocument()

        let revisedSections = try store.sections(documentId: documentID)
        let revisedReads = try store.readItems(documentId: documentID)
        XCTAssertEqual(revisedSections.count, 2)
        XCTAssertEqual(revisedReads.count, 2)
        let firstRead = try XCTUnwrap(revisedReads.first(where: { $0.sectionOrdinal == 0 }))
        let secondRead = try XCTUnwrap(revisedReads.first(where: { $0.sectionOrdinal == 1 }))
        XCTAssertEqual(firstRead.status, .completed)
        XCTAssertNotEqual(firstRead.id, readID)
        XCTAssertFalse(firstRead.isPinned)
        XCTAssertEqual(secondRead.id, readID)
        XCTAssertEqual(secondRead.status, .active)
        XCTAssertEqual(secondRead.lastCharOffset, cursorInSecond)
        XCTAssertEqual(secondRead.lastWpm, 625)
        XCTAssertEqual(secondRead.readingHand, "left")
        XCTAssertTrue(secondRead.isPinned)
        XCTAssertEqual(try store.document(id: documentID)?.activeSectionId, revisedSections[1].id)
    }

    func testBoundaryMergeIsDeferredAndBoundaryMoveCarriesActiveIdentity() async throws {
        let store = try SkimStore(path: ":memory:")
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("skim-pdf-boundary-progress-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let now = Date(timeIntervalSince1970: 1_800_000_400)
        let documentID = UUID().uuidString
        let directory = root.appendingPathComponent(documentID, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let sourceURL = directory.appendingPathComponent("source.pdf")
        try FileManager.default.copyItem(at: try fixtureURL(), to: sourceURL)

        let completedText = "Completed material stays available."
        let activeText = "The active cursor must move with this block."
        let completedBlock = revisionBlock(
            documentID: documentID,
            text: completedText,
            ordinal: 0,
            page: 0,
            now: now)
        let activeBlock = revisionBlock(
            documentID: documentID,
            text: activeText,
            ordinal: 1,
            page: 1,
            now: now)
        let completedReadID = UUID().uuidString
        let activeReadID = UUID().uuidString
        var completedSection = revisionSection(
            documentID: documentID,
            readID: completedReadID,
            title: "Completed",
            ordinal: 0,
            block: completedBlock,
            now: now)
        var activeSection = revisionSection(
            documentID: documentID,
            readID: activeReadID,
            title: "Active",
            ordinal: 1,
            block: activeBlock,
            now: now)
        let completedAssembly = PDFSectionAssembler.assemble(
            section: completedSection,
            blocks: [completedBlock])
        let activeAssembly = PDFSectionAssembler.assemble(
            section: activeSection,
            blocks: [activeBlock])
        completedSection.wordCount = Ledger.tokenize(completedAssembly.text).readingTokens.count
        activeSection.wordCount = Ledger.tokenize(activeAssembly.text).readingTokens.count
        let cursor = (activeText as NSString).range(of: "cursor").location
        let reads = [
            ReadItem(
                id: completedReadID,
                title: completedSection.title,
                body: completedAssembly.text,
                source: .pdfDocument,
                sourcePath: sourceURL.path,
                textHash: TextHash.of(completedAssembly.text),
                wordCount: completedSection.wordCount,
                createdAt: now,
                updatedAt: now,
                completedAt: now,
                lastTokenIndex: max(0, completedSection.wordCount - 1),
                status: .completed,
                tokenizerVersion: Ledger.segmentationVersion,
                lastCharOffset: max(0, (completedText as NSString).length - 1),
                documentId: documentID,
                sectionId: completedSection.id,
                sectionOrdinal: 0),
            ReadItem(
                id: activeReadID,
                title: activeSection.title,
                body: activeAssembly.text,
                source: .pdfDocument,
                sourcePath: sourceURL.path,
                textHash: TextHash.of(activeAssembly.text),
                wordCount: activeSection.wordCount,
                createdAt: now,
                updatedAt: now,
                lastTokenIndex: 2,
                lastWpm: 610,
                readingHand: "left",
                status: .active,
                tokenizerVersion: Ledger.segmentationVersion,
                lastCharOffset: cursor,
                isPinned: true,
                documentId: documentID,
                sectionId: activeSection.id,
                sectionOrdinal: 1),
        ]
        let document = revisionDocument(
            id: documentID,
            sourceURL: sourceURL,
            activeSectionID: activeSection.id,
            now: now)
        try store.finalizeDocument(
            document,
            sections: [completedSection, activeSection],
            readItems: reads,
            assembledBlocks: completedAssembly.blocks + activeAssembly.blocks)

        let coordinator = PDFImportCoordinator(store: store, documentsDirectory: root)
        coordinator.openProof(documentID: documentID)
        try await waitForProof(coordinator)

        let boundaryFirst = try XCTUnwrap(coordinator.blocks.first)
        coordinator.mergeBlockWithNext(boundaryFirst)
        XCTAssertEqual(coordinator.blocks.count, 2)
        XCTAssertEqual(coordinator.proofNotice?.title, "Merge these sections instead")
        XCTAssertEqual(try store.blocks(documentId: documentID).count, 2)
        coordinator.dismissProofNotice()

        let moving = try XCTUnwrap(coordinator.blocks.last)
        coordinator.moveBlock(moving, by: -1)
        XCTAssertEqual(coordinator.blocks.first?.id, activeBlock.id)
        XCTAssertEqual(coordinator.blocks.first?.sectionId, completedSection.id)
        coordinator.prepareSections()
        coordinator.finalizeDocument()

        let revisedSections = try store.sections(documentId: documentID)
        let revisedReads = try store.readItems(documentId: documentID)
        let carried = try XCTUnwrap(revisedReads.first)
        XCTAssertEqual(revisedSections.count, 1)
        XCTAssertEqual(revisedReads.count, 1)
        XCTAssertEqual(carried.id, activeReadID)
        XCTAssertNil(try store.readItem(id: completedReadID))
        XCTAssertEqual(carried.sectionId, completedSection.id)
        XCTAssertEqual(carried.status, .active)
        XCTAssertEqual(carried.lastCharOffset, cursor)
        XCTAssertEqual(carried.lastWpm, 610)
        XCTAssertEqual(carried.readingHand, "left")
        XCTAssertTrue(carried.isPinned)
        XCTAssertEqual(try store.document(id: documentID)?.activeSectionId, completedSection.id)
    }

    func testReadyProofEditsAndMergesStayDraftUntilApprovalAndCancelRestoresApprovedBlocks() async throws {
        let store = try SkimStore(path: ":memory:")
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("skim-pdf-ready-draft-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let fixture = try seedReadyTwoBlockDocument(
            store: store,
            root: root,
            now: Date(timeIntervalSince1970: 1_800_000_500))
        let approved = try store.blocks(documentId: fixture.documentID)

        let editing = PDFImportCoordinator(store: store, documentsDirectory: root)
        editing.openProof(documentID: fixture.documentID)
        try await waitForProof(editing)
        var correction = try XCTUnwrap(editing.blocks.first)
        correction.readingText += " Draft-only correction."
        editing.updateBlock(correction)

        XCTAssertTrue(editing.blocks[0].readingText.contains("Draft-only correction"))
        XCTAssertEqual(
            try store.blocks(documentId: fixture.documentID),
            approved,
            "A ready document's approved block map must not change before Update Reads")

        editing.prepareSections()
        XCTAssertEqual(editing.stage, .sectionReview)
        var draftPlan = try XCTUnwrap(editing.sectionPlans.first)
        draftPlan.title = "Unapproved section title"
        editing.sectionPlans[0] = draftPlan
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: root
                .appendingPathComponent(fixture.documentID, isDirectory: true)
                .appendingPathComponent("section-plans.json").path),
            "A ready-document revision must not leak its unapproved section plan into resumable import artifacts")

        editing.requestClose()
        XCTAssertEqual(editing.stage, .idle)
        XCTAssertEqual(try store.blocks(documentId: fixture.documentID), approved)

        let merging = PDFImportCoordinator(store: store, documentsDirectory: root)
        merging.openProof(documentID: fixture.documentID)
        try await waitForProof(merging)
        merging.mergeBlockWithNext(try XCTUnwrap(merging.blocks.first))

        XCTAssertEqual(merging.blocks.count, 1)
        XCTAssertEqual(
            try store.blocks(documentId: fixture.documentID),
            approved,
            "A structural ready-document edit must remain isolated from approved source placement")

        merging.requestClose()
        let reopened = PDFImportCoordinator(store: store, documentsDirectory: root)
        reopened.openProof(documentID: fixture.documentID)
        try await waitForProof(reopened)
        XCTAssertEqual(reopened.blocks, approved, "Cancel must discard the entire ready-document draft")
    }

    func testSameSectionProofMergeKeepsCursorInsideTheFormerSecondBlock() async throws {
        let store = try SkimStore(path: ":memory:")
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("skim-pdf-same-section-cursor-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let fixture = try seedReadyTwoBlockDocument(
            store: store,
            root: root,
            now: Date(timeIntervalSince1970: 1_800_000_600))

        let coordinator = PDFImportCoordinator(store: store, documentsDirectory: root)
        coordinator.openProof(documentID: fixture.documentID)
        try await waitForProof(coordinator)
        coordinator.flagBlock(try XCTUnwrap(coordinator.blocks.last), kind: .formatting)
        coordinator.mergeBlockWithNext(try XCTUnwrap(coordinator.blocks.first))
        XCTAssertEqual(coordinator.blocks.count, 1)
        XCTAssertEqual(try store.blocks(documentId: fixture.documentID).count, 2)
        XCTAssertTrue(try store.flags(documentId: fixture.documentID).isEmpty)

        coordinator.prepareSections()
        XCTAssertEqual(coordinator.stage, .sectionReview)
        XCTAssertEqual(coordinator.sectionPlans.first?.blockIds, [fixture.firstBlockID])
        coordinator.finalizeDocument()

        let revised = try XCTUnwrap(store.readItem(id: fixture.readID))
        XCTAssertEqual(revised.status, .active)
        XCTAssertEqual(
            revised.lastCharOffset,
            fixture.cursorOffsetInSection,
            "Merging source blocks must not jump an active reader back to the merged block's start")
        XCTAssertGreaterThan(revised.lastCharOffset, fixture.firstText.utf16.count)
        XCTAssertEqual(try store.blocks(documentId: fixture.documentID).map(\.id), [fixture.firstBlockID])
        XCTAssertEqual(try store.flags(documentId: fixture.documentID).map(\.blockId), [fixture.firstBlockID])
    }

    func testInitialSectionPlansRoundTripThroughKeepForLater() async throws {
        let store = try SkimStore(path: ":memory:")
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("skim-pdf-section-plan-roundtrip-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        _ = try seedProofingTwoBlockDocument(
            store: store,
            root: root,
            now: Date(timeIntervalSince1970: 1_800_000_700))

        let coordinator = PDFImportCoordinator(store: store, documentsDirectory: root)
        coordinator.offerRecoveryIfNeeded()
        coordinator.resumeRecovery()
        try await waitForProof(coordinator)
        coordinator.prepareSections()
        XCTAssertEqual(coordinator.stage, .sectionReview)
        let generated = coordinator.sectionPlans
        XCTAssertFalse(generated.isEmpty)
        coordinator.keepForLater()

        let recovered = PDFImportCoordinator(store: store, documentsDirectory: root)
        recovered.offerRecoveryIfNeeded()
        recovered.resumeRecovery()
        try await waitForSectionReview(recovered)

        XCTAssertEqual(
            recovered.sectionPlans,
            generated,
            "The first generated section plan must be durable even before the user edits it")
    }

    func testCustomizedSectionPlanSurvivesAProofTextEditAndRecovery() async throws {
        let store = try SkimStore(path: ":memory:")
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("skim-pdf-section-plan-after-edit-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let fixture = try seedProofingTwoBlockDocument(
            store: store,
            root: root,
            now: Date(timeIntervalSince1970: 1_800_000_750))

        let coordinator = PDFImportCoordinator(store: store, documentsDirectory: root)
        coordinator.offerRecoveryIfNeeded()
        coordinator.resumeRecovery()
        try await waitForProof(coordinator)

        let originalText = try XCTUnwrap(coordinator.blocks.first?.readingText)
        var edited = try XCTUnwrap(coordinator.blocks.first)
        edited.readingText = originalText + " A superseded correction."
        coordinator.updateBlock(edited)
        var latest = try XCTUnwrap(coordinator.blocks.first)
        latest.readingText = originalText + " A careful correction."
        coordinator.updateBlock(latest)
        coordinator.prepareSections()
        XCTAssertEqual(coordinator.stage, .sectionReview)

        var customized = try XCTUnwrap(coordinator.sectionPlans.first)
        customized.title = "My reviewed chapter"
        coordinator.sectionPlans[0] = customized
        coordinator.keepForLater()

        let recovered = PDFImportCoordinator(store: store, documentsDirectory: root)
        recovered.offerRecoveryIfNeeded()
        recovered.resumeRecovery()
        try await waitForSectionReview(recovered)

        XCTAssertEqual(
            recovered.sectionPlans.first?.title,
            "My reviewed chapter",
            "A proof edit must not make the user's subsequently saved section plan look stale after dates round-trip through SQLite")
        XCTAssertEqual(
            recovered.blocks.first?.readingText,
            originalText + " A careful correction.",
            "Leaving Proof must flush the final coalesced edit, not an earlier keystroke snapshot")
        XCTAssertEqual(
            try store.blocks(documentId: fixture.documentID).first?.readingText,
            originalText + " A careful correction.")
    }

    func testProofMoveAfterSectionReviewUpdatesThePlanWithoutLosingCustomization() async throws {
        let store = try SkimStore(path: ":memory:")
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("skim-pdf-plan-after-move-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        _ = try seedProofingTwoBlockDocument(
            store: store,
            root: root,
            now: Date(timeIntervalSince1970: 1_800_000_775))

        let coordinator = PDFImportCoordinator(store: store, documentsDirectory: root)
        coordinator.offerRecoveryIfNeeded()
        coordinator.resumeRecovery()
        try await waitForProof(coordinator)
        coordinator.prepareSections()
        XCTAssertEqual(coordinator.sectionPlans.count, 1)
        var customized = try XCTUnwrap(coordinator.sectionPlans.first)
        customized.title = "Keep this title"
        coordinator.sectionPlans[0] = customized

        coordinator.returnToProof()
        let first = try XCTUnwrap(coordinator.blocks.first)
        coordinator.moveBlock(first, by: 1)
        let visibleOrder = coordinator.blocks.map(\.id)
        XCTAssertEqual(visibleOrder.count, 2)
        XCTAssertEqual(visibleOrder.first, customized.blockIds.last)
        XCTAssertEqual(
            coordinator.sectionPlans.first?.blockIds,
            visibleOrder,
            "The in-memory section draft must follow the block order shown in Proof")
        coordinator.keepForLater()

        let recovered = PDFImportCoordinator(store: store, documentsDirectory: root)
        recovered.offerRecoveryIfNeeded()
        recovered.resumeRecovery()
        try await waitForProof(recovered)
        recovered.prepareSections()
        XCTAssertEqual(recovered.sectionPlans.first?.title, "Keep this title")
        XCTAssertEqual(
            recovered.sectionPlans.first?.blockIds,
            visibleOrder,
            "A Proof-stage structural edit must keep its reconciled section order after relaunch")
    }

    func testRecoveryRejectsSectionPlansThatReferenceBlocksRemovedAfterProofEdits() async throws {
        let store = try SkimStore(path: ":memory:")
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("skim-pdf-stale-section-plan-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let fixture = try seedProofingTwoBlockDocument(
            store: store,
            root: root,
            now: Date(timeIntervalSince1970: 1_800_000_800))

        let coordinator = PDFImportCoordinator(store: store, documentsDirectory: root)
        coordinator.offerRecoveryIfNeeded()
        coordinator.resumeRecovery()
        try await waitForProof(coordinator)
        coordinator.prepareSections()
        XCTAssertTrue(coordinator.sectionPlans.flatMap(\.blockIds).contains(fixture.secondBlockID))
        coordinator.returnToProof()
        coordinator.mergeBlockWithNext(try XCTUnwrap(coordinator.blocks.first))
        XCTAssertEqual(coordinator.blocks.map(\.id), [fixture.firstBlockID])
        coordinator.prepareSections()
        coordinator.keepForLater()

        let recovered = PDFImportCoordinator(store: store, documentsDirectory: root)
        recovered.offerRecoveryIfNeeded()
        recovered.resumeRecovery()
        try await waitForSectionReview(recovered)

        let durableBlockIDs = Set(try store.blocks(documentId: fixture.documentID).map(\.id))
        let recoveredPlanBlockIDs = Set(recovered.sectionPlans.flatMap(\.blockIds))
        XCTAssertEqual(recoveredPlanBlockIDs, durableBlockIDs)
        XCTAssertFalse(recoveredPlanBlockIDs.contains(fixture.secondBlockID))
    }

    private struct ReadyTwoBlockFixture {
        var documentID: String
        var readID: String
        var firstBlockID: String
        var secondBlockID: String
        var firstText: String
        var cursorOffsetInSection: Int
    }

    private struct ProofingTwoBlockFixture {
        var documentID: String
        var firstBlockID: String
        var secondBlockID: String
    }

    private func seedReadyTwoBlockDocument(
        store: SkimStore,
        root: URL,
        now: Date
    ) throws -> ReadyTwoBlockFixture {
        let documentID = UUID().uuidString
        let directory = root.appendingPathComponent(documentID, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let sourceURL = directory.appendingPathComponent("source.pdf")
        try FileManager.default.copyItem(at: try fixtureURL(), to: sourceURL)

        let firstText = "A settled opening comes before the active passage."
        let secondText = "The cursor remains in this second source block."
        let firstBlock = revisionBlock(
            documentID: documentID,
            text: firstText,
            ordinal: 0,
            page: 0,
            now: now)
        let secondBlock = revisionBlock(
            documentID: documentID,
            text: secondText,
            ordinal: 1,
            page: 1,
            now: now)
        let readID = UUID().uuidString
        var section = DocumentSection(
            documentId: documentID,
            readItemId: readID,
            title: "One continuous section",
            ordinal: 0,
            origin: .automatic,
            blockIds: [firstBlock.id, secondBlock.id],
            pageStart: 0,
            pageEnd: 1,
            wordCount: firstBlock.wordCount + secondBlock.wordCount,
            createdAt: now,
            updatedAt: now)
        let assembly = PDFSectionAssembler.assemble(
            section: section,
            blocks: [firstBlock, secondBlock])
        section.wordCount = Ledger.tokenize(assembly.text).readingTokens.count
        let assembledSecond = try XCTUnwrap(assembly.blocks.first { $0.id == secondBlock.id })
        let secondStart = try XCTUnwrap(assembledSecond.canonicalRange).location
        let cursorInSecond = (secondText as NSString).range(of: "cursor").location
        XCTAssertNotEqual(cursorInSecond, NSNotFound)
        let cursorOffset = secondStart + cursorInSecond
        let read = ReadItem(
            id: readID,
            title: section.title,
            body: assembly.text,
            source: .pdfDocument,
            sourcePath: sourceURL.path,
            textHash: TextHash.of(assembly.text),
            wordCount: section.wordCount,
            createdAt: now,
            updatedAt: now,
            lastTokenIndex: 8,
            lastWpm: 590,
            readingHand: "left",
            status: .active,
            tokenizerVersion: Ledger.segmentationVersion,
            lastCharOffset: cursorOffset,
            isPinned: true,
            documentId: documentID,
            sectionId: section.id,
            sectionOrdinal: 0)
        let document = revisionDocument(
            id: documentID,
            sourceURL: sourceURL,
            activeSectionID: section.id,
            now: now)
        try store.finalizeDocument(
            document,
            sections: [section],
            readItems: [read],
            assembledBlocks: assembly.blocks)
        return ReadyTwoBlockFixture(
            documentID: documentID,
            readID: readID,
            firstBlockID: firstBlock.id,
            secondBlockID: secondBlock.id,
            firstText: firstText,
            cursorOffsetInSection: cursorOffset)
    }

    private func seedProofingTwoBlockDocument(
        store: SkimStore,
        root: URL,
        now: Date
    ) throws -> ProofingTwoBlockFixture {
        let documentID = UUID().uuidString
        let directory = root.appendingPathComponent(documentID, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let sourceURL = directory.appendingPathComponent("source.pdf")
        try FileManager.default.copyItem(at: try fixtureURL(), to: sourceURL)
        let firstBlock = revisionBlock(
            documentID: documentID,
            text: "First proof block remains readable.",
            ordinal: 0,
            page: 0,
            now: now)
        let secondBlock = revisionBlock(
            documentID: documentID,
            text: "Second proof block can be structurally merged.",
            ordinal: 1,
            page: 1,
            now: now)
        let document = ImportedDocument(
            id: documentID,
            title: "Recoverable section plan",
            sourceFilename: sourceURL.lastPathComponent,
            localSourcePath: sourceURL.path,
            sourceFileHash: try sha256(sourceURL),
            pageCount: 2,
            importState: .proofing,
            checkpointPage: 1,
            createdAt: now,
            updatedAt: now)
        try store.upsertDocument(document)
        try store.upsertBlocks([firstBlock, secondBlock])
        return ProofingTwoBlockFixture(
            documentID: documentID,
            firstBlockID: firstBlock.id,
            secondBlockID: secondBlock.id)
    }

    private func revisionBlock(
        documentID: String,
        text: String,
        ordinal: Int,
        page: Int,
        now: Date
    ) -> DocumentBlock {
        DocumentBlock(
            documentId: documentID,
            kind: .paragraph,
            extractedText: text,
            originalOrdinal: ordinal,
            ordinal: ordinal,
            pageStart: page,
            extractionConfidence: 0.98,
            sourceRegions: [SourceRegion(
                pageIndex: page,
                rects: [.init(x: 0.1, y: 0.65, width: 0.75, height: 0.08)],
                extractionMethod: .embeddedText,
                confidence: 0.98,
                readingRange: .init(location: 0, length: (text as NSString).length))],
            createdAt: now,
            updatedAt: now)
    }

    private func revisionSection(
        documentID: String,
        readID: String,
        title: String,
        ordinal: Int,
        block: DocumentBlock,
        now: Date
    ) -> DocumentSection {
        DocumentSection(
            documentId: documentID,
            readItemId: readID,
            title: title,
            ordinal: ordinal,
            origin: .automatic,
            blockIds: [block.id],
            pageStart: block.pageStart,
            pageEnd: block.pageEnd,
            wordCount: block.wordCount,
            createdAt: now,
            updatedAt: now)
    }

    private func revisionDocument(
        id: String,
        sourceURL: URL,
        activeSectionID: String,
        now: Date
    ) -> ImportedDocument {
        ImportedDocument(
            id: id,
            title: "Revision Progress Fixture",
            sourceFilename: sourceURL.lastPathComponent,
            localSourcePath: sourceURL.path,
            sourceFileHash: try! sha256(sourceURL),
            pageCount: 2,
            importState: .ready,
            checkpointPage: 1,
            createdAt: now,
            updatedAt: now,
            approvedAt: now,
            activeSectionId: activeSectionID)
    }

    private func waitForProof(_ coordinator: PDFImportCoordinator) async throws {
        for _ in 0..<300 {
            if coordinator.stage == .proof { return }
            if case .failure(let failure) = coordinator.stage {
                XCTFail("Proof failed: \(failure.message)")
                return
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Timed out waiting for retained-source verification")
    }

    private func waitForSectionReview(_ coordinator: PDFImportCoordinator) async throws {
        for _ in 0..<300 {
            if coordinator.stage == .sectionReview { return }
            if case .failure(let failure) = coordinator.stage {
                XCTFail("Section recovery failed: \(failure.message)")
                return
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Timed out waiting for saved section plans")
    }

    private func waitForFinalization(_ coordinator: PDFImportCoordinator) async throws {
        for _ in 0..<500 {
            if coordinator.stage == .idle { return }
            if case .failure(let failure) = coordinator.stage {
                XCTFail("Finalization failed: \(failure.message)")
                return
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Timed out waiting for background PDF finalization")
    }

    private func fixtureURL(
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws -> URL {
        let bundle = Bundle(for: PDFRevisionTests.self)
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

    private func sha256(_ url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
