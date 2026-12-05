import Foundation
import CoreGraphics
import XCTest
@testable import Skim

final class PDFExtractionLimitsTests: XCTestCase {
    func testExpandedTextBudgetStopsCompressedContentGrowth() async throws {
        var configuration = PDFImportService.Configuration.standard
        configuration.maximumPayloadCharactersPerPage = 24

        do {
            _ = try await PDFImportService(configuration: configuration).extract(
                from: try fixtureURL())
            XCTFail("Expected the decompressed page-text budget to stop extraction")
        } catch let error as PDFImportError {
            guard case .extractedContentLimitExceeded = error else {
                return XCTFail("Expected extractedContentLimitExceeded; received \(error)")
            }
        }
    }

    func testBlockBudgetStopsPathologicalPageStructure() async throws {
        var configuration = PDFImportService.Configuration.standard
        configuration.maximumBlocksPerPage = 1

        do {
            _ = try await PDFImportService(configuration: configuration).extract(
                from: try fixtureURL())
            XCTFail("Expected the per-page block budget to stop extraction")
        } catch let error as PDFImportError {
            guard case .extractedContentLimitExceeded = error else {
                return XCTFail("Expected extractedContentLimitExceeded; received \(error)")
            }
        }
    }

    func testLineAndWordBudgetsStopBeforeGeometryExpansion() async throws {
        var lineConfiguration = PDFImportService.Configuration.standard
        lineConfiguration.maximumLineCandidatesPerPage = 0
        do {
            _ = try await PDFImportService(configuration: lineConfiguration).extract(
                from: try fixtureURL())
            XCTFail("Expected the line-candidate budget to stop extraction")
        } catch let error as PDFImportError {
            guard case .extractedContentLimitExceeded = error else {
                return XCTFail("Expected extractedContentLimitExceeded; received \(error)")
            }
        }

        var wordConfiguration = PDFImportService.Configuration.standard
        wordConfiguration.maximumWordAlignmentsPerPage = 0
        do {
            _ = try await PDFImportService(configuration: wordConfiguration).extract(
                from: try fixtureURL())
            XCTFail("Expected the word-geometry budget to stop extraction")
        } catch let error as PDFImportError {
            guard case .extractedContentLimitExceeded = error else {
                return XCTFail("Expected extractedContentLimitExceeded; received \(error)")
            }
        }
    }

    func testMetadataAndOutlineAreCappedAndIncludedInGlobalBudget() async throws {
        var cappedConfiguration = PDFImportService.Configuration.standard
        cappedConfiguration.maximumMetadataFieldCharacters = 4
        cappedConfiguration.maximumPageLabelCharacters = 3
        cappedConfiguration.maximumOutlineTitleCharacters = 5
        cappedConfiguration.maximumOutlinePayloadCharacters = 80

        let result = try await PDFImportService(configuration: cappedConfiguration).extract(
            from: try fixtureURL())
        XCTAssertLessThanOrEqual(result.metadata.fileName.utf16.count, 4)
        XCTAssertTrue(result.metadata.outlineEntries.allSatisfy { $0.title.utf16.count <= 5 })
        XCTAssertLessThanOrEqual(
            result.metadata.outlineEntries.reduce(0) {
                $0 + $1.id.utf16.count + $1.title.utf16.count
            },
            80)
        XCTAssertTrue(result.pages.allSatisfy {
            ($0.pageLabel?.utf16.count ?? 0) <= 3
        })

        var globalConfiguration = PDFImportService.Configuration.standard
        globalConfiguration.maximumPayloadCharacters = 80
        let counter = CheckpointCounter()
        do {
            _ = try await PDFImportService(configuration: globalConfiguration).extract(
                from: try fixtureURL(),
                checkpoint: { _ in await counter.record() })
            XCTFail("Expected metadata to consume the complete-result budget")
        } catch let error as PDFImportError {
            guard case .extractedContentLimitExceeded = error else {
                return XCTFail("Expected extractedContentLimitExceeded; received \(error)")
            }
        }
        let checkpointCount = await counter.value()
        XCTAssertEqual(checkpointCount, 0, "Metadata should be budgeted before page geometry starts")
    }

    func testResumeRejectsAChangedRetainedSourceBeforeUsingCheckpoints() async throws {
        do {
            _ = try await PDFImportService().extract(
                from: try fixtureURL(),
                expectedSourceSHA256: String(repeating: "0", count: 64))
            XCTFail("Expected a retained-source hash mismatch")
        } catch let error as PDFImportError {
            guard case .invalidCheckpoint(let detail) = error else {
                return XCTFail("Expected invalidCheckpoint; received \(error)")
            }
            XCTAssertTrue(detail.localizedCaseInsensitiveContains("no longer matches"))
        }
    }

    func testInkCoverageRasterizesMaximumLineExclusionsWithoutCartesianWork() throws {
        let width = 512
        let height = 512
        let context = try XCTUnwrap(CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))

        let coverage = PDFImportService.estimatedInkCoverage(
            context: context,
            width: width,
            height: height)
        XCTAssertEqual(coverage, 1, accuracy: 0.000_001)

        // At the configured 20k line ceiling the old per-pixel rectangle scan
        // required billions of containment checks. The union mask handles the
        // same input with four updates per rectangle plus one sampling pass.
        let fullPage = CGRect(x: 0, y: 0, width: width, height: height)
        let exclusions = Array(repeating: fullPage, count: 20_000)
        let uncovered = PDFImportService.estimatedInkCoverage(
            context: context,
            width: width,
            height: height,
            excluding: exclusions)
        XCTAssertEqual(uncovered, 0, accuracy: 0.000_001)
    }

    private func fixtureURL(
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws -> URL {
        let bundle = Bundle(for: PDFExtractionLimitsTests.self)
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
            "Missing bundled single-column PDF fixture",
            file: file,
            line: line)
    }
}

private actor CheckpointCounter {
    private var count = 0

    func record() {
        count += 1
    }

    func value() -> Int {
        count
    }
}
