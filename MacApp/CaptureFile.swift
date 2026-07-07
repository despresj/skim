import Foundation

/// The capture goodie's disk half: append one flicked-out sentence to a plain
/// Markdown file. Plain text on purpose — durable, greppable, versionable,
/// Obsidian-ready — so a read leaves an artifact without a database, a cloud,
/// or a review chore. Default lives in Documents; point `skim.captureFile` at
/// a vault note to capture straight into a second brain.
enum CaptureFile {
    static let defaultsKey = "skim.captureFile"

    static var url: URL {
        if let custom = UserDefaults.standard.string(forKey: defaultsKey), !custom.isEmpty {
            return URL(fileURLWithPath: (custom as NSString).expandingTildeInPath)
        }
        return FileManager.default
            .urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Skim Captures.md")
    }

    /// Append `- "sentence" — *source*, YYYY-MM-DD` to the captures file,
    /// creating it (with a small header) on first use.
    static func append(sentence: String, sourceTitle: String, date: Date = Date()) throws {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")

        let line = "- \"\(sentence)\" — *\(sourceTitle)*, \(formatter.string(from: date))\n"
        let target = url

        if !FileManager.default.fileExists(atPath: target.path) {
            let header = "# Skim Captures\n\nSentences flicked out of reads, newest last.\n\n"
            try (header + line).write(to: target, atomically: true, encoding: .utf8)
            return
        }

        let handle = try FileHandle(forWritingTo: target)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(line.utf8))
    }
}
