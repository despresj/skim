import Foundation
import XCTest
@testable import Skim

final class OpenAIReadAloudProviderTests: XCTestCase {
    override func tearDown() {
        StubURLProtocol.handler = nil
        super.tearDown()
    }

    func testSpeechAndWordTimestampRequestShape() async throws {
        var requestNumber = 0
        StubURLProtocol.handler = { request in
            requestNumber += 1
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-key")

            if request.url?.path == "/v1/audio/speech" {
                XCTAssertEqual(request.httpMethod, "POST")
                XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
                let body = try Self.bodyData(request)
                let json = try XCTUnwrap(
                    JSONSerialization.jsonObject(with: body) as? [String: String])
                XCTAssertEqual(json["model"], "tts-1")
                XCTAssertEqual(json["voice"], "alloy")
                XCTAssertEqual(json["response_format"], "mp3")
                XCTAssertEqual(json["input"], "Alpha beta.")
                return Self.response(request, status: 200, data: Data([1, 2, 3, 4]))
            }

            XCTAssertEqual(request.url?.path, "/v1/audio/transcriptions")
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertTrue(request.value(forHTTPHeaderField: "Content-Type")?
                .hasPrefix("multipart/form-data; boundary=") == true)
            let multipart = String(decoding: try Self.bodyData(request), as: UTF8.self)
            XCTAssertTrue(multipart.contains("name=\"model\"\r\n\r\nwhisper-1"))
            XCTAssertTrue(multipart.contains("name=\"response_format\"\r\n\r\nverbose_json"))
            XCTAssertTrue(multipart.contains("name=\"timestamp_granularities[]\"\r\n\r\nword"))
            let transcript = #"{"words":[{"word":"Alpha","start":0.0,"end":0.4},{"word":"beta","start":0.4,"end":0.9}]}"#
            return Self.response(request, status: 200, data: Data(transcript.utf8))
        }

        let provider = OpenAIReadAloudProvider(session: stubSession(), cache: nil)
        let tokens = Tokenizer.tokenize("Alpha beta.")
        let chunk = try await provider.prepare(tokens: tokens, from: 0, apiKey: "test-key")

        XCTAssertEqual(requestNumber, 2)
        XCTAssertEqual(chunk.tokenRange, 0..<2)
        XCTAssertEqual(chunk.audio, Data([1, 2, 3, 4]))
        XCTAssertEqual(chunk.transcript.map(\.word), ["Alpha", "beta"])
        XCTAssertEqual(chunk.transcript.map(\.start), [0.0, 0.4])
    }

    func testTimestampFailureFallsBackWithoutDiscardingSpeech() async throws {
        StubURLProtocol.handler = { request in
            if request.url?.path == "/v1/audio/speech" {
                return Self.response(request, status: 200, data: Data([8, 9]))
            }
            return Self.response(request, status: 500, data: Data())
        }

        let provider = OpenAIReadAloudProvider(session: stubSession(), cache: nil)
        let chunk = try await provider.prepare(
            tokens: Tokenizer.tokenize("Still plays."), from: 0, apiKey: "test-key")

        XCTAssertEqual(chunk.audio, Data([8, 9]))
        XCTAssertTrue(chunk.transcript.isEmpty)
    }

    func testInvalidKeyIsReportedFromSpeechEndpoint() async throws {
        StubURLProtocol.handler = { request in
            Self.response(request, status: 401, data: Data())
        }

        let provider = OpenAIReadAloudProvider(session: stubSession(), cache: nil)
        do {
            _ = try await provider.prepare(
                tokens: Tokenizer.tokenize("No access."), from: 0, apiKey: "bad-key")
            XCTFail("Expected invalid-key failure")
        } catch let error as ReadAloudError {
            XCTAssertEqual(error, .invalidKey)
        }
    }

    func testCompletedAudioAndTimingsSurviveProviderRelaunchWithoutNetwork() async throws {
        let root = temporaryCacheRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = ReadAloudCache(rootURL: root)
        let lock = NSLock()
        var requestCount = 0
        StubURLProtocol.handler = { request in
            lock.withLock { requestCount += 1 }
            if request.url?.path == "/v1/audio/speech" {
                return Self.response(request, status: 200, data: Data([11, 12, 13]))
            }
            let transcript = #"{"words":[{"word":"Cached","start":0.0,"end":0.4},{"word":"voice","start":0.4,"end":0.9}]}"#
            return Self.response(request, status: 200, data: Data(transcript.utf8))
        }

        let tokens = Tokenizer.tokenize("Cached voice.")
        let first = try await OpenAIReadAloudProvider(session: stubSession(), cache: cache)
            .prepare(tokens: tokens, from: 0, apiKey: "test-key")
        XCTAssertEqual(first.transcript.map(\.word), ["Cached", "voice"])
        XCTAssertEqual(lock.withLock { requestCount }, 2)

        StubURLProtocol.handler = { request in
            XCTFail("A complete disk-cache hit must not call \(request.url?.path ?? "network")")
            return Self.response(request, status: 500, data: Data())
        }
        let second = try await OpenAIReadAloudProvider(session: stubSession(), cache: cache)
            .prepare(tokens: tokens, from: 1, apiKey: "another-key")

        XCTAssertEqual(second.tokenRange, first.tokenRange)
        XCTAssertEqual(second.audio, first.audio)
        XCTAssertEqual(second.transcript, first.transcript)
        XCTAssertEqual(lock.withLock { requestCount }, 2)
    }

    func testCachedAudioStartsWithoutRettsAndRepairsMissingTimingSidecar() async throws {
        let root = temporaryCacheRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = ReadAloudCache(rootURL: root)
        let tokens = Tokenizer.tokenize("Repair timing.")
        let text = ReadingContext.fullText(tokens)
        let audio = Data([21, 22, 23])
        let audioKey = ReadAloudCache.audioKey(for: text)
        let timingKey = ReadAloudCache.timingKey(for: audio)
        await cache.storeAudio(audio, for: audioKey)

        let transcriptionRequested = expectation(description: "timing retry")
        StubURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/v1/audio/transcriptions")
            transcriptionRequested.fulfill()
            let transcript = #"{"words":[{"word":"Repair","start":0.0,"end":0.5},{"word":"timing","start":0.5,"end":1.0}]}"#
            return Self.response(request, status: 200, data: Data(transcript.utf8))
        }

        let provider = OpenAIReadAloudProvider(session: stubSession(), cache: cache)
        let immediate = try await provider.prepare(tokens: tokens, from: 0, apiKey: "test-key")
        XCTAssertEqual(immediate.audio, audio)
        XCTAssertTrue(immediate.transcript.isEmpty)
        await fulfillment(of: [transcriptionRequested], timeout: 2)

        var repaired: [TranscribedWordTiming]?
        for _ in 0..<100 where repaired == nil {
            repaired = await cache.transcript(forAudioKey: audioKey, timingKey: timingKey)
            if repaired == nil { try await Task.sleep(for: .milliseconds(10)) }
        }
        XCTAssertEqual(repaired?.map(\.word), ["Repair", "timing"])
    }

    func testSimultaneousIdenticalPreparationIsCoalesced() async throws {
        let root = temporaryCacheRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = ReadAloudCache(rootURL: root)
        let lock = NSLock()
        var requestCount = 0
        StubURLProtocol.handler = { request in
            lock.withLock { requestCount += 1 }
            if request.url?.path == "/v1/audio/speech" {
                return Self.response(request, status: 200, data: Data([31, 32]))
            }
            let transcript = #"{"words":[{"word":"One","start":0.0,"end":0.3},{"word":"request","start":0.3,"end":0.7}]}"#
            return Self.response(request, status: 200, data: Data(transcript.utf8))
        }

        let provider = OpenAIReadAloudProvider(session: stubSession(), cache: cache)
        let tokens = Tokenizer.tokenize("One request.")
        async let first = provider.prepare(tokens: tokens, from: 0, apiKey: "test-key")
        async let second = provider.prepare(tokens: tokens, from: 0, apiKey: "test-key")
        _ = try await (first, second)

        XCTAssertEqual(lock.withLock { requestCount }, 2)
    }

    func testCacheUsesAnonymousKeysAndEvictsLeastRecentlyUsedAudio() async throws {
        let root = temporaryCacheRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = ReadAloudCache(rootURL: root, maxBytes: 8)
        let firstKey = ReadAloudCache.audioKey(for: "Private first passage")
        let secondKey = ReadAloudCache.audioKey(for: "Private second passage")
        let thirdKey = ReadAloudCache.audioKey(for: "Private third passage")

        XCTAssertEqual(firstKey.count, 64)
        XCTAssertFalse(firstKey.contains("Private"))
        await cache.storeAudio(Data([1, 1, 1, 1]), for: firstKey)
        try await Task.sleep(for: .milliseconds(20))
        await cache.storeAudio(Data([2, 2, 2, 2]), for: secondKey)
        _ = await cache.audio(for: firstKey) // first becomes most recently used
        try await Task.sleep(for: .milliseconds(20))
        await cache.storeAudio(Data([3, 3, 3, 3]), for: thirdKey)

        let firstAudio = await cache.audio(for: firstKey)
        let secondAudio = await cache.audio(for: secondKey)
        let thirdAudio = await cache.audio(for: thirdKey)
        let usage = await cache.usageBytes()
        XCTAssertNotNil(firstAudio)
        XCTAssertNil(secondAudio)
        XCTAssertNotNil(thirdAudio)
        XCTAssertLessThanOrEqual(usage, 8)
    }

    func testExpiredAudioIsNotReused() async throws {
        let root = temporaryCacheRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = ReadAloudCache(rootURL: root, maxAge: 0.01)
        let key = ReadAloudCache.audioKey(for: "Short-lived passage")
        await cache.storeAudio(Data([4, 5, 6]), for: key)
        try await Task.sleep(for: .milliseconds(30))

        let expired = await cache.audio(for: key)
        XCTAssertNil(expired)
    }

    private func stubSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    private func temporaryCacheRoot() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("skim-voice-cache-tests-\(UUID().uuidString)",
                                    isDirectory: true)
    }

    private static func response(
        _ request: URLRequest, status: Int, data: Data
    ) -> (HTTPURLResponse, Data) {
        let response = HTTPURLResponse(
            url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
        return (response, data)
    }

    /// URLSession presents upload bodies to URLProtocol as streams even when the
    /// original URLRequest used `httpBody`.
    private static func bodyData(_ request: URLRequest) throws -> Data {
        if let body = request.httpBody { return body }
        let stream = try XCTUnwrap(request.httpBodyStream)
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4_096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count < 0 { throw stream.streamError ?? URLError(.cannotDecodeRawData) }
            if count == 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }
}

private final class StubURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler:
        ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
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
