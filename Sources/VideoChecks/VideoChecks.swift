@preconcurrency import AVFoundation
import CoreMedia
import Foundation
import SkimCore
import SkimVideo

@main
enum VideoChecks {
    static func main() async {
        var failures: [String] = []

        func expect(_ condition: Bool, _ message: String) {
            if condition {
                print("  ✓ \(message)")
            } else {
                print("  ✗ \(message)")
                failures.append(message)
            }
        }

        print("VideoExportOptions")
        let defaults = VideoExportOptions()
        expect(defaults.width == ExportSpec.width, "width defaults to iPhone video contract")
        expect(defaults.height == ExportSpec.height, "height defaults to iPhone video contract")
        expect(defaults.fps == ExportSpec.fps, "fps defaults to 30")
        expect(defaults.wpm == SpeedBand.cruise.wpm, "speed defaults to Cruise")

        do {
            try VideoExportOptions(wpm: 425).validate()
            expect(true, "valid speed detent passes")
        } catch {
            expect(false, "valid speed detent passes")
        }
        do {
            try VideoExportOptions(wpm: 410).validate()
            expect(false, "off-grid speed is rejected")
        } catch VideoExportError.invalidWPM(410) {
            expect(true, "off-grid speed is rejected")
        } catch {
            expect(false, "off-grid speed is rejected")
        }

        print("VideoExporter")
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SkimVideoChecks-\(UUID().uuidString)", isDirectory: true)
        let output = directory.appendingPathComponent("fixture.mp4")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let markdown = "# Demo\n\nSkim renders **Markdown** with exact video cadence."
        let tokens = Tokenizer.tokenize(markdown)
        var options = VideoExportOptions(wpm: 1000)
        options.includeTitleCard = false
        options.includeEndCard = false
        let timeline = options.timeline(for: tokens)

        do {
            let result = try await VideoExporter.export(
                text: markdown,
                options: options,
                to: output
            )
            expect(FileManager.default.fileExists(atPath: output.path), "writes an MP4")
            expect(result.tokenCount == tokens.count, "reports tokenizer word count")
            expect(abs(result.duration - timeline.totalDuration) < 1e-9,
                   "reports the canonical timeline duration")

            let asset = AVURLAsset(url: output)
            let duration = try await asset.load(.duration).seconds
            expect(abs(duration - timeline.totalDuration) <= 1 / Double(options.fps) + 0.001,
                   "asset duration is within one frame of ExportTimeline")

            let videoTracks = try await asset.loadTracks(withMediaType: .video)
            let audioTracks = try await asset.loadTracks(withMediaType: .audio)
            expect(videoTracks.count == 1, "contains one video track")
            expect(audioTracks.isEmpty, "contains no audio track")
            if let track = videoTracks.first {
                let naturalSize = try await track.load(.naturalSize)
                let transform = try await track.load(.preferredTransform)
                let displayRect = CGRect(origin: .zero, size: naturalSize)
                    .applying(transform).standardized
                expect(Int(displayRect.width.rounded()) == options.width,
                       "video width is 1080")
                expect(Int(displayRect.height.rounded()) == options.height,
                       "video height is 1920")
                let descriptions = try await track.load(.formatDescriptions)
                let isH264 = descriptions.contains {
                    CMFormatDescriptionGetMediaSubType($0) == kCMVideoCodecType_H264
                }
                expect(isH264, "video codec is H.264")
            }

            do {
                _ = try await VideoExporter.export(text: markdown, options: options, to: output)
                expect(false, "refuses an existing destination by default")
            } catch VideoExportError.destinationExists {
                expect(true, "refuses an existing destination by default")
            }
            _ = try await VideoExporter.export(
                text: markdown,
                options: options,
                to: output,
                overwrite: true
            )
            expect(FileManager.default.fileExists(atPath: output.path),
                   "--force replacement leaves a complete output")
        } catch {
            expect(false, "exports and inspects the fixture: \(error.localizedDescription)")
        }

        do {
            _ = try await VideoExporter.export(
                text: "too short",
                options: options,
                to: directory.appendingPathComponent("short.mp4")
            )
            expect(false, "rejects fewer than five words")
        } catch VideoExportError.tooFewWords(2) {
            expect(true, "rejects fewer than five words")
        } catch {
            expect(false, "rejects fewer than five words")
        }

        let cancelledOutput = directory.appendingPathComponent("cancelled.mp4")
        let longText = Array(repeating: "cancel", count: 300).joined(separator: " ")
        let cancellationTask = Task {
            try await VideoExporter.export(
                text: longText,
                options: options,
                to: cancelledOutput
            )
        }
        try? await Task.sleep(for: .milliseconds(10))
        cancellationTask.cancel()
        do {
            _ = try await cancellationTask.value
            expect(false, "cancellation stops an active export")
        } catch is CancellationError {
            expect(true, "cancellation stops an active export")
        } catch {
            expect(false, "cancellation stops an active export")
        }
        expect(!FileManager.default.fileExists(atPath: cancelledOutput.path),
               "cancellation leaves no final output")

        let partials = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        ))?.filter { $0.lastPathComponent.contains(".partial.mp4") } ?? []
        expect(partials.isEmpty, "leaves no partial files")

        if failures.isEmpty {
            print("\nAll video checks passed ✅")
        } else {
            print("\n\(failures.count) video check(s) failed")
            Foundation.exit(1)
        }
    }
}
