import AVFoundation
import CoreGraphics
import UIKit

/// Renders pasted text into a Skim-native vertical MP4 — a clean reading video, not
/// a screen recording of the app. It reuses the real reading core end to end: the
/// `Tokenizer` for words + rhythm, `Pacing`/`ExportTimeline` for frame timing, and
/// `ORP` + `PivotFitSolver` (via `FrameRenderer`) for the locked, never-clipping
/// pivot word.
///
/// All heavy work runs off the main actor (a nonisolated `static` method), driving
/// an `AVAssetWriter` through a manual, back-pressure-aware frame loop.
enum VideoExporter {
    enum ExportError: LocalizedError {
        case tooFewWords(Int)
        case writerSetupFailed
        case pixelBufferUnavailable
        case appendFailed
        case writerFailed(String)

        var errorDescription: String? {
            switch self {
            case let .tooFewWords(n):
                return "Need at least \(ExportSpec.minimumTokens) words to make a video (got \(n))."
            case .writerSetupFailed:      return "Couldn't start the video writer."
            case .pixelBufferUnavailable: return "Ran out of frame buffers."
            case .appendFailed:           return "A frame failed to encode."
            case let .writerFailed(m):    return "Export failed: \(m)"
            }
        }
    }

    /// Render `text` under `settings` to an MP4 and return its temp-dir URL.
    /// `onProgress` reports 0…1 from a background context — the caller hops to main.
    static func export(
        text: String,
        settings: ExportSettings,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        let tokens = Tokenizer.tokenize(text)
        guard tokens.count >= ExportSpec.minimumTokens else {
            throw ExportError.tooFewWords(tokens.count)
        }

        let timeline = settings.timeline(for: tokens)
        let outW = settings.videoSize.width
        let outH = settings.videoSize.height

        // Fresh temp file; AVAssetWriter refuses to overwrite.
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("Skim-\(Int(Date().timeIntervalSince1970)).mp4")
        try? FileManager.default.removeItem(at: url)

        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else {
            throw ExportError.writerSetupFailed
        }

        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: outW,
            AVVideoHeightKey: outH,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: outW >= 1080 ? 10_000_000 : 6_000_000,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoMaxKeyFrameIntervalKey: settings.videoFps,
                // The export contains static holds. B-frame reordering adds work
                // and latency without improving those frames materially.
                AVVideoAllowFrameReorderingKey: false,
            ],
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        input.expectsMediaDataInRealTime = false

        let bufferAttrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: outW,
            kCVPixelBufferHeightKey as String: outH,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input, sourcePixelBufferAttributes: bufferAttrs)

        guard writer.canAdd(input) else { throw ExportError.writerSetupFailed }
        writer.add(input)
        guard writer.startWriting() else {
            throw ExportError.writerFailed(writer.error?.localizedDescription ?? "unknown")
        }
        writer.startSession(atSourceTime: .zero)
        guard let pool = adaptor.pixelBufferPool else { throw ExportError.pixelBufferUnavailable }

        let renderer = FrameRenderer(
            width: outW, height: outH,
            title: settings.trimmedTitle,
            sourceCredit: settings.sourceCredit.trimmingCharacters(in: .whitespacesAndNewlines),
            endCardText: settings.endCardText,
            showProgressBar: settings.includeProgressBar,
            showWatermark: settings.includeWatermark)

        let totalFrames = max(1, timeline.totalFrames)
        let fps = Int32(timeline.fps)
        let changeFrames = timeline.visualChangeFrames
        // The normal path always has samples (minimum token count + positive WPM).
        // Keep the writer valid if a future caller constructs a zero-duration
        // timeline anyway.
        let sampleFrames = changeFrames.isEmpty ? [0] : changeFrames
        let totalSamples = sampleFrames.count
        let progressStride = max(1, totalSamples / 100)
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        // MP4 samples carry presentation timestamps, so a player holds each sample
        // until the next one. Submit only visual changes instead of allocating and
        // copying the same 8 MB 1080p image for every frame of a word's hold.

        do {
        for (sampleIndex, frame) in sampleFrames.enumerated() {
            try Task.checkCancellation()

            // Render one buffer ahead while the encoder consumes the prior sample.
            let phase = timeline.phase(atFrame: frame)
            let buffer = try makeBuffer(pool: pool)
            autoreleasepool {
                renderInto(buffer, colorSpace: colorSpace,
                           renderer: renderer, phase: phase, tokens: tokens)
            }

            // Back-pressure: yield until the writer can take more, never blocking main.
            while !input.isReadyForMoreMediaData {
                if writer.status == .failed {
                    throw ExportError.writerFailed(writer.error?.localizedDescription ?? "unknown")
                }
                try Task.checkCancellation()
                try await Task.sleep(nanoseconds: 1_000_000)
            }

            let time = CMTime(value: Int64(frame), timescale: fps)
            guard adaptor.append(buffer, withPresentationTime: time) else {
                throw ExportError.appendFailed
            }

            let completed = sampleIndex + 1
            if completed % progressStride == 0 || completed == totalSamples {
                onProgress(Double(completed) / Double(totalSamples))
            }
        }

        // The last sparse sample needs an explicit end time; otherwise AVAssetWriter
        // ends the movie at that sample's timestamp and drops its intended hold.
        writer.endSession(atSourceTime: CMTime(value: Int64(totalFrames), timescale: fps))
        input.markAsFinished()
        await writer.finishWritingAsync()
        if writer.status == .failed {
            throw ExportError.writerFailed(writer.error?.localizedDescription ?? "unknown")
        }
        onProgress(1)
        return url
        } catch {
            // Cancelled or failed mid-render: abort the writer, which discards the
            // partial output file, so no truncated MP4 is ever left behind.
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    /// Draw one frame into a pixel buffer: wrap it in a CG context, flip to UIKit's
    /// top-left origin, and hand off to the shared `FrameRenderer`.
    private static func renderInto(
        _ buffer: CVPixelBuffer,
        colorSpace: CGColorSpace,
        renderer: FrameRenderer,
        phase: ExportPhase,
        tokens: [ReadingToken]
    ) {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return }

        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue
            | CGBitmapInfo.byteOrder32Little.rawValue
        guard let ctx = CGContext(
            data: base,
            width: CVPixelBufferGetWidth(buffer),
            height: CVPixelBufferGetHeight(buffer),
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else { return }

        ctx.translateBy(x: 0, y: CGFloat(CVPixelBufferGetHeight(buffer)))
        ctx.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(ctx)
        renderer.drawContents(
            phase: phase,
            word: phase.wordText(tokens: tokens),
            progress: phase.readingProgress(tokenCount: tokens.count))
        UIGraphicsPopContext()
    }

    private static func makeBuffer(pool: CVPixelBufferPool) throws -> CVPixelBuffer {
        var out: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &out) == kCVReturnSuccess,
              let buffer = out else {
            throw ExportError.pixelBufferUnavailable
        }
        return buffer
    }
}

extension AVAssetWriter {
    /// `finishWriting`'s completion handler wrapped for `await`.
    func finishWritingAsync() async {
        await withCheckedContinuation { continuation in
            self.finishWriting { continuation.resume() }
        }
    }
}
