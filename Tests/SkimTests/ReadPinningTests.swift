import XCTest
@testable import Skim

@MainActor
final class ReadPinningTests: XCTestCase {
    func testPinnedShelfIncludesOlderReadsOutsideRecentLimit() throws {
        let store = try SkimStore(path: ":memory:")
        let base = Date(timeIntervalSince1970: 100_000)
        try store.upsertReadItem(makeRead(
            id: "older-pin", updatedAt: base, isPinned: true))
        for index in 1...21 {
            try store.upsertReadItem(makeRead(
                id: "recent-\(index)",
                updatedAt: base.addingTimeInterval(TimeInterval(index))))
        }

        let viewModel = ReaderViewModel(store: store)
        viewModel.refreshRecents()

        XCTAssertEqual(viewModel.recents.count, 20)
        XCTAssertFalse(viewModel.recents.contains { $0.id == "older-pin" })
        XCTAssertEqual(viewModel.pinnedReads.map(\.id), ["older-pin"])
    }

    func testTogglePinRefreshesTabsAndHeroSnapshot() throws {
        let store = try SkimStore(path: ":memory:")
        let item = makeRead(
            id: "finished",
            updatedAt: Date(timeIntervalSince1970: 200_000),
            status: .completed)
        try store.upsertReadItem(item)

        let viewModel = ReaderViewModel(store: store)
        viewModel.openRecents()
        viewModel.refreshRecents()
        let candidate = try XCTUnwrap(viewModel.pendingResume)

        viewModel.togglePinned(candidate)
        XCTAssertEqual(viewModel.pendingResume?.isPinned, true)
        XCTAssertEqual(viewModel.recents.first?.isPinned, true)
        XCTAssertEqual(viewModel.pinnedReads.map(\.id), ["finished"])

        let pinned = try XCTUnwrap(viewModel.pinnedReads.first)
        viewModel.togglePinned(pinned)
        XCTAssertEqual(viewModel.pendingResume?.isPinned, false)
        XCTAssertTrue(viewModel.pinnedReads.isEmpty)
        XCTAssertEqual(try store.readItem(id: "finished")?.isPinned, false)
    }

    func testDeletingHeroKeepsAllCompletedLibraryOpen() throws {
        let store = try SkimStore(path: ":memory:")
        let base = Date(timeIntervalSince1970: 300_000)
        let older = makeRead(id: "older", updatedAt: base, status: .completed)
        let newer = makeRead(
            id: "newer",
            updatedAt: base.addingTimeInterval(1),
            status: .completed)
        try store.upsertReadItem(older)
        try store.upsertReadItem(newer)

        let viewModel = ReaderViewModel(store: store)
        viewModel.openRecents()
        viewModel.refreshRecents()
        XCTAssertEqual(viewModel.pendingResume?.id, "newer")

        viewModel.deleteRead(newer)

        XCTAssertEqual(viewModel.pendingResume?.id, "older")
        XCTAssertEqual(viewModel.recents.map(\.id), ["older"])
    }

    func testNewTextBackReturnsToAllCompletedShelf() throws {
        let store = try SkimStore(path: ":memory:")
        let finished = makeRead(
            id: "finished-only",
            updatedAt: Date(timeIntervalSince1970: 400_000),
            status: .completed,
            isPinned: true)
        try store.upsertReadItem(finished)

        let viewModel = ReaderViewModel(store: store)
        viewModel.openRecents()
        viewModel.dismissResume()
        XCTAssertTrue(viewModel.canReturnToReads)

        viewModel.returnToReads()

        XCTAssertEqual(viewModel.pendingResume?.id, "finished-only")
        XCTAssertEqual(viewModel.pendingResume?.isPinned, true)
    }

    private func makeRead(
        id: String,
        updatedAt: Date,
        status: ReadStatus = .active,
        isPinned: Bool = false
    ) -> ReadItem {
        ReadItem(
            id: id,
            title: id,
            body: "Alpha beta gamma.",
            source: .manual,
            wordCount: 3,
            createdAt: updatedAt,
            updatedAt: updatedAt,
            completedAt: status == .completed ? updatedAt : nil,
            status: status,
            isPinned: isPinned)
    }
}
