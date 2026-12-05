import Foundation
import XCTest
@testable import Skim

final class PDFCoreStoreTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    func testCanonicalModelsRoundTripSourceGeometry() throws {
        let region = SourceRegion(
            pageIndex: 4,
            rects: [.init(x: 0.1, y: 0.2, width: 0.5, height: 0.08)],
            extractionMethod: .visionOCR,
            granularity: .word,
            confidence: 0.91,
            sourceText: "hello",
            readingRange: .init(location: 0, length: 5),
            originalReadingRange: .init(location: 0, length: 5),
            wordAlignments: [.init(
                readingRange: .init(location: 0, length: 5),
                rect: .init(x: 0.1, y: 0.2, width: 0.12, height: 0.08),
                confidence: 0.97
            )]
        )
        let block = makeBlock(id: "block", text: "hello", regions: [region])

        let data = try JSONEncoder().encode(block)
        XCTAssertEqual(try JSONDecoder().decode(DocumentBlock.self, from: data), block)
        XCTAssertTrue(region.rects[0].isValid)

        // Imports created before the reset-baseline field existed remain
        // decodable; their live reading/word geometry is already sufficient.
        var legacyObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any])
        var legacyRegions = try XCTUnwrap(legacyObject["sourceRegions"] as? [[String: Any]])
        legacyRegions[0].removeValue(forKey: "originalReadingRange")
        legacyObject["sourceRegions"] = legacyRegions
        let legacyData = try JSONSerialization.data(withJSONObject: legacyObject)
        let legacyBlock = try JSONDecoder().decode(DocumentBlock.self, from: legacyData)
        XCTAssertNil(legacyBlock.sourceRegions.first?.originalReadingRange)
        XCTAssertEqual(legacyBlock.sourceRegions.first?.readingRange, region.readingRange)
    }

    func testSectioningPrecedenceAndTOCOrigin() {
        var blocks = [
            makeBlock(id: "b0", text: "Preface words", ordinal: 0, page: 0),
            makeBlock(id: "b1", text: "Corrected Heading", ordinal: 1, page: 1, kind: .heading, headingLevel: 1),
            makeBlock(id: "b2", text: "Body words", ordinal: 2, page: 1),
            makeBlock(id: "b3", text: "Second body", ordinal: 3, page: 3),
        ]
        let outline = [PDFSectionHint(title: "Authored Chapter", pageIndex: 3)]
        let toc = [PDFSectionHint(title: "TOC Chapter", pageIndex: 1)]

        let outlineSections = PDFSectioner.makeSections(
            documentTitle: "Book", blocks: blocks, outline: outline, tableOfContents: toc)
        XCTAssertEqual(outlineSections.map(\.origin), [.outline, .outline])
        XCTAssertEqual(outlineSections.map(\.title), ["Book", "Authored Chapter"])

        blocks[1].kind = .paragraph
        let tocSections = PDFSectioner.makeSections(
            documentTitle: "Book", blocks: blocks, tableOfContents: toc)
        XCTAssertEqual(tocSections.map(\.origin), [.tableOfContents, .tableOfContents])
        XCTAssertEqual(tocSections.last?.title, "TOC Chapter")
    }

    func testOutlineContainerDescendsToChapterSiblings() {
        let blocks = (0..<5).map {
            makeBlock(id: "page-\($0)", text: "Page \($0)", ordinal: $0, page: $0)
        }
        let outline = [
            PDFSectionHint(title: "Whole Book", pageIndex: 0, level: 0),
            PDFSectionHint(title: "Chapter One", pageIndex: 0, level: 1),
            PDFSectionHint(title: "Chapter Two", pageIndex: 2, level: 1),
            PDFSectionHint(title: "Chapter Three", pageIndex: 4, level: 1),
        ]

        let sections = PDFSectioner.makeSections(
            documentTitle: "Book",
            blocks: blocks,
            outline: outline)

        XCTAssertEqual(sections.map(\.title), [
            "Chapter One", "Chapter Two", "Chapter Three",
        ])
        XCTAssertEqual(sections.map(\.pageStart), [0, 2, 4])
        XCTAssertTrue(sections.allSatisfy { $0.origin == .outline })
    }

    func testUnstructuredTwentyMinuteReadStaysWholeThenFallsBackAtSixThousandWords() {
        let sevenThousand = (0..<7).map {
            makeBlock(id: "short-\($0)", text: words(1_000), ordinal: $0, page: $0)
        }
        XCTAssertEqual(PDFSectioner.makeSections(
            documentTitle: "Short", blocks: sevenThousand).count, 1)

        let nineThousand = (0..<9).map {
            makeBlock(id: "long-\($0)", text: words(1_000), ordinal: $0, page: $0)
        }
        let sections = PDFSectioner.makeSections(documentTitle: "Long", blocks: nineThousand)
        XCTAssertEqual(sections.map(\.wordCount), [6_000, 3_000])
        XCTAssertEqual(sections.map(\.title), ["Long — Part 1", "Long — Part 2"])
        XCTAssertEqual(sections.flatMap(\.blockIds), nineThousand.map(\.id))
    }

    func testAuthoredSectionOverTwelveThousandWordsUsesPartTitles() {
        var blocks = [makeBlock(
            id: "heading", text: "The Beginning", ordinal: 0, page: 0,
            kind: .heading, headingLevel: 1)]
        blocks += (1...13).map {
            makeBlock(id: "body-\($0)", text: words(1_000), ordinal: $0, page: $0)
        }

        let sections = PDFSectioner.makeSections(documentTitle: "Book", blocks: blocks)
        XCTAssertEqual(sections.count, 3)
        XCTAssertEqual(sections.map(\.title), [
            "The Beginning — Part 1", "The Beginning — Part 2", "The Beginning — Part 3",
        ])
        XCTAssertEqual(sections.flatMap(\.blockIds), blocks.map(\.id))
    }

    func testSectionAssemblyStoresExactUTF16BlockRanges() {
        let first = makeBlock(id: "first", text: "A 👩🏾‍🔬 scientist", ordinal: 0, page: 0)
        let second = makeBlock(id: "second", text: "Second paragraph", ordinal: 1, page: 1)
        let section = DocumentSection(
            id: "section", documentId: "doc", title: "Section", ordinal: 0,
            origin: .manual, blockIds: [first.id, second.id], pageStart: 0,
            pageEnd: 1, wordCount: first.wordCount + second.wordCount,
            createdAt: now, updatedAt: now)

        let result = PDFSectionAssembler.assemble(section: section, blocks: [first, second])
        XCTAssertEqual(result.text, "A 👩🏾‍🔬 scientist\n\nSecond paragraph")
        XCTAssertEqual(result.blocks[0].canonicalRange, .init(
            location: 0, length: "A 👩🏾‍🔬 scientist".utf16.count))
        XCTAssertEqual(result.blocks[1].canonicalRange?.location,
                       "A 👩🏾‍🔬 scientist\n\n".utf16.count)
        XCTAssertEqual(result.blocks.map(\.sectionId), ["section", "section"])
    }

    func testStorePersistsProofStateFinalizesChildrenAndResolvesSource() throws {
        let store = try SkimStore(path: ":memory:")
        var document = makeDocument(state: .proofing)
        try store.upsertDocument(document)
        var blocks = [
            makeBlock(id: "b0", text: "A 👩🏾‍🔬 scientist", ordinal: 0, page: 0),
            makeBlock(id: "b1", text: "Second paragraph", ordinal: 1, page: 1),
        ]
        try store.upsertBlocks(blocks)
        let flag = DocumentFlag(
            id: "flag", documentId: document.id, blockId: blocks[1].id,
            kind: .readingOrder, note: "Check this", sourceRegion: blocks[1].sourceRegions.first,
            createdAt: now, updatedAt: now)
        try store.upsertFlag(flag)

        XCTAssertEqual(try store.blocks(documentId: document.id), blocks)
        XCTAssertEqual(try store.flags(documentId: document.id), [flag])
        XCTAssertEqual(try store.recoverableDocuments().map(\.id), [document.id])

        let section = DocumentSection(
            id: "section", documentId: document.id, readItemId: "child",
            title: "Part One", ordinal: 0, origin: .automatic,
            blockIds: blocks.map(\.id), pageStart: 0, pageEnd: 1,
            wordCount: blocks.reduce(0) { $0 + $1.wordCount },
            createdAt: now, updatedAt: now)
        let assembly = PDFSectionAssembler.assemble(section: section, blocks: blocks)
        blocks = assembly.blocks
        let child = ReadItem(
            id: "child", title: section.title, body: assembly.text,
            source: .pdfDocument, wordCount: section.wordCount,
            createdAt: now, updatedAt: now, lastTokenIndex: 2, isPinned: true,
            documentId: document.id, sectionId: section.id, sectionOrdinal: 0)
        let standalone = ReadItem(
            id: "standalone", body: "Independent read", source: .manual,
            wordCount: 2, createdAt: now.addingTimeInterval(1),
            updatedAt: now.addingTimeInterval(1), isPinned: true)
        try store.upsertReadItem(standalone)
        document.importState = .ready
        document.approvedAt = now
        document.activeSectionId = section.id
        try store.finalizeDocument(
            document, sections: [section], readItems: [child], assembledBlocks: blocks)

        XCTAssertEqual(try store.recentReads(limit: 10).map(\.id), ["standalone"])
        XCTAssertEqual(try store.pinnedReads().map(\.id), ["standalone"])
        XCTAssertEqual(try store.mostRecentActive()?.id, "standalone")
        XCTAssertEqual(try store.document(forReadItemId: child.id)?.id, document.id)
        XCTAssertEqual(try store.section(forReadItemId: child.id), section)
        XCTAssertEqual(try store.firstSection(documentId: document.id), section)
        XCTAssertEqual(try store.activeSection(documentId: document.id), section)
        XCTAssertEqual(try store.sourceBlock(
            sectionId: section.id,
            charOffset: "A 👩🏾‍🔬 scientist\n\n".utf16.count
        )?.id, "b1")

        let summary = try XCTUnwrap(store.documentSummary(id: document.id))
        XCTAssertEqual(summary.totalWordCount, section.wordCount)
        XCTAssertEqual(summary.completedWordCount, 2)
        XCTAssertEqual(summary.document.importState, .ready)
        XCTAssertEqual(try store.documentSummaries().map(\.document.id), [document.id])

        try store.markDocumentSourceDeleted(id: document.id, updatedAt: now)
        XCTAssertEqual(try store.document(id: document.id)?.sourceAvailability, .deleted)
        XCTAssertNil(try store.document(id: document.id)?.localSourcePath)

        try store.deleteDocument(id: document.id)
        XCTAssertNil(try store.readItem(id: child.id))
        XCTAssertTrue(try store.flags(documentId: document.id).isEmpty)
        XCTAssertNil(try store.block(id: "b0"))
        XCTAssertNotNil(try store.readItem(id: standalone.id))
    }

    func testFinalizationRollbackRestoresApprovedGraphWhenFlagPublicationFails() throws {
        let store = try SkimStore(path: ":memory:")
        var document = makeDocument(state: .ready)
        document.approvedAt = now
        document.activeSectionId = "approved-section"
        let proofBlock = makeBlock(id: "approved-block", text: "Approved text")
        var section = DocumentSection(
            id: "approved-section",
            documentId: document.id,
            readItemId: "approved-read",
            title: "Approved section",
            ordinal: 0,
            origin: .manual,
            blockIds: [proofBlock.id],
            pageStart: 0,
            pageEnd: 0,
            wordCount: proofBlock.wordCount,
            createdAt: now,
            updatedAt: now)
        let assembly = PDFSectionAssembler.assemble(section: section, blocks: [proofBlock])
        section.wordCount = Ledger.tokenize(assembly.text).readingTokens.count
        let read = ReadItem(
            id: "approved-read",
            title: section.title,
            body: assembly.text,
            source: .pdfDocument,
            wordCount: section.wordCount,
            createdAt: now,
            updatedAt: now,
            documentId: document.id,
            sectionId: section.id,
            sectionOrdinal: 0)
        let approvedFlag = DocumentFlag(
            id: "approved-flag",
            documentId: document.id,
            blockId: proofBlock.id,
            kind: .formatting,
            createdAt: now,
            updatedAt: now)
        try store.finalizeDocument(
            document,
            sections: [section],
            readItems: [read],
            assembledBlocks: assembly.blocks,
            proofBlocks: assembly.blocks,
            flags: [approvedFlag])

        let approvedDocument = try store.document(id: document.id)
        let approvedSections = try store.sections(documentId: document.id)
        let approvedReads = try store.readItems(documentId: document.id)
        let approvedBlocks = try store.blocks(documentId: document.id)
        let approvedFlags = try store.flags(documentId: document.id)

        var attemptedDocument = document
        attemptedDocument.title = "Should roll back"
        attemptedDocument.updatedAt = now.addingTimeInterval(10)
        let invalidFlag = DocumentFlag(
            id: "invalid-flag",
            documentId: document.id,
            blockId: "missing-block",
            kind: .missingText,
            createdAt: now,
            updatedAt: now)
        XCTAssertThrowsError(try store.finalizeDocument(
            attemptedDocument,
            sections: [section],
            readItems: [read],
            assembledBlocks: assembly.blocks,
            proofBlocks: assembly.blocks,
            flags: [invalidFlag]))

        XCTAssertEqual(try store.document(id: document.id), approvedDocument)
        XCTAssertEqual(try store.sections(documentId: document.id), approvedSections)
        XCTAssertEqual(try store.readItems(documentId: document.id), approvedReads)
        XCTAssertEqual(try store.blocks(documentId: document.id), approvedBlocks)
        XCTAssertEqual(try store.flags(documentId: document.id), approvedFlags)
    }

    func testPDFCleanupIsConservativeAndWebDefaultIsUnchanged() {
        let source = """
        https://example.com/source
        A finding [12]
        Figure 2: Important image
        Subscribe to our newsletter

        inter-
        national result
        """
        let pdf = TextCleanup.clean(source, profile: .pdfDocument)
        XCTAssertTrue(pdf.text.contains("https://example.com/source"))
        XCTAssertTrue(pdf.text.contains("[12]"))
        XCTAssertTrue(pdf.text.contains("Figure 2: Important image"))
        XCTAssertTrue(pdf.text.contains("Subscribe to our newsletter"))
        XCTAssertTrue(pdf.text.contains("international result"))
        XCTAssertTrue(pdf.operations.contains { $0.kind == .dehyphenateLineBreak })

        let legacyDefault = TextCleanup.clean(source)
        let explicitWeb = TextCleanup.clean(source, profile: .webPaste)
        XCTAssertEqual(legacyDefault, explicitWeb)
        XCTAssertFalse(explicitWeb.text.contains("https://example.com/source"))
        XCTAssertFalse(explicitWeb.text.contains("[12]"))
        XCTAssertFalse(explicitWeb.text.contains("Figure 2: Important image"))
        XCTAssertFalse(explicitWeb.text.localizedCaseInsensitiveContains("subscribe to our newsletter"))
    }

    private func makeDocument(state: PDFImportState) -> ImportedDocument {
        ImportedDocument(
            id: "doc", title: "Humanity", author: "Skim", sourceFilename: "humanity.pdf",
            sourceURL: "https://example.com/humanity.pdf",
            localSourcePath: "/documents/doc/source.pdf", sourceFileHash: "abc",
            pageCount: 2, importState: state, checkpointPage: 1,
            warnings: ["A low-confidence block remains"],
            createdAt: now, updatedAt: now)
    }

    private func makeBlock(
        id: String,
        text: String,
        ordinal: Int = 0,
        page: Int = 0,
        kind: DocumentBlockKind = .paragraph,
        headingLevel: Int? = nil,
        regions: [SourceRegion]? = nil
    ) -> DocumentBlock {
        let defaultRegion = SourceRegion(
            pageIndex: page,
            rects: [.init(x: 0.1, y: 0.2, width: 0.7, height: 0.1)],
            extractionMethod: .embeddedText,
            granularity: .block,
            confidence: 0.95,
            sourceText: text)
        return DocumentBlock(
            id: id, documentId: "doc", kind: kind, extractedText: text,
            originalOrdinal: ordinal, headingLevel: headingLevel, pageStart: page,
            extractionConfidence: 0.95, sourceRegions: regions ?? [defaultRegion],
            createdAt: now, updatedAt: now)
    }

    private func words(_ count: Int) -> String {
        Array(repeating: "word", count: count).joined(separator: " ")
    }
}
