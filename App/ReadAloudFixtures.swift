#if DEBUG
import Foundation

/// Deterministic narration used only by the simulator UI check. It produces a
/// quiet WAV plus measured word cues, then hands both through the same
/// `AVAudioPlayer` and `SpeechTiming` path as OpenAI audio.
final class FixtureReadAloudProvider: ReadAloudProviding, Sendable {
    // Long enough that XCUI's accessibility polling cannot skip an intermediate
    // word even on a busy simulator.
    private let secondsPerWord: Double
    private let maxCharacters: Int

    init(
        secondsPerWord: Double = 1.5,
        maxCharacters: Int = ReadAloudChunking.defaultMaxCharacters
    ) {
        self.secondsPerWord = max(0.05, secondsPerWord)
        self.maxCharacters = max(1, maxCharacters)
    }

    func prepare(tokens: [ReadingToken], from startIndex: Int, apiKey: String) async throws
        -> PreparedReadAloudChunk {
        guard let range = ReadAloudChunking.range(
            containing: startIndex, tokens: tokens, maxCharacters: maxCharacters)
        else { throw ReadAloudError.emptyAudio }
        let transcript = tokens[range].enumerated().map { offset, token in
            let start = Double(offset) * secondsPerWord
            return TranscribedWordTiming(
                word: token.text,
                start: start,
                end: start + secondsPerWord * 0.82)
        }
        let duration = Double(range.count) * secondsPerWord + 0.1
        return PreparedReadAloudChunk(
            tokenRange: range,
            audio: Self.wav(duration: duration),
            transcript: transcript)
    }

    /// 16-bit mono PCM. A very low sine tone keeps Core Audio's clock running
    /// reliably without making simulator verification distracting.
    private static func wav(duration: Double) -> Data {
        let sampleRate: UInt32 = 8_000
        let sampleCount = max(1, Int(Double(sampleRate) * duration))
        let dataSize = UInt32(sampleCount * MemoryLayout<Int16>.size)
        var data = Data()

        func appendASCII(_ value: String) { data.append(contentsOf: value.utf8) }
        func appendLE<T: FixedWidthInteger>(_ value: T) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
        }

        appendASCII("RIFF")
        appendLE(UInt32(36) + dataSize)
        appendASCII("WAVEfmt ")
        appendLE(UInt32(16))               // PCM format chunk size
        appendLE(UInt16(1))                // linear PCM
        appendLE(UInt16(1))                // mono
        appendLE(sampleRate)
        appendLE(sampleRate * 2)            // byte rate
        appendLE(UInt16(2))                 // block alignment
        appendLE(UInt16(16))                // bits per sample
        appendASCII("data")
        appendLE(dataSize)

        for i in 0..<sampleCount {
            let phase = 2 * Double.pi * 220 * Double(i) / Double(sampleRate)
            appendLE(Int16(sin(phase) * 180))
        }
        return data
    }
}

/// Isolated from the real Keychain so UI verification can prove both sides of
/// the conditional menu without reading, replacing, or persisting a user key.
final class FixtureAPIKeyStore: APIKeyStore {
    private var key: String?

    init(hasKey: Bool) { key = hasKey ? "fixture-key" : nil }

    func saveOpenAIKey(_ key: String) throws { self.key = key }
    func loadOpenAIKey() throws -> String? { key }
    func deleteOpenAIKey() throws { key = nil }
    func hasOpenAIKey() -> Bool { key != nil }
    func maskedKey() -> String? { key.map { _ in "sk-••••fixture" } }
}
#endif
