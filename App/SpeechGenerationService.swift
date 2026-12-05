import Foundation
import os

enum SpeechGenerationError: Error, Equatable {
    case notConfigured
    case invalidCredentials
    case rateLimited(retryAfter: TimeInterval?)
    case connectivity
    case server(status: Int)
    case emptyAudio

    var userMessage: String {
        switch self {
        case .notConfigured:
            return "Audio generation is not configured. Add the Skim speech proxy URL."
        case .invalidCredentials:
            return "The speech service could not authorize this request."
        case .rateLimited:
            return "The speech service is rate-limited. Your completed audio parts are safe."
        case .connectivity:
            return "Audio generation lost its network connection. Resume when you’re online."
        case .server:
            return "The speech service could not generate this audio part."
        case .emptyAudio:
            return "The speech service returned an empty audio part."
        }
    }
}

/// One API result, bounded to one semantic text chunk. The complete audiobook is
/// never represented as one in-memory value.
struct GeneratedAudio: Sendable {
    var data: Data
    var fileExtension: String
    /// Tests and non-OpenAI implementations may supply a known duration. The
    /// OpenAI transports leave this nil and AVFoundation measures the saved file.
    var suggestedDuration: Double?

    init(data: Data, fileExtension: String = "aac", suggestedDuration: Double? = nil) {
        self.data = data
        self.fileExtension = fileExtension
        self.suggestedDuration = suggestedDuration
    }
}

protocol SpeechGenerationService: Sendable {
    func generateSpeech(
        text: String,
        voice: VoiceConfiguration
    ) async throws -> GeneratedAudio
}

/// Production transport. This URL is controlled by the Skim deployment and the
/// proxy owns the OpenAI credential; no OpenAI secret appears in the app request
/// or binary. The request body deliberately mirrors the upstream Speech API so
/// the minimal backend can validate then forward it without inventing another
/// document/audio domain.
final class ProxySpeechGenerationService: SpeechGenerationService, @unchecked Sendable {
    private let endpoint: URL
    private let session: URLSession

    init(endpoint: URL, session: URLSession = .shared) {
        self.endpoint = endpoint
        self.session = session
    }

    func generateSpeech(text: String, voice: VoiceConfiguration) async throws -> GeneratedAudio {
        try await SpeechHTTPTransport.generate(
            endpoint: endpoint,
            apiKey: nil,
            text: text,
            voice: voice,
            session: session)
    }
}

/// Local-development-only BYOK path. The key is resolved from the existing iOS
/// Keychain store at request time and is never embedded in build settings,
/// source, Info.plist, UserDefaults, or logs.
final class DeveloperOpenAISpeechGenerationService: SpeechGenerationService, @unchecked Sendable {
    private let endpoint = URL(string: "https://api.openai.com/v1/audio/speech")!
    private let keyStore: any APIKeyStore
    private let session: URLSession

    init(keyStore: any APIKeyStore, session: URLSession = .shared) {
        self.keyStore = keyStore
        self.session = session
    }

    func generateSpeech(text: String, voice: VoiceConfiguration) async throws -> GeneratedAudio {
        guard let key = try? keyStore.loadOpenAIKey(), !key.isEmpty else {
            throw SpeechGenerationError.notConfigured
        }
        return try await SpeechHTTPTransport.generate(
            endpoint: endpoint,
            apiKey: key,
            text: text,
            voice: voice,
            session: session)
    }
}

struct UnavailableSpeechGenerationService: SpeechGenerationService {
    func generateSpeech(text: String, voice: VoiceConfiguration) async throws -> GeneratedAudio {
        throw SpeechGenerationError.notConfigured
    }
}

@MainActor
enum DocumentSpeechServiceFactory {
    /// `SKIM_SPEECH_PROXY_URL` can be an Xcode scheme environment value for local
    /// testing or `SkimSpeechProxyURL` can be injected by release configuration.
    /// Neither value is an OpenAI credential.
    static func make(keyStore: any APIKeyStore) -> any SpeechGenerationService {
        if let endpoint = proxyEndpoint {
            return ProxySpeechGenerationService(endpoint: endpoint)
        }
#if DEBUG
        return DeveloperOpenAISpeechGenerationService(keyStore: keyStore)
#else
        return UnavailableSpeechGenerationService()
#endif
    }

    /// Whether this build can generate document audio at all: a configured
    /// HTTPS proxy, or the Debug-only BYOK fallback. A Release build without a
    /// proxy cannot, so the library hides "Generate Audio" rather than offering
    /// a control that can only fail. Already-generated audio stays playable.
    static var canGenerate: Bool {
#if DEBUG
        return true
#else
        return proxyEndpoint != nil
#endif
    }

    private static var proxyEndpoint: URL? {
        let environmentURL = ProcessInfo.processInfo.environment["SKIM_SPEECH_PROXY_URL"]
        let bundleURL = Bundle.main.object(forInfoDictionaryKey: "SkimSpeechProxyURL") as? String
        guard let raw = [environmentURL, bundleURL]
            .compactMap({ $0?.trimmingCharacters(in: .whitespacesAndNewlines) })
            .first(where: { !$0.isEmpty && !$0.hasPrefix("$(") }),
              let endpoint = URL(string: raw),
              endpoint.scheme?.lowercased() == "https" else { return nil }
        return endpoint
    }
}

private enum SpeechHTTPTransport {
    private struct RequestBody: Encodable {
        var model: String
        var input: String
        var voice: String
        var instructions: String
        var responseFormat: String

        enum CodingKeys: String, CodingKey {
            case model, input, voice, instructions
            case responseFormat = "response_format"
        }
    }

    static func generate(
        endpoint: URL,
        apiKey: String?,
        text: String,
        voice: VoiceConfiguration,
        session: URLSession
    ) async throws -> GeneratedAudio {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 180
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("audio/aac", forHTTPHeaderField: "Accept")
        if let apiKey { request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization") }
        request.httpBody = try JSONEncoder().encode(RequestBody(
            model: voice.model,
            input: text,
            voice: voice.voice,
            instructions: voice.instructions,
            responseFormat: voice.format))

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw SpeechGenerationError.connectivity
        }
        guard let http = response as? HTTPURLResponse else {
            throw SpeechGenerationError.connectivity
        }
        switch http.statusCode {
        case 200..<300:
            guard !data.isEmpty else { throw SpeechGenerationError.emptyAudio }
            return GeneratedAudio(data: data, fileExtension: voice.format)
        case 401, 403:
            throw SpeechGenerationError.invalidCredentials
        case 429:
            throw SpeechGenerationError.rateLimited(
                retryAfter: http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init))
        default:
            throw SpeechGenerationError.server(status: http.statusCode)
        }
    }
}
