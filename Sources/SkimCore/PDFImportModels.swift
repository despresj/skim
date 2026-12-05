import Foundation

// MARK: - Import lifecycle

/// Durable lifecycle for a PDF import. Imports are written from the first page so
/// an interrupted extraction can be offered for recovery after relaunch.
public enum PDFImportState: String, Codable, CaseIterable, Sendable {
    case provisional
    case extracting
    case proofing
    case sectioning
    case ready
    case failed
    case cancelled
}

public enum PDFSourceAvailability: String, Codable, Sendable {
    case retained
    case deleted
    case missing
}

public enum PDFExtractionMethod: String, Codable, Sendable {
    case embeddedText = "embedded_text"
    case visionOCR = "vision_ocr"
    /// Authoritative embedded text plus non-overlapping, on-device Vision OCR
    /// recovered from raster content on the same PDF page.
    case hybrid = "hybrid"
    case documentRecognition = "document_recognition"
    case manual
}

public enum SourceAlignmentGranularity: String, Codable, Sendable {
    case word
    case sentence
    case block
    case page
    case unmapped
}

public enum DocumentReviewStatus: String, Codable, CaseIterable, Sendable {
    case unreviewed
    case needsReview = "needs_review"
    case reviewed
}

public enum DocumentBlockKind: String, Codable, CaseIterable, Sendable {
    case heading
    case paragraph
    case listItem = "list_item"
    case quote
    case equation
    case table
    case figure
    case caption
    case footnote
    case pageBreak = "page_break"
    case placeholder
}

public enum DocumentFlagKind: String, Codable, CaseIterable, Sendable {
    case readingOrder = "reading_order"
    case missingText = "missing_text"
    case garbledText = "garbled_text"
    case lowConfidenceOCR = "low_confidence_ocr"
    case heading
    case formatting
    case repeatedFurniture = "repeated_furniture"
    case complexLayout = "complex_layout"
    case other
}

public enum DocumentFlagStatus: String, Codable, Sendable {
    case unresolved
    case resolved
}

public enum DocumentSectionOrigin: String, Codable, CaseIterable, Sendable {
    case outline
    case heading
    case tableOfContents = "table_of_contents"
    case automatic
    case manual
}

// MARK: - Source geometry

/// A page-relative rectangle. PDFKit/Vision coordinate conversion belongs at the
/// framework boundary; keeping bottom-left-origin crop-box coordinates in 0...1
/// makes stored provenance portable across page sizes, rotations, devices, and
/// renderer zoom levels.
public struct NormalizedRect: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var isValid: Bool {
        x.isFinite && y.isFinite && width.isFinite && height.isFinite
            && x >= 0 && y >= 0 && width >= 0 && height >= 0
            && x + width <= 1.000_001 && y + height <= 1.000_001
    }
}

/// A UTF-16 range into `DocumentBlock.readingText`, matching Foundation/SwiftUI
/// text ranges without forcing UI frameworks into SkimCore.
public struct UTF16TextRange: Codable, Equatable, Sendable {
    public var location: Int
    public var length: Int

    public init(location: Int, length: Int) {
        self.location = location
        self.length = length
    }

    public var upperBound: Int { location + length }
}

/// Optional word-level lineage. It is deliberately embedded in the block's JSON
/// geometry rather than expanded into thousands of SQLite rows.
public struct SourceWordAlignment: Codable, Equatable, Sendable {
    public var readingRange: UTF16TextRange
    public var rect: NormalizedRect
    public var confidence: Double

    public init(readingRange: UTF16TextRange, rect: NormalizedRect, confidence: Double) {
        self.readingRange = readingRange
        self.rect = rect
        self.confidence = confidence
    }
}

public struct SourceRegion: Codable, Equatable, Sendable {
    /// Zero-based PDF page index.
    public var pageIndex: Int
    public var rects: [NormalizedRect]
    public var extractionMethod: PDFExtractionMethod
    public var granularity: SourceAlignmentGranularity
    public var confidence: Double
    public var sourceText: String?
    /// The portion of the owning block's UTF-16 reading text represented by
    /// this region. Optional only for backward compatibility with imports made
    /// before regional ranges were recorded.
    public var readingRange: UTF16TextRange?
    /// Durable extractor-coordinate baseline held while a free-form Proof edit
    /// makes `readingRange` temporarily untrustworthy. Live source lookup never
    /// consults this field; Reset consumes it explicitly. Older imports decode
    /// it as nil and continue to use their existing reading/word geometry.
    public var originalReadingRange: UTF16TextRange?
    public var wordAlignments: [SourceWordAlignment]

    public init(
        pageIndex: Int,
        rects: [NormalizedRect],
        extractionMethod: PDFExtractionMethod,
        granularity: SourceAlignmentGranularity = .block,
        confidence: Double,
        sourceText: String? = nil,
        readingRange: UTF16TextRange? = nil,
        originalReadingRange: UTF16TextRange? = nil,
        wordAlignments: [SourceWordAlignment] = []
    ) {
        self.pageIndex = pageIndex
        self.rects = rects
        self.extractionMethod = extractionMethod
        self.granularity = granularity
        self.confidence = confidence
        self.sourceText = sourceText
        self.readingRange = readingRange
        self.originalReadingRange = originalReadingRange
        self.wordAlignments = wordAlignments
    }
}

// MARK: - Canonical document domain

public struct ImportedDocument: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public var title: String
    public var author: String?
    public var sourceFilename: String
    public var sourceURL: String?
    public var localSourcePath: String?
    public var sourceFileHash: String?
    public var pageCount: Int
    public var importState: PDFImportState
    /// Last fully committed page, zero based; -1 means no page is complete.
    public var checkpointPage: Int
    public var importVersion: Int
    public var warnings: [String]
    public var sourceAvailability: PDFSourceAvailability
    public var failureMessage: String?
    public var createdAt: Date
    public var updatedAt: Date
    public var approvedAt: Date?
    public var isPinned: Bool
    public var activeSectionId: String?
    /// Document-owned offline narration. The small metadata record lives in
    /// SQLite; normalized text, the resumable manifest, and audio chunks live in
    /// this document's durable asset directory.
    public var audio: DocumentAudioMetadata?

    public init(
        id: String = UUID().uuidString,
        title: String,
        author: String? = nil,
        sourceFilename: String,
        sourceURL: String? = nil,
        localSourcePath: String? = nil,
        sourceFileHash: String? = nil,
        pageCount: Int,
        importState: PDFImportState = .provisional,
        checkpointPage: Int = -1,
        importVersion: Int = 1,
        warnings: [String] = [],
        sourceAvailability: PDFSourceAvailability = .retained,
        failureMessage: String? = nil,
        createdAt: Date,
        updatedAt: Date,
        approvedAt: Date? = nil,
        isPinned: Bool = false,
        activeSectionId: String? = nil,
        audio: DocumentAudioMetadata? = nil
    ) {
        self.id = id
        self.title = title
        self.author = author
        self.sourceFilename = sourceFilename
        self.sourceURL = sourceURL
        self.localSourcePath = localSourcePath
        self.sourceFileHash = sourceFileHash
        self.pageCount = pageCount
        self.importState = importState
        self.checkpointPage = checkpointPage
        self.importVersion = importVersion
        self.warnings = warnings
        self.sourceAvailability = sourceAvailability
        self.failureMessage = failureMessage
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.approvedAt = approvedAt
        self.isPinned = isPinned
        self.activeSectionId = activeSectionId
        self.audio = audio
    }
}

public struct DocumentBlock: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let documentId: String
    public var kind: DocumentBlockKind
    /// The extractor's immutable result, retained for reset/diff/proofing.
    public let extractedText: String
    /// The user-approved text consumed by section assembly and the reader.
    public var readingText: String
    public let originalOrdinal: Int
    public var ordinal: Int
    public var headingLevel: Int?
    public var pageStart: Int
    public var pageEnd: Int
    public var extractionConfidence: Double
    public var isExcluded: Bool
    public var reviewStatus: DocumentReviewStatus
    public var sourceRegions: [SourceRegion]
    /// Filled when final sections are assembled, allowing a reader cursor to map
    /// back to this block without re-running cleanup.
    public var sectionId: String?
    public var canonicalRange: UTF16TextRange?
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: String = UUID().uuidString,
        documentId: String,
        kind: DocumentBlockKind,
        extractedText: String,
        readingText: String? = nil,
        originalOrdinal: Int,
        ordinal: Int? = nil,
        headingLevel: Int? = nil,
        pageStart: Int,
        pageEnd: Int? = nil,
        extractionConfidence: Double,
        isExcluded: Bool = false,
        reviewStatus: DocumentReviewStatus = .unreviewed,
        sourceRegions: [SourceRegion] = [],
        sectionId: String? = nil,
        canonicalRange: UTF16TextRange? = nil,
        createdAt: Date,
        updatedAt: Date
    ) {
        self.id = id
        self.documentId = documentId
        self.kind = kind
        self.extractedText = extractedText
        self.readingText = readingText ?? extractedText
        self.originalOrdinal = originalOrdinal
        self.ordinal = ordinal ?? originalOrdinal
        self.headingLevel = headingLevel
        self.pageStart = pageStart
        self.pageEnd = pageEnd ?? pageStart
        self.extractionConfidence = extractionConfidence
        self.isExcluded = isExcluded
        self.reviewStatus = reviewStatus
        self.sourceRegions = sourceRegions
        self.sectionId = sectionId
        self.canonicalRange = canonicalRange
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var wordCount: Int {
        readingText.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).count
    }
}

public struct DocumentSection: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let documentId: String
    public var readItemId: String?
    public var title: String
    public var ordinal: Int
    public var origin: DocumentSectionOrigin
    public var blockIds: [String]
    public var pageStart: Int
    public var pageEnd: Int
    public var wordCount: Int
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: String = UUID().uuidString,
        documentId: String,
        readItemId: String? = nil,
        title: String,
        ordinal: Int,
        origin: DocumentSectionOrigin,
        blockIds: [String],
        pageStart: Int,
        pageEnd: Int,
        wordCount: Int,
        createdAt: Date,
        updatedAt: Date
    ) {
        self.id = id
        self.documentId = documentId
        self.readItemId = readItemId
        self.title = title
        self.ordinal = ordinal
        self.origin = origin
        self.blockIds = blockIds
        self.pageStart = pageStart
        self.pageEnd = pageEnd
        self.wordCount = wordCount
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct DocumentFlag: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let documentId: String
    public var blockId: String?
    public var kind: DocumentFlagKind
    public var note: String?
    public var status: DocumentFlagStatus
    public var sourceRegion: SourceRegion?
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: String = UUID().uuidString,
        documentId: String,
        blockId: String? = nil,
        kind: DocumentFlagKind,
        note: String? = nil,
        status: DocumentFlagStatus = .unresolved,
        sourceRegion: SourceRegion? = nil,
        createdAt: Date,
        updatedAt: Date
    ) {
        self.id = id
        self.documentId = documentId
        self.blockId = blockId
        self.kind = kind
        self.note = note
        self.status = status
        self.sourceRegion = sourceRegion
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

/// One top-level document shelf entry. Section reads remain queryable by id but
/// are intentionally absent from the legacy Recent/Pinned read APIs.
public struct ImportedDocumentSummary: Equatable, Sendable {
    public var document: ImportedDocument
    public var sections: [DocumentSection]
    public var totalWordCount: Int
    public var completedWordCount: Int
    public var completedSectionCount: Int

    public init(
        document: ImportedDocument,
        sections: [DocumentSection],
        totalWordCount: Int,
        completedWordCount: Int,
        completedSectionCount: Int
    ) {
        self.document = document
        self.sections = sections
        self.totalWordCount = totalWordCount
        self.completedWordCount = completedWordCount
        self.completedSectionCount = completedSectionCount
    }

    public var progress: Double {
        guard totalWordCount > 0 else { return sections.isEmpty ? 0 : 1 }
        return min(1, max(0, Double(completedWordCount) / Double(totalWordCount)))
    }
}
