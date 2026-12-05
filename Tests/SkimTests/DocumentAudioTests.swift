import Foundation
import XCTest
@testable import Skim

final class DocumentAudioAssetStoreTests: XCTestCase {
    func testManifestResumeOfflineLookupCorruptionAndCleanup() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let documentID = UUID().uuidString
        let text = [
            "Chapter One\n\nFirst complete sentence. Second complete sentence.",
            "Chapter Two\n\nThird complete sentence. Fourth complete sentence.",
        ].joined(separator: "\n\n\n")
        let chunks = DocumentAudioSemanticChunker.chunks(from: text, maxCharacters: 54)
        XCTAssertGreaterThan(chunks.count, 1)
        let voice = VoiceConfiguration()
        let firstStore = DocumentAudioAssetStore(rootURL: root)
        var manifest = try await firstStore.prepare(
            documentID: documentID,
            normalizedText: text,
            chunks: chunks,
            voice: voice)

        let firstBytes = Data("first-valid-audio-part".utf8)
        let installed = try await firstStore.installChunk(
            documentID: documentID,
            index: 0,
            data: firstBytes)
        manifest = try await firstStore.markChunkComplete(
            documentID: documentID,
            index: 0,
            duration: 2.5,
            installed: installed)
        XCTAssertEqual(manifest.completedChunkCount, 1)

        // A fresh object simulates app termination/relaunch. Preparing the same
        // deterministic plan must keep part zero and resume at the next part.
        let relaunchedStore = DocumentAudioAssetStore(rootURL: root)
        manifest = try await relaunchedStore.prepare(
            documentID: documentID,
            normalizedText: text,
            chunks: chunks,
            voice: voice)
        XCTAssertEqual(manifest.chunks[0].status, .complete)
        XCTAssertTrue(manifest.chunks.dropFirst().allSatisfy { $0.status == .pending })
        let relaunchedText = try await relaunchedStore.normalizedText(documentID: documentID)
        XCTAssertEqual(relaunchedText, text)

        for index in manifest.chunks.indices where manifest.chunks[index].status == .pending {
            let bytes = Data("audio-part-\(index)".utf8)
            let installed = try await relaunchedStore.installChunk(
                documentID: documentID,
                index: index,
                data: bytes)
            manifest = try await relaunchedStore.markChunkComplete(
                documentID: documentID,
                index: index,
                duration: Double(index + 1),
                installed: installed)
        }
        manifest = try await relaunchedStore.updateState(documentID: documentID, state: .ready)
        let offline = try await relaunchedStore.offlineTrack(documentID: documentID)
        XCTAssertEqual(offline.chunkURLs.count, chunks.count)
        XCTAssertEqual(offline.manifest.state, .ready)

        // Same-size damage is caught by the hash, not merely file existence.
        let damagedURL = offline.chunkURLs[0]
        try Data(repeating: 0xFF, count: firstBytes.count).write(to: damagedURL, options: .atomic)
        do {
            _ = try await relaunchedStore.offlineTrack(documentID: documentID)
            XCTFail("A corrupt chunk must not be presented as offline-ready")
        } catch let error as DocumentAudioAssetError {
            XCTAssertEqual(error, .invalidChunk(0))
        }
        manifest = try await relaunchedStore.prepare(
            documentID: documentID,
            normalizedText: text,
            chunks: chunks,
            voice: voice)
        XCTAssertEqual(manifest.chunks[0].status, .pending)

        try await relaunchedStore.removeAudio(documentID: documentID)
        await XCTAssertThrowsErrorAsync {
            _ = try await relaunchedStore.offlineTrack(documentID: documentID)
        }
        let retainedText = try await relaunchedStore.normalizedText(documentID: documentID)
        XCTAssertEqual(retainedText, text)
    }

    private func temporaryRoot() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("skim-document-audio-\(UUID().uuidString)", isDirectory: true)
    }
}

final class ProxySpeechGenerationServiceTests: XCTestCase {
    override func tearDown() {
        DocumentAudioURLProtocol.handler = nil
        super.tearDown()
    }

    func testProxyRequestMatchesSpeechAPIWithoutOpenAIAuthorizationHeader() async throws {
        DocumentAudioURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/document-speech")
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
            let body = try Self.bodyData(request)
            let json = try XCTUnwrap(
                JSONSerialization.jsonObject(with: body) as? [String: String])
            XCTAssertEqual(json["model"], "gpt-4o-mini-tts")
            XCTAssertEqual(json["voice"], "marin")
            XCTAssertEqual(json["response_format"], "aac")
            XCTAssertEqual(json["input"], "Read this document.")
            return (
                HTTPURLResponse(
                    url: request.url!,
                    statusCode: 200,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Content-Type": "audio/aac"])!,
                Data("aac-bytes".utf8))
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [DocumentAudioURLProtocol.self]
        let service = ProxySpeechGenerationService(
            endpoint: URL(string: "https://skim.example/document-speech")!,
            session: URLSession(configuration: configuration))

        let audio = try await service.generateSpeech(
            text: "Read this document.",
            voice: VoiceConfiguration())
        XCTAssertEqual(audio.data, Data("aac-bytes".utf8))
    }

    private static func bodyData(_ request: URLRequest) throws -> Data {
        if let body = request.httpBody { return body }
        let stream = try XCTUnwrap(request.httpBodyStream)
        stream.open()
        defer { stream.close() }
        var result = Data()
        var buffer = [UInt8](repeating: 0, count: 4_096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count < 0 { throw stream.streamError ?? URLError(.cannotDecodeRawData) }
            if count == 0 { break }
            result.append(buffer, count: count)
        }
        return result
    }
}

@MainActor
final class DocumentAudioGenerationCoordinatorTests: XCTestCase {
    func testGenerationResumesAfterCompletedChunkWithMockSpeechService() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("skim-document-generation-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try SkimStore(path: ":memory:")
        let assets = DocumentAudioAssetStore(rootURL: root)
        let documentID = UUID().uuidString
        let sectionID = UUID().uuidString
        let readID = UUID().uuidString
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let body = (0..<180)
            .map { "Sentence \($0) is complete and intentionally long enough for semantic audio chunking." }
            .joined(separator: " ")
        var document = ImportedDocument(
            id: documentID,
            title: "Long offline book",
            sourceFilename: "book.pdf",
            pageCount: 50,
            importState: .ready,
            createdAt: now,
            updatedAt: now,
            approvedAt: now)
        let section = DocumentSection(
            id: sectionID,
            documentId: documentID,
            readItemId: readID,
            title: "Part One",
            ordinal: 0,
            origin: .automatic,
            blockIds: [],
            pageStart: 0,
            pageEnd: 49,
            wordCount: Ledger.tokenize(body).readingTokens.count,
            createdAt: now,
            updatedAt: now)
        let read = ReadItem(
            id: readID,
            title: section.title,
            body: body,
            source: .pdfDocument,
            wordCount: section.wordCount,
            createdAt: now,
            updatedAt: now,
            documentId: documentID,
            sectionId: sectionID,
            sectionOrdinal: 0)
        document.activeSectionId = sectionID
        try store.finalizeDocument(
            document,
            sections: [section],
            readItems: [read],
            assembledBlocks: [])

        let normalized = DocumentAudioTextNormalizer.normalize(sections: [
            .init(title: section.title, text: body, ordinal: 0),
        ])
        let chunks = DocumentAudioSemanticChunker.chunks(from: normalized)
        XCTAssertGreaterThan(chunks.count, 2)
        var manifest = try await assets.prepare(
            documentID: documentID,
            normalizedText: normalized,
            chunks: chunks,
            voice: VoiceConfiguration())
        let installed = try await assets.installChunk(
            documentID: documentID,
            index: 0,
            data: Data("already-complete".utf8))
        manifest = try await assets.markChunkComplete(
            documentID: documentID,
            index: 0,
            duration: 1,
            installed: installed)
        _ = try await assets.updateState(
            documentID: documentID,
            state: .paused(progress: manifest.progress))

        let speech = MockDocumentSpeechService()
        let coordinator = DocumentAudioGenerationCoordinator(
            store: store,
            assets: assets,
            speech: speech,
            durationLoader: FailingDurationLoader())
        coordinator.generate(documentID: documentID)

        for _ in 0..<300 {
            if coordinator.liveMetadata[documentID]?.state == .ready { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(coordinator.liveMetadata[documentID]?.state, .ready)
        let requestCount = await speech.requestCount
        XCTAssertEqual(requestCount, chunks.count - 1)
        XCTAssertEqual(try store.document(id: documentID)?.audio?.state, .ready)
        let offline = try await coordinator.offlineTrack(documentID: documentID)
        XCTAssertEqual(offline.chunkURLs.count, chunks.count)
        let requestsAfterOfflineLookup = await speech.requestCount
        XCTAssertEqual(requestsAfterOfflineLookup, requestCount)

        let damagedIndex = 1
        let damagedURL = offline.chunkURLs[damagedIndex]
        let originalSize = try Data(contentsOf: damagedURL).count
        try Data(repeating: 0xA5, count: originalSize).write(
            to: damagedURL,
            options: .atomic)
        do {
            _ = try await coordinator.offlineTrack(documentID: documentID)
            XCTFail("Damaged offline audio must fail verification")
        } catch let error as DocumentAudioAssetError {
            XCTAssertEqual(error, .invalidChunk(damagedIndex))
        }
        guard case .failed = coordinator.liveMetadata[documentID]?.state else {
            return XCTFail("A damaged chunk must expose an actionable Resume state")
        }

        coordinator.generate(documentID: documentID)
        for _ in 0..<300 {
            if coordinator.liveMetadata[documentID]?.state == .ready { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(coordinator.liveMetadata[documentID]?.state, .ready)
        let repairedRequestCount = await speech.requestCount
        XCTAssertEqual(repairedRequestCount, chunks.count)
    }
}

private actor MockDocumentSpeechService: SpeechGenerationService {
    private(set) var requestCount = 0

    func generateSpeech(text: String, voice: VoiceConfiguration) async throws -> GeneratedAudio {
        requestCount += 1
        return GeneratedAudio(
            data: Data("mock-audio-\(requestCount)-\(TextHash.of(text))".utf8),
            suggestedDuration: 1.25)
    }
}

private struct FailingDurationLoader: DocumentAudioDurationLoading {
    func duration(of url: URL) async throws -> Double {
        XCTFail("Mock speech supplies duration; AVFoundation must not be used")
        return 0
    }
}

private func XCTAssertThrowsErrorAsync(
    _ expression: () async throws -> Void,
    file: StaticString = #filePath,
    line: UInt = #line
) async {
    do {
        try await expression()
        XCTFail("Expected expression to throw", file: file, line: line)
    } catch {
        // Expected.
    }
}

private final class DocumentAudioURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler:
        ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        do {
            guard let handler = Self.handler else { throw URLError(.badServerResponse) }
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
