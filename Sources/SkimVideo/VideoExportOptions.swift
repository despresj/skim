import Foundation
#if SWIFT_PACKAGE
import SkimCore
#endif

/// UI-free settings shared by the iPhone exporter and the `skim-video` command.
/// Defaults reproduce Skim's primary vertical MP4 export.
public struct VideoExportOptions: Sendable, Equatable {
    public static let defaultEndCardText = "Read anything\nlike this with Skim"

    public var wpm: Int
    public var width: Int
    public var height: Int
    public var fps: Int
    public var title: String
    public var sourceCredit: String
    public var endCardText: String
    public var includeTitleCard: Bool
    public var includeEndCard: Bool
    public var includeProgressBar: Bool
    public var includeWatermark: Bool

    public init(
        wpm: Int = SpeedBand.cruise.wpm,
        width: Int = ExportSpec.width,
        height: Int = ExportSpec.height,
        fps: Int = ExportSpec.fps,
        title: String = "",
        sourceCredit: String = "",
        endCardText: String = VideoExportOptions.defaultEndCardText,
        includeTitleCard: Bool = true,
        includeEndCard: Bool = true,
        includeProgressBar: Bool = true,
        includeWatermark: Bool = true
    ) {
        self.wpm = wpm
        self.width = width
        self.height = height
        self.fps = fps
        self.title = title
        self.sourceCredit = sourceCredit
        self.endCardText = endCardText
        self.includeTitleCard = includeTitleCard
        self.includeEndCard = includeEndCard
        self.includeProgressBar = includeProgressBar
        self.includeWatermark = includeWatermark
    }

    public var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var trimmedSourceCredit: String {
        sourceCredit.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var rendersTitleCard: Bool {
        includeTitleCard && !trimmedTitle.isEmpty
    }

    public func timeline(for tokens: [ReadingToken]) -> ExportTimeline {
        ExportTimeline(
            tokens: tokens,
            wpm: wpm,
            fps: fps,
            titleDuration: rendersTitleCard ? ExportSpec.titleCardDuration : 0,
            endDuration: includeEndCard ? ExportSpec.endCardDuration : 0
        )
    }

    public func validate() throws {
        guard width > 0, height > 0 else { throw VideoExportError.invalidDimensions(width, height) }
        guard fps > 0 else { throw VideoExportError.invalidFPS(fps) }
        let validWPM = wpm >= SpeedBand.minWPM && wpm <= SpeedBand.maxWPM
            && (wpm - SpeedBand.minWPM).isMultiple(of: SpeedBand.step)
        guard validWPM else { throw VideoExportError.invalidWPM(wpm) }
    }
}

public extension ExportPhase {
    func wordText(tokens: [ReadingToken]) -> String {
        if case let .reading(i) = self, tokens.indices.contains(i) { return tokens[i].text }
        return ""
    }

    func readingProgress(tokenCount: Int) -> Double {
        guard case let .reading(i) = self, tokenCount > 0 else { return 0 }
        return Double(i + 1) / Double(tokenCount)
    }
}
