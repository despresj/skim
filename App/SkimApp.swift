import SwiftUI

@main
struct SkimApp: App {
    @State private var viewModel: ReaderViewModel
    @State private var ideas: IdeasViewModel
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // One local SQLite store, shared by the reader (read records, resume), the
        // comprehension service, and the Ideas scratchpad. Opened once at launch;
        // `nil` if it fails, in which case all three run without persistence.
        let store = AppStore.open()
#if DEBUG
        // A deterministic saved-reads shelf for end-to-end tab/pinning checks.
        // Existing fixture rows are never overwritten, which lets the UI test
        // prove that a pin survives terminating and relaunching the process.
        if ProcessInfo.processInfo.environment["SKIM_PINNED_TABS_FIXTURE"] == "1",
           let store {
            Self.seedPinnedTabsFixture(in: store)
        }
#endif
        let settings = AISettings()
        let keyStore: any APIKeyStore
        let readAloudProvider: any ReadAloudProviding
#if DEBUG
        // UI verification gets deterministic local audio and an isolated key
        // store. Neither flag changes a normal development or shipping launch.
        if ProcessInfo.processInfo.environment["SKIM_READ_ALOUD_FIXTURE"] == "1" {
            let hasFixtureKey = ProcessInfo.processInfo.environment["SKIM_READ_ALOUD_FIXTURE_KEY"] == "1"
            keyStore = FixtureAPIKeyStore(hasKey: hasFixtureKey)
            if let fixtureRate = ProcessInfo.processInfo.environment["SKIM_READ_ALOUD_FIXTURE_RATE"]
                .flatMap(Double.init) {
                UserDefaults.standard.set(fixtureRate, forKey: "skim.readAloudRate")
            }
            let fixtureSeconds = ProcessInfo.processInfo.environment["SKIM_READ_ALOUD_FIXTURE_WORD_SECONDS"]
                .flatMap(Double.init) ?? 1.5
            let fixtureChunkCharacters =
                ProcessInfo.processInfo.environment["SKIM_READ_ALOUD_FIXTURE_CHUNK_CHARACTERS"]
                    .flatMap(Int.init) ?? ReadAloudChunking.defaultMaxCharacters
            readAloudProvider = FixtureReadAloudProvider(
                secondsPerWord: fixtureSeconds,
                maxCharacters: fixtureChunkCharacters)
        } else {
            keyStore = KeychainAPIKeyStore()
            readAloudProvider = OpenAIReadAloudProvider()
        }
#else
        keyStore = KeychainAPIKeyStore()
        readAloudProvider = OpenAIReadAloudProvider()
#endif
        let service = ComprehensionService(
            store: store,
            keyStore: keyStore,
            provider: OpenAIComprehensionProvider(),
            settings: settings)
        _viewModel = State(initialValue: ReaderViewModel(
            store: store,
            comprehension: service,
            readAloudProvider: readAloudProvider))
        _ideas = State(initialValue: IdeasViewModel(store: store))
    }

    var body: some Scene {
        WindowGroup {
            ContentView(viewModel: viewModel, ideas: ideas)
                // Dev shortcut: `SKIM_SAMPLE` (set in the Xcode scheme or the
                // launch env) preloads sample prose instead of the clipboard, so
                // the reading surface can be opened without a copy step.
                .task {
#if DEBUG
                    if ProcessInfo.processInfo.environment["SKIM_PINNED_TABS_FIXTURE"] == "1" {
                        viewModel.openRecents()
                        return
                    }
#endif
                    if let sample = ProcessInfo.processInfo.environment["SKIM_SAMPLE"],
                       !sample.isEmpty {
                        viewModel.load(sample)
#if DEBUG
                        // Screenshot/accessibility harness for the transport dock.
                        // Effective only with an explicit development launch env.
                        if ProcessInfo.processInfo.environment["SKIM_READ_ALOUD_FIXTURE_AUTOSTART"] == "1" {
                            viewModel.toggleReadAloud()
                        }
#endif
                    }
                }
                // The single delivery hook for inbound URLs — iOS routes cold
                // launch, already-running, and foreground-from-open all through
                // here. A `.txt` file opened into Skim (Shortcut / Action Button
                // / Share Sheet / Files) arrives as a file URL and carries the
                // full text; a `skim://read` deep link arrives by scheme.
                .onOpenURL { url in
                    if url.isFileURL {
                        viewModel.handleFileURL(url)
                    } else {
                        viewModel.handleDeepLink(url)
                    }
                }
        }
        // Clipboard-first on an empty launch. Once a read is loaded, foreground
        // changes are ignored until the user deliberately opens New Text.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                viewModel.loadClipboard()
            } else {
                // Leaving the foreground: stop advancing through unseen text.
                viewModel.pauseForBackground()
            }
        }
    }

#if DEBUG
    private static func seedPinnedTabsFixture(in store: SkimStore) {
        let anchor = Date(timeIntervalSince1970: 1_800_000_000)
        let reads = [
            ReadItem(
                id: "ui-pin-active",
                title: "Quarterly planning notes",
                body: "Alpha beta gamma delta epsilon.",
                source: .manual,
                wordCount: 5,
                createdAt: anchor,
                updatedAt: anchor,
                lastTokenIndex: 2),
            ReadItem(
                id: "ui-pin-finished",
                title: "Research highlights",
                body: "One two three four five.",
                source: .manual,
                wordCount: 5,
                createdAt: anchor.addingTimeInterval(-1),
                updatedAt: anchor.addingTimeInterval(-1),
                completedAt: anchor.addingTimeInterval(-1),
                lastTokenIndex: 4,
                status: .completed),
        ]
        for item in reads where (try? store.readItem(id: item.id)) == nil {
            try? store.upsertReadItem(item)
        }
    }
#endif
}
