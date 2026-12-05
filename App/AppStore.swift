import Foundation

/// Opens Skim's one local database. Boring on purpose: a single SQLite file in
/// Application Support, no server, no accounts, no sync. Returns `nil` if the
/// store can't be opened — the app still runs, just without persistence — so a
/// disk hiccup never blocks reading.
enum AppStore {
    /// Skim's private Application Support root. Keeping this resolution in one
    /// place ensures the SQLite database and retained PDF sources share the same
    /// durable, backed-up container without leaking security-scoped file URLs.
    static func applicationSupportDirectory() throws -> URL {
        try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true)
    }

    /// Original PDFs live beside (not inside) SQLite. A document owns a stable
    /// folder so source deletion and eventual migration are atomic and obvious.
    static func documentsDirectory() throws -> URL {
        let directory = try applicationSupportDirectory()
            .appendingPathComponent("Documents", isDirectory: true)
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true)
        return directory
    }

    static func open() -> SkimStore? {
        guard let dir = try? applicationSupportDirectory() else { return nil }
        let url = dir.appendingPathComponent("skim.sqlite")
        guard let store = try? SkimStore(path: url.path) else { return nil }
        if let documents = try? documentsDirectory() {
            reconcilePDFQuarantines(in: documents.standardizedFileURL, store: store)
        }
        return store
    }

    /// Complete the tiny two-phase delete protocol after process death.
    ///
    /// - A live SQLite row means the rename happened but the database commit did
    ///   not, so restore the app-owned directory/source.
    /// - A missing row or `sourceAvailability == .deleted` means SQLite committed,
    ///   so the quarantine is stale and can be reaped best-effort.
    static func reconcilePDFQuarantines(in root: URL, store: SkimStore) {
        let manager = FileManager.default
        // Hidden entries are intentionally included explicitly because both
        // transaction markers begin with a dot.
        guard let hiddenEntries = try? manager.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: []) else { return }
        let documentPrefix = ".quarantine-"
        for quarantine in hiddenEntries where quarantine.lastPathComponent.hasPrefix(documentPrefix) {
            let suffix = quarantine.lastPathComponent.dropFirst(documentPrefix.count)
            guard suffix.count >= 36 else { continue }
            let id = String(suffix.prefix(36))
            guard UUID(uuidString: id) != nil else { continue }
            let original = root.appendingPathComponent(id, isDirectory: true).standardizedFileURL
            guard original.deletingLastPathComponent() == root else { continue }
            do {
                if try store.document(id: id) != nil {
                    if manager.fileExists(atPath: original.path) {
                        try? manager.removeItem(at: quarantine)
                    } else {
                        try manager.moveItem(at: quarantine, to: original)
                    }
                } else {
                    try? manager.removeItem(at: quarantine)
                }
            } catch {
                // Unknown database state or a failed restore is safer left in
                // quarantine for the next launch than guessed away.
                continue
            }
        }

        let liveDirectories = (try? manager.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [])) ?? []
        for directory in liveDirectories where UUID(uuidString: directory.lastPathComponent) != nil {
            let transactionArtifacts = (try? manager.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: nil,
                options: [])) ?? []
            // A `.partial` name is never a published source. It can survive only
            // process death during staging/adoption and is always safe to reap.
            for partial in transactionArtifacts where
                partial.lastPathComponent.hasPrefix(".source-")
                    && partial.lastPathComponent.hasSuffix(".partial") {
                try? manager.removeItem(at: partial)
            }
            let sourceQuarantines = transactionArtifacts
                .filter { $0.lastPathComponent.hasPrefix(".source-quarantine-") }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
            guard !sourceQuarantines.isEmpty else { continue }
            do {
                let document = try store.document(id: directory.lastPathComponent)
                guard document?.sourceAvailability == .retained else {
                    for quarantine in sourceQuarantines { try? manager.removeItem(at: quarantine) }
                    continue
                }
                let source = directory.appendingPathComponent("source.pdf")
                if manager.fileExists(atPath: source.path) {
                    for quarantine in sourceQuarantines { try? manager.removeItem(at: quarantine) }
                } else if let restore = sourceQuarantines.first {
                    try manager.moveItem(at: restore, to: source)
                    for quarantine in sourceQuarantines.dropFirst() {
                        try? manager.removeItem(at: quarantine)
                    }
                }
            } catch {
                continue
            }
        }
    }
}
