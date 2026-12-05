import Foundation

// MARK: - Document-owned audio model

/// Durable lifecycle for a document audiobook. `paused` is intentionally
/// distinct from `failed`: cancelling, losing connectivity, or relaunching after
/// process death leaves completed chunks reusable and presents a resumable job.
public enum AudioGenerationState: Equatable, Sendable, Codable {
    case none
    case preparing
    case generating(progress: Double)
    case paused(progress: Double)
    case ready
    case failed(String)

    private enum CodingKeys: String, CodingKey { case kind, progress, message }
    private enum Kind: String, Codable { case none, preparing, generating, paused, ready, failed }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        switch try values.decode(Kind.self, forKey: .kind) {
        case .none: self = .none
        case .preparing: self = .preparing
        case .generating:
            self = .generating(progress: try values.decodeIfPresent(Double.self, forKey: .progress) ?? 0)
        case .paused:
            self = .paused(progress: try values.decodeIfPresent(Double.self, forKey: .progress) ?? 0)
        case .ready: self = .ready
        case .failed:
            self = .failed(try values.decodeIfPresent(String.self, forKey: .message) ?? "Audio generation failed.")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .none:
            try values.encode(Kind.none, forKey: .kind)
        case .preparing:
            try values.encode(Kind.preparing, forKey: .kind)
        case .generating(let progress):
            try values.encode(Kind.generating, forKey: .kind)
            try values.encode(progress, forKey: .progress)
        case .paused(let progress):
            try values.encode(Kind.paused, forKey: .kind)
            try values.encode(progress, forKey: .progress)
        case .ready:
            try values.encode(Kind.ready, forKey: .kind)
        case .failed(let message):
            try values.encode(Kind.failed, forKey: .kind)
            try values.encode(message, forKey: .message)
        }
    }

    public var progress: Double {
        switch self {
        case .none, .preparing: return 0
        case .generating(let value), .paused(let value): return min(1, max(0, value))
        case .ready: return 1
        case .failed: return 0
        }
    }
}

/// Persisted on the existing imported-document model. Paths are relative to the
/// app-owned per-document directory, so container relocation never invalidates
/// an offline audiobook.
public struct DocumentAudioMetadata: Equatable, Sendable, Codable {
    public var state: AudioGenerationState
    public var normalizedTextPath: String
    public var manifestPath: String
    public var duration: Double
    public var byteCount: Int64
    public var voice: String
    public var model: String
    public var generatedAt: Date?
    public var generationVersion: Int
    public var updatedAt: Date

    public init(
        state: AudioGenerationState,
        normalizedTextPath: String = "normalized.txt",
        manifestPath: String = "audio/manifest.json",
        duration: Double = 0,
        byteCount: Int64 = 0,
        voice: String,
        model: String,
        generatedAt: Date? = nil,
        generationVersion: Int,
        updatedAt: Date
    ) {
        self.state = state
        self.normalizedTextPath = normalizedTextPath
        self.manifestPath = manifestPath
        self.duration = max(0, duration)
        self.byteCount = max(0, byteCount)
        self.voice = voice
        self.model = model
        self.generatedAt = generatedAt
        self.generationVersion = generationVersion
        self.updatedAt = updatedAt
    }
}

public struct VoiceConfiguration: Equatable, Sendable, Codable {
    public var model: String
    public var voice: String
    public var format: String
    public var instructions: String

    public init(
        model: String = "gpt-4o-mini-tts",
        voice: String = "marin",
        format: String = "aac",
        instructions: String = "Read clearly and naturally. Preserve section and paragraph pauses."
    ) {
        self.model = model
        self.voice = voice
        self.format = format
        self.instructions = instructions
    }
}

public enum DocumentAudioChunkStatus: String, Equatable, Sendable, Codable {
    case pending
    case complete
}

public struct DocumentAudioChunkRecord: Identifiable, Equatable, Sendable, Codable {
    public var id: Int { index }
    public var index: Int
    public var textHash: String
    public var relativePath: String
    public var status: DocumentAudioChunkStatus
    public var duration: Double
    public var byteCount: Int64
    public var audioHash: String?

    public init(
        index: Int,
        textHash: String,
        relativePath: String,
        status: DocumentAudioChunkStatus = .pending,
        duration: Double = 0,
        byteCount: Int64 = 0,
        audioHash: String? = nil
    ) {
        self.index = index
        self.textHash = textHash
        self.relativePath = relativePath
        self.status = status
        self.duration = max(0, duration)
        self.byteCount = max(0, byteCount)
        self.audioHash = audioHash
    }
}

/// The playlist is the logical single track. It is small, atomically replaced
/// after each completed chunk, and contains enough integrity data to resume or
/// repair one damaged part without regenerating the rest of a document.
public struct DocumentAudioManifest: Equatable, Sendable, Codable {
    public static let currentGenerationVersion = 1

    public var documentID: String
    public var normalizedTextHash: String
    public var voice: VoiceConfiguration
    public var generationVersion: Int
    public var state: AudioGenerationState
    public var chunks: [DocumentAudioChunkRecord]
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        documentID: String,
        normalizedTextHash: String,
        voice: VoiceConfiguration,
        generationVersion: Int = currentGenerationVersion,
        state: AudioGenerationState = .preparing,
        chunks: [DocumentAudioChunkRecord],
        createdAt: Date,
        updatedAt: Date
    ) {
        self.documentID = documentID
        self.normalizedTextHash = normalizedTextHash
        self.voice = voice
        self.generationVersion = generationVersion
        self.state = state
        self.chunks = chunks.sorted { $0.index < $1.index }
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var completedChunkCount: Int { chunks.lazy.filter { $0.status == .complete }.count }
    public var progress: Double {
        guard !chunks.isEmpty else { return 0 }
        return Double(completedChunkCount) / Double(chunks.count)
    }
    public var duration: Double { chunks.reduce(0) { $0 + max(0, $1.duration) } }
    public var byteCount: Int64 { chunks.reduce(0) { $0 + max(0, $1.byteCount) } }
    public var isComplete: Bool { !chunks.isEmpty && completedChunkCount == chunks.count }

    public func metadata(updatedAt: Date? = nil) -> DocumentAudioMetadata {
        DocumentAudioMetadata(
            state: state,
            duration: duration,
            byteCount: byteCount,
            voice: voice.voice,
            model: voice.model,
            generatedAt: state == .ready ? self.updatedAt : nil,
            generationVersion: generationVersion,
            updatedAt: updatedAt ?? self.updatedAt)
    }
}

// MARK: - Canonical audio text

public struct DocumentAudioTextSection: Equatable, Sendable {
    public var title: String
    public var text: String
    public var ordinal: Int

    public init(title: String, text: String, ordinal: Int) {
        self.title = title
        self.text = text
        self.ordinal = ordinal
    }
}

/// Produces one common normalized representation from Skim's already-approved
/// section bodies. The PDF importer has already handled reading order and
/// repeated furniture; this last pass repairs whitespace and removes only page
/// markers whose structural role is unambiguous.
public enum DocumentAudioTextNormalizer {
    public static func normalize(sections: [DocumentAudioTextSection]) -> String {
        sections
            .sorted {
                if $0.ordinal != $1.ordinal { return $0.ordinal < $1.ordinal }
                return $0.title < $1.title
            }
            .compactMap(normalizeSection)
            .joined(separator: "\n\n\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func normalize(_ text: String) -> String {
        normalizeBody(text)
    }

    private static func normalizeSection(_ section: DocumentAudioTextSection) -> String? {
        let body = normalizeBody(section.text)
        let title = collapseInlineWhitespace(section.title)
        guard !body.isEmpty || !title.isEmpty else { return nil }
        guard !title.isEmpty else { return body }
        let firstLine = body.components(separatedBy: "\n").first.map(collapseInlineWhitespace) ?? ""
        if firstLine.compare(title, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame {
            return body
        }
        return body.isEmpty ? title : title + "\n\n" + body
    }

    private static func normalizeBody(_ text: String) -> String {
        let cleaned = TextCleanup.clean(text, profile: .pdfDocument).text
        let lines = cleaned.components(separatedBy: "\n").compactMap { raw -> String? in
            let line = collapseInlineWhitespace(raw)
            if line.isEmpty { return "" }
            return isObviousPageMarker(line) ? nil : line
        }
        var result: [String] = []
        var previousWasBlank = true
        for line in lines {
            if line.isEmpty {
                if !previousWasBlank { result.append("") }
                previousWasBlank = true
            } else {
                result.append(line)
                previousWasBlank = false
            }
        }
        while result.last == "" { result.removeLast() }
        return result.joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func collapseInlineWhitespace(_ value: String) -> String {
        value.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
    }

    private static func isObviousPageMarker(_ line: String) -> Bool {
        let patterns = [
            #"(?i)^page\s+[0-9ivxlcdm]+(?:\s+of\s+[0-9ivxlcdm]+)?$"#,
            #"(?i)^[0-9ivxlcdm]+\s+of\s+[0-9ivxlcdm]+$"#,
            #"^[-–—]\s*[0-9]+\s*[-–—]$"#,
        ]
        return patterns.contains { line.range(of: $0, options: .regularExpression) != nil }
    }
}

public struct DocumentAudioTextChunk: Identifiable, Equatable, Sendable {
    public var id: Int { index }
    public var index: Int
    public var text: String
    public var textHash: String

    public init(index: Int, text: String) {
        self.index = index
        self.text = text
        self.textHash = TextHash.of(text)
    }
}

/// Deterministic hierarchy-aware chunking: section, paragraph, sentence, then a
/// word/character hard boundary only when one sentence itself exceeds the API
/// budget. The same normalized text and limit always produce identical indexes
/// and hashes, which is the foundation of crash-safe resume.
public enum DocumentAudioSemanticChunker {
    public static let defaultMaxCharacters = 3_000

    public static func chunks(
        from normalizedText: String,
        maxCharacters: Int = defaultMaxCharacters
    ) -> [DocumentAudioTextChunk] {
        let limit = max(1, maxCharacters)
        let text = normalizedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }

        var values: [String] = []
        var current = ""
        let sections = text.components(separatedBy: "\n\n\n")
        for section in sections {
            let paragraphs = section.components(separatedBy: "\n\n")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            for paragraph in paragraphs {
                for unit in boundedUnits(paragraph, limit: limit) {
                    append(unit, separator: "\n\n", limit: limit, current: &current, output: &values)
                }
            }
            flush(&current, into: &values)
        }
        flush(&current, into: &values)
        return values.enumerated().map { DocumentAudioTextChunk(index: $0.offset, text: $0.element) }
    }

    private static func boundedUnits(_ paragraph: String, limit: Int) -> [String] {
        guard paragraph.count > limit else { return [paragraph] }
        let tokens = Ledger.tokenize(paragraph).readingTokens
        guard !tokens.isEmpty else { return hardSplit(paragraph, limit: limit) }

        var sentences: [String] = []
        var start = 0
        while start < tokens.count {
            let sentence = tokens[start].sentenceIndex
            var end = start + 1
            while end < tokens.count, tokens[end].sentenceIndex == sentence { end += 1 }
            let value = ReadingContext.fullText(Array(tokens[start..<end]))
            sentences.append(contentsOf: value.count <= limit ? [value] : hardSplit(value, limit: limit))
            start = end
        }
        return sentences
    }

    private static func hardSplit(_ value: String, limit: Int) -> [String] {
        var result: [String] = []
        var current = ""
        for wordSlice in value.split(whereSeparator: { $0.isWhitespace || $0.isNewline }) {
            var word = String(wordSlice)
            while word.count > limit {
                if !current.isEmpty {
                    result.append(current)
                    current = ""
                }
                let boundary = word.index(word.startIndex, offsetBy: limit)
                result.append(String(word[..<boundary]))
                word = String(word[boundary...])
            }
            guard !word.isEmpty else { continue }
            if current.isEmpty {
                current = word
            } else if current.count + 1 + word.count <= limit {
                current += " " + word
            } else {
                result.append(current)
                current = word
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    private static func append(
        _ value: String,
        separator: String,
        limit: Int,
        current: inout String,
        output: inout [String]
    ) {
        guard !value.isEmpty else { return }
        if current.isEmpty {
            current = value
        } else if current.count + separator.count + value.count <= limit {
            current += separator + value
        } else {
            flush(&current, into: &output)
            current = value
        }
    }

    private static func flush(_ current: inout String, into output: inout [String]) {
        let value = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty { output.append(value) }
        current = ""
    }
}
