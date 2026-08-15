import XCTest
@testable import Skim

@MainActor
final class ReadAloudFollowStateTests: XCTestCase {
    func testPlayingNarrationKeepsAdvancingUnderAnUncommittedPreview() async throws {
        let viewModel = makeViewModel(secondsPerWord: 0.12)
        loadNumberedWords(100, into: viewModel)
        viewModel.toggleReadAloud()
        try await waitUntil { viewModel.isReadAloudPlaying }

        viewModel.beginScrub()
        viewModel.scrub(toProgress: 0.82)
        viewModel.endScrub()
        let preview = try XCTUnwrap(viewModel.readAloudPreviewIndex)
        let audioBefore = viewModel.currentIndex

        try await Task.sleep(for: .milliseconds(420))

        XCTAssertGreaterThan(viewModel.currentIndex, audioBefore,
                             "Previewing must not pause the media clock")
        XCTAssertEqual(viewModel.readAloudPreviewIndex, preview,
                       "The cue loop must not overwrite the reader's preview")
        XCTAssertEqual(viewModel.threadlineHighlightedIndex, viewModel.currentIndex)
        XCTAssertEqual(viewModel.threadlineScrollTargetIndex, preview)
        viewModel.stopReadAloud()
    }

    func testBackToCurrentDiscardsPreviewWithoutSeekingAudio() async throws {
        let viewModel = makeViewModel(secondsPerWord: 0.4)
        loadNumberedWords(80, into: viewModel)
        viewModel.toggleReadAloud()
        try await waitUntil { viewModel.isReadAloudPlaying }
        viewModel.toggleReadAloudPlayback()
        XCTAssertTrue(viewModel.isReadAloudPaused)
        let audioIndex = viewModel.currentIndex

        viewModel.beginScrub()
        viewModel.scrub(toProgress: 0.75)
        viewModel.endScrub()
        XCTAssertNotNil(viewModel.readAloudPreviewIndex)

        viewModel.returnToReadAloudCursor()

        XCTAssertEqual(viewModel.readAloudFollowState, .following)
        XCTAssertNil(viewModel.readAloudPreviewIndex)
        XCTAssertEqual(viewModel.currentIndex, audioIndex)
        XCTAssertTrue(viewModel.isReadAloudPaused,
                      "Returning the viewport must not change transport")
        viewModel.stopReadAloud()
    }

    func testPreviewNeverOverwritesDurableProgress() async throws {
        let store = try SkimStore(path: ":memory:")
        let viewModel = makeViewModel(store: store, secondsPerWord: 0.4)
        loadNumberedWords(90, into: viewModel)
        let readID = try XCTUnwrap(viewModel.currentReadId)
        viewModel.toggleReadAloud()
        try await waitUntil { viewModel.isReadAloudPlaying }
        viewModel.toggleReadAloudPlayback()
        let audioIndex = viewModel.currentIndex

        viewModel.beginScrub()
        viewModel.scrub(toProgress: 0.9)
        viewModel.endScrub()
        let preview = try XCTUnwrap(viewModel.readAloudPreviewIndex)
        XCTAssertGreaterThan(preview, audioIndex)

        viewModel.pauseForBackground()

        XCTAssertEqual(try store.readItem(id: readID)?.lastTokenIndex, audioIndex)
        XCTAssertEqual(viewModel.readAloudFollowState, .following,
                       "Backgrounding must discard an invisible preview")
        viewModel.stopReadAloud()
    }

    func testJumpWithinLoadedChunkPreservesPausedTransport() async throws {
        let viewModel = makeViewModel(secondsPerWord: 0.35)
        loadNumberedWords(80, into: viewModel)
        viewModel.toggleReadAloud()
        try await waitUntil { viewModel.isReadAloudPlaying }
        viewModel.toggleReadAloudPlayback()

        viewModel.beginScrub()
        viewModel.scrub(toProgress: 0.7)
        viewModel.endScrub()
        let target = try XCTUnwrap(viewModel.readAloudPreviewIndex)
        viewModel.jumpReadAloudToPreview()

        XCTAssertEqual(viewModel.readAloudFollowState, .following)
        XCTAssertEqual(viewModel.currentIndex, target)
        XCTAssertEqual(viewModel.readAloudAudioCursorIndex, target)
        XCTAssertTrue(viewModel.isReadAloudPaused)
        viewModel.stopReadAloud()
    }

    func testCrossChunkJumpPreparesTargetAndPreservesPausedTransport() async throws {
        let viewModel = makeViewModel(
            secondsPerWord: 0.35, maxCharacters: 55)
        loadNumberedWords(100, into: viewModel)
        viewModel.toggleReadAloud()
        try await waitUntil { viewModel.isReadAloudPlaying }
        viewModel.toggleReadAloudPlayback()

        viewModel.beginScrub()
        viewModel.scrub(toProgress: 0.86)
        viewModel.endScrub()
        let target = try XCTUnwrap(viewModel.readAloudPreviewIndex)
        viewModel.jumpReadAloudToPreview()
        try await waitUntil {
            viewModel.readAloudFollowState == .following &&
            viewModel.currentIndex >= target
        }

        XCTAssertEqual(viewModel.currentIndex, target)
        XCTAssertEqual(viewModel.readAloudAudioCursorIndex, target)
        XCTAssertTrue(viewModel.isReadAloudPaused)
        XCTAssertNil(viewModel.readAloudSeekError)
        viewModel.stopReadAloud()
    }

    func testFailedCrossChunkJumpKeepsPreviewAndRealAudioPosition() async throws {
        let provider = TargetFailingReadAloudProvider(failAtOrAfter: 30)
        let viewModel = makeViewModel(
            secondsPerWord: 0.35, maxCharacters: 55, provider: provider)
        loadNumberedWords(100, into: viewModel)
        viewModel.toggleReadAloud()
        try await waitUntil { viewModel.isReadAloudPlaying }
        viewModel.toggleReadAloudPlayback()
        let audioIndex = viewModel.currentIndex

        viewModel.beginScrub()
        viewModel.scrub(toProgress: 0.86)
        viewModel.endScrub()
        let preview = try XCTUnwrap(viewModel.readAloudPreviewIndex)
        viewModel.jumpReadAloudToPreview()
        try await waitUntil { viewModel.readAloudSeekError != nil }

        XCTAssertEqual(viewModel.readAloudFollowState, .previewing(preview))
        XCTAssertEqual(viewModel.currentIndex, audioIndex)
        XCTAssertEqual(viewModel.readAloudAudioCursorIndex, audioIndex)
        XCTAssertTrue(viewModel.isReadAloudPaused)
        viewModel.returnToReadAloudCursor()
        XCTAssertEqual(viewModel.readAloudFollowState, .following)
        XCTAssertNil(viewModel.readAloudSeekError)
        viewModel.stopReadAloud()
    }

    func testManualBrowseRequiresExplicitReturnToAudio() async throws {
        let viewModel = makeViewModel(secondsPerWord: 0.4)
        loadNumberedWords(50, into: viewModel)
        viewModel.toggleReadAloud()
        try await waitUntil { viewModel.isReadAloudPlaying }

        viewModel.detachReadAloudView()
        XCTAssertTrue(viewModel.isReadAloudBrowsing)
        XCTAssertFalse(viewModel.isReadAloudFollowingAudio)

        viewModel.returnToReadAloudCursor()
        XCTAssertTrue(viewModel.isReadAloudFollowingAudio)
        viewModel.stopReadAloud()
    }

    private func makeViewModel(
        store: SkimStore? = nil,
        secondsPerWord: Double,
        maxCharacters: Int = ReadAloudChunking.defaultMaxCharacters,
        provider: (any ReadAloudProviding)? = nil
    ) -> ReaderViewModel {
        let service = ComprehensionService(
            store: nil,
            keyStore: FixtureAPIKeyStore(hasKey: true),
            provider: OpenAIComprehensionProvider(),
            settings: AISettings())
        let viewModel = ReaderViewModel(
            store: store,
            comprehension: service,
            readAloudProvider: provider ?? FixtureReadAloudProvider(
                secondsPerWord: secondsPerWord, maxCharacters: maxCharacters))
        viewModel.startInCruise = false
        return viewModel
    }

    private func loadNumberedWords(_ count: Int, into viewModel: ReaderViewModel) {
        let text = (0..<count).map { String(format: "word%03d", $0) }
            .joined(separator: " ") + "."
        viewModel.load(text)
    }

    private func waitUntil(
        timeout: TimeInterval = 4,
        _ condition: @escaping @MainActor () -> Bool
    ) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() >= deadline {
                XCTFail("Timed out waiting for narration state")
                return
            }
            try await Task.sleep(for: .milliseconds(30))
        }
    }
}

private struct TargetFailingReadAloudProvider: ReadAloudProviding {
    let failAtOrAfter: Int
    private let base = FixtureReadAloudProvider(
        secondsPerWord: 0.35, maxCharacters: 55)

    func prepare(tokens: [ReadingToken], from startIndex: Int, apiKey: String) async throws
        -> PreparedReadAloudChunk {
        if startIndex >= failAtOrAfter { throw ReadAloudError.network }
        return try await base.prepare(tokens: tokens, from: startIndex, apiKey: apiKey)
    }
}
