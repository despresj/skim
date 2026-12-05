import Foundation
import XCTest
@testable import Skim

final class PDFImportServiceTests: XCTestCase {
    private enum Fixture: String, CaseIterable {
        case singleColumnOutline = "single_column_outline"
        case twoColumn = "two_column"
        case repeatedHeadersFooters = "repeated_headers_footers"
        case softHyphenWraps = "soft_hyphen_wraps"
        case imageOnlyScan = "image_only_scan"
        case mixedEmbeddedScan = "mixed_embedded_scan"
        case complexLayout = "complex_layout"
        case encryptedPassword = "encrypted_password"
    }

    func testExactlyEightFixturesAreBundledAndReadable() throws {
        XCTAssertEqual(Fixture.allCases.count, 8)
        let urls = try Fixture.allCases.map { try fixtureURL($0) }
        XCTAssertEqual(Set(urls.map(\.lastPathComponent)).count, 8)
        for url in urls {
            let prefix = try Data(contentsOf: url, options: .mappedIfSafe).prefix(5)
            XCTAssertEqual(String(decoding: prefix, as: UTF8.self), "%PDF-")
        }
    }

    func testSingleColumnExtractsMetadataOutlineAndWordProvenance() async throws {
        let result = try await PDFImportService().extract(
            from: fixtureURL(.singleColumnOutline))

        XCTAssertEqual(result.metadata.fileName, "single_column_outline.pdf")
        XCTAssertEqual(result.metadata.pageCount, 2)
        XCTAssertEqual(result.metadata.title, "The Shared Horizon")
        XCTAssertEqual(result.metadata.author, "Skim Fixture Lab")
        XCTAssertEqual(result.metadata.outlineEntries.map(\.title), [
            "Chapter One: Attention",
            "Chapter Two: Understanding",
        ])
        XCTAssertEqual(result.metadata.outlineEntries.map(\.pageIndex), [0, 1])
        XCTAssertEqual(result.pages.map(\.extractionMethod), [.embeddedText, .embeddedText])

        let firstPage = try XCTUnwrap(result.pages.first)
        let firstText = pageText(firstPage)
        XCTAssertTrue(firstText.contains("Careful reading is a form of respect"))
        XCTAssertTrue(firstText.contains("embedded text geometry"))
        XCTAssertTrue(firstPage.orderedBlocks.contains {
            $0.kind == .heading && $0.readingText.contains("Chapter One")
        })
        assertValidProvenance(result)

        let careful = try XCTUnwrap(firstPage.orderedBlocks
            .flatMap(\.wordOrigins)
            .first { $0.text.caseInsensitiveCompare("Careful") == .orderedSame })
        XCTAssertGreaterThan(careful.normalizedBounds.y, 0.70)
        XCTAssertLessThan(careful.normalizedBounds.x, 0.30)
        XCTAssertGreaterThan(careful.confidence, 0.95)
    }

    func testTwoColumnUsesColumnReadingOrderAndRetainsPlacement() async throws {
        let result = try await PDFImportService().extract(from: fixtureURL(.twoColumn))
        let page = try XCTUnwrap(result.pages.first)
        let text = pageText(page)

        let lastLeft = try XCTUnwrap(text.range(of: "Left idea three"))
        let firstRight = try XCTUnwrap(text.range(of: "Right idea one"))
        XCTAssertLessThan(lastLeft.lowerBound, firstRight.lowerBound)
        XCTAssertTrue(page.warnings.contains(.uncertainReadingOrder))

        let words = page.orderedBlocks.flatMap(\.wordOrigins)
        let left = try XCTUnwrap(words.first {
            $0.text.caseInsensitiveCompare("Left") == .orderedSame
        })
        let rightBlock = try XCTUnwrap(page.orderedBlocks.first {
            $0.readingText.contains("Right idea one")
        })
        let right = try XCTUnwrap(rightBlock.wordOrigins.first {
            $0.text.caseInsensitiveCompare("Right") == .orderedSame
        })
        XCTAssertLessThan(left.normalizedBounds.x, 0.5)
        XCTAssertGreaterThan(right.normalizedBounds.x, 0.5)
        assertValidProvenance(result)
    }

    func testRepeatedHeadersAndFootersRemainPresentButAreMarked() async throws {
        let result = try await PDFImportService().extract(
            from: fixtureURL(.repeatedHeadersFooters))
        XCTAssertEqual(result.pages.count, 3)

        for (index, page) in result.pages.enumerated() {
            let headers = page.orderedBlocks.filter { $0.probableRunningMatter == .header }
            let footers = page.orderedBlocks.filter { $0.probableRunningMatter == .footer }
            XCTAssertEqual(headers.count, 1, "Page \(index + 1) should mark its repeated header")
            XCTAssertEqual(footers.count, 1, "Page \(index + 1) should mark its page footer")
            XCTAssertTrue(headers[0].readingText.contains("SKIM RESEARCH NOTE"))
            XCTAssertTrue(footers[0].readingText.contains("PAGE \(index + 1)"))
            XCTAssertTrue(pageText(page).contains("Finding \(index + 1)"))
        }
        assertValidProvenance(result)
    }

    func testSoftWrapRepairIsConservativeAndTraceable() async throws {
        let result = try await PDFImportService().extract(from: fixtureURL(.softHyphenWraps))
        let page = try XCTUnwrap(result.pages.first)
        let text = pageText(page)
        let raw = page.orderedBlocks.map(\.rawText).joined(separator: "\n")

        XCTAssertTrue(raw.contains("inter-\nnational"))
        XCTAssertTrue(text.contains("protects international research"))
        XCTAssertFalse(text.contains("inter-national"))
        XCTAssertFalse(text.contains("inter- national"))
        XCTAssertTrue(text.contains("sentence should continue with one space"))

        let national = try XCTUnwrap(page.orderedBlocks
            .flatMap(\.wordOrigins)
            .first { $0.text.caseInsensitiveCompare("national") == .orderedSame })
        XCTAssertGreaterThan(national.readingRange.location, 0)
        assertValidProvenance(result)
    }

    func testImageOnlyPageUsesVisionOrAnHonestSourcePlaceholder() async throws {
        let result = try await PDFImportService().extract(from: fixtureURL(.imageOnlyScan))
        let page = try XCTUnwrap(result.pages.first)
        let text = pageText(page)

        XCTAssertTrue(page.warnings.contains(.sparseEmbeddedText))
        if page.warnings.contains(.usedVisionOCR) {
            XCTAssertEqual(page.extractionMethod, .visionOCR)
            XCTAssertTrue(
                text.localizedCaseInsensitiveContains("Vision OCR"),
                "OCR text: \(text)")
            XCTAssertTrue(
                text.localizedCaseInsensitiveContains("proof view"),
                "OCR text: \(text)")
            XCTAssertGreaterThan(page.orderedBlocks.flatMap(\.wordOrigins).count, 8)
            XCTAssertTrue(page.orderedBlocks.allSatisfy { $0.extractionMethod == .visionOCR })
        } else {
            XCTAssertTrue(page.warnings.contains(.ocrUnavailable))
            XCTAssertTrue(page.warnings.contains(.complexLayout))
            XCTAssertEqual(page.orderedBlocks.map(\.kind), [.figure])
            XCTAssertTrue(text.contains("view PDF source"))
        }
        assertValidProvenance(result)
    }

    func testMixedDocumentMergesEmbeddedHeadingWithNonOverlappingPageOCR() async throws {
        let result = try await PDFImportService().extract(
            from: fixtureURL(.mixedEmbeddedScan))

        XCTAssertEqual(result.pages.count, 2)
        XCTAssertEqual(result.pages[0].extractionMethod, .embeddedText)
        XCTAssertTrue(pageText(result.pages[0]).contains("selectable text"))
        if result.pages[1].warnings.contains(.usedVisionOCR) {
            XCTAssertEqual(result.pages[1].extractionMethod, .hybrid)
            XCTAssertTrue(result.pages[1].orderedBlocks.contains {
                $0.extractionMethod == .embeddedText
                    && $0.readingText.contains("PAGE TWO: SCANNED TEXT")
            })
            // Assert the merge, not Vision's recall of any single line: on the
            // iOS 26.1 simulator Vision omits the fixture's third scanned line
            // ("...both source methods.") under every recognition setting.
            for scannedPhrase in ["photographed handout", "extraction decisions"] {
                XCTAssertTrue(result.pages[1].orderedBlocks.contains {
                    $0.extractionMethod == .visionOCR
                        && $0.readingText.localizedCaseInsensitiveContains(scannedPhrase)
                }, scannedPhrase)
                XCTAssertTrue(pageText(result.pages[1])
                    .localizedCaseInsensitiveContains(scannedPhrase), scannedPhrase)
            }
            let titleOccurrences = result.pages[1].orderedBlocks.reduce(into: 0) { count, block in
                if block.readingText.localizedCaseInsensitiveContains("PAGE TWO: SCANNED TEXT") {
                    count += 1
                }
            }
            XCTAssertEqual(titleOccurrences, 1, "OCR must not duplicate the embedded title")
        } else {
            XCTAssertTrue(result.pages[1].warnings.contains(.ocrUnavailable))
            XCTAssertEqual(result.pages[1].extractionMethod, .embeddedText)
            XCTAssertTrue(pageText(result.pages[1]).contains("PAGE TWO: SCANNED TEXT"))
        }
        assertValidProvenance(result)
    }

    func testComplexLayoutKeepsReviewableTextAndPageGeometry() async throws {
        let result = try await PDFImportService().extract(from: fixtureURL(.complexLayout))
        let page = try XCTUnwrap(result.pages.first)
        let text = pageText(page)
        let raw = page.orderedBlocks.map(\.rawText).joined(separator: "\n")

        XCTAssertTrue(raw.contains("COMMUNITY OUTCOMES"))
        XCTAssertTrue(raw.contains("Reading access"))
        XCTAssertTrue(raw.contains("91 percent"))
        XCTAssertTrue(raw.contains("E = m*c^2 + sum(i=1..n)"))
        XCTAssertTrue(text.contains("Figure 1"))
        XCTAssertTrue(text.contains("source-linked corrections"))
        XCTAssertTrue(page.orderedBlocks.contains {
            $0.kind == .table && $0.readingText.contains("view PDF source")
        })
        XCTAssertTrue(page.orderedBlocks.contains {
            $0.kind == .equation && $0.readingText.contains("view PDF source")
        })
        XCTAssertTrue(page.warnings.contains(.complexLayout))
        XCTAssertGreaterThan(page.orderedBlocks.count, 3)
        assertValidProvenance(result)
    }

    func testWordlessFragmentsAreRecognizedButRealTextAndPlaceholdersAreNot() {
        func block(_ text: String, kind: DocumentBlockKind = .paragraph) -> PDFExtractedBlock {
            PDFExtractedBlock(
                id: "b",
                pageIndex: 0,
                kind: kind,
                rawText: text,
                readingText: text,
                normalizedBounds: NormalizedRect(x: 0.1, y: 0.5, width: 0.1, height: 0.02),
                nativeBounds: nil,
                confidence: 0.99,
                extractionMethod: .embeddedText,
                wordOrigins: [],
                probableRunningMatter: nil)
        }

        for debris in [".", ",", "=", "\u{2211}", "\u{F8EC} \u{F8EC}", "\u{2022}",
                       ". . . . .", "\u{FFFD}\u{FFFD}\u{FFFD}", "\u{2032})."] {
            XCTAssertTrue(block(debris).isWordlessFragment, debris)
            XCTAssertTrue(block(debris, kind: .heading).isWordlessFragment, debris)
        }
        for text in ["1", "x", "Figure 2", "e.g.", "\u{03B1} = 2"] {
            XCTAssertFalse(block(text).isWordlessFragment, text)
        }
        for kind in [DocumentBlockKind.table, .equation, .figure, .placeholder] {
            XCTAssertFalse(block("=", kind: kind).isWordlessFragment,
                           "Source placeholders are already honest about missing words")
        }
    }

    func testShortBornDigitalPageKeepsEmbeddedTextWhenOCROnlyAddsRunningMatter() async throws {
        // A short page qualifies for the hybrid ink probe, so OCR runs. OCR's
        // full-page count includes the running header and page number, which
        // the embedded body count excludes; that must not let lossy OCR
        // ("becomes aread", "| 81") replace an exact embedded layer.
        let url = try await MainActor.run { try DebugPDFFixture.make() }
        let result = try await PDFImportService().extract(from: url)
        let page = try XCTUnwrap(result.pages.first)
        let text = pageText(page)

        XCTAssertEqual(page.extractionMethod, .embeddedText)
        XCTAssertFalse(page.warnings.contains(.usedVisionOCR))
        XCTAssertTrue(text.contains("before the document becomes a read."))
        XCTAssertTrue(text.contains("recognized on the device."))
        XCTAssertFalse(text.contains("aread"))
        assertValidProvenance(result)
    }

    func testEncryptedPDFRequiresItsPasswordThenExtractsLocally() async throws {
        let url = try fixtureURL(.encryptedPassword)
        let service = PDFImportService()

        do {
            _ = try await service.extract(from: url)
            XCTFail("A password-protected PDF must not open without its password")
        } catch let error as PDFImportError {
            XCTAssertEqual(error, .locked)
        }

        do {
            _ = try await service.extract(from: url, password: "incorrect")
            XCTFail("A password-protected PDF must reject an incorrect password")
        } catch let error as PDFImportError {
            XCTAssertEqual(error, .incorrectPassword)
        }

        let result = try await service.extract(from: url, password: "skim-humanity")
        XCTAssertTrue(result.metadata.isEncrypted)
        XCTAssertTrue(pageText(try XCTUnwrap(result.pages.first)).contains("Protected Knowledge"))
        assertValidProvenance(result)
    }

    func testPageCheckpointsResumeWithoutRepeatingCompletedPages() async throws {
        let url = try fixtureURL(.repeatedHeadersFooters)
        let firstRecorder = PDFExtractionRecorder()
        let service = PDFImportService()
        let first = try await service.extract(
            from: url,
            progress: { update in await firstRecorder.record(progress: update) },
            checkpoint: { checkpoint in await firstRecorder.record(checkpoint: checkpoint) }
        )

        let firstCheckpoints = await firstRecorder.checkpoints
        XCTAssertEqual(firstCheckpoints.map(\.completedPage.pageIndex), [0, 1, 2])
        XCTAssertEqual(Set(firstCheckpoints.map(\.sourceSHA256)).count, 1)
        XCTAssertEqual(firstCheckpoints.map(\.nextPageIndex), [1, 2, 3])
        let stages = await firstRecorder.progress.map(\.stage)
        XCTAssertEqual(stages.first, .inspecting)
        XCTAssertTrue(stages.contains(.extracting))
        XCTAssertEqual(stages.last, .finalizing)

        let resumeRecorder = PDFExtractionRecorder()
        let priorPages = firstCheckpoints.prefix(2).map(\.completedPage)
        let resumed = try await service.extract(
            from: url,
            priorPages: Array(priorPages),
            checkpoint: { checkpoint in await resumeRecorder.record(checkpoint: checkpoint) }
        )
        let resumedCheckpoints = await resumeRecorder.checkpoints

        XCTAssertEqual(resumedCheckpoints.map(\.completedPage.pageIndex), [2])
        XCTAssertEqual(resumed.pages, first.pages)
    }

    func testRegionalOCRReturnsSourceLinkedBounds() async throws {
        let selectedRegion = NormalizedRect(x: 0.05, y: 0.55, width: 0.9, height: 0.4)
        let block: PDFExtractedBlock
        do {
            block = try await PDFImportService().recognizeRegion(
                in: fixtureURL(.imageOnlyScan),
                pageIndex: 0,
                normalizedBounds: selectedRegion)
        } catch let error as PDFImportError {
            if case .ocrFailed = error {
                throw XCTSkip("Vision OCR is unavailable in this test runtime: \(error)")
            }
            throw error
        }

        XCTAssertEqual(block.pageIndex, 0)
        XCTAssertEqual(block.extractionMethod, .visionOCR)
        XCTAssertTrue(block.readingText.localizedCaseInsensitiveContains("network"))
        XCTAssertTrue(block.normalizedBounds.isValid)
        XCTAssertGreaterThan(block.normalizedBounds.width, 0)
        XCTAssertGreaterThan(block.normalizedBounds.height, 0)
        XCTAssertGreaterThan(block.wordOrigins.count, 5)
    }

    func testLocalOnlyBoundaryLimitsAndCancellationAreTyped() async throws {
        let service = PDFImportService()
        do {
            _ = try await service.extract(from: URL(string: "https://example.com/private.pdf")!)
            XCTFail("The extractor must not fetch remote content")
        } catch let error as PDFImportError {
            XCTAssertEqual(error, .sourceMustBeLocalFile)
        }

        var pageLimited = PDFImportService.Configuration.standard
        pageLimited.maximumPageCount = 1
        do {
            _ = try await PDFImportService(configuration: pageLimited).extract(
                from: fixtureURL(.singleColumnOutline))
            XCTFail("Expected the configured page envelope to reject two pages")
        } catch let error as PDFImportError {
            XCTAssertEqual(error, .pageLimitExceeded(actual: 2, limit: 1))
        }

        var byteLimited = PDFImportService.Configuration.standard
        byteLimited.maximumFileSizeBytes = 10
        do {
            _ = try await PDFImportService(configuration: byteLimited).extract(
                from: fixtureURL(.singleColumnOutline))
            XCTFail("Expected the configured byte envelope to reject the fixture")
        } catch let error as PDFImportError {
            guard case .fileTooLarge(let actual, let limit) = error else {
                return XCTFail("Expected fileTooLarge; received \(error)")
            }
            XCTAssertGreaterThan(actual, 10)
            XCTAssertEqual(limit, 10)
        }

        let cancellationURL = try fixtureURL(.repeatedHeadersFooters)
        let cancelled = Task {
            try await service.extract(from: cancellationURL)
        }
        cancelled.cancel()
        do {
            _ = try await cancelled.value
            XCTFail("A pre-cancelled import must stop")
        } catch let error as PDFImportError {
            XCTAssertEqual(error, .cancelled)
        }
    }

    private func fixtureURL(
        _ fixture: Fixture,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws -> URL {
        let bundle = Bundle(for: PDFImportServiceTests.self)
        let candidates = [
            bundle.url(
                forResource: fixture.rawValue,
                withExtension: "pdf",
                subdirectory: "Fixtures/PDFs"),
            bundle.url(
                forResource: fixture.rawValue,
                withExtension: "pdf",
                subdirectory: "PDFs"),
            bundle.url(forResource: fixture.rawValue, withExtension: "pdf"),
        ]
        return try XCTUnwrap(
            candidates.compactMap { $0 }.first,
            "Missing bundled PDF fixture \(fixture.rawValue).pdf",
            file: file,
            line: line)
    }

    private func pageText(_ page: PDFPageExtraction) -> String {
        page.orderedBlocks.map(\.readingText).joined(separator: "\n\n")
    }

    private func assertValidProvenance(
        _ result: PDFImportResult,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertFalse(result.pages.isEmpty, file: file, line: line)
        for page in result.pages {
            XCTAssertGreaterThan(page.dimensions.width, 0, file: file, line: line)
            XCTAssertGreaterThan(page.dimensions.height, 0, file: file, line: line)
            XCTAssertFalse(page.orderedBlocks.isEmpty, file: file, line: line)
            for block in page.orderedBlocks {
                XCTAssertEqual(block.pageIndex, page.pageIndex, file: file, line: line)
                XCTAssertTrue(block.normalizedBounds.isValid, file: file, line: line)
                XCTAssertGreaterThan(block.normalizedBounds.width, 0, file: file, line: line)
                XCTAssertGreaterThan(block.normalizedBounds.height, 0, file: file, line: line)
                XCTAssertGreaterThanOrEqual(block.confidence, 0, file: file, line: line)
                XCTAssertLessThanOrEqual(block.confidence, 1, file: file, line: line)
                XCTAssertNotNil(block.nativeBounds, file: file, line: line)
                let isSourcePlaceholder = block.kind == .table
                    || block.kind == .equation
                    || block.kind == .figure
                    || block.kind == .placeholder
                if isSourcePlaceholder {
                    XCTAssertTrue(block.wordOrigins.isEmpty, file: file, line: line)
                } else {
                    XCTAssertFalse(block.wordOrigins.isEmpty, file: file, line: line)
                }
                for word in block.wordOrigins {
                    XCTAssertTrue(word.normalizedBounds.isValid, file: file, line: line)
                    XCTAssertGreaterThan(word.normalizedBounds.width, 0, file: file, line: line)
                    XCTAssertGreaterThan(word.normalizedBounds.height, 0, file: file, line: line)
                    XCTAssertGreaterThanOrEqual(word.readingRange.location, 0, file: file, line: line)
                    XCTAssertGreaterThan(word.readingRange.length, 0, file: file, line: line)
                    XCTAssertLessThanOrEqual(
                        word.readingRange.upperBound,
                        block.readingText.utf16.count,
                        file: file,
                        line: line)
                }
            }
        }
    }
}

private actor PDFExtractionRecorder {
    private(set) var progress: [PDFImportProgress] = []
    private(set) var checkpoints: [PDFImportCheckpoint] = []

    func record(progress update: PDFImportProgress) {
        progress.append(update)
    }

    func record(checkpoint: PDFImportCheckpoint) {
        checkpoints.append(checkpoint)
    }
}
