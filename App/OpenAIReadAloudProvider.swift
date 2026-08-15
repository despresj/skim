import Foundation
import os

enum ReadAloudError: Error, Equatable {
    case invalidKey
    case rateLimit
    case network
    case apiError
    case emptyAudio
    case playback

    var userMessage: String {
        switch self {
        case .invalidKey: return "That API key did not work."
        case .rateLimit: return "OpenAI is busy or the key has reached its limit."
        case .network: return "Voice could not connect. Try again."
        case .apiError: return "Voice is unavailable right now."
        case .emptyAudio: return "OpenAI returned no voice audio."
        case .playback: return "Voice playback stopped. Try again."
        }
    }
}

struct PreparedReadAloudChunk: Sendable {
    let tokenRange: Range<Int>
    let audio: Data
    let transcript: [TranscribedWordTiming]
}

/// Small transport seam so the shipping OpenAI client and deterministic UI
/// fixture can exercise the exact same playback/tracker loop. Production only
/// ever injects `OpenAIReadAloudProvider`; the fixture is compiled in DEBUG.
protocol ReadAloudProviding: Sendable {
    func prepare(tokens: [ReadingToken], from startIndex: Int, apiKey: String) async throws
        -> PreparedReadAloudChunk
}

/// OpenAI speech transport for the paused reader. Narration is generated in
/// sentence-bounded chunks so the next chunk can be prepared while the current
/// one plays. The generated audio is transcribed once with word timestamps;
/// those measured times drive Skim's canonical token tracker.
final class OpenAIReadAloudProvider: ReadAloudProviding, Sendable {
    private let speechEndpoint = URL(string: "https://api.openai.com/v1/audio/speech")!
    private let transcriptionEndpoint = URL(string: "https://api.openai.com/v1/audio/transcriptions")!
    private let session: URLSession
    private let cache: ReadAloudCache?
    private let preparationCoordinator = ReadAloudPreparationCoordinator()
    private let timingCoordinator = ReadAloudTimingCoordinator()
    private let log = Logger(subsystem: "com.despresj.skim", category: "read-aloud")

    init(session: URLSession = .shared, cache: ReadAloudCache? = .shared) {
        self.session = session
        self.cache = cache
    }

    func prepare(tokens: [ReadingToken], from startIndex: Int, apiKey: String) async throws
        -> PreparedReadAloudChunk {
        guard let range = ReadAloudChunking.range(containing: startIndex, tokens: tokens) else {
            throw ReadAloudError.emptyAudio
        }
        let text = ReadingContext.fullText(Array(tokens[range]))
        let audioKey = ReadAloudCache.audioKey(for: text)

        return try await preparationCoordinator.value(for: audioKey) { [self] in
            try await prepareChunk(
                range: range, text: text, audioKey: audioKey, apiKey: apiKey)
        }
    }

    private func prepareChunk(
        range: Range<Int>,
        text: String,
        audioKey: String,
        apiKey: String
    ) async throws -> PreparedReadAloudChunk {
        let cachedAudio = await cache?.audio(for: audioKey)
        let audio: Data
        if let cachedAudio {
            audio = cachedAudio
        } else {
            audio = try await synthesize(text: text, apiKey: apiKey)
            await cache?.storeAudio(audio, for: audioKey)
        }

        let timingKey = ReadAloudCache.timingKey(for: audio)
        if let transcript = await cache?.transcript(
            forAudioKey: audioKey, timingKey: timingKey) {
            return PreparedReadAloudChunk(
                tokenRange: range, audio: audio, transcript: transcript)
        }

        // A cached MP3 should start instantly even if its optional alignment
        // sidecar is absent or corrupt. Retry that sidecar in the background;
        // this play uses SpeechTiming's duration fallback and the next one gets
        // measured word cues. A freshly generated MP3 still waits once so its
        // first play can track accurately.
        if cachedAudio != nil {
            await timingCoordinator.begin(for: timingKey) { [self] in
                do {
                    let transcript = try await transcribe(audio: audio, apiKey: apiKey)
                    await cache?.storeTranscript(
                        transcript, forAudioKey: audioKey, timingKey: timingKey)
                } catch {
                    log.notice("read aloud: cached audio timing retry unavailable")
                }
            }
            return PreparedReadAloudChunk(tokenRange: range, audio: audio, transcript: [])
        }

        // Alignment is best-effort. Speech playback still succeeds when a
        // timestamp transcription is temporarily unavailable; `SpeechTiming`
        // will distribute the audio's measured duration across the source words.
        let timestamps: [TranscribedWordTiming]
        do {
            timestamps = try await transcribe(audio: audio, apiKey: apiKey)
            await cache?.storeTranscript(
                timestamps, forAudioKey: audioKey, timingKey: timingKey)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            log.notice("read aloud: timestamp alignment unavailable; using duration fallback")
            timestamps = []
        }
        return PreparedReadAloudChunk(tokenRange: range, audio: audio, transcript: timestamps)
    }

    private func synthesize(text: String, apiKey: String) async throws -> Data {
        var request = URLRequest(url: speechEndpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(SpeechRequest(
            model: ReadAloudCache.speechModel,
            input: text,
            voice: ReadAloudCache.voice,
            responseFormat: ReadAloudCache.audioFormat))

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ReadAloudError.network
        }
        try validate(response: response, data: data)
        guard !data.isEmpty else { throw ReadAloudError.emptyAudio }
        return data
    }

    private func transcribe(audio: Data, apiKey: String) async throws -> [TranscribedWordTiming] {
        let boundary = "skim-\(UUID().uuidString)"
        var request = URLRequest(url: transcriptionEndpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = multipartBody(boundary: boundary, audio: audio)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ReadAloudError.network
        }
        try validate(response: response, data: data)
        guard let decoded = try? JSONDecoder().decode(TimestampTranscript.self, from: data) else {
            throw ReadAloudError.apiError
        }
        return (decoded.words ?? []).map {
            TranscribedWordTiming(word: $0.word, start: $0.start, end: $0.end)
        }
    }

    private func validate(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { throw ReadAloudError.network }
        switch http.statusCode {
        case 200..<300: return
        case 401, 403: throw ReadAloudError.invalidKey
        case 429: throw ReadAloudError.rateLimit
        default:
            log.error("read aloud: OpenAI HTTP \(http.statusCode, privacy: .public), bytes=\(data.count, privacy: .public)")
            throw ReadAloudError.apiError
        }
    }

    private func multipartBody(boundary: String, audio: Data) -> Data {
        var body = Data()
        func append(_ string: String) { body.append(contentsOf: string.utf8) }
        func field(_ name: String, _ value: String) {
            append("--\(boundary)\r\n")
            append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n")
            append("\(value)\r\n")
        }
        field("model", ReadAloudCache.transcriptionModel)
        field("response_format", "verbose_json")
        field("timestamp_granularities[]", "word")
        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"file\"; filename=\"speech.mp3\"\r\n")
        append("Content-Type: audio/mpeg\r\n\r\n")
        body.append(audio)
        append("\r\n--\(boundary)--\r\n")
        return body
    }

}

private actor ReadAloudPreparationCoordinator {
    private var inFlight: [String: Task<PreparedReadAloudChunk, Error>] = [:]

    func value(
        for key: String,
        operation: @escaping @Sendable () async throws -> PreparedReadAloudChunk
    ) async throws -> PreparedReadAloudChunk {
        if let existing = inFlight[key] { return try await existing.value }
        let task = Task { try await operation() }
        inFlight[key] = task
        defer { inFlight[key] = nil }
        return try await task.value
    }
}

private actor ReadAloudTimingCoordinator {
    private var inFlight: [String: Task<Void, Never>] = [:]

    func begin(for key: String, operation: @escaping @Sendable () async -> Void) {
        guard inFlight[key] == nil else { return }
        let task = Task { await operation() }
        inFlight[key] = task
        Task {
            await task.value
            inFlight[key] = nil
        }
    }
}

private struct SpeechRequest: Encodable {
    let model: String
    let input: String
    let voice: String
    let responseFormat: String

    enum CodingKeys: String, CodingKey {
        case model, input, voice
        case responseFormat = "response_format"
    }
}

private struct TimestampTranscript: Decodable {
    struct Word: Decodable {
        let word: String
        let start: Double
        let end: Double
    }
    let words: [Word]?
}
