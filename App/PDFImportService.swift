import Foundation
import CoreGraphics
import CryptoKit
@preconcurrency import PDFKit
@preconcurrency import Vision

enum PDFImportLimits {
    static let maximumFileSizeBytes: Int64 = 100 * 1_024 * 1_024
    static let maximumPageCount = 1_000
}

// MARK: - Public extraction envelope

/// Page-space geometry retained alongside normalized geometry. PDFKit uses a
/// bottom-left origin; `normalizedBounds` below keep the same origin and scale
/// it into 0...1 so Proof can convert it straight back into a PDF annotation.
struct PDFNativeRect: Codable, Equatable, Sendable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    init(_ rect: CGRect) {
        x = rect.origin.x
        y = rect.origin.y
        width = rect.width
        height = rect.height
    }

    var cgRect: CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }
}

struct PDFPageDimensions: Codable, Equatable, Sendable {
    var width: Double
    var height: Double
}

enum PDFRunningMatter: String, Codable, Equatable, Sendable {
    case header
    case footer
}

struct PDFWordOrigin: Codable, Equatable, Sendable {
    var text: String
    var readingRange: UTF16TextRange
    var normalizedBounds: NormalizedRect
    var nativeBounds: PDFNativeRect?
    var confidence: Double
}

struct PDFExtractedBlock: Identifiable, Codable, Equatable, Sendable {
    var id: String
    var pageIndex: Int
    var kind: DocumentBlockKind
    /// The source lines as PDFKit/Vision returned them, separated by newlines.
    var rawText: String
    /// Conservatively joined text intended for proofing and eventual reading.
    var readingText: String
    var normalizedBounds: NormalizedRect
    var nativeBounds: PDFNativeRect?
    var confidence: Double
    var extractionMethod: PDFExtractionMethod
    var wordOrigins: [PDFWordOrigin]
    /// Set only after the complete document has been examined. Proofing can
    /// hide this by default without ever discarding the source text.
    var probableRunningMatter: PDFRunningMatter?

    /// Symbol-only debris such as a lone ".", "=", a math-brace glyph, or
    /// leader dots: there is no word to read or link to the source. Proof keeps
    /// it; the reading path starts without it. Source placeholders are excluded
    /// because they already say what is missing.
    var isWordlessFragment: Bool {
        switch kind {
        case .table, .equation, .figure, .placeholder:
            return false
        default:
            return !readingText.unicodeScalars.contains {
                CharacterSet.alphanumerics.contains($0)
            }
        }
    }
}

struct PDFOutlineEntry: Identifiable, Codable, Equatable, Sendable {
    var id: String
    var title: String
    var pageIndex: Int?
    var level: Int
}

enum PDFPageWarning: String, Codable, Equatable, Sendable {
    case sparseEmbeddedText = "sparse_embedded_text"
    case garbledEmbeddedText = "garbled_embedded_text"
    case usedVisionOCR = "used_vision_ocr"
    case lowConfidenceOCR = "low_confidence_ocr"
    case ocrUnavailable = "ocr_unavailable"
    case noReadableText = "no_readable_text"
    case uncertainReadingOrder = "uncertain_reading_order"
    case complexLayout = "complex_layout"
}

struct PDFPageExtraction: Identifiable, Codable, Equatable, Sendable {
    var id: String { "page-\(pageIndex)" }
    /// Zero-based index in the source PDF.
    var pageIndex: Int
    var pageLabel: String?
    var dimensions: PDFPageDimensions
    var rotation: Int
    var extractionMethod: PDFExtractionMethod
    var embeddedTextQuality: Double
    var orderedBlocks: [PDFExtractedBlock]
    var outlineEntries: [PDFOutlineEntry]
    var warnings: [PDFPageWarning]
}

struct PDFImportMetadata: Codable, Equatable, Sendable {
    var fileName: String
    var fileSizeBytes: Int64
    var sha256: String
    var pageCount: Int
    var title: String?
    var author: String?
    var subject: String?
    var creator: String?
    var producer: String?
    var keywords: [String]
    var creationDate: Date?
    var modificationDate: Date?
    var isEncrypted: Bool
    var outlineEntries: [PDFOutlineEntry]
}

struct PDFImportWarning: Codable, Equatable, Sendable {
    var pageIndex: Int?
    var message: String
}

struct PDFImportResult: Codable, Equatable, Sendable {
    var metadata: PDFImportMetadata
    /// Includes supplied checkpoint pages and newly extracted pages, sorted by
    /// page index. Running headers/footers are classified in this final array.
    var pages: [PDFPageExtraction]
    var warnings: [PDFImportWarning]
}

enum PDFImportProgressStage: String, Codable, Equatable, Sendable {
    case inspecting
    case extracting
    case finalizing
}

struct PDFImportProgress: Codable, Equatable, Sendable {
    var stage: PDFImportProgressStage
    var completedPages: Int
    var totalPages: Int

    var fractionCompleted: Double {
        guard totalPages > 0 else { return stage == .finalizing ? 1 : 0 }
        if stage == .inspecting { return 0 }
        if stage == .finalizing { return 1 }
        return min(1, max(0, Double(completedPages) / Double(totalPages)))
    }
}

/// A durable, page-sized unit for provisional persistence. The final pass may
/// later annotate its blocks as repeated headers/footers, but extraction itself
/// never needs to revisit a completed page.
struct PDFImportCheckpoint: Codable, Equatable, Sendable {
    var sourceSHA256: String
    var completedPage: PDFPageExtraction
    var nextPageIndex: Int
    var totalPages: Int
}

typealias PDFImportProgressHandler = @Sendable (PDFImportProgress) async -> Void
typealias PDFImportCheckpointHandler = @Sendable (PDFImportCheckpoint) async throws -> Void

enum PDFImportError: Error, Equatable, Sendable {
    case sourceMustBeLocalFile
    case fileAccess(String)
    case fileTooLarge(actualBytes: Int64, limitBytes: Int64)
    case invalidPDFSignature
    case corruptDocument
    case locked
    case incorrectPassword
    case copyRestricted
    case pageLimitExceeded(actual: Int, limit: Int)
    case extractedContentLimitExceeded(String)
    case pageUnavailable(Int)
    case invalidRegion
    case ocrFailed(page: Int, detail: String)
    case invalidCheckpoint(String)
    case checkpointWriteFailed(String)
    case noReadableText
    case cancelled
}

extension PDFImportError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .sourceMustBeLocalFile:
            return "The PDF must be copied to this device before it can be imported."
        case .fileAccess(let detail):
            return "Skim could not read this PDF. \(detail)"
        case .fileTooLarge(let actual, let limit):
            return "This PDF is \(Self.formatBytes(actual)); the import limit is \(Self.formatBytes(limit))."
        case .invalidPDFSignature:
            return "This file does not appear to be a PDF."
        case .corruptDocument:
            return "This PDF is damaged or uses a format PDFKit cannot open."
        case .locked:
            return "This PDF is password protected."
        case .incorrectPassword:
            return "That password did not unlock the PDF."
        case .copyRestricted:
            return "The PDF owner has disabled text extraction."
        case .pageLimitExceeded(let actual, let limit):
            return "This PDF has \(actual) pages; the import limit is \(limit)."
        case .extractedContentLimitExceeded(let detail):
            return "This PDF expands beyond Skim’s safe local extraction limits. \(detail)"
        case .pageUnavailable(let page):
            return "Page \(page + 1) could not be read."
        case .invalidRegion:
            return "Select a valid area of the PDF page to read again."
        case .ocrFailed(let page, let detail):
            return "Page \(page + 1) could not be read with OCR. \(detail)"
        case .invalidCheckpoint(let detail):
            return "The saved import checkpoint does not match this PDF. \(detail)"
        case .checkpointWriteFailed(let detail):
            return "Skim extracted a page but could not save its checkpoint. \(detail)"
        case .noReadableText:
            return "Skim could not find readable text in this PDF."
        case .cancelled:
            return "PDF import was cancelled."
        }
    }

    private static func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

// MARK: - PDFKit + Vision engine

/// A local-only extractor. PDFKit objects never leave this actor; callers get
/// Codable/Sendable page snapshots suitable for provisional persistence.
actor PDFImportService {
    struct Configuration: Sendable {
        var maximumFileSizeBytes = PDFImportLimits.maximumFileSizeBytes
        var maximumPageCount = PDFImportLimits.maximumPageCount
        var minimumEmbeddedCharacters = 32
        var minimumEmbeddedBodyCharacters = 96
        /// A short, otherwise healthy embedded layer may only be a title or
        /// caption laid over a scanned page. Probe those pages locally so OCR
        /// can recover non-overlapping raster text without replacing the
        /// authoritative embedded words.
        var maximumEmbeddedBodyCharactersForHybridProbe = 480
        var maximumHybridProbeImageDimension = 520
        var minimumUncoveredInkCoverageForHybridOCR = 0.0008
        var maximumOCRImageDimension = 2_600
        var minimumOCRConfidence: Double = 0.58
        /// Reject pathological PDF coordinate spaces before any renderer scale
        /// calculation or bitmap dimension conversion. These are intentionally
        /// far above ordinary print and architectural page sizes.
        var maximumPageDimensionPoints: Double = 200_000
        var maximumPageAreaSquarePoints: Double = 4_000_000_000
        /// PDF streams can expand far beyond their compressed file size. These
        /// ceilings cover duplicated raw/reading text plus provenance objects.
        var maximumPayloadCharactersPerPage = 750_000
        var maximumPayloadCharacters = 24_000_000
        var maximumBlocksPerPage = 5_000
        var maximumBlocks = 150_000
        /// PDFKit and Vision return their result arrays as a unit. Skim cannot
        /// prevent those frameworks from materializing the array, but it stops
        /// before expanding an excessive result into per-line geometry.
        var maximumLineCandidatesPerPage = 20_000
        var maximumVisionObservationsPerPage = 20_000
        var maximumWordAlignmentsPerPage = 30_000
        var maximumWordAlignments = 400_000
        var maximumHybridLineComparisons = 2_000_000
        var maximumMetadataFieldCharacters = 8_192
        var maximumMetadataKeywordCount = 256
        var maximumMetadataPayloadCharacters = 128_000
        var maximumPageLabelCharacters = 1_024
        var maximumOutlineEntries = 10_000
        var maximumOutlineDepth = 32
        var maximumOutlineTitleCharacters = 1_024
        var maximumOutlinePayloadCharacters = 1_000_000

        static let standard = Configuration()
    }

    private let configuration: Configuration

    init(configuration: Configuration = .standard) {
        self.configuration = configuration
    }

    /// Extracts pages sequentially. To resume, pass every previously checkpointed
    /// page in `priorPages`; extraction begins at the first page after that prefix.
    /// The per-page checkpoint callback runs before the document-wide furniture
    /// pass and may safely write each page transactionally.
    func extract(
        from sourceURL: URL,
        password: String? = nil,
        priorPages: [PDFPageExtraction] = [],
        expectedSourceSHA256: String? = nil,
        progress: PDFImportProgressHandler? = nil,
        checkpoint: PDFImportCheckpointHandler? = nil
    ) async throws -> PDFImportResult {
        do {
            try Task.checkCancellation()
            guard sourceURL.isFileURL else { throw PDFImportError.sourceMustBeLocalFile }
            await progress?(PDFImportProgress(stage: .inspecting, completedPages: 0, totalPages: 0))

            let fileSize = try Self.fileSize(at: sourceURL)
            guard fileSize <= configuration.maximumFileSizeBytes else {
                throw PDFImportError.fileTooLarge(
                    actualBytes: fileSize,
                    limitBytes: configuration.maximumFileSizeBytes)
            }
            guard try Self.hasPDFSignature(at: sourceURL) else {
                throw PDFImportError.invalidPDFSignature
            }
            let sourceHash = try Self.sha256(at: sourceURL)
            if let expectedSourceSHA256,
               !expectedSourceSHA256.isEmpty,
               sourceHash != expectedSourceSHA256 {
                throw PDFImportError.invalidCheckpoint(
                    "The retained source no longer matches the pages saved earlier.")
            }

            guard let document = PDFDocument(url: sourceURL) else {
                throw PDFImportError.corruptDocument
            }
            if document.isLocked {
                guard let password else { throw PDFImportError.locked }
                guard document.unlock(withPassword: password), !document.isLocked else {
                    throw PDFImportError.incorrectPassword
                }
            }
            guard document.allowsCopying else { throw PDFImportError.copyRestricted }

            let pageCount = document.pageCount
            guard pageCount > 0 else { throw PDFImportError.corruptDocument }
            guard pageCount <= configuration.maximumPageCount else {
                throw PDFImportError.pageLimitExceeded(
                    actual: pageCount,
                    limit: configuration.maximumPageCount)
            }

            let outline = Self.flattenOutline(
                document.outlineRoot,
                in: document,
                maximumEntries: configuration.maximumOutlineEntries,
                maximumDepth: configuration.maximumOutlineDepth,
                maximumTitleCharacters: configuration.maximumOutlineTitleCharacters,
                maximumPayloadCharacters: configuration.maximumOutlinePayloadCharacters)
            let metadata = makeMetadata(
                document: document,
                sourceURL: sourceURL,
                fileSize: fileSize,
                sourceHash: sourceHash,
                outline: outline)
            var pages = try Self.validate(priorPages: priorPages, pageCount: pageCount)
                .map(sanitizedCheckpointPage)
            var usage = ExtractionUsage()
            try add(Self.usage(of: metadata), to: &usage)
            for page in pages {
                let pageUsage = Self.usage(of: page)
                try enforce(pageUsage: pageUsage, pageIndex: page.pageIndex)
                try add(pageUsage, to: &usage)
            }
            let firstPage = pages.count
            await progress?(PDFImportProgress(
                stage: .extracting,
                completedPages: firstPage,
                totalPages: pageCount))

            if firstPage < pageCount {
                for pageIndex in firstPage..<pageCount {
                    try Task.checkCancellation()
                    guard let page = document.page(at: pageIndex) else {
                        throw PDFImportError.pageUnavailable(pageIndex)
                    }
                    let pageOutline = outline.filter { $0.pageIndex == pageIndex }
                    let extracted = try extractPage(
                        page,
                        pageIndex: pageIndex,
                        outlineEntries: pageOutline)
                    let pageUsage = Self.usage(of: extracted)
                    try enforce(pageUsage: pageUsage, pageIndex: pageIndex)
                    try add(pageUsage, to: &usage)
                    pages.append(extracted)

                    if let checkpoint {
                        do {
                            try await checkpoint(PDFImportCheckpoint(
                                sourceSHA256: sourceHash,
                                completedPage: extracted,
                                nextPageIndex: pageIndex + 1,
                                totalPages: pageCount))
                        } catch is CancellationError {
                            throw PDFImportError.cancelled
                        } catch let error as PDFImportError {
                            throw error
                        } catch {
                            throw PDFImportError.checkpointWriteFailed(error.localizedDescription)
                        }
                    }
                    await progress?(PDFImportProgress(
                        stage: .extracting,
                        completedPages: pageIndex + 1,
                        totalPages: pageCount))
                }
            }

            try Task.checkCancellation()
            await progress?(PDFImportProgress(
                stage: .finalizing,
                completedPages: pageCount,
                totalPages: pageCount))
            pages = Self.markRepeatedRunningMatter(in: pages)

            let readableCharacters = pages.lazy
                .flatMap(\.orderedBlocks)
                .reduce(into: 0) { count, block in
                    guard count < 4 else { return }
                    count += Self.meaningfulCharacterCount(in: block.readingText)
                }
            guard readableCharacters >= 4 else {
                throw PDFImportError.noReadableText
            }

            let warnings = pages.flatMap { page in
                page.warnings.map { warning in
                    PDFImportWarning(
                        pageIndex: page.pageIndex,
                        message: Self.message(for: warning, pageIndex: page.pageIndex))
                }
            }
            return PDFImportResult(metadata: metadata, pages: pages, warnings: warnings)
        } catch is CancellationError {
            throw PDFImportError.cancelled
        }
    }

    /// Re-runs on-device OCR for a user-selected crop in Proof. Bounds use the
    /// same normalized, bottom-left crop-box coordinates as `SourceRegion`.
    /// The returned block is intentionally standalone; the coordinator decides
    /// whether it replaces, splits, or is inserted beside the selected block.
    func recognizeRegion(
        in sourceURL: URL,
        pageIndex: Int,
        normalizedBounds: NormalizedRect,
        password: String? = nil
    ) async throws -> PDFExtractedBlock {
        do {
            try Task.checkCancellation()
            guard sourceURL.isFileURL else { throw PDFImportError.sourceMustBeLocalFile }
            let fileSize = try Self.fileSize(at: sourceURL)
            guard fileSize <= configuration.maximumFileSizeBytes else {
                throw PDFImportError.fileTooLarge(
                    actualBytes: fileSize,
                    limitBytes: configuration.maximumFileSizeBytes)
            }
            guard normalizedBounds.isValid,
                  normalizedBounds.width > 0,
                  normalizedBounds.height > 0 else {
                throw PDFImportError.invalidRegion
            }
            guard try Self.hasPDFSignature(at: sourceURL),
                  let document = PDFDocument(url: sourceURL) else {
                throw PDFImportError.corruptDocument
            }
            if document.isLocked {
                guard let password else { throw PDFImportError.locked }
                guard document.unlock(withPassword: password), !document.isLocked else {
                    throw PDFImportError.incorrectPassword
                }
            }
            guard document.allowsCopying else { throw PDFImportError.copyRestricted }
            guard pageIndex >= 0, pageIndex < document.pageCount,
                  let page = document.page(at: pageIndex) else {
                throw PDFImportError.pageUnavailable(pageIndex)
            }

            let pageBounds = try validatedCropBounds(for: page, pageIndex: pageIndex)
            let nativeRegion = CGRect(
                x: pageBounds.minX + normalizedBounds.x * pageBounds.width,
                y: pageBounds.minY + normalizedBounds.y * pageBounds.height,
                width: normalizedBounds.width * pageBounds.width,
                height: normalizedBounds.height * pageBounds.height)
                .intersection(pageBounds)
            guard !nativeRegion.isNull, !nativeRegion.isEmpty else {
                throw PDFImportError.invalidRegion
            }

            let lines: [LineCandidate]
            do {
                lines = try visionLines(
                    on: page,
                    pageIndex: pageIndex,
                    nativeRegion: nativeRegion).lines
            } catch is CancellationError {
                throw PDFImportError.cancelled
            } catch let error as PDFImportError {
                throw error
            } catch {
                throw PDFImportError.ocrFailed(page: pageIndex, detail: error.localizedDescription)
            }
            let ordering = Self.order(lines: Self.coalesceTableRows(in: lines))
            let blocks = Self.makeBlocks(
                from: ordering.lines,
                pageIndex: pageIndex,
                method: .visionOCR)
            guard !blocks.isEmpty else {
                throw PDFImportError.ocrFailed(
                    page: pageIndex,
                    detail: "Vision returned no recognized text in that region.")
            }
            let combined = Self.combineRegionBlocks(
                blocks,
                pageIndex: pageIndex,
                fallbackBounds: normalizedBounds,
                fallbackNativeBounds: nativeRegion)
            try enforce(pageUsage: Self.usage(of: combined), pageIndex: pageIndex)
            return combined
        } catch is CancellationError {
            throw PDFImportError.cancelled
        }
    }

    // MARK: Page extraction

    private func extractPage(
        _ page: PDFPage,
        pageIndex: Int,
        outlineEntries: [PDFOutlineEntry]
    ) throws -> PDFPageExtraction {
        try Task.checkCancellation()
        let cropBounds = try validatedCropBounds(for: page, pageIndex: pageIndex)

        // PDFKit necessarily materializes `page.string` before exposing its
        // length. Bound it immediately, before requesting line/word geometry.
        let embeddedText = page.string ?? ""
        // Raw text, reading text, and word-origin text are retained separately;
        // reserve for that worst-case triplication before geometry expansion.
        let sourceTextBudget = max(0, configuration.maximumPayloadCharactersPerPage / 3)
        guard embeddedText.utf16.count <= sourceTextBudget else {
            throw PDFImportError.extractedContentLimitExceeded(
                "Page \(pageIndex + 1) contains an unusually large embedded text stream.")
        }
        let assessment = Self.assessEmbeddedText(
            embeddedText,
            minimumCharacters: configuration.minimumEmbeddedCharacters)
        let embeddedLines = try embeddedLines(
            on: page,
            pageIndex: pageIndex,
            sourceText: embeddedText)
        let embeddedOrdering = Self.order(lines: Self.coalesceTableRows(in: embeddedLines))
        let embeddedBlocks = Self.makeBlocks(
            from: embeddedOrdering.lines,
            pageIndex: pageIndex,
            method: .embeddedText)
        let embeddedTotalQuality = Self.meaningfulCharacterCount(
            in: embeddedBlocks.map(\.readingText).joined(separator: " "))
        let embeddedBodyQuality = Self.bodyQuality(of: embeddedBlocks)
        // Empty and garbled layers need OCR outright. A short but valid layer
        // first gets a cheap low-resolution ink probe; this avoids running
        // Vision across hundreds of ordinary short born-digital pages.
        let ocrIsRequired = embeddedTotalQuality == 0 || assessment.isGarbled
        let shouldProbeForHybrid = !assessment.isGarbled
            && embeddedTotalQuality > 0
            && (embeddedBodyQuality < configuration.minimumEmbeddedBodyCharacters
                || (embeddedBodyQuality
                    <= configuration.maximumEmbeddedBodyCharactersForHybridProbe
                    && embeddedBlocks.count <= 6))
        let hybridProbeFindsUncoveredInk: Bool
        if shouldProbeForHybrid,
           let probe = try? render(
               page: page,
               pageIndex: pageIndex,
               excludingNativeRects: embeddedLines.compactMap { $0.nativeBounds?.cgRect },
               maximumImageDimension: configuration.maximumHybridProbeImageDimension) {
            hybridProbeFindsUncoveredInk = probe.uncoveredInkCoverage
                >= configuration.minimumUncoveredInkCoverageForHybridOCR
        } else {
            hybridProbeFindsUncoveredInk = false
        }
        let shouldUseOCR = ocrIsRequired || hybridProbeFindsUncoveredInk

        var chosenBlocks = embeddedBlocks
        var method: PDFExtractionMethod = .embeddedText
        var warnings: [PDFPageWarning] = []
        if assessment.isSparse { warnings.append(.sparseEmbeddedText) }
        if assessment.isGarbled { warnings.append(.garbledEmbeddedText) }
        if embeddedOrdering.isUncertain { warnings.append(.uncertainReadingOrder) }

        if shouldUseOCR {
            let embeddedQuality = embeddedBodyQuality
            do {
                let ocr = try visionLines(
                    on: page,
                    pageIndex: pageIndex,
                    excludingNativeRects: embeddedLines.compactMap { $0.nativeBounds?.cgRect })
                let ocrOrdering = Self.order(lines: Self.coalesceTableRows(in: ocr.lines))
                let ocrBlocks = Self.makeBlocks(
                    from: ocrOrdering.lines,
                    pageIndex: pageIndex,
                    method: .visionOCR)
                let ocrText = ocrBlocks.map(\.readingText).joined(separator: " ")
                let ocrQuality = Self.meaningfulCharacterCount(in: ocrText)
                let nonOverlappingOCRLines = try Self.usefulNonOverlappingOCRLines(
                    ocrOrdering.lines,
                    embeddedLines: embeddedLines,
                    maximumComparisons: configuration.maximumHybridLineComparisons,
                    pageIndex: pageIndex)
                let hybridOCRBlocks = Self.makeBlocks(
                    from: nonOverlappingOCRLines,
                    pageIndex: pageIndex,
                    method: .visionOCR)
                    .enumerated()
                    .map { ordinal, block in
                        var renamed = block
                        renamed.id = "p\(pageIndex)-ocr-b\(ordinal)"
                        return renamed
                    }
                let hybridOCRQuality = Self.meaningfulCharacterCount(
                    in: hybridOCRBlocks.map(\.readingText).joined(separator: " "))
                let hasSubstantialUncoveredInk = ocr.uncoveredInkCoverage
                    >= configuration.minimumUncoveredInkCoverageForHybridOCR
                let shouldMergeHybrid = embeddedTotalQuality > 0
                    && !assessment.isGarbled
                    && hasSubstantialUncoveredInk
                    && hybridOCRQuality >= 16
                // Sparse embedded text is often just a page number laid over a
                // scanned page, but it can also be the only reliable text in a
                // difficult image. Never replace a richer embedded body merely
                // because OCR was attempted; require useful coverage, with a
                // narrower exception for text that is demonstrably garbled.
                // Compare body to body: OCR's full-page count also includes the
                // running header and page number that the embedded body count
                // excludes, which would let lossy OCR replace an exact layer.
                let ocrImprovesCoverage = Self.bodyQuality(of: ocrBlocks) > embeddedQuality
                let ocrSalvagesGarbledText = assessment.isGarbled
                    && ocrQuality >= max(24, embeddedQuality / 2)
                if shouldMergeHybrid {
                    chosenBlocks = Self.orderHybridBlocks(
                        embeddedBlocks + hybridOCRBlocks,
                        pageIndex: pageIndex)
                    method = .hybrid
                    warnings.append(.usedVisionOCR)
                    if ocrOrdering.isUncertain {
                        warnings.append(.uncertainReadingOrder)
                    }
                    let meanConfidence = Self.weightedConfidence(of: hybridOCRBlocks)
                    if meanConfidence < configuration.minimumOCRConfidence {
                        warnings.append(.lowConfidenceOCR)
                    }
                } else if ocrQuality > 0
                    && (embeddedQuality == 0 || ocrImprovesCoverage || ocrSalvagesGarbledText) {
                    chosenBlocks = ocrBlocks
                    method = .visionOCR
                    warnings.append(.usedVisionOCR)
                    if ocrOrdering.isUncertain {
                        warnings.append(.uncertainReadingOrder)
                    }
                    let meanConfidence = Self.weightedConfidence(of: ocrBlocks)
                    if meanConfidence < configuration.minimumOCRConfidence {
                        warnings.append(.lowConfidenceOCR)
                    }
                    if ocr.inkCoverage > 0.42, ocrQuality < 120 {
                        chosenBlocks.append(Self.figurePlaceholder(
                            page: page,
                            pageIndex: pageIndex,
                            method: .visionOCR))
                        warnings.append(.complexLayout)
                    }
                } else if embeddedQuality == 0, ocr.inkCoverage > 0.0002 {
                    chosenBlocks = embeddedBlocks + [Self.figurePlaceholder(
                        page: page,
                        pageIndex: pageIndex,
                        method: .visionOCR)]
                    method = .visionOCR
                    warnings.append(.complexLayout)
                } else if embeddedQuality == 0 {
                    warnings.append(.ocrUnavailable)
                }
            } catch is CancellationError {
                throw PDFImportError.cancelled
            } catch let error as PDFImportError {
                switch error {
                case .cancelled, .extractedContentLimitExceeded:
                    throw error
                default:
                    if ocrIsRequired { warnings.append(.ocrUnavailable) }
                    if embeddedQuality == 0,
                       let rendered = try? render(page: page, pageIndex: pageIndex),
                       rendered.inkCoverage > 0.0002 {
                        chosenBlocks = embeddedBlocks + [Self.figurePlaceholder(
                            page: page,
                            pageIndex: pageIndex,
                            method: .visionOCR)]
                        method = .visionOCR
                        warnings.append(.complexLayout)
                    }
                }
            } catch {
                // A damaged image or an OCR failure should not discard usable
                // embedded text elsewhere in the document. Proof marks the page.
                if ocrIsRequired {
                    warnings.append(.ocrUnavailable)
                }
                if embeddedQuality == 0,
                   let rendered = try? render(page: page, pageIndex: pageIndex),
                   rendered.inkCoverage > 0.0002 {
                    chosenBlocks = embeddedBlocks + [Self.figurePlaceholder(
                        page: page,
                        pageIndex: pageIndex,
                        method: .visionOCR)]
                    method = .visionOCR
                    warnings.append(.complexLayout)
                }
            }
        }

        if chosenBlocks.isEmpty {
            warnings.append(.noReadableText)
        }
        if chosenBlocks.contains(where: {
            $0.kind == .table || $0.kind == .equation || $0.kind == .figure
        }) {
            warnings.append(.complexLayout)
        }
        warnings = Self.uniqued(warnings)
        return PDFPageExtraction(
            pageIndex: pageIndex,
            pageLabel: Self.sanitizedText(
                page.label,
                maximumUTF16Units: configuration.maximumPageLabelCharacters),
            dimensions: PDFPageDimensions(
                width: cropBounds.width,
                height: cropBounds.height),
            rotation: page.rotation,
            extractionMethod: method,
            embeddedTextQuality: assessment.score,
            orderedBlocks: chosenBlocks,
            outlineEntries: outlineEntries,
            warnings: warnings)
    }

    // MARK: Embedded text geometry

    private struct LineCandidate {
        var text: String
        var normalizedBounds: NormalizedRect
        var nativeBounds: PDFNativeRect?
        var confidence: Double
        var words: [LineWord]
    }

    private struct LineWord {
        var text: String
        var normalizedBounds: NormalizedRect
        var nativeBounds: PDFNativeRect?
        var confidence: Double
    }

    private struct OrderedLines {
        var lines: [LineCandidate]
        var isUncertain: Bool
    }

    private struct TextAssessment {
        var score: Double
        var isSparse: Bool
        var isGarbled: Bool
        var shouldUseOCR: Bool { isSparse || isGarbled }
    }

    private func embeddedLines(
        on page: PDFPage,
        pageIndex: Int,
        sourceText: String
    ) throws -> [LineCandidate] {
        guard !sourceText.isEmpty else { return [] }
        let source = sourceText as NSString
        guard let fullSelection = page.selection(
            for: NSRange(location: 0, length: source.length)) else { return [] }
        // PDFKit does not provide a streaming line-selection API. It may have
        // allocated this array already; reject it before any per-line or
        // per-word bounds calls multiply that work.
        let selections = fullSelection.selectionsByLine()
        guard selections.count <= max(0, configuration.maximumLineCandidatesPerPage) else {
            throw PDFImportError.extractedContentLimitExceeded(
                "Page \(pageIndex + 1) produced too many embedded text lines.")
        }
        var results: [LineCandidate] = []
        results.reserveCapacity(selections.count)
        var sourceCursor = 0
        var inspectedWords = 0
        var inspectedLineCharacters = 0
        let sourceTextBudget = max(0, configuration.maximumPayloadCharactersPerPage / 3)
        for selection in selections {
            let selectionText = selection.string ?? ""
            let raw = selectionText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty else { continue }
            let (nextLineCharacters, characterOverflow) = inspectedLineCharacters
                .addingReportingOverflow(raw.utf16.count)
            guard !characterOverflow, nextLineCharacters <= sourceTextBudget else {
                throw PDFImportError.extractedContentLimitExceeded(
                    "Page \(pageIndex + 1) produced too much embedded line text.")
            }
            inspectedLineCharacters = nextLineCharacters
            let nativeRect = selection.bounds(for: page)
            guard nativeRect.width.isFinite, nativeRect.height.isFinite,
                  nativeRect.width > 0, nativeRect.height > 0,
                let normalized = Self.normalized(rect: nativeRect, on: page)
            else { continue }

            let available = NSRange(
                location: min(sourceCursor, source.length),
                length: max(0, source.length - min(sourceCursor, source.length)))
            var selectionRange = source.range(of: selectionText, options: [], range: available)
            if selectionRange.location == NSNotFound {
                selectionRange = source.range(of: raw, options: [], range: available)
            }
            if selectionRange.location == NSNotFound {
                selectionRange = source.range(
                    of: raw,
                    options: [],
                    range: NSRange(location: 0, length: source.length))
            }
            let selectionNSString = selectionText as NSString
            let rawRange = selectionNSString.range(of: raw)
            let remainingWords = max(
                0,
                configuration.maximumWordAlignmentsPerPage - inspectedWords)
            let sourceWords = try Self.wordRanges(
                in: raw,
                maximumCount: remainingWords,
                overflowDetail: "Page \(pageIndex + 1) contains too many embedded words.")
            inspectedWords += sourceWords.count
            let words = sourceWords.compactMap { word, range -> LineWord? in
                guard selectionRange.location != NSNotFound,
                      rawRange.location != NSNotFound else { return nil }
                let globalRange = NSRange(
                    location: selectionRange.location + rawRange.location + range.location,
                    length: range.length)
                guard let wordNative = Self.nativeBounds(
                    on: page,
                    range: globalRange),
                    let wordNormalized = Self.normalized(rect: wordNative, on: page)
                else { return nil }
                return LineWord(
                    text: word,
                    normalizedBounds: wordNormalized,
                    nativeBounds: PDFNativeRect(wordNative),
                    confidence: 0.99)
            }
            if selectionRange.location != NSNotFound {
                sourceCursor = NSMaxRange(selectionRange)
            }
            results.append(LineCandidate(
                text: raw,
                normalizedBounds: normalized,
                nativeBounds: PDFNativeRect(nativeRect),
                confidence: 0.99,
                words: words))
        }
        return results
    }

    private static func nativeBounds(
        on page: PDFPage,
        range: NSRange
    ) -> CGRect? {
        guard range.location != NSNotFound, range.length > 0,
              let selection = page.selection(for: range) else { return nil }
        let bounds = selection.bounds(for: page)
        guard bounds.width.isFinite, bounds.height.isFinite,
              bounds.width > 0, bounds.height > 0 else { return nil }
        return bounds
    }

    // MARK: Vision OCR

    private struct RenderedPage {
        var image: CGImage
        var pageToImage: CGAffineTransform
        var inkCoverage: Double
        /// Fraction of sampled page pixels that remain non-white after areas
        /// backed by embedded text geometry are ignored.
        var uncoveredInkCoverage: Double
    }

    private struct VisionPageResult {
        var lines: [LineCandidate]
        var inkCoverage: Double
        var uncoveredInkCoverage: Double
    }

    private func visionLines(
        on page: PDFPage,
        pageIndex: Int,
        nativeRegion: CGRect? = nil,
        excludingNativeRects: [CGRect] = []
    ) throws -> VisionPageResult {
        try Task.checkCancellation()
        let pageBounds = try validatedCropBounds(for: page, pageIndex: pageIndex)
        let rendered = try render(
            page: page,
            pageIndex: pageIndex,
            excludingNativeRects: excludingNativeRects)
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        if let nativeRegion {
            let imageRegion = nativeRegion.applying(rendered.pageToImage).standardized
            let normalizedRegion = CGRect(
                x: imageRegion.minX / Double(rendered.image.width),
                y: imageRegion.minY / Double(rendered.image.height),
                width: imageRegion.width / Double(rendered.image.width),
                height: imageRegion.height / Double(rendered.image.height))
                .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
            guard !normalizedRegion.isNull, !normalizedRegion.isEmpty else {
                throw PDFImportError.invalidRegion
            }
            request.regionOfInterest = normalizedRegion
        }

        let handler = VNImageRequestHandler(cgImage: rendered.image, orientation: .up)
        try handler.perform([request])
        try Task.checkCancellation()
        let observations = request.results ?? []
        guard observations.count <= max(0, configuration.maximumVisionObservationsPerPage),
              observations.count <= max(0, configuration.maximumLineCandidatesPerPage) else {
            throw PDFImportError.extractedContentLimitExceeded(
                "Page \(pageIndex + 1) produced too many OCR observations.")
        }
        let inverse = rendered.pageToImage.inverted()
        let imageWidth = Double(rendered.image.width)
        let imageHeight = Double(rendered.image.height)

        var lines: [LineCandidate] = []
        lines.reserveCapacity(observations.count)
        var inspectedWords = 0
        var recognizedCharacters = 0
        let sourceTextBudget = max(0, configuration.maximumPayloadCharactersPerPage / 3)
        for observation in observations {
            guard let candidate = observation.topCandidates(1).first else { continue }
            let text = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            let (nextCharacterCount, characterOverflow) = recognizedCharacters
                .addingReportingOverflow(text.utf16.count)
            guard !characterOverflow,
                  nextCharacterCount <= sourceTextBudget else {
                throw PDFImportError.extractedContentLimitExceeded(
                    "Page \(pageIndex + 1) produced too much OCR text.")
            }
            recognizedCharacters = nextCharacterCount

            let remainingWords = max(
                0,
                configuration.maximumWordAlignmentsPerPage - inspectedWords)
            let stringRanges = try Self.wordStringRanges(
                in: text,
                maximumCount: remainingWords,
                overflowDetail: "Page \(pageIndex + 1) produced too many OCR words.")
            inspectedWords += stringRanges.count
            let native = Self.nativeRect(
                fromVisionRect: observation.boundingBox,
                imageWidth: imageWidth,
                imageHeight: imageHeight,
                imageToPage: inverse)
            guard Self.isFiniteNonemptyRect(native) else { continue }
            let normalized = Self.normalized(nativeRect: native, pageBounds: pageBounds)
            guard normalized.isValid, normalized.width > 0, normalized.height > 0 else {
                continue
            }
            if let nativeRegion {
                let overlap = native.intersection(nativeRegion)
                if overlap.isNull || overlap.isEmpty { continue }
            }
            let words = stringRanges.compactMap { word, stringRange -> LineWord? in
                let wordObservation = try? candidate.boundingBox(for: stringRange)
                let visionRect = wordObservation?.boundingBox ?? observation.boundingBox
                let wordNative = Self.nativeRect(
                    fromVisionRect: visionRect,
                    imageWidth: imageWidth,
                    imageHeight: imageHeight,
                    imageToPage: inverse)
                guard Self.isFiniteNonemptyRect(wordNative) else { return nil }
                let wordNormalized = Self.normalized(
                    nativeRect: wordNative,
                    pageBounds: pageBounds)
                guard wordNormalized.isValid,
                      wordNormalized.width > 0,
                      wordNormalized.height > 0 else { return nil }
                return LineWord(
                    text: word,
                    normalizedBounds: wordNormalized,
                    nativeBounds: PDFNativeRect(wordNative),
                    confidence: Double(candidate.confidence).isFinite
                        ? Double(candidate.confidence)
                        : 0)
            }
            lines.append(LineCandidate(
                text: text,
                normalizedBounds: normalized,
                nativeBounds: PDFNativeRect(native),
                confidence: Double(candidate.confidence).isFinite
                    ? Double(candidate.confidence)
                    : 0,
                words: words))
        }
        return VisionPageResult(
            lines: lines,
            inkCoverage: rendered.inkCoverage,
            uncoveredInkCoverage: rendered.uncoveredInkCoverage)
    }

    private func render(
        page: PDFPage,
        pageIndex: Int,
        excludingNativeRects: [CGRect] = [],
        maximumImageDimension: Int? = nil
    ) throws -> RenderedPage {
        guard let pageRef = page.pageRef else { throw PDFImportError.pageUnavailable(pageIndex) }
        let bounds = try validatedCropBounds(for: page, pageIndex: pageIndex)
        let rotation = abs(page.rotation % 180)
        let visualWidth = rotation == 90 ? bounds.height : bounds.width
        let visualHeight = rotation == 90 ? bounds.width : bounds.height
        guard visualWidth.isFinite, visualHeight.isFinite,
              visualWidth > 0, visualHeight > 0 else {
            throw PDFImportError.extractedContentLimitExceeded(
                "Page \(pageIndex + 1) has invalid render geometry.")
        }
        let longest = max(visualWidth, visualHeight)
        let targetDimension = maximumImageDimension
            ?? configuration.maximumOCRImageDimension
        // Keep the hard ceiling independent from a malformed/custom
        // configuration. The standard OCR path is 2,600 px and the hybrid ink
        // probe is 520 px; 8,192 is only defensive headroom.
        guard targetDimension > 0, targetDimension <= 8_192 else {
            throw PDFImportError.extractedContentLimitExceeded(
                "Page \(pageIndex + 1) requested an unsafe render size.")
        }
        let scale = Double(targetDimension) / longest
        let scaledWidth = (visualWidth * scale).rounded(.up)
        let scaledHeight = (visualHeight * scale).rounded(.up)
        guard scale.isFinite, scale > 0,
              scaledWidth.isFinite, scaledHeight.isFinite,
              scaledWidth >= 1, scaledHeight >= 1,
              scaledWidth <= 8_192, scaledHeight <= 8_192 else {
            throw PDFImportError.extractedContentLimitExceeded(
                "Page \(pageIndex + 1) could not be rendered within safe dimensions.")
        }
        // Conversion is safe only after the finite/range checks above.
        let width = Int(scaledWidth)
        let height = Int(scaledHeight)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw PDFImportError.pageUnavailable(pageIndex) }

        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .high
        let canvas = CGRect(x: 0, y: 0, width: width, height: height)
        let transform = pageRef.getDrawingTransform(
            .cropBox,
            rect: canvas,
            rotate: 0,
            preserveAspectRatio: true)
        context.saveGState()
        context.concatenate(transform)
        context.drawPDFPage(pageRef)
        context.restoreGState()
        let imageExclusions = excludingNativeRects.map {
            $0.applying(transform).standardized.insetBy(dx: -5, dy: -5)
        }
        let inkCoverage = Self.estimatedInkCoverage(
            context: context,
            width: width,
            height: height)
        let uncoveredInkCoverage = Self.estimatedInkCoverage(
            context: context,
            width: width,
            height: height,
            excluding: imageExclusions)
        guard let image = context.makeImage() else {
            throw PDFImportError.pageUnavailable(pageIndex)
        }
        return RenderedPage(
            image: image,
            pageToImage: transform,
            inkCoverage: inkCoverage,
            uncoveredInkCoverage: uncoveredInkCoverage)
    }

    private func validatedCropBounds(
        for page: PDFPage,
        pageIndex: Int
    ) throws -> CGRect {
        let bounds = page.bounds(for: .cropBox)
        let width = Double(bounds.width)
        let height = Double(bounds.height)
        let area = width * height
        guard Self.isFiniteNonemptyRect(bounds),
              width <= configuration.maximumPageDimensionPoints,
              height <= configuration.maximumPageDimensionPoints,
              area.isFinite,
              area <= configuration.maximumPageAreaSquarePoints else {
            throw PDFImportError.extractedContentLimitExceeded(
                "Page \(pageIndex + 1) has an unsafe or unsupported coordinate space.")
        }
        return bounds
    }

    /// Samples the exact RGBA bitmap sent to Vision. A nearly white page is
    /// blank; a page with substantial non-white area but no recognized words is
    /// probably a figure, scan, or diagram and should remain source-first.
    /// Exclusions are rasterized into the same coarse sampling grid before any
    /// pixel inspection. This keeps the work O(samples + rectangles) instead
    /// of letting a hostile page multiply roughly 100k samples by as many as
    /// 20k embedded line rectangles.
    nonisolated static func estimatedInkCoverage(
        context: CGContext,
        width: Int,
        height: Int,
        excluding exclusionRects: [CGRect] = []
    ) -> Double {
        guard let raw = context.data else { return 0 }
        let bytesPerPixel = max(4, context.bitsPerPixel / 8)
        let bytesPerRow = context.bytesPerRow
        let pixels = raw.assumingMemoryBound(to: UInt8.self)
        let stride = max(1, min(width, height) / 320)
        var sampled = 0
        var inked = 0
        let contentStartY = Int(Double(height) * 0.14)
        let contentEndY = Int(Double(height) * 0.86)
        let xCount = max(0, (width + stride - 1) / stride)
        let sampledHeight = max(0, contentEndY - contentStartY)
        let yCount = max(0, (sampledHeight + stride - 1) / stride)
        let exclusionMask = Self.inkExclusionMask(
            xCount: xCount,
            yCount: yCount,
            xStart: 0,
            yStart: contentStartY,
            stride: stride,
            rectangles: exclusionRects)
        let hasExclusionMask = exclusionMask.count == xCount * yCount

        for (row, y) in Swift.stride(
            from: contentStartY,
            to: contentEndY,
            by: stride
        ).enumerated() {
            for (column, x) in Swift.stride(from: 0, to: width, by: stride).enumerated() {
                if hasExclusionMask, exclusionMask[row * xCount + column] {
                    sampled += 1
                    continue
                }
                let offset = y * bytesPerRow + x * bytesPerPixel
                let red = Int(pixels[offset])
                let green = Int(pixels[offset + 1])
                let blue = Int(pixels[offset + 2])
                if min(red, min(green, blue)) < 242 { inked += 1 }
                sampled += 1
            }
        }
        guard sampled > 0 else { return 0 }
        return Double(inked) / Double(sampled)
    }

    /// Builds a rectangle-union mask with a two-dimensional difference grid.
    /// Each rectangle contributes four constant-time corner updates, followed
    /// by one prefix-sum pass over the already bounded ink-sampling grid.
    nonisolated private static func inkExclusionMask(
        xCount: Int,
        yCount: Int,
        xStart: Int,
        yStart: Int,
        stride: Int,
        rectangles: [CGRect]
    ) -> [Bool] {
        guard !rectangles.isEmpty,
              xCount > 0,
              yCount > 0,
              stride > 0 else { return [] }
        let gridWidth = xCount + 1
        let gridHeight = yCount + 1
        let (cellCount, overflow) = gridWidth.multipliedReportingOverflow(by: gridHeight)
        guard !overflow, cellCount > 0 else { return [] }
        var differences = [Int32](repeating: 0, count: cellCount)
        let sampleMaximumX = Double(xStart + (xCount - 1) * stride)
        let sampleMaximumY = Double(yStart + (yCount - 1) * stride)
        let strideValue = Double(stride)

        func sampleRange(
            minimum: Double,
            maximum: Double,
            start: Int,
            sampleMaximum: Double,
            count: Int
        ) -> Range<Int>? {
            guard minimum.isFinite, maximum.isFinite else { return nil }
            let clippedMinimum = max(Double(start), minimum)
            let clippedMaximum = min(sampleMaximum, maximum)
            guard clippedMinimum <= clippedMaximum else { return nil }
            let lower = max(
                0,
                min(count, Int(ceil((clippedMinimum - Double(start)) / strideValue))))
            let upper = max(
                lower,
                min(count, Int(floor((clippedMaximum - Double(start)) / strideValue)) + 1))
            return lower < upper ? lower..<upper : nil
        }

        for rawRect in rectangles {
            let rect = rawRect.standardized
            guard let columns = sampleRange(
                      minimum: Double(rect.minX),
                      maximum: Double(rect.maxX),
                      start: xStart,
                      sampleMaximum: sampleMaximumX,
                      count: xCount),
                  let rows = sampleRange(
                      minimum: Double(rect.minY),
                      maximum: Double(rect.maxY),
                      start: yStart,
                      sampleMaximum: sampleMaximumY,
                      count: yCount)
            else { continue }
            differences[rows.lowerBound * gridWidth + columns.lowerBound] += 1
            differences[rows.lowerBound * gridWidth + columns.upperBound] -= 1
            differences[rows.upperBound * gridWidth + columns.lowerBound] -= 1
            differences[rows.upperBound * gridWidth + columns.upperBound] += 1
        }

        var mask = [Bool](repeating: false, count: xCount * yCount)
        for row in 0..<yCount {
            var horizontal: Int32 = 0
            for column in 0..<xCount {
                let index = row * gridWidth + column
                horizontal += differences[index]
                let coverage = horizontal + (row > 0 ? differences[index - gridWidth] : 0)
                differences[index] = coverage
                mask[row * xCount + column] = coverage > 0
            }
        }
        return mask
    }

    // MARK: Reading order and blocks

    /// Keeps embedded text authoritative while allowing OCR to fill genuinely
    /// different areas of the same page. Vision often rediscovers the embedded
    /// title or footer; geometry is the strongest dedupe signal, with normalized
    /// text as a fallback when PDF and Vision bounds differ slightly.
    private static func usefulNonOverlappingOCRLines(
        _ ocrLines: [LineCandidate],
        embeddedLines: [LineCandidate],
        maximumComparisons: Int,
        pageIndex: Int
    ) throws -> [LineCandidate] {
        var comparisonCount = 0
        var useful: [LineCandidate] = []
        useful.reserveCapacity(ocrLines.count)
        for ocrLine in ocrLines {
            guard meaningfulCharacterCount(in: ocrLine.text) >= 2,
                  ocrLine.confidence >= 0.25 else { continue }
            let ocrKey = comparisonKey(ocrLine.text)
            var isDuplicate = false
            for embeddedLine in embeddedLines {
                comparisonCount += 1
                guard comparisonCount <= max(0, maximumComparisons) else {
                    throw PDFImportError.extractedContentLimitExceeded(
                        "Page \(pageIndex + 1) produced too many hybrid text comparisons.")
                }
                let ocrRect = CGRect(
                    x: ocrLine.normalizedBounds.x,
                    y: ocrLine.normalizedBounds.y,
                    width: ocrLine.normalizedBounds.width,
                    height: ocrLine.normalizedBounds.height)
                let embeddedRect = CGRect(
                    x: embeddedLine.normalizedBounds.x,
                    y: embeddedLine.normalizedBounds.y,
                    width: embeddedLine.normalizedBounds.width,
                    height: embeddedLine.normalizedBounds.height)
                let intersection = ocrRect.intersection(embeddedRect)
                let minimumArea = min(
                    ocrRect.width * ocrRect.height,
                    embeddedRect.width * embeddedRect.height)
                let geometricallyDuplicate = !intersection.isNull
                    && !intersection.isEmpty
                    && minimumArea > 0
                    && (intersection.width * intersection.height) / minimumArea >= 0.28
                let embeddedKey = comparisonKey(embeddedLine.text)
                let textuallyDuplicate = ocrKey.count >= 4
                    && embeddedKey.count >= 4
                    && (ocrKey == embeddedKey
                        || (min(ocrKey.count, embeddedKey.count) >= 12
                            && (ocrKey.contains(embeddedKey)
                                || embeddedKey.contains(ocrKey))))
                if geometricallyDuplicate || textuallyDuplicate {
                    isDuplicate = true
                    break
                }
            }
            if !isDuplicate { useful.append(ocrLine) }
        }
        return useful
    }

    private static func comparisonKey(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) }
            .map(String.init)
            .joined()
    }

    /// Reuses the same conservative page ordering used for source lines while
    /// leaving each block's extraction method and word provenance untouched.
    private static func orderHybridBlocks(
        _ blocks: [PDFExtractedBlock],
        pageIndex: Int
    ) -> [PDFExtractedBlock] {
        guard blocks.count > 1 else { return blocks }
        var byID: [String: PDFExtractedBlock] = [:]
        let candidates = blocks.enumerated().map { ordinal, original -> LineCandidate in
            var block = original
            if byID[block.id] != nil {
                block.id = "p\(pageIndex)-hybrid-b\(ordinal)"
            }
            byID[block.id] = block
            return LineCandidate(
                text: block.id,
                normalizedBounds: block.normalizedBounds,
                nativeBounds: block.nativeBounds,
                confidence: block.confidence,
                words: [])
        }
        let ordered = order(lines: candidates).lines.compactMap { byID[$0.text] }
        return ordered.count == blocks.count ? ordered : blocks
    }

    /// PDFKit sometimes exposes a table row as several same-baseline line
    /// selections (one per cell). Merge only a repeated three-or-more-column
    /// grid; two-column prose is deliberately left alone.
    private static func coalesceTableRows(in lines: [LineCandidate]) -> [LineCandidate] {
        guard lines.count >= 6 else { return lines }
        let sorted = lines.sorted(by: verticalThenHorizontal)
        var rows: [[LineCandidate]] = []
        for line in sorted {
            guard var row = rows.popLast() else {
                rows.append([line])
                continue
            }
            let rowCenter = row.map {
                $0.normalizedBounds.y + $0.normalizedBounds.height / 2
            }.reduce(0, +) / Double(row.count)
            let lineCenter = line.normalizedBounds.y + line.normalizedBounds.height / 2
            let tolerance = max(
                0.004,
                max(line.normalizedBounds.height,
                    row.map(\.normalizedBounds.height).max() ?? 0) * 0.55)
            if abs(rowCenter - lineCenter) <= tolerance {
                row.append(line)
                rows.append(row)
            } else {
                rows.append(row)
                rows.append([line])
            }
        }

        func logicalColumnPositions(in cells: [LineCandidate]) -> [Double] {
            var positions = cells.map(\.normalizedBounds.x)
            for cell in cells {
                let words = cell.words.sorted { $0.normalizedBounds.x < $1.normalizedBounds.x }
                for (lhs, rhs) in zip(words, words.dropFirst()) {
                    let gap = rhs.normalizedBounds.x
                        - (lhs.normalizedBounds.x + lhs.normalizedBounds.width)
                    if gap >= 0.055 { positions.append(rhs.normalizedBounds.x) }
                }
            }
            var unique: [Double] = []
            for position in positions.sorted() where !unique.contains(where: { abs($0 - position) < 0.025 }) {
                unique.append(position)
            }
            return unique
        }

        let candidateIndexes = rows.indices.filter { index in
            let cells = rows[index].sorted { $0.normalizedBounds.x < $1.normalizedBounds.x }
            guard cells.count >= 2, cells.count <= 8,
                  logicalColumnPositions(in: cells).count >= 3,
                  cells.allSatisfy({ $0.text.count <= 80 }) else { return false }
            return zip(cells, cells.dropFirst()).allSatisfy { lhs, rhs in
                rhs.normalizedBounds.x
                    - (lhs.normalizedBounds.x + lhs.normalizedBounds.width) >= 0.018
            }
        }
        guard candidateIndexes.count >= 3 else { return lines }

        let byCellCount = Dictionary(grouping: candidateIndexes) {
            logicalColumnPositions(in: rows[$0]).count
        }
        guard let dominant = byCellCount.values
            .filter({ $0.count >= 3 })
            .max(by: { $0.count < $1.count }) else { return lines }
        let reference = logicalColumnPositions(in: rows[dominant[0]])
        let matching = dominant.filter { rowIndex in
            let positions = logicalColumnPositions(in: rows[rowIndex])
            return zip(reference, positions).allSatisfy { abs($0 - $1) <= 0.045 }
        }
        guard matching.count >= 3 else { return lines }
        let matchingSet = Set(matching)

        return rows.enumerated().flatMap { rowIndex, row -> [LineCandidate] in
            guard matchingSet.contains(rowIndex) else { return row }
            let cells = row.sorted { $0.normalizedBounds.x < $1.normalizedBounds.x }
            let normalizedBounds = cells.dropFirst().reduce(cells[0].normalizedBounds) {
                union($0, $1.normalizedBounds)
            }
            let nativeRects = cells.compactMap(\.nativeBounds).map(\.cgRect)
            let native = nativeRects.dropFirst().reduce(nativeRects.first) { partial, rect in
                partial?.union(rect) ?? rect
            }.map(PDFNativeRect.init)
            let totalWeight = cells.map { max(1, meaningfulCharacterCount(in: $0.text)) }
                .reduce(0, +)
            let confidence = zip(cells, cells.map {
                max(1, meaningfulCharacterCount(in: $0.text))
            }).reduce(0.0) { $0 + $1.0.confidence * Double($1.1) }
                / Double(max(1, totalWeight))
            return [LineCandidate(
                text: cells.map(\.text).joined(separator: "    "),
                normalizedBounds: normalizedBounds,
                nativeBounds: native,
                confidence: confidence,
                words: cells.flatMap(\.words))]
        }
    }

    /// Uses a conservative two-column detector. It only selects column order
    /// when both clusters have multiple lines and a clear horizontal gap;
    /// otherwise source lines remain in ordinary top-to-bottom order.
    private static func order(lines: [LineCandidate]) -> OrderedLines {
        guard lines.count > 1 else { return OrderedLines(lines: lines, isUncertain: false) }
        let geometric = lines.sorted(by: verticalThenHorizontal)
        let candidates = geometric.filter { $0.normalizedBounds.width < 0.72 }
        guard candidates.count >= 4 else {
            return OrderedLines(lines: geometric, isUncertain: false)
        }

        var leftCenter = candidates.map { $0.normalizedBounds.x }.min() ?? 0
        var rightCenter = candidates.map { $0.normalizedBounds.x }.max() ?? 1
        for _ in 0..<8 {
            let partition = Dictionary(grouping: candidates) { line in
                let center = line.normalizedBounds.x
                return abs(center - leftCenter) <= abs(center - rightCenter) ? 0 : 1
            }
            guard let left = partition[0], let right = partition[1],
                  left.count >= 2, right.count >= 2 else {
                return OrderedLines(lines: geometric, isUncertain: false)
            }
            leftCenter = left.map { $0.normalizedBounds.x }
                .reduce(0, +) / Double(left.count)
            rightCenter = right.map { $0.normalizedBounds.x }
                .reduce(0, +) / Double(right.count)
        }
        if leftCenter > rightCenter { swap(&leftCenter, &rightCenter) }
        guard rightCenter - leftCenter >= 0.18 else {
            return OrderedLines(lines: geometric, isUncertain: false)
        }

        let midpoint = (leftCenter + rightCenter) / 2
        let spanning = geometric.filter { $0.normalizedBounds.width >= 0.72 }
        let columnLines = geometric.filter { $0.normalizedBounds.width < 0.72 }
        let left = columnLines.filter {
            $0.normalizedBounds.x < midpoint
        }.sorted(by: verticalThenHorizontal)
        let right = columnLines.filter {
            $0.normalizedBounds.x >= midpoint
        }.sorted(by: verticalThenHorizontal)

        guard let firstColumnTop = (left + right).map({ $0.normalizedBounds.y + $0.normalizedBounds.height }).max() else {
            return OrderedLines(lines: geometric, isUncertain: false)
        }
        let before = spanning.filter { $0.normalizedBounds.y + $0.normalizedBounds.height >= firstColumnTop - 0.015 }
            .sorted(by: verticalThenHorizontal)
        let after = spanning.filter { $0.normalizedBounds.y + $0.normalizedBounds.height < firstColumnTop - 0.015 }
            .sorted(by: verticalThenHorizontal)
        return OrderedLines(lines: before + left + right + after, isUncertain: true)
    }

    private static func verticalThenHorizontal(_ lhs: LineCandidate, _ rhs: LineCandidate) -> Bool {
        let yDelta = lhs.normalizedBounds.y - rhs.normalizedBounds.y
        if abs(yDelta) > max(0.004, min(lhs.normalizedBounds.height, rhs.normalizedBounds.height) * 0.45) {
        return yDelta > 0
        }
        return lhs.normalizedBounds.x < rhs.normalizedBounds.x
    }

    private static func makeBlocks(
        from lines: [LineCandidate],
        pageIndex: Int,
        method: PDFExtractionMethod
    ) -> [PDFExtractedBlock] {
        guard !lines.isEmpty else { return [] }
        let medianHeight = median(lines.map { $0.normalizedBounds.height })
        var groups: [[LineCandidate]] = []

        for line in lines {
            guard var last = groups.popLast() else {
                groups.append([line])
                continue
            }
            if shouldJoin(previous: last.last!, next: line, medianHeight: medianHeight) {
                last.append(line)
                groups.append(last)
            } else {
                groups.append(last)
                groups.append([line])
            }
        }

        let blocks = groups.enumerated().map { ordinal, group in
            let rawText = group.map(\.text).joined(separator: "\n")
            let joined = joinForReading(group)
            let normalizedBounds = group.dropFirst().reduce(group[0].normalizedBounds) {
                union($0, $1.normalizedBounds)
            }
            let nativeRects = group.compactMap(\.nativeBounds).map(\.cgRect)
            let nativeBounds = nativeRects.dropFirst().reduce(nativeRects.first) { partial, rect in
                partial?.union(rect) ?? rect
            }.map(PDFNativeRect.init)
            let kind = classify(group: group, medianHeight: medianHeight)
            let isSourcePlaceholder = kind == .table || kind == .equation
            let confidence = isSourcePlaceholder
                ? min(0.55, weightedConfidence(lines: group))
                : weightedConfidence(lines: group)
            return PDFExtractedBlock(
                id: "p\(pageIndex)-b\(ordinal)",
                pageIndex: pageIndex,
                kind: kind,
                rawText: rawText,
                readingText: isSourcePlaceholder
                    ? placeholderText(for: kind)
                    : joined.text,
                normalizedBounds: normalizedBounds,
                nativeBounds: nativeBounds,
                confidence: confidence,
                extractionMethod: method,
                wordOrigins: isSourcePlaceholder ? [] : joined.words,
                probableRunningMatter: nil)
        }.filter { !$0.readingText.isEmpty }
        return collapseFigureRegions(
            in: blocks,
            pageIndex: pageIndex,
            method: method)
    }

    /// A figure caption plus nearby short/rotated labels is stronger evidence
    /// of a diagram than any attempt to linearize those labels as prose. Keep
    /// their raw text and one approximate source region behind a placeholder.
    private static func collapseFigureRegions(
        in blocks: [PDFExtractedBlock],
        pageIndex: Int,
        method: PDFExtractionMethod
    ) -> [PDFExtractedBlock] {
        guard let captionIndex = blocks.firstIndex(where: { block in
            let value = block.rawText
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            return value.hasPrefix("figure ")
                || value.hasPrefix("figure\u{00a0}")
                || value.hasPrefix("fig. ")
        }) else { return blocks }

        let caption = blocks[captionIndex]
        let captionTop = caption.normalizedBounds.y + caption.normalizedBounds.height
        var included: Set<Int> = [captionIndex]
        if captionIndex > 0 {
            for index in stride(from: captionIndex - 1, through: 0, by: -1) {
                let candidate = blocks[index]
                let closeEnough = candidate.normalizedBounds.y <= captionTop + 0.30
                    && candidate.normalizedBounds.y >= caption.normalizedBounds.y
                let labelLike = candidate.rawText.count <= 90
                    || candidate.normalizedBounds.height > candidate.normalizedBounds.width * 1.5
                guard closeEnough, labelLike,
                      candidate.kind != .equation,
                      candidate.kind != .table else { break }
                included.insert(index)
                if included.count == 4 { break }
            }
        }

        let source = included.sorted().map { blocks[$0] }
        let bounds = source.dropFirst().reduce(source[0].normalizedBounds) {
            union($0, $1.normalizedBounds)
        }
        let padded = clampedNormalizedRect(
            x: bounds.x - 0.025,
            y: bounds.y - 0.025,
            width: bounds.width + 0.05,
            height: bounds.height + 0.10)
        let nativeRects = source.compactMap(\.nativeBounds).map(\.cgRect)
        let native = nativeRects.dropFirst().reduce(nativeRects.first) { partial, rect in
            partial?.union(rect) ?? rect
        }
        let figure = PDFExtractedBlock(
            id: "p\(pageIndex)-figure-caption-\(captionIndex)",
            pageIndex: pageIndex,
            kind: .figure,
            rawText: source.map(\.rawText).joined(separator: "\n"),
            readingText: placeholderText(for: .figure) + "\n" + caption.rawText,
            normalizedBounds: padded,
            nativeBounds: native.map(PDFNativeRect.init),
            confidence: 0.35,
            extractionMethod: method,
            wordOrigins: [],
            probableRunningMatter: nil)

        var result: [PDFExtractedBlock] = []
        for index in blocks.indices {
            if index == included.min() { result.append(figure) }
            if !included.contains(index) { result.append(blocks[index]) }
        }
        return result
    }

    private static func figurePlaceholder(
        page: PDFPage,
        pageIndex: Int,
        method: PDFExtractionMethod
    ) -> PDFExtractedBlock {
        let native = page.bounds(for: .cropBox)
        return PDFExtractedBlock(
            id: "p\(pageIndex)-figure",
            pageIndex: pageIndex,
            kind: .figure,
            rawText: "",
            readingText: placeholderText(for: .figure),
            normalizedBounds: NormalizedRect(x: 0, y: 0, width: 1, height: 1),
            nativeBounds: PDFNativeRect(native),
            confidence: 0.25,
            extractionMethod: method,
            wordOrigins: [],
            probableRunningMatter: nil)
    }

    private static func placeholderText(for kind: DocumentBlockKind) -> String {
        switch kind {
        case .table: return "[Table - view PDF source]"
        case .equation: return "[Equation - view PDF source]"
        case .figure: return "[Figure or scanned page - view PDF source]"
        default: return "[Complex content - view PDF source]"
        }
    }

    private static func combineRegionBlocks(
        _ blocks: [PDFExtractedBlock],
        pageIndex: Int,
        fallbackBounds: NormalizedRect,
        fallbackNativeBounds: CGRect
    ) -> PDFExtractedBlock {
        if blocks.count == 1 {
            var block = blocks[0]
            block.id = "p\(pageIndex)-regional-ocr-\(UUID().uuidString)"
            return block
        }
        var readingText = ""
        var rawText = ""
        var words: [PDFWordOrigin] = []
        for block in blocks {
            if !readingText.isEmpty {
                readingText.append("\n\n")
                rawText.append("\n\n")
            }
            let offset = (readingText as NSString).length
            readingText.append(block.readingText)
            rawText.append(block.rawText)
            words.append(contentsOf: block.wordOrigins.map { origin in
                var copy = origin
                copy.readingRange.location += offset
                return copy
            })
        }
        let normalized = blocks.dropFirst().reduce(blocks[0].normalizedBounds) {
            union($0, $1.normalizedBounds)
        }
        let nativeRects = blocks.compactMap(\.nativeBounds).map(\.cgRect)
        let native = nativeRects.dropFirst().reduce(nativeRects.first) { partial, rect in
            partial?.union(rect) ?? rect
        } ?? fallbackNativeBounds
        return PDFExtractedBlock(
            id: "p\(pageIndex)-regional-ocr-\(UUID().uuidString)",
            pageIndex: pageIndex,
            kind: .paragraph,
            rawText: rawText,
            readingText: readingText,
            normalizedBounds: normalized.isValid ? normalized : fallbackBounds,
            nativeBounds: PDFNativeRect(native),
            confidence: weightedConfidence(of: blocks),
            extractionMethod: .visionOCR,
            wordOrigins: words,
            probableRunningMatter: nil)
    }

    private static func shouldJoin(
        previous: LineCandidate,
        next: LineCandidate,
        medianHeight: Double
    ) -> Bool {
        if isListLike(previous.text) || isListLike(next.text) { return false }
        if isHeadingLike(previous, medianHeight: medianHeight)
            || isHeadingLike(next, medianHeight: medianHeight) { return false }
        let verticalGap = previous.normalizedBounds.y
            - (next.normalizedBounds.y + next.normalizedBounds.height)
        guard verticalGap >= -medianHeight * 0.7,
              verticalGap <= max(0.018, medianHeight * 1.15) else { return false }
        let overlap = horizontalOverlap(previous.normalizedBounds, next.normalizedBounds)
        let narrowWidth = min(previous.normalizedBounds.width, next.normalizedBounds.width)
        guard narrowWidth <= 0 || overlap / narrowWidth >= 0.18 else { return false }
        let indent = next.normalizedBounds.x - previous.normalizedBounds.x
        if indent > 0.055 && endsParagraph(previous.text) { return false }
        return true
    }

    private static func joinForReading(_ lines: [LineCandidate]) -> (text: String, words: [PDFWordOrigin]) {
        var text = ""
        var origins: [PDFWordOrigin] = []

        for (lineIndex, line) in lines.enumerated() {
            let lineText = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if lineIndex > 0 {
                let nextStartsLowercase = lineText.first.map { String($0).lowercased() == String($0) && String($0).uppercased() != String($0) } ?? false
                if text.last == "-", nextStartsLowercase {
                    text.removeLast()
                } else {
                    text.append(" ")
                }
            }
            let lineStart = (text as NSString).length
            text.append(lineText)

            // Match the source words against the joined line in order. This
            // keeps word provenance correct through whitespace repair and
            // conservative dehyphenation without inventing source coordinates.
            let lineNSString = lineText as NSString
            var searchLocation = 0
            for word in line.words {
                let remaining = NSRange(
                    location: searchLocation,
                    length: max(0, lineNSString.length - searchLocation))
                let found = lineNSString.range(
                    of: word.text,
                    options: [.caseInsensitive, .diacriticInsensitive],
                    range: remaining)
                guard found.location != NSNotFound else { continue }
                origins.append(PDFWordOrigin(
                    text: word.text,
                    readingRange: UTF16TextRange(
                        location: lineStart + found.location,
                        length: found.length),
                    normalizedBounds: word.normalizedBounds,
                    nativeBounds: word.nativeBounds,
                    confidence: word.confidence))
                searchLocation = NSMaxRange(found)
            }
        }
        return (text.trimmingCharacters(in: .whitespacesAndNewlines), origins)
    }

    private static func classify(
        group: [LineCandidate],
        medianHeight: Double
    ) -> DocumentBlockKind {
        guard let first = group.first else { return .paragraph }
        if isTableLike(group) { return .table }
        if isEquationLike(group) { return .equation }
        if isListLike(first.text) { return .listItem }
        if first.text.hasPrefix("> ") || first.text.hasPrefix("> ") { return .quote }
        if group.count == 1 && isHeadingLike(first, medianHeight: medianHeight) { return .heading }
        return .paragraph
    }

    /// Requires repeated, similarly positioned large gaps. Ordinary prose can
    /// contain one wide gap, but rarely aligns that gap across several rows.
    private static func isTableLike(_ group: [LineCandidate]) -> Bool {
        guard group.count >= 2 else { return false }
        let gapCenters: [[Double]] = group.map { line in
            let words = line.words.sorted { $0.normalizedBounds.x < $1.normalizedBounds.x }
            guard words.count >= 2, words.count <= 18, line.text.count <= 180 else { return [] }
            return zip(words, words.dropFirst()).compactMap { lhs, rhs in
                let gap = rhs.normalizedBounds.x
                    - (lhs.normalizedBounds.x + lhs.normalizedBounds.width)
                guard gap >= 0.055 else { return nil }
                return lhs.normalizedBounds.x + lhs.normalizedBounds.width + gap / 2
            }
        }
        let rowsWithGaps = gapCenters.filter { !$0.isEmpty }
        guard rowsWithGaps.count >= 2 else { return false }
        for anchor in rowsWithGaps.flatMap({ $0 }) {
            let alignedRows = rowsWithGaps.filter { centers in
                centers.contains { abs($0 - anchor) <= 0.035 }
            }.count
            if alignedRows >= max(2, Int(ceil(Double(group.count) * 0.6))) {
                return true
            }
        }
        return false
    }

    private static func isEquationLike(_ group: [LineCandidate]) -> Bool {
        guard group.count <= 3 else { return false }
        let text = group.map(\.text).joined(separator: " ")
        guard text.count <= 240 else { return false }
        let scalars = text.unicodeScalars.filter {
            !CharacterSet.whitespacesAndNewlines.contains($0)
        }
        guard scalars.count >= 3 else { return false }
        let distinctive = CharacterSet(charactersIn: "∑∫√∂∞≈≠≤≥±×÷∈∉∪∩→↔∇")
        let operators = CharacterSet(charactersIn: "=+−-*/^_<>|")
        let distinctiveCount = scalars.filter { distinctive.contains($0) }.count
        let operatorCount = scalars.filter { operators.contains($0) }.count
        let numericCount = scalars.filter { CharacterSet.decimalDigits.contains($0) }.count
        let greekCount = scalars.filter { (0x0370...0x03FF).contains($0.value) }.count
        let mathWeight = distinctiveCount * 3 + operatorCount + numericCount + greekCount * 2
        let mathRatio = Double(mathWeight) / Double(scalars.count)
        return distinctiveCount > 0
            || (operatorCount >= 2 && mathRatio >= 0.30)
            || (text.contains("=") && operatorCount >= 2 && mathRatio >= 0.22)
    }

    private static func isHeadingLike(_ line: LineCandidate, medianHeight: Double) -> Bool {
        let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count <= 120, text.split(separator: " ").count <= 14 else { return false }
        if line.normalizedBounds.height > medianHeight * 1.22 { return true }
        let letters = text.filter(\.isLetter)
        let uppercase = letters.filter(\.isUppercase)
        return letters.count >= 4
            && uppercase.count == letters.count
            && !endsParagraph(text)
    }

    private static func isListLike(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if ["• ", "◦ ", "▪ ", "- ", "– ", "— "].contains(where: trimmed.hasPrefix) {
            return true
        }
        let prefix = trimmed.prefix(8)
        guard let punctuation = prefix.firstIndex(where: { $0 == "." || $0 == ")" }) else {
            return false
        }
        let number = prefix[..<punctuation]
        return !number.isEmpty && number.allSatisfy(\.isNumber)
    }

    private static func endsParagraph(_ text: String) -> Bool {
        guard let last = text.trimmingCharacters(in: .whitespaces).last else { return false }
        return ".?!:;”’\")]}".contains(last)
    }

    // MARK: Document-wide running matter

    private struct RunningMatterKey: Hashable {
        var location: PDFRunningMatter
        var signature: String
    }

    private static func markRepeatedRunningMatter(
        in pages: [PDFPageExtraction]
    ) -> [PDFPageExtraction] {
        var occurrences: [RunningMatterKey: Set<Int>] = [:]
        for page in pages {
            for block in page.orderedBlocks {
                guard let location = runningMatterLocation(for: block.normalizedBounds),
                      let signature = runningMatterSignature(block.readingText) else { continue }
                occurrences[RunningMatterKey(location: location, signature: signature), default: []]
                    .insert(page.pageIndex)
            }
        }
        // Two-page sources can still have unmistakable running heads and page
        // numbers. Requiring three sightings made every short paper retain them
        // even when the same edge signature appeared on every available page.
        let minimumOccurrences = pages.count == 2 ? 2 : 3
        let repeated = Set(occurrences.compactMap { key, pageIndexes in
            pageIndexes.count >= minimumOccurrences ? key : nil
        })
        guard !repeated.isEmpty else { return pages }

        return pages.map { page in
            var copy = page
            copy.orderedBlocks = page.orderedBlocks.map { block in
                var block = block
                if let location = runningMatterLocation(for: block.normalizedBounds),
                   let signature = runningMatterSignature(block.readingText),
                   repeated.contains(RunningMatterKey(location: location, signature: signature)) {
                    block.probableRunningMatter = location
                }
                return block
            }
            return copy
        }
    }

    private static func runningMatterLocation(for rect: NormalizedRect) -> PDFRunningMatter? {
        if rect.y >= 0.86 { return .header }
        if rect.y + rect.height <= 0.14 { return .footer }
        return nil
    }

    private static func runningMatterSignature(_ text: String) -> String? {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        var result = ""
        var sawNumber = false
        var inNumber = false
        var previousWasSpace = false
        for scalar in folded.unicodeScalars {
            if CharacterSet.decimalDigits.contains(scalar) {
                sawNumber = true
                if !inNumber { result.append("#") }
                inNumber = true
                previousWasSpace = false
            } else {
                inNumber = false
                if CharacterSet.letters.contains(scalar) {
                    result.unicodeScalars.append(scalar)
                    previousWasSpace = false
                } else if CharacterSet.whitespacesAndNewlines.contains(scalar) || CharacterSet.punctuationCharacters.contains(scalar) {
                    if !previousWasSpace && !result.isEmpty {
                        result.append(" ")
                        previousWasSpace = true
                    }
                }
            }
        }
        result = result.trimmingCharacters(in: .whitespaces)
        if result == "#" && sawNumber { return "<page-number>" }
        return result.count >= 2 ? result : nil
    }

    // MARK: Metadata and outline

    private func makeMetadata(
        document: PDFDocument,
        sourceURL: URL,
        fileSize: Int64,
        sourceHash: String,
        outline: [PDFOutlineEntry]
    ) -> PDFImportMetadata {
        // PDFKit exposes the attributes dictionary as a materialized object.
        // Copy only a bounded, display-safe subset into Skim's durable model.
        let attributes = document.documentAttributes ?? [:]
        var remainingAttributeCharacters = max(
            0,
            configuration.maximumMetadataPayloadCharacters)
        func consume(_ value: String?) -> String? {
            guard remainingAttributeCharacters > 0,
                  let value = Self.sanitizedText(
                    value,
                    maximumUTF16Units: min(
                        max(0, configuration.maximumMetadataFieldCharacters),
                        remainingAttributeCharacters)) else { return nil }
            remainingAttributeCharacters -= value.utf16.count
            return value
        }

        let fileName = consume(sourceURL.lastPathComponent)
            ?? consume("Imported PDF.pdf")
            ?? ""
        let title = consume(attributes[PDFDocumentAttribute.titleAttribute] as? String)
        let author = consume(attributes[PDFDocumentAttribute.authorAttribute] as? String)
        let subject = consume(attributes[PDFDocumentAttribute.subjectAttribute] as? String)
        let creator = consume(attributes[PDFDocumentAttribute.creatorAttribute] as? String)
        let producer = consume(attributes[PDFDocumentAttribute.producerAttribute] as? String)
        let rawKeywords = attributes[PDFDocumentAttribute.keywordsAttribute] as? [String] ?? []
        var keywords: [String] = []
        keywords.reserveCapacity(min(
            rawKeywords.count,
            max(0, configuration.maximumMetadataKeywordCount)))
        for rawKeyword in rawKeywords.prefix(max(0, configuration.maximumMetadataKeywordCount)) {
            guard let keyword = consume(rawKeyword) else { continue }
            keywords.append(keyword)
            if remainingAttributeCharacters == 0 { break }
        }

        return PDFImportMetadata(
            fileName: fileName,
            fileSizeBytes: fileSize,
            sha256: sourceHash,
            pageCount: document.pageCount,
            title: title,
            author: author,
            subject: subject,
            creator: creator,
            producer: producer,
            keywords: keywords,
            creationDate: attributes[PDFDocumentAttribute.creationDateAttribute] as? Date,
            modificationDate: attributes[PDFDocumentAttribute.modificationDateAttribute] as? Date,
            isEncrypted: document.isEncrypted,
            outlineEntries: outline)
    }

    private static func flattenOutline(
        _ root: PDFOutline?,
        in document: PDFDocument,
        maximumEntries: Int,
        maximumDepth: Int,
        maximumTitleCharacters: Int,
        maximumPayloadCharacters: Int
    ) -> [PDFOutlineEntry] {
        guard let root else { return [] }
        var entries: [PDFOutlineEntry] = []
        var payloadCharacters = 0
        var exhaustedPayload = false
        func visit(_ node: PDFOutline, level: Int, path: String) {
            guard !exhaustedPayload,
                  level <= max(0, maximumDepth),
                  entries.count < max(0, maximumEntries) else { return }
            for childIndex in 0..<node.numberOfChildren {
                guard !exhaustedPayload,
                      entries.count < max(0, maximumEntries) else { break }
                guard let child = node.child(at: childIndex) else { continue }
                let childPath = path.isEmpty ? "\(childIndex)" : "\(path).\(childIndex)"
                let id = "outline-\(childPath)"
                let remainingPayload = max(
                    0,
                    max(0, maximumPayloadCharacters) - payloadCharacters - id.utf16.count)
                guard remainingPayload > 0 else {
                    exhaustedPayload = true
                    break
                }
                let title = sanitizedText(
                    child.label,
                    maximumUTF16Units: min(
                        max(0, maximumTitleCharacters),
                        remainingPayload)) ?? ""
                var pageIndex: Int?
                if let page = child.destination?.page {
                    let index = document.index(for: page)
                    if index != NSNotFound { pageIndex = index }
                }
                if !title.isEmpty {
                    let entryPayload = id.utf16.count + title.utf16.count
                    guard payloadCharacters <= max(0, maximumPayloadCharacters) - entryPayload else {
                        exhaustedPayload = true
                        break
                    }
                    payloadCharacters += entryPayload
                    entries.append(PDFOutlineEntry(
                        id: id,
                        title: title,
                        pageIndex: pageIndex,
                        level: level))
                }
                if level < max(0, maximumDepth) {
                    visit(child, level: level + 1, path: childPath)
                }
            }
        }
        visit(root, level: 0, path: "")
        return entries
    }

    /// Single-line, control-free metadata suitable for both display and durable
    /// JSON/SQLite storage. The result is capped by UTF-16 units because that is
    /// the indexing/storage convention used by the rest of the import model.
    private static func sanitizedText(
        _ value: String?,
        maximumUTF16Units: Int
    ) -> String? {
        guard let value, maximumUTF16Units > 0 else { return nil }
        var result = ""
        result.reserveCapacity(min(maximumUTF16Units, 4_096))
        var usedUnits = 0
        var inspectedUnits = 0
        let maximumInspectedUnits = maximumUTF16Units > Int.max / 4
            ? Int.max
            : maximumUTF16Units * 4
        var previousWasSpace = true
        for scalar in value.unicodeScalars {
            let scalarUnits = scalar.value > 0xFFFF ? 2 : 1
            inspectedUnits += scalarUnits
            guard inspectedUnits <= maximumInspectedUnits else { break }
            if CharacterSet.controlCharacters.contains(scalar)
                || CharacterSet.illegalCharacters.contains(scalar)
                || (0x200B...0x200F).contains(scalar.value)
                || (0x202A...0x202E).contains(scalar.value)
                || (0x2066...0x2069).contains(scalar.value)
                || scalar.value == 0xFEFF {
                continue
            }
            let isWhitespace = CharacterSet.whitespacesAndNewlines.contains(scalar)
            if isWhitespace {
                guard !previousWasSpace else { continue }
                guard usedUnits < maximumUTF16Units else { break }
                result.append(" ")
                usedUnits += 1
                previousWasSpace = true
                continue
            }
            guard usedUnits + scalarUnits <= maximumUTF16Units else { break }
            result.unicodeScalars.append(scalar)
            usedUnits += scalarUnits
            previousWasSpace = false
        }
        let sanitized = result.trimmingCharacters(in: .whitespacesAndNewlines)
        return sanitized.isEmpty ? nil : sanitized
    }

    // MARK: Validation and utility

    private struct ExtractionUsage {
        var payloadCharacters = 0
        var blocks = 0
        var wordAlignments = 0
    }

    private static func boundedSum(_ values: some Sequence<Int>) -> Int {
        var total = 0
        for value in values {
            let (next, overflow) = total.addingReportingOverflow(max(0, value))
            if overflow { return Int.max }
            total = next
        }
        return total
    }

    private static func outlinePayload(_ entries: [PDFOutlineEntry]) -> Int {
        boundedSum(entries.lazy.map { $0.id.utf16.count + $0.title.utf16.count })
    }

    private static func usage(of metadata: PDFImportMetadata) -> ExtractionUsage {
        let optionalFields = [
            metadata.title,
            metadata.author,
            metadata.subject,
            metadata.creator,
            metadata.producer,
        ]
        let characters = boundedSum([
            metadata.fileName.utf16.count,
            metadata.sha256.utf16.count,
            boundedSum(optionalFields.lazy.map { $0?.utf16.count ?? 0 }),
            boundedSum(metadata.keywords.lazy.map { $0.utf16.count }),
            outlinePayload(metadata.outlineEntries),
        ])
        return ExtractionUsage(payloadCharacters: characters)
    }

    private static func usage(of block: PDFExtractedBlock) -> ExtractionUsage {
        ExtractionUsage(
            payloadCharacters: boundedSum([
                block.id.utf16.count,
                block.rawText.utf16.count,
                block.readingText.utf16.count,
                boundedSum(block.wordOrigins.lazy.map { $0.text.utf16.count }),
            ]),
            blocks: 1,
            wordAlignments: block.wordOrigins.count)
    }

    private static func usage(of page: PDFPageExtraction) -> ExtractionUsage {
        var result = ExtractionUsage(
            payloadCharacters: boundedSum([
                page.pageLabel?.utf16.count ?? 0,
                outlinePayload(page.outlineEntries),
                boundedSum(page.warnings.lazy.map { $0.rawValue.utf16.count }),
            ]))
        for block in page.orderedBlocks {
            let value = usage(of: block)
            result.payloadCharacters = boundedSum([
                result.payloadCharacters,
                value.payloadCharacters,
            ])
            result.blocks = boundedSum([result.blocks, value.blocks])
            result.wordAlignments = boundedSum([
                result.wordAlignments,
                value.wordAlignments,
            ])
        }
        return result
    }

    private func enforce(pageUsage: ExtractionUsage, pageIndex: Int) throws {
        guard pageUsage.payloadCharacters <= configuration.maximumPayloadCharactersPerPage else {
            throw PDFImportError.extractedContentLimitExceeded(
                "Page \(pageIndex + 1) produced too much text to proof safely.")
        }
        guard pageUsage.blocks <= configuration.maximumBlocksPerPage else {
            throw PDFImportError.extractedContentLimitExceeded(
                "Page \(pageIndex + 1) produced too many layout blocks.")
        }
        guard pageUsage.wordAlignments <= configuration.maximumWordAlignmentsPerPage else {
            throw PDFImportError.extractedContentLimitExceeded(
                "Page \(pageIndex + 1) produced too many source positions.")
        }
    }

    private func add(_ page: ExtractionUsage, to total: inout ExtractionUsage) throws {
        let (characters, characterOverflow) = total.payloadCharacters
            .addingReportingOverflow(page.payloadCharacters)
        let (blocks, blockOverflow) = total.blocks.addingReportingOverflow(page.blocks)
        let (alignments, alignmentOverflow) = total.wordAlignments
            .addingReportingOverflow(page.wordAlignments)
        guard !characterOverflow, characters <= configuration.maximumPayloadCharacters,
              !blockOverflow, blocks <= configuration.maximumBlocks,
              !alignmentOverflow, alignments <= configuration.maximumWordAlignments else {
            throw PDFImportError.extractedContentLimitExceeded(
                "The complete document produced more text or source geometry than this device can safely retain.")
        }
        total.payloadCharacters = characters
        total.blocks = blocks
        total.wordAlignments = alignments
    }

    private static func validate(
        priorPages: [PDFPageExtraction],
        pageCount: Int
    ) throws -> [PDFPageExtraction] {
        let sorted = priorPages.sorted { $0.pageIndex < $1.pageIndex }
        guard sorted.count <= pageCount else {
            throw PDFImportError.invalidCheckpoint("It contains more pages than the source.")
        }
        for (expected, page) in sorted.enumerated() where page.pageIndex != expected {
            throw PDFImportError.invalidCheckpoint(
                "Expected page \(expected + 1), found page \(page.pageIndex + 1).")
        }
        return sorted
    }

    private func sanitizedCheckpointPage(_ page: PDFPageExtraction) -> PDFPageExtraction {
        var copy = page
        copy.pageLabel = Self.sanitizedText(
            page.pageLabel,
            maximumUTF16Units: configuration.maximumPageLabelCharacters)
        var outlinePayload = 0
        let outlineLimit = max(0, configuration.maximumOutlinePayloadCharacters)
        var safeEntries: [PDFOutlineEntry] = []
        safeEntries.reserveCapacity(min(
            page.outlineEntries.count,
            max(0, configuration.maximumOutlineEntries)))
        for (ordinal, entry) in page.outlineEntries
            .prefix(max(0, configuration.maximumOutlineEntries))
            .enumerated() {
            guard outlinePayload < outlineLimit else { break }
            let safeID = Self.sanitizedText(entry.id, maximumUTF16Units: 256)
                ?? "outline-resumed-\(page.pageIndex)-\(ordinal)"
            let remaining = max(
                0,
                outlineLimit - outlinePayload - safeID.utf16.count)
            guard let title = Self.sanitizedText(
                entry.title,
                maximumUTF16Units: min(
                    max(0, configuration.maximumOutlineTitleCharacters),
                    remaining)) else { continue }
            outlinePayload += safeID.utf16.count + title.utf16.count
            var safeEntry = entry
            safeEntry.id = safeID
            safeEntry.title = title
            safeEntries.append(safeEntry)
        }
        copy.outlineEntries = safeEntries
        return copy
    }

    private static func fileSize(at url: URL) throws -> Int64 {
        do {
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values.isRegularFile == true else {
                throw PDFImportError.fileAccess("The selected item is not a regular file.")
            }
            guard let size = values.fileSize else {
                throw PDFImportError.fileAccess("Its size could not be determined.")
            }
            return Int64(size)
        } catch let error as PDFImportError {
            throw error
        } catch {
            throw PDFImportError.fileAccess(error.localizedDescription)
        }
    }

    private static func hasPDFSignature(at url: URL) throws -> Bool {
        do {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            let prefix = try handle.read(upToCount: 1_024) ?? Data()
            return prefix.range(of: Data("%PDF-".utf8)) != nil
        } catch {
            throw PDFImportError.fileAccess(error.localizedDescription)
        }
    }

    private static func sha256(at url: URL) throws -> String {
        do {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            var digest = SHA256()
            while true {
                try Task.checkCancellation()
                let chunk = try handle.read(upToCount: 256 * 1_024) ?? Data()
                if chunk.isEmpty { break }
                digest.update(data: chunk)
            }
            return digest.finalize().map { String(format: "%02x", $0) }.joined()
        } catch is CancellationError {
            throw PDFImportError.cancelled
        } catch let error as PDFImportError {
            throw error
        } catch {
            throw PDFImportError.fileAccess(error.localizedDescription)
        }
    }

    private static func assessEmbeddedText(
        _ text: String,
        minimumCharacters: Int
    ) -> TextAssessment {
        let scalars = text.unicodeScalars.filter {
            !CharacterSet.whitespacesAndNewlines.contains($0)
        }
        guard !scalars.isEmpty else {
            return TextAssessment(score: 0, isSparse: true, isGarbled: false)
        }
        let meaningful = scalars.filter {
            CharacterSet.alphanumerics.contains($0) || CharacterSet.punctuationCharacters.contains($0)
        }.count
        let control = scalars.filter {
            CharacterSet.controlCharacters.contains($0)
                || CharacterSet.illegalCharacters.contains($0)
                || $0.value == 0xFFFD
                || (0xE000...0xF8FF).contains($0.value)
        }.count
        let score = min(1, max(0,
            Double(meaningful) / Double(scalars.count) - Double(control) / Double(scalars.count)))
        let wordCount = text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).count
        let isSparse = meaningful < minimumCharacters || wordCount < 4
        let isGarbled = score < 0.58 || Double(control) / Double(scalars.count) > 0.025
        return TextAssessment(score: score, isSparse: isSparse, isGarbled: isGarbled)
    }

    private static func normalized(rect: CGRect, on page: PDFPage) -> NormalizedRect? {
        let pageBounds = page.bounds(for: .cropBox)
        guard isFiniteNonemptyRect(pageBounds),
              isFiniteNonemptyRect(rect) else { return nil }
        let value = normalized(nativeRect: rect, pageBounds: pageBounds)
        return value.isValid && value.width > 0 && value.height > 0 ? value : nil
    }

    private static func normalized(nativeRect rect: CGRect, pageBounds: CGRect) -> NormalizedRect {
        clampedNormalizedRect(
            x: (rect.minX - pageBounds.minX) / pageBounds.width,
            y: (rect.minY - pageBounds.minY) / pageBounds.height,
            width: rect.width / pageBounds.width,
            height: rect.height / pageBounds.height)
    }

    private static func nativeRect(
        fromVisionRect rect: CGRect,
        imageWidth: Double,
        imageHeight: Double,
        imageToPage: CGAffineTransform
    ) -> CGRect {
        CGRect(
            x: rect.minX * imageWidth,
            y: rect.minY * imageHeight,
            width: rect.width * imageWidth,
            height: rect.height * imageHeight)
            .applying(imageToPage)
            .standardized
    }

    private static func isFiniteNonemptyRect(_ rect: CGRect) -> Bool {
        !rect.isNull && !rect.isInfinite && !rect.isEmpty
            && rect.origin.x.isFinite && rect.origin.y.isFinite
            && rect.width.isFinite && rect.height.isFinite
            && rect.width > 0 && rect.height > 0
    }

    private static func clampedNormalizedRect(
        x: Double,
        y: Double,
        width: Double,
        height: Double
    ) -> NormalizedRect {
        let minX = min(1, max(0, x))
        let minY = min(1, max(0, y))
        let maxX = min(1, max(minX, x + max(0, width)))
        let maxY = min(1, max(minY, y + max(0, height)))
        return NormalizedRect(
            x: minX,
            y: minY,
            width: maxX - minX,
            height: maxY - minY)
    }

    private static func wordRanges(
        in text: String,
        maximumCount: Int,
        overflowDetail: String
    ) throws -> [(String, NSRange)] {
        try wordStringRanges(
            in: text,
            maximumCount: maximumCount,
            overflowDetail: overflowDetail).map { word, range in
            (word, NSRange(range, in: text))
        }
    }

    private static func wordStringRanges(
        in text: String,
        maximumCount: Int,
        overflowDetail: String
    ) throws -> [(String, Range<String.Index>)] {
        var words: [(String, Range<String.Index>)] = []
        words.reserveCapacity(min(max(0, maximumCount), 1_024))
        var exceeded = false
        text.enumerateSubstrings(in: text.startIndex..<text.endIndex, options: [.byWords, .localized]) {
            substring, range, _, stop in
            if let substring, !substring.isEmpty {
                guard words.count < max(0, maximumCount) else {
                    exceeded = true
                    stop = true
                    return
                }
                words.append((substring, range))
            }
        }
        guard !exceeded else {
            throw PDFImportError.extractedContentLimitExceeded(overflowDetail)
        }
        return words
    }

    /// Meaningful characters in blocks outside the running-header and footer
    /// bands, so page furniture never decides between extraction methods.
    private static func bodyQuality(of blocks: [PDFExtractedBlock]) -> Int {
        meaningfulCharacterCount(
            in: blocks
                .filter { block in
                    block.normalizedBounds.y < 0.86
                        && block.normalizedBounds.y + block.normalizedBounds.height > 0.14
                }
                .map(\.readingText)
                .joined(separator: " "))
    }

    private static func meaningfulCharacterCount(in text: String) -> Int {
        text.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.count
    }

    private static func horizontalOverlap(_ lhs: NormalizedRect, _ rhs: NormalizedRect) -> Double {
        max(0, min(lhs.x + lhs.width, rhs.x + rhs.width) - max(lhs.x, rhs.x))
    }

    private static func union(_ lhs: NormalizedRect, _ rhs: NormalizedRect) -> NormalizedRect {
        let x = min(lhs.x, rhs.x)
        let y = min(lhs.y, rhs.y)
        return NormalizedRect(
            x: x,
            y: y,
            width: max(lhs.x + lhs.width, rhs.x + rhs.width) - x,
            height: max(lhs.y + lhs.height, rhs.y + rhs.height) - y)
    }

    private static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return 0.012 }
        let middle = sorted.count / 2
        if sorted.count.isMultiple(of: 2) {
            return (sorted[middle - 1] + sorted[middle]) / 2
        }
        return sorted[middle]
    }

    private static func weightedConfidence(lines: [LineCandidate]) -> Double {
        let weights = lines.map { max(1, meaningfulCharacterCount(in: $0.text)) }
        let total = weights.reduce(0, +)
        guard total > 0 else { return 0 }
        let score = zip(lines, weights).reduce(0.0) { partial, pair in
            partial + pair.0.confidence * Double(pair.1)
        }
        return min(1, max(0, score / Double(total)))
    }

    private static func weightedConfidence(of blocks: [PDFExtractedBlock]) -> Double {
        let weights = blocks.map { max(1, meaningfulCharacterCount(in: $0.readingText)) }
        let total = weights.reduce(0, +)
        guard total > 0 else { return 0 }
        return zip(blocks, weights).reduce(0.0) { partial, pair in
            partial + pair.0.confidence * Double(pair.1)
        } / Double(total)
    }

    private static func uniqued<T: Hashable>(_ values: [T]) -> [T] {
        var seen: Set<T> = []
        return values.filter { seen.insert($0).inserted }
    }

    private static func message(for warning: PDFPageWarning, pageIndex: Int) -> String {
        let page = pageIndex + 1
        switch warning {
        case .sparseEmbeddedText:
            return "Page \(page) contained too little embedded text to trust."
        case .garbledEmbeddedText:
            return "Page \(page)'s embedded text appeared damaged or badly encoded."
        case .usedVisionOCR:
            return "Page \(page) was read with on-device Vision OCR."
        case .lowConfidenceOCR:
            return "Page \(page)'s OCR result needs review."
        case .ocrUnavailable:
            return "Page \(page) could not be read reliably with OCR."
        case .noReadableText:
            return "Page \(page) has no readable text."
        case .uncertainReadingOrder:
            return "Page \(page) has a multi-column or ambiguous reading order."
        case .complexLayout:
            return "Page \(page) contains a table, equation, figure, or other source-first content that needs review."
        }
    }
}
