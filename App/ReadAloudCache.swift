import CryptoKit
import Foundation
import os

/// Persistent, content-addressed storage for generated narration. Each audio
/// identity owns one anonymous directory containing the MP3 and any compatible
/// timing sidecars. Directory modification time is the LRU clock.
actor ReadAloudCache {
    static let shared = ReadAloudCache(rootURL: defaultRootURL())

    static let providerName = "openai"
    static let speechModel = "tts-1"
    static let voice = "alloy"
    static let audioFormat = "mp3"
    static let transcriptionModel = "whisper-1"
    static let defaultMaxBytes = 250 * 1_024 * 1_024
    static let defaultMaxAge: TimeInterval = 30 * 24 * 60 * 60

    private let rootURL: URL
    private let maxBytes: Int
    private let maxAge: TimeInterval
    private let fileManager: FileManager
    private let log = Logger(subsystem: "com.despresj.skim", category: "voice-cache")

    init(
        rootURL: URL,
        maxBytes: Int = ReadAloudCache.defaultMaxBytes,
        maxAge: TimeInterval = ReadAloudCache.defaultMaxAge,
        fileManager: FileManager = .default
    ) {
        self.rootURL = rootURL
        self.maxBytes = max(0, maxBytes)
        self.maxAge = max(0, maxAge)
        self.fileManager = fileManager
    }

    static func audioKey(for text: String) -> String {
        digest([
            "skim-read-aloud-audio-v1",
            "provider=\(providerName)",
            "model=\(speechModel)",
            "voice=\(voice)",
            "format=\(audioFormat)",
            text,
        ].joined(separator: "\u{0}"))
    }

    static func timingKey(for audio: Data) -> String {
        let audioDigest = SHA256.hash(data: audio).map { String(format: "%02x", $0) }.joined()
        return digest([
            "skim-read-aloud-timing-v1",
            "model=\(transcriptionModel)",
            "granularity=word",
            audioDigest,
        ].joined(separator: "\u{0}"))
    }

    func audio(for key: String) -> Data? {
        do {
            let directory = directory(for: key)
            if isExpired(directory) {
                try? fileManager.removeItem(at: directory)
                return nil
            }
            let url = directory.appendingPathComponent("audio.mp3")
            let data = try Data(contentsOf: url, options: [.mappedIfSafe])
            guard !data.isEmpty else {
                try? fileManager.removeItem(at: url)
                return nil
            }
            touch(directory)
            return data
        } catch {
            return nil
        }
    }

    func storeAudio(_ data: Data, for key: String) {
        guard !data.isEmpty else { return }
        do {
            let directory = directory(for: key)
            try prepare(directory)
            try protectedAtomicWrite(data, to: directory.appendingPathComponent("audio.mp3"))
            touch(directory)
            prune()
        } catch {
            log.notice("voice cache: audio write skipped")
        }
    }

    func transcript(forAudioKey audioKey: String, timingKey: String) -> [TranscribedWordTiming]? {
        do {
            let url = timingURL(audioKey: audioKey, timingKey: timingKey)
            let data = try Data(contentsOf: url)
            let transcript = try JSONDecoder().decode([TranscribedWordTiming].self, from: data)
            guard !transcript.isEmpty else {
                try? fileManager.removeItem(at: url)
                return nil
            }
            touch(directory(for: audioKey))
            return transcript
        } catch {
            return nil
        }
    }

    func storeTranscript(
        _ transcript: [TranscribedWordTiming],
        forAudioKey audioKey: String,
        timingKey: String
    ) {
        guard !transcript.isEmpty else { return }
        do {
            let directory = directory(for: audioKey)
            try prepare(directory)
            let data = try JSONEncoder().encode(transcript)
            try protectedAtomicWrite(data, to: timingURL(audioKey: audioKey, timingKey: timingKey))
            touch(directory)
            prune()
        } catch {
            log.notice("voice cache: timing write skipped")
        }
    }

    func usageBytes() -> Int {
        (try? cacheDirectories().reduce(0) { $0 + directorySize($1) }) ?? 0
    }

    func clear() {
        try? fileManager.removeItem(at: rootURL)
        try? prepare(rootURL)
    }

    private static func defaultRootURL(fileManager: FileManager = .default) -> URL {
        let base = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        return base
            .appendingPathComponent("ReadAloud", isDirectory: true)
            .appendingPathComponent("v1", isDirectory: true)
    }

    private static func digest(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func directory(for key: String) -> URL {
        rootURL.appendingPathComponent(key, isDirectory: true)
    }

    private func timingURL(audioKey: String, timingKey: String) -> URL {
        directory(for: audioKey).appendingPathComponent("timing-\(timingKey).json")
    }

    private func prepare(_ directory: URL) throws {
        try fileManager.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var mutableDirectory = directory
        try? mutableDirectory.setResourceValues(values)
    }

    private func protectedAtomicWrite(_ data: Data, to url: URL) throws {
        try data.write(
            to: url,
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var mutableURL = url
        try? mutableURL.setResourceValues(values)
    }

    private func touch(_ url: URL) {
        try? fileManager.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
    }

    private func isExpired(_ url: URL, now: Date = Date()) -> Bool {
        guard let modified = try? url.resourceValues(
            forKeys: [.contentModificationDateKey]).contentModificationDate else { return false }
        return modified < now.addingTimeInterval(-maxAge)
    }

    private func cacheDirectories() throws -> [URL] {
        guard fileManager.fileExists(atPath: rootURL.path) else { return [] }
        return try fileManager.contentsOfDirectory(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles])
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
    }

    private func directorySize(_ directory: URL) -> Int {
        guard let enumerator = fileManager.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]) else { return 0 }
        var total = 0
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(
                forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true else { continue }
            total += values.fileSize ?? 0
        }
        return total
    }

    private func prune(now: Date = Date()) {
        guard var entries = try? cacheDirectories().map({ url -> (URL, Date, Int) in
            let values = try url.resourceValues(forKeys: [.contentModificationDateKey])
            return (url, values.contentModificationDate ?? .distantPast, directorySize(url))
        }) else { return }

        let cutoff = now.addingTimeInterval(-maxAge)
        for entry in entries where entry.1 < cutoff {
            try? fileManager.removeItem(at: entry.0)
        }
        entries.removeAll { $0.1 < cutoff }

        var total = entries.reduce(0) { $0 + $1.2 }
        for entry in entries.sorted(by: { $0.1 < $1.1 }) where total > maxBytes {
            do {
                try fileManager.removeItem(at: entry.0)
                total -= entry.2
            } catch {
                continue
            }
        }
    }
}
