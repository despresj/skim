import Foundation

enum DocumentAudioAssetError: Error, Equatable {
    case invalidDocumentID
    case emptyText
    case missingManifest
    case incompatibleManifest
    case invalidChunk(Int)

    var userMessage: String {
        switch self {
        case .invalidDocumentID: return "Skim could not safely locate this document’s audio folder."
        case .emptyText: return "This document has no readable text to narrate."
        case .missingManifest: return "This document does not have downloaded audio yet."
        case .incompatibleManifest: return "The saved audio needs to be regenerated for this version of Skim."
        case .invalidChunk(let index): return "Audio part \(index + 1) is damaged. Resume generation to repair it."
        }
    }
}

struct InstalledDocumentAudioChunk: Sendable {
    var url: URL
    var byteCount: Int64
    var audioHash: String
}

struct DocumentAudioOfflineTrack: Sendable {
    var manifest: DocumentAudioManifest
    var chunkURLs: [URL]
}

/// Durable, non-cache storage under `Application Support/Documents/<UUID>`.
/// Every write is atomic and manifest publication follows the chunk write, so a
/// killed process can leave at worst an unreferenced part that will be repaired
/// on the next deterministic resume.
actor DocumentAudioAssetStore {
    private let rootURL: URL
    private let fileManager: FileManager
    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()
    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    init(rootURL: URL, fileManager: FileManager = .default) {
        self.rootURL = rootURL.standardizedFileURL
        self.fileManager = fileManager
    }

    /// Persist normalized text once and recover all still-valid chunks from an
    /// earlier run. A changed text/config/version intentionally starts a new
    /// playlist because old audio no longer represents the approved document.
    func prepare(
        documentID: String,
        normalizedText: String,
        chunks: [DocumentAudioTextChunk],
        voice: VoiceConfiguration,
        now: Date = Date()
    ) throws -> DocumentAudioManifest {
        let trimmed = normalizedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !chunks.isEmpty else { throw DocumentAudioAssetError.emptyText }
        let locations = try locations(for: documentID)
        try makeDirectory(locations.document)
        try makeDirectory(locations.audio)
        try protectedAtomicWrite(Data(trimmed.utf8), to: locations.normalizedText)

        let textHash = TextHash.of(trimmed)
        let expectedRecords = chunks.map { chunk in
            DocumentAudioChunkRecord(
                index: chunk.index,
                textHash: chunk.textHash,
                relativePath: String(format: "audio/%03d.aac", chunk.index + 1))
        }
        var manifest: DocumentAudioManifest
        if let existing = try? decodeManifest(at: locations.manifest),
           existing.documentID == documentID,
           existing.normalizedTextHash == textHash,
           existing.voice == voice,
           existing.generationVersion == DocumentAudioManifest.currentGenerationVersion,
           existing.chunks.map(\.textHash) == expectedRecords.map(\.textHash),
           existing.chunks.map(\.relativePath) == expectedRecords.map(\.relativePath) {
            manifest = existing
            manifest = try reconcile(manifest, in: locations.document)
            manifest.state = manifest.isComplete
                ? .ready
                : (manifest.completedChunkCount > 0
                    ? .paused(progress: manifest.progress)
                    : .preparing)
            manifest.updatedAt = now
        } else {
            // Only the exact document-owned audio directory is replaced. The
            // retained PDF and normalized text stay untouched.
            if fileManager.fileExists(atPath: locations.audio.path) {
                try fileManager.removeItem(at: locations.audio)
            }
            try makeDirectory(locations.audio)
            manifest = DocumentAudioManifest(
                documentID: documentID,
                normalizedTextHash: textHash,
                voice: voice,
                chunks: expectedRecords,
                createdAt: now,
                updatedAt: now)
        }
        try writeManifest(manifest, to: locations.manifest)
        return manifest
    }

    func manifest(documentID: String) throws -> DocumentAudioManifest {
        let locations = try locations(for: documentID)
        guard fileManager.fileExists(atPath: locations.manifest.path) else {
            throw DocumentAudioAssetError.missingManifest
        }
        let value = try decodeManifest(at: locations.manifest)
        guard value.documentID == documentID else { throw DocumentAudioAssetError.incompatibleManifest }
        return value
    }

    func installChunk(
        documentID: String,
        index: Int,
        data: Data
    ) throws -> InstalledDocumentAudioChunk {
        var value = try manifest(documentID: documentID)
        guard value.chunks.indices.contains(index) else {
            throw DocumentAudioAssetError.invalidChunk(index)
        }
        let locations = try locations(for: documentID)
        let destination = locations.document
            .appendingPathComponent(value.chunks[index].relativePath)
            .standardizedFileURL
        guard destination.deletingLastPathComponent() == locations.audio else {
            throw DocumentAudioAssetError.invalidChunk(index)
        }
        guard !data.isEmpty else { throw DocumentAudioAssetError.invalidChunk(index) }
        try protectedAtomicWrite(data, to: destination)
        let installed = InstalledDocumentAudioChunk(
            url: destination,
            byteCount: Int64(data.count),
            audioHash: Self.hash(data))

        // The bytes are durable but not complete until duration validation has
        // succeeded. If the process dies now, resume safely regenerates this one.
        value.chunks[index].status = .pending
        value.chunks[index].duration = 0
        value.chunks[index].byteCount = installed.byteCount
        value.chunks[index].audioHash = installed.audioHash
        value.updatedAt = Date()
        try writeManifest(value, to: locations.manifest)
        return installed
    }

    func markChunkComplete(
        documentID: String,
        index: Int,
        duration: Double,
        installed: InstalledDocumentAudioChunk,
        now: Date = Date()
    ) throws -> DocumentAudioManifest {
        guard duration.isFinite, duration > 0 else {
            throw DocumentAudioAssetError.invalidChunk(index)
        }
        var value = try manifest(documentID: documentID)
        guard value.chunks.indices.contains(index) else {
            throw DocumentAudioAssetError.invalidChunk(index)
        }
        value.chunks[index].status = .complete
        value.chunks[index].duration = duration
        value.chunks[index].byteCount = installed.byteCount
        value.chunks[index].audioHash = installed.audioHash
        value.state = value.isComplete ? .ready : .generating(progress: value.progress)
        value.updatedAt = now
        try writeManifest(value, to: try locations(for: documentID).manifest)
        return value
    }

    func updateState(
        documentID: String,
        state: AudioGenerationState,
        now: Date = Date()
    ) throws -> DocumentAudioManifest {
        var value = try manifest(documentID: documentID)
        value.state = state
        value.updatedAt = now
        try writeManifest(value, to: try locations(for: documentID).manifest)
        return value
    }

    /// Resolve a zero-network playlist and verify every chunk against the
    /// manifest before playback. Verification is one chunk at a time, never the
    /// whole audiobook in memory.
    func offlineTrack(documentID: String) throws -> DocumentAudioOfflineTrack {
        let locations = try locations(for: documentID)
        let value = try manifest(documentID: documentID)
        guard value.state == .ready, value.isComplete else {
            throw DocumentAudioAssetError.missingManifest
        }
        var urls: [URL] = []
        for chunk in value.chunks.sorted(by: { $0.index < $1.index }) {
            let url = locations.document.appendingPathComponent(chunk.relativePath).standardizedFileURL
            guard url.deletingLastPathComponent() == locations.audio,
                  try isValid(chunk: chunk, at: url) else {
                throw DocumentAudioAssetError.invalidChunk(chunk.index)
            }
            urls.append(url)
        }
        return DocumentAudioOfflineTrack(manifest: value, chunkURLs: urls)
    }

    /// Reclaim generated/downloaded audio while preserving the normalized text
    /// and the rest of the imported document.
    func removeAudio(documentID: String) throws {
        let locations = try locations(for: documentID)
        if fileManager.fileExists(atPath: locations.audio.path) {
            try fileManager.removeItem(at: locations.audio)
        }
    }

    /// Test/support hook matching full document deletion semantics.
    func removeDocumentAssets(documentID: String) throws {
        let locations = try locations(for: documentID)
        if fileManager.fileExists(atPath: locations.document.path) {
            try fileManager.removeItem(at: locations.document)
        }
    }

    func normalizedText(documentID: String) throws -> String {
        let url = try locations(for: documentID).normalizedText
        return try String(contentsOf: url, encoding: .utf8)
    }

    private struct Locations {
        var document: URL
        var normalizedText: URL
        var audio: URL
        var manifest: URL
    }

    private func locations(for documentID: String) throws -> Locations {
        guard UUID(uuidString: documentID) != nil else {
            throw DocumentAudioAssetError.invalidDocumentID
        }
        let document = rootURL.appendingPathComponent(documentID, isDirectory: true).standardizedFileURL
        guard document.deletingLastPathComponent() == rootURL else {
            throw DocumentAudioAssetError.invalidDocumentID
        }
        let audio = document.appendingPathComponent("audio", isDirectory: true).standardizedFileURL
        return Locations(
            document: document,
            normalizedText: document.appendingPathComponent("normalized.txt").standardizedFileURL,
            audio: audio,
            manifest: audio.appendingPathComponent("manifest.json").standardizedFileURL)
    }

    private func reconcile(
        _ value: DocumentAudioManifest,
        in documentDirectory: URL
    ) throws -> DocumentAudioManifest {
        var value = value
        for index in value.chunks.indices where value.chunks[index].status == .complete {
            let url = documentDirectory
                .appendingPathComponent(value.chunks[index].relativePath)
                .standardizedFileURL
            if !(try isValid(chunk: value.chunks[index], at: url)) {
                try? fileManager.removeItem(at: url)
                value.chunks[index].status = .pending
                value.chunks[index].duration = 0
                value.chunks[index].byteCount = 0
                value.chunks[index].audioHash = nil
            }
        }
        return value
    }

    private func isValid(chunk: DocumentAudioChunkRecord, at url: URL) throws -> Bool {
        guard chunk.status == .complete,
              chunk.duration > 0,
              chunk.byteCount > 0,
              let expectedHash = chunk.audioHash,
              let values = try? url.resourceValues(
                forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              values.isRegularFile == true,
              values.isSymbolicLink != true,
              Int64(values.fileSize ?? -1) == chunk.byteCount else { return false }
        let data = try Data(contentsOf: url, options: [.mappedIfSafe])
        return Self.hash(data) == expectedHash
    }

    private func decodeManifest(at url: URL) throws -> DocumentAudioManifest {
        try decoder.decode(DocumentAudioManifest.self, from: Data(contentsOf: url))
    }

    private func writeManifest(_ value: DocumentAudioManifest, to url: URL) throws {
        try protectedAtomicWrite(try encoder.encode(value), to: url)
    }

    private func makeDirectory(_ url: URL) throws {
        try fileManager.createDirectory(
            at: url,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
    }

    private func protectedAtomicWrite(_ data: Data, to url: URL) throws {
        try fileManager.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        try data.write(
            to: url,
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private static func hash(_ data: Data) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        let prime: UInt64 = 0x100000001b3
        for byte in data {
            hash ^= UInt64(byte)
            hash = hash &* prime
        }
        return String(hash, radix: 16)
    }
}
