import Foundation
import XCTest
@testable import Skim

final class PDFParseSuiteLibraryTests: XCTestCase {
    private enum ParserFixture: String, CaseIterable {
        case deepLearningNatureReview = "1-Deep-Learning-Review-Nature-Yann-LeCun-Yoshua-Bengio-Geoffrey-Hinton"
        case hyperparametersAndTuningStrategiesForRandomForest = "1-Hyperparameters-and-Tuning-Strategies-for-Random-Forest"
        case taleOfTwoMatrixFactorizations = "2-A-Tale-of-Two-Matrix-Factorizations"
        case logicProbabilityAndBayesianInference = "3-Logic-Probability-and-Bayesian-Inference"
        case independentComponentAnalysisAlgorithmsAndApplications = "4-Independent-Component-Analysis-Algorithms-and-Applications"
        case cookbookOfSelfSupervisedLearning = "5-A-cookbook-of-self-supervised-learning"
        case flavorGraph = "6-FlavorGraph-a-large-scale-food-chemical-graph-for-generating-food-representations-and-recommending-food-pairings"
        case conceptualHamiltonianMonteCarlo = "7-A-Conceptual-Introduction-to-Hamiltonian-Monte-Carlo"
        case introductionToNMF = "8-Introduction-to-Nonnegative-Matrix-Factorization"
    }

    private struct FixtureProfile {
        let fixture: ParserFixture
        let expectedTerms: [String]
        let minPages: Int
        let minWordCount: Int
        let minTextLength: Int
    }

    private var profiles: [FixtureProfile] {
        [
            FixtureProfile(
                fixture: .deepLearningNatureReview,
                expectedTerms: ["deep learning", "yann lecun", "yoshua bengio", "geoffrey hinton"],
                minPages: 2,
                minWordCount: 50,
                minTextLength: 500
            ),
            FixtureProfile(
                fixture: .hyperparametersAndTuningStrategiesForRandomForest,
                expectedTerms: ["random forest", "hyperparameter", "tuning"],
                minPages: 2,
                minWordCount: 40,
                minTextLength: 250
            ),
            FixtureProfile(
                fixture: .taleOfTwoMatrixFactorizations,
                expectedTerms: ["matrix factorization", "nonnegative", "optimization"],
                minPages: 2,
                minWordCount: 40,
                minTextLength: 250
            ),
            FixtureProfile(
                fixture: .logicProbabilityAndBayesianInference,
                expectedTerms: ["bayes", "probability", "inference"],
                minPages: 2,
                minWordCount: 40,
                minTextLength: 250
            ),
            FixtureProfile(
                fixture: .independentComponentAnalysisAlgorithmsAndApplications,
                expectedTerms: ["independent component", "signal", "algorithm"],
                minPages: 2,
                minWordCount: 40,
                minTextLength: 250
            ),
            FixtureProfile(
                fixture: .cookbookOfSelfSupervisedLearning,
                expectedTerms: ["self-supervised", "representation", "augmentation"],
                minPages: 2,
                minWordCount: 40,
                minTextLength: 250
            ),
            FixtureProfile(
                fixture: .flavorGraph,
                expectedTerms: ["flavorgraph", "food", "chemical", "pairing"],
                minPages: 2,
                minWordCount: 40,
                minTextLength: 200
            ),
            FixtureProfile(
                fixture: .conceptualHamiltonianMonteCarlo,
                expectedTerms: ["hamiltonian", "monte carlo", "markov"],
                minPages: 2,
                minWordCount: 40,
                minTextLength: 250
            ),
            FixtureProfile(
                fixture: .introductionToNMF,
                expectedTerms: ["nonnegative matrix factorization", "matrix", "factorization"],
                minPages: 2,
                minWordCount: 40,
                minTextLength: 250
            ),
        ]
    }

    func testParserSuiteContainsExpectedFixtureLibrary() {
        XCTAssertEqual(ParserFixture.allCases.count, 9)
        XCTAssertEqual(ParserFixture.allCases.map(\.rawValue).count, profiles.count)
    }

    func testParserSuiteFixturesAreBundled() throws {
        for profile in profiles {
            let fixture = profile.fixture
            let url = try fixtureURL(fixture)
            let pdfPrefix = try Data(contentsOf: url, options: .mappedIfSafe).prefix(5)
            XCTAssertEqual(String(decoding: pdfPrefix, as: UTF8.self), "%PDF-")
            XCTAssertTrue(fileSize(url) > 1024)
        }
    }

    func testParserSuiteCanParseEveryFixtureInReality() async throws {
        for profile in profiles {
            let result = try await PDFImportService().extract(from: fixtureURL(profile.fixture))

            XCTAssertEqual(result.metadata.fileName, "\(profile.fixture.rawValue).pdf")
            XCTAssertEqual(result.pages.count, result.metadata.pageCount)
            XCTAssertGreaterThanOrEqual(result.pages.count, profile.minPages)
            XCTAssertGreaterThan(totalWords(result), profile.minWordCount)

            let extractedText = documentText(result)
            XCTAssertGreaterThan(extractedText.count, profile.minTextLength)
            XCTAssertFalse(result.pages.isEmpty)
            XCTAssertTrue(profile.expectedTerms.contains { extractedText.localizedCaseInsensitiveContains($0) })
        }
    }

    func testParserSuiteProvidesValidPageGeometryAndOrdering() async throws {
        for profile in profiles {
            let result = try await PDFImportService().extract(from: fixtureURL(profile.fixture))
            let pages = result.pages.sorted { $0.pageIndex < $1.pageIndex }
            XCTAssertEqual(pages.map(\.pageIndex), Array(0..<pages.count))

            for page in pages {
                XCTAssertGreaterThan(page.dimensions.width, 0)
                XCTAssertGreaterThan(page.dimensions.height, 0)
                XCTAssertTrue(page.orderedBlocks.allSatisfy { $0.normalizedBounds.isValid })

                if page.warnings.isEmpty {
                    XCTAssertTrue(page.orderedBlocks.count > 0)
                }
            }

            let methods = pages.map(\.extractionMethod)
            XCTAssertTrue(methods.contains(.embeddedText) || methods.contains(.hybrid) || methods.contains(.visionOCR))
        }
    }

    func testParserSuiteBlockAndWordProvenanceIsWellFormed() async throws {
        for profile in profiles {
            let result = try await PDFImportService().extract(from: fixtureURL(profile.fixture))
            XCTAssertFalse(result.pages.isEmpty)

            for page in result.pages {
                XCTAssertFalse(page.orderedBlocks.isEmpty)
                for block in page.orderedBlocks {
                    XCTAssertEqual(block.pageIndex, page.pageIndex)
                    XCTAssertTrue(block.normalizedBounds.isValid)
                    XCTAssertGreaterThan(block.normalizedBounds.width, 0)
                    XCTAssertGreaterThan(block.normalizedBounds.height, 0)
                    XCTAssertFalse(block.readingText.isEmpty)
                    XCTAssertGreaterThanOrEqual(block.confidence, 0)
                    XCTAssertLessThanOrEqual(block.confidence, 1)

                    let sourcePlaceholder = block.kind == .table
                        || block.kind == .equation
                        || block.kind == .figure
                        || block.kind == .placeholder
                    // Symbol-only debris (a lone "=", a brace glyph, leader
                    // dots) has no word to link; it stays in Proof but starts
                    // out of the reading path instead of claiming provenance.
                    XCTAssertEqual(
                        block.wordOrigins.isEmpty,
                        sourcePlaceholder || block.isWordlessFragment)

                    for word in block.wordOrigins {
                        XCTAssertTrue(word.normalizedBounds.isValid)
                        XCTAssertGreaterThan(word.normalizedBounds.width, 0)
                        XCTAssertGreaterThan(word.normalizedBounds.height, 0)
                        XCTAssertGreaterThanOrEqual(word.readingRange.location, 0)
                        XCTAssertGreaterThan(word.readingRange.length, 0)
                        XCTAssertLessThanOrEqual(word.readingRange.upperBound, block.readingText.utf16.count)
                        XCTAssertFalse(word.text.isEmpty)
                    }
                }
            }
        }
    }

    func testParserSuiteExtractionIsStableAcrossIndependentRuns() async throws {
        for profile in profiles {
            let first = try await PDFImportService().extract(from: fixtureURL(profile.fixture))
            let second = try await PDFImportService().extract(from: fixtureURL(profile.fixture))

            let firstSignature = extractionSignature(first)
            let secondSignature = extractionSignature(second)
            XCTAssertEqual(firstSignature.pageCount, secondSignature.pageCount)
            XCTAssertEqual(firstSignature.totalBlockCount, secondSignature.totalBlockCount)
            XCTAssertEqual(firstSignature.totalWordCount, secondSignature.totalWordCount)
            XCTAssertEqual(firstSignature.totalTextLength, secondSignature.totalTextLength)
            XCTAssertEqual(firstSignature.methods, secondSignature.methods)
        }
    }

    func testParserSuiteTextDistributionAcrossPagesIsNotDegenerate() async throws {
        for profile in profiles {
            let result = try await PDFImportService().extract(from: fixtureURL(profile.fixture))
            let pageTextLength = result.pages.map { pageText($0).count }
            let nonEmptyPages = pageTextLength.filter { $0 > 50 }.count
            XCTAssertGreaterThanOrEqual(nonEmptyPages, max(1, result.pages.count / 2))
        }
    }

    private func extractionSignature(_ result: PDFImportResult) -> ExtractionSignature {
        let totalWordCount = result.pages.reduce(0) { $0 + $1.orderedBlocks.reduce(0) { $0 + $1.wordOrigins.count } }
        let totalBlockCount = result.pages.reduce(0) { $0 + $1.orderedBlocks.count }
        let totalTextLength = documentText(result).count
        let methods = result.pages.map(\.extractionMethod).sorted { "\($0)" < "\($1)" }
        return ExtractionSignature(
            pageCount: result.pages.count,
            totalWordCount: totalWordCount,
            totalBlockCount: totalBlockCount,
            totalTextLength: totalTextLength,
            methods: methods
        )
    }

    private func fixtureURL(_ fixture: ParserFixture, file: StaticString = #filePath, line: UInt = #line) throws -> URL {
        let bundle = Bundle(for: PDFParseSuiteLibraryTests.self)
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
        // The parser corpus is third-party papers that are not redistributable,
        // so it stays local-only (gitignored). Without it the suite skips rather
        // than failing; drop the PDFs into Fixtures/PDFs to run it.
        guard let url = candidates.compactMap({ $0 }).first else {
            throw XCTSkip("Local-only parser corpus not present: \(fixture.rawValue).pdf")
        }
        return url
    }

    private func fileSize(_ url: URL) -> Int {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
    }

    private func totalWords(_ result: PDFImportResult) -> Int {
        result.pages.reduce(0) { running, page in
            running + page.orderedBlocks.reduce(0) { $0 + $1.wordOrigins.count }
        }
    }

    private func pageText(_ page: PDFPageExtraction) -> String {
        page.orderedBlocks.map(\.readingText).joined(separator: "\n\n")
    }

    private func documentText(_ result: PDFImportResult) -> String {
        result.pages.flatMap { page in page.orderedBlocks.map(\.readingText) }.joined(separator: "\n\n")
    }
}

private struct ExtractionSignature: Equatable {
    let pageCount: Int
    let totalWordCount: Int
    let totalBlockCount: Int
    let totalTextLength: Int
    let methods: [PDFExtractionMethod]
}
