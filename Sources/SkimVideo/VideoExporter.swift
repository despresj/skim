@preconcurrency import AVFoundation
import CoreGraphics
import CoreVideo
import Foundation
#if SWIFT_PACKAGE
import SkimCore
#endif

public enum VideoExportError: LocalizedError, Sendable, Equatable {
    case invalidDimensions(Int, Int)
    case invalidFPS(Int)
    case invalidWPM(Int)
    case tooFewWords(Int)
    case invalidDestination
    case destinationExists(String)
    case destinationDirectoryUnavailable(String)
    case writerSetupFailed
    case pixelBufferUnavailable
    case renderContextFailed
    case appendFailed
    case writerFailed(String)

    public var errorDescription: String? {
        switch self {
        case let .invalidDimensions(width, height):
            return "Video dimensions must be positive (got \(width)x\(height))."
        case let .invalidFPS(fps):
            return "Video FPS must be positive (got \(fps))."
        case let .invalidWPM(wpm):
            return "WPM must be a 25-WPM step from \(SpeedBand.minWPM) through \(SpeedBand.maxWPM) (got \(wpm))."
        case let .tooFewWords(count):
            return "Need at least \(ExportSpec.minimumTokens) words to make a video (got \(count))."
        case .invalidDestination:
            return "The output must be a local file URL."
        case let .destinationExists(path):
            return "Output already exists: \(path) (pass --force to replace it)."
        case let .destinationDirectoryUnavailable(path):
            return "Output directory does not exist or is not writable: \(path)"
        case .writerSetupFailed:
            return "Couldn't start the video writer."
        case .pixelBufferUnavailable:
            return "Ran out of frame buffers."
        case .renderContextFailed:
            return "Couldn't create a frame drawing context."
        case .appendFailed:
            return "A frame failed to encode."
        case let .writerFailed(message):
            return "Video export failed: \(message)"
        }
    }
}

public struct VideoExportResult: Sendable, Equatable {
    public let url: URL
    public let tokenCount: Int
    public let duration: Double

    public init(url: URL, tokenCount: Int, duration: Double) {
        self.url = url
        self.tokenCount = tokenCount
        self.duration = duration
    }
}

/// Shared Apple-platform MP4 exporter used by both the iPhone app and CLI.
public enum VideoExporter {
    public static func export(
        text: String,
        options: VideoExportOptions,
        to destination: URL,
        overwrite: Bool = false,
        onProgress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> VideoExportResult {
        try options.validate()
        guard destination.isFileURL else { throw VideoExportError.invalidDestination }

        let tokens = Tokenizer.tokenize(text)
        guard tokens.count >= ExportSpec.minimumTokens else {
            throw VideoExportError.tooFewWords(tokens.count)
        }

        let fileManager = FileManager.default
        let destination = destination.standardizedFileURL
        let directory = destination.deletingLastPathComponent()
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: directory.path, isDirectory: &isDirectory),
              isDirectory.boolValue,
              fileManager.isWritableFile(atPath: directory.path) else {
            throw VideoExportError.destinationDirectoryUnavailable(directory.path)
        }
        let destinationExists = fileManager.fileExists(atPath: destination.path)
        if destinationExists && !overwrite {
            throw VideoExportError.destinationExists(destination.path)
        }

        let partial = directory.appendingPathComponent(
            ".\(destination.lastPathComponent).\(UUID().uuidString).partial.mp4"
        )
        let timeline = options.timeline(for: tokens)

        guard let writer = try? AVAssetWriter(outputURL: partial, fileType: .mp4) else {
            throw VideoExportError.writerSetupFailed
        }
        var installedOutput = false
        defer {
            if !installedOutput {
                if writer.status == .writing { writer.cancelWriting() }
                try? fileManager.removeItem(at: partial)
            }
        }

        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: options.width,
            AVVideoHeightKey: options.height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: options.width >= 1080 ? 10_000_000 : 6_000_000,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoMaxKeyFrameIntervalKey: options.fps,
                AVVideoAllowFrameReorderingKey: false,
            ],
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        input.expectsMediaDataInRealTime = false

        let bufferAttributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: options.width,
            kCVPixelBufferHeightKey as String: options.height,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: bufferAttributes
        )

        guard writer.canAdd(input) else { throw VideoExportError.writerSetupFailed }
        writer.add(input)
        guard writer.startWriting() else {
            throw VideoExportError.writerFailed(writer.error?.localizedDescription ?? "unknown")
        }
        writer.startSession(atSourceTime: .zero)
        guard let pool = adaptor.pixelBufferPool else {
            writer.cancelWriting()
            try? fileManager.removeItem(at: partial)
            throw VideoExportError.pixelBufferUnavailable
        }

        let renderer = FrameRenderer(
            width: options.width,
            height: options.height,
            title: options.trimmedTitle,
            sourceCredit: options.trimmedSourceCredit,
            endCardText: options.endCardText,
            showProgressBar: options.includeProgressBar,
            showWatermark: options.includeWatermark
        )
        let totalFrames = max(1, timeline.totalFrames)
        let fps = Int32(timeline.fps)
        let changeFrames = timeline.visualChangeFrames
        let sampleFrames = changeFrames.isEmpty ? [0] : changeFrames
        let totalSamples = sampleFrames.count
        let progressStride = max(1, totalSamples / 100)
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        do {
            for (sampleIndex, frame) in sampleFrames.enumerated() {
                try Task.checkCancellation()
                let phase = timeline.phase(atFrame: frame)
                let buffer = try makeBuffer(pool: pool)
                guard render(
                    buffer: buffer,
                    colorSpace: colorSpace,
                    renderer: renderer,
                    phase: phase,
                    tokens: tokens
                ) else {
                    throw VideoExportError.renderContextFailed
                }

                while !input.isReadyForMoreMediaData {
                    if writer.status == .failed {
                        throw VideoExportError.writerFailed(
                            writer.error?.localizedDescription ?? "unknown"
                        )
                    }
                    try Task.checkCancellation()
                    try await Task.sleep(for: .milliseconds(1))
                }

                let time = CMTime(value: Int64(frame), timescale: fps)
                guard adaptor.append(buffer, withPresentationTime: time) else {
                    throw VideoExportError.appendFailed
                }

                let completed = sampleIndex + 1
                if completed % progressStride == 0 || completed == totalSamples {
                    onProgress(Double(completed) / Double(totalSamples))
                }
            }

            writer.endSession(atSourceTime: CMTime(value: Int64(totalFrames), timescale: fps))
            input.markAsFinished()
            await writer.finishWritingAsync()
            guard writer.status == .completed else {
                throw VideoExportError.writerFailed(
                    writer.error?.localizedDescription ?? "unknown"
                )
            }
            try Task.checkCancellation()

            if fileManager.fileExists(atPath: destination.path) {
                guard overwrite else { throw VideoExportError.destinationExists(destination.path) }
                _ = try fileManager.replaceItemAt(destination, withItemAt: partial)
            } else {
                try fileManager.moveItem(at: partial, to: destination)
            }
            installedOutput = true
            onProgress(1)
            return VideoExportResult(
                url: destination,
                tokenCount: tokens.count,
                duration: timeline.totalDuration
            )
        } catch {
            if writer.status == .writing { writer.cancelWriting() }
            try? fileManager.removeItem(at: partial)
            throw error
        }
    }

    private static func makeBuffer(pool: CVPixelBufferPool) throws -> CVPixelBuffer {
        var output: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &output) == kCVReturnSuccess,
              let output else {
            throw VideoExportError.pixelBufferUnavailable
        }
        return output
    }

    private static func render(
        buffer: CVPixelBuffer,
        colorSpace: CGColorSpace,
        renderer: FrameRenderer,
        phase: ExportPhase,
        tokens: [ReadingToken]
    ) -> Bool {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let baseAddress = CVPixelBufferGetBaseAddress(buffer) else { return false }

        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue
            | CGBitmapInfo.byteOrder32Little.rawValue
        guard let context = CGContext(
            data: baseAddress,
            width: CVPixelBufferGetWidth(buffer),
            height: CVPixelBufferGetHeight(buffer),
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else { return false }

        renderer.draw(
            in: context,
            phase: phase,
            word: phase.wordText(tokens: tokens),
            progress: phase.readingProgress(tokenCount: tokens.count)
        )
        return true
    }
}

private extension AVAssetWriter {
    func finishWritingAsync() async {
        await withCheckedContinuation { continuation in
            finishWriting { continuation.resume() }
        }
    }
}
