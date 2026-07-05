import ArgumentParser
import Darwin
import Dispatch
import Foundation
import SkimCore
import SkimVideo

@main
struct SkimVideoCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "skim-video",
        abstract: "Render Markdown or plain text as a Skim-paced iPhone video.",
        version: "0.1.0"
    )

    @Argument(help: "UTF-8 Markdown/text file. Omit or pass '-' to read stdin.")
    var input: String?

    @Option(name: [.short, .long], help: "Destination MP4 file.")
    var output: String

    @Option(help: "Reading speed in 25-WPM steps from 300 through 1000.")
    var wpm = SpeedBand.cruise.wpm

    @Option(help: "Optional title-card heading.")
    var title = ""

    @Option(name: .long, help: "Optional title-card source line.")
    var sourceCredit = ""

    @Flag(name: .long, help: "Suppress the title card even when --title is set.")
    var noTitleCard = false

    @Flag(name: .long, help: "Suppress the closing card.")
    var noEndCard = false

    @Option(name: .long, help: "Closing-card copy; literal \\n inserts a line break.")
    var endCardText = VideoExportOptions.defaultEndCardText

    @Flag(name: .long, help: "Hide the reading progress bar.")
    var noProgressBar = false

    @Flag(name: .long, help: "Hide SKIM branding.")
    var noWatermark = false

    @Flag(name: [.short, .long], help: "Atomically replace an existing output.")
    var force = false

    @Flag(name: [.short, .long], help: "Suppress progress and success output.")
    var quiet = false

    mutating func run() async throws {
        let text = try readInput()
        let destination = URL(
            fileURLWithPath: (output as NSString).expandingTildeInPath,
            relativeTo: URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        ).standardizedFileURL
        let options = VideoExportOptions(
            wpm: wpm,
            title: title,
            sourceCredit: sourceCredit,
            endCardText: endCardText.replacingOccurrences(of: "\\n", with: "\n"),
            includeTitleCard: !noTitleCard,
            includeEndCard: !noEndCard,
            includeProgressBar: !noProgressBar,
            includeWatermark: !noWatermark
        )
        do {
            try options.validate()
        } catch {
            throw ValidationError(error.localizedDescription)
        }

        let reporter = ProgressReporter(enabled: !quiet)
        let shouldOverwrite = force
        signal(SIGINT, SIG_IGN)
        let exportTask = Task {
            try await VideoExporter.export(
                text: text,
                options: options,
                to: destination,
                overwrite: shouldOverwrite,
                onProgress: { reporter.update($0) }
            )
        }
        let interrupt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global())
        interrupt.setEventHandler { exportTask.cancel() }
        interrupt.resume()
        defer { interrupt.cancel() }

        do {
            let result = try await exportTask.value
            reporter.finish()
            if !quiet {
                print(result.url.path)
            }
        } catch is CancellationError {
            reporter.finish()
            throw ExitCode(130)
        } catch {
            reporter.finish()
            throw error
        }
    }

    private func readInput() throws -> String {
        if let input, input != "-" {
            let path = (input as NSString).expandingTildeInPath
            do {
                return try String(contentsOfFile: path, encoding: .utf8)
            } catch {
                throw ValidationError("Could not read UTF-8 input at \(path): \(error.localizedDescription)")
            }
        }

        guard isatty(STDIN_FILENO) == 0 else {
            throw ValidationError("Provide an input file or pipe Markdown/text on stdin.")
        }
        let data = FileHandle.standardInput.readDataToEndOfFile()
        guard let text = String(data: data, encoding: .utf8) else {
            throw ValidationError("Standard input is not valid UTF-8.")
        }
        return text
    }
}

private final class ProgressReporter: @unchecked Sendable {
    private let lock = NSLock()
    private let enabled: Bool
    private let terminal: Bool
    private var lastPercent = -1
    private var emitted = false

    init(enabled: Bool) {
        self.enabled = enabled
        self.terminal = isatty(STDERR_FILENO) != 0
    }

    func update(_ progress: Double) {
        guard enabled else { return }
        let percent = min(100, max(0, Int((progress * 100).rounded())))
        lock.lock()
        defer { lock.unlock() }
        guard percent != lastPercent else { return }
        if terminal || percent == 100 || percent == 0 || percent - lastPercent >= 10 {
            let line = terminal ? "\rRendering \(percent)%" : "Rendering \(percent)%\n"
            FileHandle.standardError.write(Data(line.utf8))
            emitted = true
            lastPercent = percent
        }
    }

    func finish() {
        guard enabled else { return }
        lock.lock()
        defer { lock.unlock() }
        if terminal && emitted { FileHandle.standardError.write(Data("\n".utf8)) }
        emitted = false
    }
}
