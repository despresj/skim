import Foundation
import SQLite3

// SQLite hands back a sentinel destructor (`SQLITE_TRANSIENT`) telling it to copy
// bound text rather than borrow our buffer — without this, a Swift `String`'s
// transient UTF-8 pointer would dangle the moment the bind call returns. Not
// surfaced by the SQLite module map, so we reconstruct the documented value.
private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

// MARK: - Models

/// Lifecycle of one captured improvement idea. Defaults to `open`; the panel only
/// shows `open` ideas, so marking `done`/`dismissed` quietly clears it from view
/// without deleting the record.
public enum IdeaStatus: String, Sendable, CaseIterable {
    case open, done, dismissed
}

/// One improvement idea jotted while reading — a private local scratchpad bullet,
/// not feedback or analytics. `text`, `createdAt`, and `status` are the minimum;
/// the rest is best-effort reader context captured at the moment of writing, so a
/// future reread of the idea can recall *what* in the reader provoked it.
public struct ImprovementIdea: Identifiable, Equatable, Sendable {
    public let id: String
    public var text: String
    public var status: IdeaStatus
    /// The read this idea was captured during, if any (`read_items.id`).
    public var sourceReadId: String?
    /// Token position in that read when the idea was jotted.
    public var tokenIndex: Int?
    /// Reading speed (wpm) at capture — e.g. "gauge too bright at 650".
    public var wpm: Int?
    /// A short phrase around the active word at capture, for "what was on screen".
    public var contextSnippet: String?
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: String = UUID().uuidString,
        text: String,
        status: IdeaStatus = .open,
        sourceReadId: String? = nil,
        tokenIndex: Int? = nil,
        wpm: Int? = nil,
        contextSnippet: String? = nil,
        createdAt: Date,
        updatedAt: Date
    ) {
        self.id = id
        self.text = text
        self.status = status
        self.sourceReadId = sourceReadId
        self.tokenIndex = tokenIndex
        self.wpm = wpm
        self.contextSnippet = contextSnippet
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

/// Where a read came from, so recents can show provenance and the resume logic can
/// reason about it. Raw values match the on-disk `source` column.
public enum ReadSource: String, Sendable {
    case file, shortcut, manual
    case shareSheet = "share_sheet"
    case deepLink = "deep_link"
    case pdfDocument = "pdf_document"
}

/// Lifecycle of a read record. `active` = in progress / resumable; `completed` =
/// finished to the end; `archived` reserved for a later "hide from recents".
public enum ReadStatus: String, Sendable {
    case active, completed, archived
}

/// A durable record of one thing read: the full body plus enough metadata to
/// resume it (last position, speed, hand) and list it under recents. The body is
/// stored inline — fine for the 5k–100k-char clipboard/article chunks Skim takes;
/// bodies would move to files only if Skim ever ingests whole books.
public struct ReadItem: Identifiable, Equatable, Sendable {
    public let id: String
    /// First few words / heading, for the recents list. `nil` until derived.
    public var title: String?
    public var body: String
    public var source: ReadSource
    /// Original file path for a `.txt` import, if any.
    public var sourcePath: String?
    /// Stable content hash, so the same text can be recognized on re-import.
    public var textHash: String?
    public var wordCount: Int
    public var createdAt: Date
    public var updatedAt: Date
    public var completedAt: Date?
    public var lastTokenIndex: Int
    public var lastWpm: Int
    /// "right" / "left" — the hand the read was last driven with.
    public var readingHand: String
    public var status: ReadStatus
    /// `Ledger.segmentationVersion` that produced `lastTokenIndex`. 0 = saved
    /// before versioning existed; treat the index as best-effort.
    public var tokenizerVersion: Int
    /// UTF-16 start offset of the last word in the canonical text, or -1 when
    /// unknown. The durable half of the position: survives re-segmentation.
    public var lastCharOffset: Int
    /// Whether the user has kept this read on the Pinned shelf. Pinning is
    /// independent of reading recency, progress, and completion.
    public var isPinned: Bool
    /// Child reads generated from an imported document carry all three values.
    /// Standalone/manual reads leave them nil and retain legacy shelf behavior.
    public var documentId: String?
    public var sectionId: String?
    public var sectionOrdinal: Int?

    public init(
        id: String = UUID().uuidString,
        title: String? = nil,
        body: String,
        source: ReadSource,
        sourcePath: String? = nil,
        textHash: String? = nil,
        wordCount: Int,
        createdAt: Date,
        updatedAt: Date,
        completedAt: Date? = nil,
        lastTokenIndex: Int = 0,
        lastWpm: Int = 400,
        readingHand: String = "right",
        status: ReadStatus = .active,
        tokenizerVersion: Int = 0,
        lastCharOffset: Int = -1,
        isPinned: Bool = false,
        documentId: String? = nil,
        sectionId: String? = nil,
        sectionOrdinal: Int? = nil
    ) {
        self.id = id
        self.title = title
        self.body = body
        self.source = source
        self.sourcePath = sourcePath
        self.textHash = textHash
        self.wordCount = wordCount
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.completedAt = completedAt
        self.lastTokenIndex = lastTokenIndex
        self.lastWpm = lastWpm
        self.readingHand = readingHand
        self.status = status
        self.tokenizerVersion = tokenizerVersion
        self.lastCharOffset = lastCharOffset
        self.isPinned = isPinned
        self.documentId = documentId
        self.sectionId = sectionId
        self.sectionOrdinal = sectionOrdinal
    }

    /// A short, stable title from the body's first words — what shows in recents.
    /// Strips whitespace runs and caps at `maxWords`, adding an ellipsis only when
    /// the body actually runs longer. Empty/whitespace text yields `"Untitled"`.
    public static func deriveTitle(from body: String, maxWords: Int = 10) -> String {
        let words = body.split(whereSeparator: { $0.isWhitespace || $0.isNewline })
        guard !words.isEmpty else { return "Untitled" }
        let head = words.prefix(maxWords).joined(separator: " ")
        return words.count > maxWords ? head + "…" : head
    }
}

/// A deterministic, run-stable content hash (64-bit FNV-1a, hex). Swift's built-in
/// `Hasher` is seeded per-process so it can't recognize the same text across
/// launches; this can, which is what re-import detection needs.
public enum TextHash {
    public static func of(_ text: String) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        let prime: UInt64 = 0x100000001b3
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* prime
        }
        return String(hash, radix: 16)
    }
}

// MARK: - Store

public enum SkimStoreError: Error, Equatable {
    case open(String)
    case exec(String)
    case prepare(String)
    case step(String)
    case coding(String)
}

/// The app's local persistence: a single SQLite database holding read records and
/// improvement ideas. No server, no accounts, no sync — just a boring durable
/// store so Skim remembers what you were reading, where you stopped, and the ideas
/// you jotted. Foundation + SQLite only (no UI), so `CoreChecks` can exercise the
/// whole thing on macOS.
///
/// Not `Sendable` and not thread-safe: it wraps a raw connection meant to be
/// touched from one place. The app owns it from the `@MainActor` view model; tests
/// drive it synchronously. Open once and keep it.
public final class SkimStore {
    private var db: OpaquePointer?
    /// ISO-8601 with fractional seconds — the on-disk format for every timestamp,
    /// so dates sort correctly as plain TEXT and round-trip without locale drift.
    private let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    /// Open (creating if needed) the database at `path`, then run migrations. Pass
    /// `":memory:"` for an ephemeral store (tests). Throws if the file can't be
    /// opened or the schema can't be created.
    public init(path: String) throws {
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(path, &db, flags, nil) == SQLITE_OK, db != nil else {
            let message = db.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown"
            sqlite3_close(db)
            throw SkimStoreError.open(message)
        }
        try exec("PRAGMA journal_mode = WAL;")
        try exec("PRAGMA foreign_keys = ON;")
        try migrate()
    }

    deinit { sqlite3_close(db) }

    // MARK: Schema

    private func migrate() throws {
        try exec("""
        CREATE TABLE IF NOT EXISTS read_items (
            id TEXT PRIMARY KEY,
            title TEXT,
            body TEXT NOT NULL,
            source TEXT NOT NULL,
            source_path TEXT,
            text_hash TEXT,
            word_count INTEGER NOT NULL,
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL,
            completed_at TEXT,
            last_token_index INTEGER NOT NULL DEFAULT 0,
            last_wpm INTEGER NOT NULL DEFAULT 400,
            reading_hand TEXT NOT NULL DEFAULT 'right',
            status TEXT NOT NULL DEFAULT 'active',
            tokenizer_version INTEGER NOT NULL DEFAULT 0,
            last_char_offset INTEGER NOT NULL DEFAULT -1,
            is_pinned INTEGER NOT NULL DEFAULT 0,
            document_id TEXT,
            section_id TEXT,
            section_ordinal INTEGER,
            FOREIGN KEY(document_id) REFERENCES imported_documents(id) ON DELETE CASCADE,
            FOREIGN KEY(section_id) REFERENCES document_sections(id) ON DELETE CASCADE
        );
        """)
        try ensureReadItemColumns()
        try exec("CREATE INDEX IF NOT EXISTS idx_read_items_updated ON read_items(updated_at DESC);")
        try exec("CREATE INDEX IF NOT EXISTS idx_read_items_pinned ON read_items(is_pinned, updated_at DESC);")
        try exec("CREATE INDEX IF NOT EXISTS idx_read_items_document ON read_items(document_id, section_ordinal);")

        try migratePDFImports()

        try exec("""
        CREATE TABLE IF NOT EXISTS improvement_ideas (
            id TEXT PRIMARY KEY,
            text TEXT NOT NULL,
            status TEXT NOT NULL DEFAULT 'open',
            source_read_id TEXT,
            token_index INTEGER,
            wpm INTEGER,
            context_snippet TEXT,
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL
        );
        """)
        try exec("CREATE INDEX IF NOT EXISTS idx_ideas_created ON improvement_ideas(created_at DESC);")

        try exec("""
        CREATE TABLE IF NOT EXISTS comprehension_checks (
            id TEXT PRIMARY KEY,
            read_id TEXT NOT NULL,
            text_hash TEXT NOT NULL,
            model TEXT NOT NULL,
            prompt_version INTEGER NOT NULL,
            generated_at TEXT NOT NULL,
            kind TEXT NOT NULL,
            parent_check_id TEXT,
            batch_index INTEGER NOT NULL DEFAULT 0,
            completed_at TEXT,
            score INTEGER
        );
        """)
        try exec("CREATE INDEX IF NOT EXISTS idx_checks_read ON comprehension_checks(read_id);")
        try exec("""
        CREATE INDEX IF NOT EXISTS idx_checks_initial
        ON comprehension_checks(text_hash, model, prompt_version, kind);
        """)
        try exec("""
        CREATE TABLE IF NOT EXISTS comprehension_questions (
            id TEXT PRIMARY KEY,
            check_id TEXT NOT NULL,
            ordinal INTEGER NOT NULL,
            question TEXT NOT NULL,
            choice_a TEXT NOT NULL,
            choice_b TEXT NOT NULL,
            choice_c TEXT NOT NULL,
            choice_d TEXT NOT NULL,
            correct_choice TEXT NOT NULL,
            explanation TEXT NOT NULL,
            supporting_quote TEXT NOT NULL,
            type TEXT NOT NULL,
            source_start_token_index INTEGER,
            source_end_token_index INTEGER,
            disputed INTEGER NOT NULL DEFAULT 0,
            FOREIGN KEY(check_id) REFERENCES comprehension_checks(id) ON DELETE CASCADE
        );
        """)
        try exec("CREATE INDEX IF NOT EXISTS idx_questions_check ON comprehension_questions(check_id, ordinal);")
        try exec("""
        CREATE TABLE IF NOT EXISTS comprehension_answers (
            question_id TEXT PRIMARY KEY,
            selected_choice TEXT NOT NULL,
            is_correct INTEGER NOT NULL,
            answered_at TEXT NOT NULL,
            FOREIGN KEY(question_id) REFERENCES comprehension_questions(id) ON DELETE CASCADE
        );
        """)
    }

    /// Additive migration for databases created before position durability or
    /// pinned reads. `CREATE TABLE IF NOT EXISTS` never alters an existing table,
    /// so each new read-item column is installed explicitly with a safe default.
    /// Legacy rows stay unpinned and retain their pre-versioning cursor semantics.
    private func ensureReadItemColumns() throws {
        var existing = Set<String>()
        try query("PRAGMA table_info(read_items);", bind: { _ in }, each: { stmt in
            if let name = Self.columnText(stmt, 1) { existing.insert(name) }
        })
        if !existing.contains("tokenizer_version") {
            try exec("ALTER TABLE read_items ADD COLUMN tokenizer_version INTEGER NOT NULL DEFAULT 0;")
        }
        if !existing.contains("last_char_offset") {
            try exec("ALTER TABLE read_items ADD COLUMN last_char_offset INTEGER NOT NULL DEFAULT -1;")
        }
        if !existing.contains("is_pinned") {
            try exec("ALTER TABLE read_items ADD COLUMN is_pinned INTEGER NOT NULL DEFAULT 0;")
        }
        if !existing.contains("document_id") {
            try exec("ALTER TABLE read_items ADD COLUMN document_id TEXT;")
        }
        if !existing.contains("section_id") {
            try exec("ALTER TABLE read_items ADD COLUMN section_id TEXT;")
        }
        if !existing.contains("section_ordinal") {
            try exec("ALTER TABLE read_items ADD COLUMN section_ordinal INTEGER;")
        }
    }

    /// Additive PDF-import schema. The canonical blocks and their compact source
    /// geometry live independently of assembled child reads, so proof edits never
    /// destroy the extractor's original output.
    private func migratePDFImports() throws {
        try exec("""
        CREATE TABLE IF NOT EXISTS imported_documents (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            author TEXT,
            source_filename TEXT NOT NULL,
            source_url TEXT,
            local_source_path TEXT,
            source_file_hash TEXT,
            page_count INTEGER NOT NULL,
            import_state TEXT NOT NULL,
            checkpoint_page INTEGER NOT NULL DEFAULT -1,
            import_version INTEGER NOT NULL DEFAULT 1,
            warnings_json TEXT NOT NULL DEFAULT '[]',
            source_availability TEXT NOT NULL DEFAULT 'retained',
            failure_message TEXT,
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL,
            approved_at TEXT,
            is_pinned INTEGER NOT NULL DEFAULT 0,
            active_section_id TEXT
        );
        """)
        try exec("""
        CREATE INDEX IF NOT EXISTS idx_documents_library
        ON imported_documents(import_state, is_pinned DESC, updated_at DESC);
        """)
        try exec("""
        CREATE TABLE IF NOT EXISTS document_blocks (
            id TEXT PRIMARY KEY,
            document_id TEXT NOT NULL,
            kind TEXT NOT NULL,
            extracted_text TEXT NOT NULL,
            reading_text TEXT NOT NULL,
            original_ordinal INTEGER NOT NULL,
            ordinal INTEGER NOT NULL,
            heading_level INTEGER,
            page_start INTEGER NOT NULL,
            page_end INTEGER NOT NULL,
            extraction_confidence REAL NOT NULL,
            is_excluded INTEGER NOT NULL DEFAULT 0,
            review_status TEXT NOT NULL DEFAULT 'unreviewed',
            source_regions_json TEXT NOT NULL DEFAULT '[]',
            section_id TEXT,
            canonical_start_utf16 INTEGER,
            canonical_length_utf16 INTEGER,
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL,
            FOREIGN KEY(document_id) REFERENCES imported_documents(id) ON DELETE CASCADE
        );
        """)
        try exec("""
        CREATE INDEX IF NOT EXISTS idx_document_blocks_order
        ON document_blocks(document_id, ordinal, id);
        """)
        try exec("""
        CREATE INDEX IF NOT EXISTS idx_document_blocks_section_range
        ON document_blocks(section_id, canonical_start_utf16, canonical_length_utf16);
        """)
        try exec("""
        CREATE TABLE IF NOT EXISTS document_sections (
            id TEXT PRIMARY KEY,
            document_id TEXT NOT NULL,
            read_item_id TEXT UNIQUE,
            title TEXT NOT NULL,
            ordinal INTEGER NOT NULL,
            origin TEXT NOT NULL,
            block_ids_json TEXT NOT NULL DEFAULT '[]',
            page_start INTEGER NOT NULL,
            page_end INTEGER NOT NULL,
            word_count INTEGER NOT NULL,
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL,
            FOREIGN KEY(document_id) REFERENCES imported_documents(id) ON DELETE CASCADE
        );
        """)
        try exec("""
        CREATE INDEX IF NOT EXISTS idx_document_sections_order
        ON document_sections(document_id, ordinal, id);
        """)
        try exec("""
        CREATE TABLE IF NOT EXISTS document_flags (
            id TEXT PRIMARY KEY,
            document_id TEXT NOT NULL,
            block_id TEXT,
            kind TEXT NOT NULL,
            note TEXT,
            status TEXT NOT NULL DEFAULT 'unresolved',
            source_region_json TEXT,
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL,
            FOREIGN KEY(document_id) REFERENCES imported_documents(id) ON DELETE CASCADE,
            FOREIGN KEY(block_id) REFERENCES document_blocks(id) ON DELETE SET NULL
        );
        """)
        try exec("""
        CREATE INDEX IF NOT EXISTS idx_document_flags_review
        ON document_flags(document_id, status, created_at);
        """)
        try exec("""
        CREATE TABLE IF NOT EXISTS document_audio (
            document_id TEXT PRIMARY KEY,
            state TEXT NOT NULL,
            progress REAL NOT NULL DEFAULT 0,
            normalized_text_path TEXT NOT NULL DEFAULT 'normalized.txt',
            manifest_path TEXT NOT NULL DEFAULT 'audio/manifest.json',
            duration REAL NOT NULL DEFAULT 0,
            byte_count INTEGER NOT NULL DEFAULT 0,
            voice TEXT NOT NULL,
            model TEXT NOT NULL,
            generated_at TEXT,
            generation_version INTEGER NOT NULL,
            error_message TEXT,
            updated_at TEXT NOT NULL,
            FOREIGN KEY(document_id) REFERENCES imported_documents(id) ON DELETE CASCADE
        );
        """)

        // Legacy databases gained nullable child columns through ALTER TABLE and
        // therefore cannot gain inline foreign keys. These triggers give fresh and
        // migrated stores identical, deterministic cascade behavior.
        try exec("""
        CREATE TRIGGER IF NOT EXISTS delete_document_child_reads
        AFTER DELETE ON imported_documents
        BEGIN
            DELETE FROM read_items WHERE document_id = OLD.id;
        END;
        """)
        try exec("""
        CREATE TRIGGER IF NOT EXISTS delete_section_child_read
        AFTER DELETE ON document_sections
        WHEN OLD.read_item_id IS NOT NULL
        BEGIN
            DELETE FROM read_items WHERE id = OLD.read_item_id;
        END;
        """)
        try exec("""
        CREATE TRIGGER IF NOT EXISTS detach_deleted_child_read
        AFTER DELETE ON read_items
        BEGIN
            UPDATE document_sections SET read_item_id = NULL WHERE read_item_id = OLD.id;
        END;
        """)
    }

    // MARK: Ideas

    /// Save a new idea. Newest-first ordering is by `created_at`, so the caller
    /// just stamps `createdAt`/`updatedAt` at capture time.
    public func insertIdea(_ idea: ImprovementIdea) throws {
        let sql = """
        INSERT INTO improvement_ideas
          (id, text, status, source_read_id, token_index, wpm, context_snippet, created_at, updated_at)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);
        """
        try run(sql) { stmt in
            bindText(stmt, 1, idea.id)
            bindText(stmt, 2, idea.text)
            bindText(stmt, 3, idea.status.rawValue)
            bindText(stmt, 4, idea.sourceReadId)
            bindInt(stmt, 5, idea.tokenIndex)
            bindInt(stmt, 6, idea.wpm)
            bindText(stmt, 7, idea.contextSnippet)
            bindText(stmt, 8, iso.string(from: idea.createdAt))
            bindText(stmt, 9, iso.string(from: idea.updatedAt))
        }
    }

    /// Ideas, newest first. Pass a `status` to filter (the panel asks for `.open`);
    /// pass `nil` for every idea regardless of status.
    public func ideas(status: IdeaStatus? = .open) throws -> [ImprovementIdea] {
        let base = """
        SELECT id, text, status, source_read_id, token_index, wpm, context_snippet, created_at, updated_at
        FROM improvement_ideas
        """
        let sql = (status == nil ? base : base + " WHERE status = ?")
            + " ORDER BY created_at DESC;"
        var out: [ImprovementIdea] = []
        try query(sql, bind: { stmt in
            if let status { bindText(stmt, 1, status.rawValue) }
        }, each: { stmt in
            out.append(ImprovementIdea(
                id: text(stmt, 0) ?? "",
                text: text(stmt, 1) ?? "",
                status: IdeaStatus(rawValue: text(stmt, 2) ?? "open") ?? .open,
                sourceReadId: text(stmt, 3),
                tokenIndex: int(stmt, 4),
                wpm: int(stmt, 5),
                contextSnippet: text(stmt, 6),
                createdAt: date(stmt, 7),
                updatedAt: date(stmt, 8)
            ))
        })
        return out
    }

    /// Replace an idea's text (the panel's inline edit) and bump `updated_at`. The
    /// caller trims; an empty string is the caller's to reject before getting here.
    public func updateIdeaText(id: String, text: String, updatedAt: Date) throws {
        try run("UPDATE improvement_ideas SET text = ?, updated_at = ? WHERE id = ?;") { stmt in
            bindText(stmt, 1, text)
            bindText(stmt, 2, iso.string(from: updatedAt))
            bindText(stmt, 3, id)
        }
    }

    /// Flip an idea's status (open → done / dismissed) and bump `updated_at`.
    public func updateIdeaStatus(id: String, status: IdeaStatus, updatedAt: Date) throws {
        try run("UPDATE improvement_ideas SET status = ?, updated_at = ? WHERE id = ?;") { stmt in
            bindText(stmt, 1, status.rawValue)
            bindText(stmt, 2, iso.string(from: updatedAt))
            bindText(stmt, 3, id)
        }
    }

    /// Permanently remove an idea (the panel's swipe-delete).
    public func deleteIdea(id: String) throws {
        try run("DELETE FROM improvement_ideas WHERE id = ?;") { bindText($0, 1, id) }
    }

    // MARK: Read items

    /// Insert or replace a read record by id. Used to create the record at import
    /// and to persist coarse changes; fine-grained position updates go through
    /// `updatePosition`.
    public func upsertReadItem(_ item: ReadItem) throws {
        let sql = """
        INSERT INTO read_items
          (id, title, body, source, source_path, text_hash, word_count,
           created_at, updated_at, completed_at, last_token_index, last_wpm,
           reading_hand, status, tokenizer_version, last_char_offset, is_pinned,
           document_id, section_id, section_ordinal)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
          title = excluded.title,
          body = excluded.body,
          source = excluded.source,
          source_path = excluded.source_path,
          text_hash = excluded.text_hash,
          word_count = excluded.word_count,
          updated_at = excluded.updated_at,
          completed_at = excluded.completed_at,
          last_token_index = excluded.last_token_index,
          last_wpm = excluded.last_wpm,
          reading_hand = excluded.reading_hand,
          status = excluded.status,
          tokenizer_version = excluded.tokenizer_version,
          last_char_offset = excluded.last_char_offset,
          is_pinned = excluded.is_pinned,
          document_id = excluded.document_id,
          section_id = excluded.section_id,
          section_ordinal = excluded.section_ordinal;
        """
        try run(sql) { stmt in
            bindText(stmt, 1, item.id)
            bindText(stmt, 2, item.title)
            bindText(stmt, 3, item.body)
            bindText(stmt, 4, item.source.rawValue)
            bindText(stmt, 5, item.sourcePath)
            bindText(stmt, 6, item.textHash)
            bindInt(stmt, 7, item.wordCount)
            bindText(stmt, 8, iso.string(from: item.createdAt))
            bindText(stmt, 9, iso.string(from: item.updatedAt))
            bindText(stmt, 10, item.completedAt.map { iso.string(from: $0) })
            bindInt(stmt, 11, item.lastTokenIndex)
            bindInt(stmt, 12, item.lastWpm)
            bindText(stmt, 13, item.readingHand)
            bindText(stmt, 14, item.status.rawValue)
            bindInt(stmt, 15, item.tokenizerVersion)
            bindInt(stmt, 16, item.lastCharOffset)
            bindInt(stmt, 17, item.isPinned ? 1 : 0)
            bindText(stmt, 18, item.documentId)
            bindText(stmt, 19, item.sectionId)
            bindInt(stmt, 20, item.sectionOrdinal)
        }
    }

    /// The cheap, hot-path write: update just the resume cursor (position, speed,
    /// hand) and `updated_at`. Called on pause, scrub-release, background, and
    /// periodically while reading — so it touches only the columns that move.
    public func updatePosition(
        id: String,
        tokenIndex: Int,
        wpm: Int,
        readingHand: String,
        charOffset: Int,
        tokenizerVersion: Int,
        updatedAt: Date
    ) throws {
        let sql = """
        UPDATE read_items
        SET last_token_index = ?, last_wpm = ?, reading_hand = ?,
            last_char_offset = ?, tokenizer_version = ?, updated_at = ?
        WHERE id = ?;
        """
        try run(sql) { stmt in
            bindInt(stmt, 1, tokenIndex)
            bindInt(stmt, 2, wpm)
            bindText(stmt, 3, readingHand)
            bindInt(stmt, 4, charOffset)
            bindInt(stmt, 5, tokenizerVersion)
            bindText(stmt, 6, iso.string(from: updatedAt))
            bindText(stmt, 7, id)
        }
        // A child read's activity is its parent document's recency and resume
        // target; standalone reads simply make this UPDATE a no-op.
        try run("""
        UPDATE imported_documents
        SET updated_at = ?, active_section_id = (
            SELECT section_id FROM read_items WHERE id = ?
        )
        WHERE id = (SELECT document_id FROM read_items WHERE id = ?);
        """) { stmt in
            bindText(stmt, 1, iso.string(from: updatedAt))
            bindText(stmt, 2, id)
            bindText(stmt, 3, id)
        }
    }

    /// Mark a read finished: status `completed`, stamp `completed_at`, and land the
    /// cursor on the final token.
    public func markCompleted(id: String, tokenIndex: Int, completedAt: Date) throws {
        let sql = """
        UPDATE read_items
        SET status = 'completed', completed_at = ?, last_token_index = ?, updated_at = ?
        WHERE id = ?;
        """
        try run(sql) { stmt in
            bindText(stmt, 1, iso.string(from: completedAt))
            bindInt(stmt, 2, tokenIndex)
            bindText(stmt, 3, iso.string(from: completedAt))
            bindText(stmt, 4, id)
        }
        try run("""
        UPDATE imported_documents SET updated_at = ?
        WHERE id = (SELECT document_id FROM read_items WHERE id = ?);
        """) { stmt in
            bindText(stmt, 1, iso.string(from: completedAt))
            bindText(stmt, 2, id)
        }
    }

    /// The most recent still-`active` read, or `nil` if none — the candidate the
    /// launch screen offers to resume.
    public func mostRecentActive() throws -> ReadItem? {
        try readItems("WHERE status = 'active' AND document_id IS NULL ORDER BY updated_at DESC LIMIT 1;").first
    }

    /// The `limit` most recently touched reads, newest first, for the recents list.
    public func recentReads(limit: Int) throws -> [ReadItem] {
        try readItems("WHERE document_id IS NULL ORDER BY updated_at DESC LIMIT \(max(0, limit));")
    }

    /// Pinned reads, ordered by their actual reading recency. Pinning and
    /// unpinning deliberately do not make a read look newly opened.
    public func pinnedReads() throws -> [ReadItem] {
        try readItems("WHERE is_pinned = 1 AND document_id IS NULL ORDER BY updated_at DESC;")
    }

    /// One read by id (e.g. resuming a chosen recent), or `nil` if absent.
    public func readItem(id: String) throws -> ReadItem? {
        var found: ReadItem?
        try query("\(readItemSelect) WHERE id = ? LIMIT 1;", bind: { bindText($0, 1, id) },
                  each: { found = Self.readItem(from: $0, iso: self.iso) })
        return found
    }

    /// Rename a read (the recents inline edit) and bump `updated_at`. A `nil` title
    /// clears it back to "Untitled" at display time; the caller trims and decides.
    public func updateReadTitle(id: String, title: String?, updatedAt: Date) throws {
        try run("UPDATE read_items SET title = ?, updated_at = ? WHERE id = ?;") { stmt in
            bindText(stmt, 1, title)
            bindText(stmt, 2, iso.string(from: updatedAt))
            bindText(stmt, 3, id)
        }
    }

    /// Move a read on or off the Pinned shelf without changing its recency.
    public func setReadPinned(id: String, isPinned: Bool) throws {
        try run("UPDATE read_items SET is_pinned = ? WHERE id = ?;") { stmt in
            bindInt(stmt, 1, isPinned ? 1 : 0)
            bindText(stmt, 2, id)
        }
    }

    /// Forget a read entirely (recents swipe-delete).
    public func deleteReadItem(id: String) throws {
        try run("DELETE FROM read_items WHERE id = ?;") { bindText($0, 1, id) }
    }

    private let readItemSelect = """
    SELECT id, title, body, source, source_path, text_hash, word_count,
           created_at, updated_at, completed_at, last_token_index, last_wpm,
           reading_hand, status, tokenizer_version, last_char_offset, is_pinned,
           document_id, section_id, section_ordinal
    FROM read_items
    """

    private func readItems(_ tail: String) throws -> [ReadItem] {
        var out: [ReadItem] = []
        try query("\(readItemSelect) \(tail)", bind: { _ in }, each: { out.append(Self.readItem(from: $0, iso: self.iso)) })
        return out
    }

    private static func readItem(from stmt: OpaquePointer?, iso: ISO8601DateFormatter) -> ReadItem {
        ReadItem(
            id: columnText(stmt, 0) ?? "",
            title: columnText(stmt, 1),
            body: columnText(stmt, 2) ?? "",
            source: ReadSource(rawValue: columnText(stmt, 3) ?? "manual") ?? .manual,
            sourcePath: columnText(stmt, 4),
            textHash: columnText(stmt, 5),
            wordCount: Int(sqlite3_column_int64(stmt, 6)),
            createdAt: iso.date(from: columnText(stmt, 7) ?? "") ?? Date(timeIntervalSince1970: 0),
            updatedAt: iso.date(from: columnText(stmt, 8) ?? "") ?? Date(timeIntervalSince1970: 0),
            completedAt: columnText(stmt, 9).flatMap { iso.date(from: $0) },
            lastTokenIndex: Int(sqlite3_column_int64(stmt, 10)),
            lastWpm: Int(sqlite3_column_int64(stmt, 11)),
            readingHand: columnText(stmt, 12) ?? "right",
            status: ReadStatus(rawValue: columnText(stmt, 13) ?? "active") ?? .active,
            tokenizerVersion: Int(sqlite3_column_int64(stmt, 14)),
            lastCharOffset: Int(sqlite3_column_int64(stmt, 15)),
            isPinned: sqlite3_column_int64(stmt, 16) == 1,
            documentId: columnText(stmt, 17),
            sectionId: columnText(stmt, 18),
            sectionOrdinal: sqlite3_column_type(stmt, 19) == SQLITE_NULL
                ? nil : Int(sqlite3_column_int64(stmt, 19))
        )
    }

    // MARK: PDF documents

    public func upsertDocument(_ document: ImportedDocument) throws {
        try upsertDocumentRow(document)
    }

    public func document(id: String) throws -> ImportedDocument? {
        var found: ImportedDocument?
        try query("\(documentSelect) WHERE id = ? LIMIT 1;", bind: { bindText($0, 1, id) }) {
            found = self.document(from: $0)
        }
        return found
    }

    public func document(sourceFileHash: String) throws -> ImportedDocument? {
        var found: ImportedDocument?
        try query("\(documentSelect) WHERE source_file_hash = ? ORDER BY created_at DESC LIMIT 1;",
                  bind: { bindText($0, 1, sourceFileHash) }) {
            found = self.document(from: $0)
        }
        return found
    }

    /// Incomplete imports worth offering after relaunch. Terminal failure and
    /// cancellation records remain inspectable by id but are not auto-resumed.
    public func recoverableDocuments() throws -> [ImportedDocument] {
        try documentRows("""
        WHERE d.import_state IN ('provisional', 'extracting', 'proofing', 'sectioning')
        ORDER BY d.updated_at DESC;
        """)
    }

    public func readyDocuments() throws -> [ImportedDocument] {
        try documentRows("WHERE d.import_state = 'ready' ORDER BY d.is_pinned DESC, d.updated_at DESC;")
    }

    public func updateDocumentState(
        id: String,
        state: PDFImportState,
        checkpointPage: Int? = nil,
        failureMessage: String? = nil,
        updatedAt: Date
    ) throws {
        let sql = """
        UPDATE imported_documents
        SET import_state = ?, checkpoint_page = COALESCE(?, checkpoint_page),
            failure_message = ?, updated_at = ?
        WHERE id = ?;
        """
        try run(sql) { stmt in
            bindText(stmt, 1, state.rawValue)
            bindInt(stmt, 2, checkpointPage)
            bindText(stmt, 3, failureMessage)
            bindText(stmt, 4, iso.string(from: updatedAt))
            bindText(stmt, 5, id)
        }
    }

    /// Atomically advances a provisional import and persists the blocks produced
    /// for its latest page. A crash can therefore never advertise a checkpoint
    /// whose canonical blocks were not committed.
    public func saveImportCheckpoint(
        _ document: ImportedDocument,
        pageBlocks: [DocumentBlock]
    ) throws {
        guard pageBlocks.allSatisfy({ $0.documentId == document.id }) else {
            throw SkimStoreError.coding("Import checkpoint contains blocks from another document")
        }
        try exec("BEGIN IMMEDIATE;")
        do {
            try upsertDocumentRow(document)
            for block in pageBlocks { try upsertBlockRow(block) }
            try exec("COMMIT;")
        } catch {
            try? exec("ROLLBACK;")
            throw error
        }
    }

    /// Atomically publishes the completed extraction as the editable Proof
    /// snapshot. Blocks, automatic flags, and lifecycle state become visible
    /// together or not at all.
    public func saveExtractedProof(
        _ document: ImportedDocument,
        blocks: [DocumentBlock],
        flags: [DocumentFlag]
    ) throws {
        guard blocks.allSatisfy({ $0.documentId == document.id }),
              flags.allSatisfy({ $0.documentId == document.id }) else {
            throw SkimStoreError.coding("Extracted Proof contains mismatched document identifiers")
        }
        try exec("BEGIN IMMEDIATE;")
        do {
            try run("DELETE FROM document_flags WHERE document_id = ?;") {
                bindText($0, 1, document.id)
            }
            try run("DELETE FROM document_blocks WHERE document_id = ?;") {
                bindText($0, 1, document.id)
            }
            for block in blocks { try upsertBlockRow(block) }
            for flag in flags { try upsertFlagRow(flag) }
            try upsertDocumentRow(document)
            try exec("COMMIT;")
        } catch {
            try? exec("ROLLBACK;")
            throw error
        }
    }

    public func updateDocumentTitle(id: String, title: String, updatedAt: Date) throws {
        try run("UPDATE imported_documents SET title = ?, updated_at = ? WHERE id = ?;") { stmt in
            bindText(stmt, 1, title)
            bindText(stmt, 2, iso.string(from: updatedAt))
            bindText(stmt, 3, id)
        }
    }

    public func setDocumentPinned(id: String, isPinned: Bool) throws {
        try run("UPDATE imported_documents SET is_pinned = ? WHERE id = ?;") { stmt in
            bindInt(stmt, 1, isPinned ? 1 : 0)
            bindText(stmt, 2, id)
        }
    }

    public func setActiveSection(documentId: String, sectionId: String?, updatedAt: Date) throws {
        try run("UPDATE imported_documents SET active_section_id = ?, updated_at = ? WHERE id = ?;") { stmt in
            bindText(stmt, 1, sectionId)
            bindText(stmt, 2, iso.string(from: updatedAt))
            bindText(stmt, 3, documentId)
        }
    }

    /// Call after the retained file is successfully removed. Parsed sections and
    /// progress survive; Source Lens can key off `sourceAvailability`.
    public func markDocumentSourceDeleted(id: String, updatedAt: Date) throws {
        try run("""
        UPDATE imported_documents
        SET source_availability = 'deleted', local_source_path = NULL, updated_at = ?
        WHERE id = ?;
        """) { stmt in
            bindText(stmt, 1, iso.string(from: updatedAt))
            bindText(stmt, 2, id)
        }
    }

    public func deleteDocument(id: String) throws {
        try run("DELETE FROM imported_documents WHERE id = ?;") { bindText($0, 1, id) }
    }

    public func document(forReadItemId readItemId: String) throws -> ImportedDocument? {
        var found: ImportedDocument?
        try query("""
        SELECT d.id, d.title, d.author, d.source_filename, d.source_url,
               d.local_source_path, d.source_file_hash, d.page_count,
               d.import_state, d.checkpoint_page, d.import_version,
               d.warnings_json, d.source_availability, d.failure_message,
               d.created_at, d.updated_at, d.approved_at, d.is_pinned,
               d.active_section_id,
               a.state, a.progress, a.normalized_text_path, a.manifest_path,
               a.duration, a.byte_count, a.voice, a.model, a.generated_at,
               a.generation_version, a.error_message, a.updated_at
        FROM imported_documents d
        JOIN read_items r ON r.document_id = d.id
        LEFT JOIN document_audio a ON a.document_id = d.id
        WHERE r.id = ? LIMIT 1;
        """, bind: { bindText($0, 1, readItemId) }) { found = self.document(from: $0) }
        return found
    }

    private let documentSelect = """
    SELECT d.id, d.title, d.author, d.source_filename, d.source_url, d.local_source_path,
           d.source_file_hash, d.page_count, d.import_state, d.checkpoint_page,
           d.import_version, d.warnings_json, d.source_availability, d.failure_message,
           d.created_at, d.updated_at, d.approved_at, d.is_pinned, d.active_section_id,
           a.state, a.progress, a.normalized_text_path, a.manifest_path,
           a.duration, a.byte_count, a.voice, a.model, a.generated_at,
           a.generation_version, a.error_message, a.updated_at
    FROM imported_documents d
    LEFT JOIN document_audio a ON a.document_id = d.id
    """

    private func upsertDocumentRow(_ document: ImportedDocument) throws {
        let warnings = try encodeJSON(document.warnings)
        try run("""
        INSERT INTO imported_documents
          (id, title, author, source_filename, source_url, local_source_path,
           source_file_hash, page_count, import_state, checkpoint_page,
           import_version, warnings_json, source_availability, failure_message,
           created_at, updated_at, approved_at, is_pinned, active_section_id)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
          title = excluded.title, author = excluded.author,
          source_filename = excluded.source_filename, source_url = excluded.source_url,
          local_source_path = excluded.local_source_path,
          source_file_hash = excluded.source_file_hash, page_count = excluded.page_count,
          import_state = excluded.import_state, checkpoint_page = excluded.checkpoint_page,
          import_version = excluded.import_version, warnings_json = excluded.warnings_json,
          source_availability = excluded.source_availability,
          failure_message = excluded.failure_message, updated_at = excluded.updated_at,
          approved_at = excluded.approved_at, is_pinned = excluded.is_pinned,
          active_section_id = excluded.active_section_id;
        """) { stmt in
            bindText(stmt, 1, document.id)
            bindText(stmt, 2, document.title)
            bindText(stmt, 3, document.author)
            bindText(stmt, 4, document.sourceFilename)
            bindText(stmt, 5, document.sourceURL)
            bindText(stmt, 6, document.localSourcePath)
            bindText(stmt, 7, document.sourceFileHash)
            bindInt(stmt, 8, document.pageCount)
            bindText(stmt, 9, document.importState.rawValue)
            bindInt(stmt, 10, document.checkpointPage)
            bindInt(stmt, 11, document.importVersion)
            bindText(stmt, 12, warnings)
            bindText(stmt, 13, document.sourceAvailability.rawValue)
            bindText(stmt, 14, document.failureMessage)
            bindText(stmt, 15, iso.string(from: document.createdAt))
            bindText(stmt, 16, iso.string(from: document.updatedAt))
            bindText(stmt, 17, document.approvedAt.map { iso.string(from: $0) })
            bindInt(stmt, 18, document.isPinned ? 1 : 0)
            bindText(stmt, 19, document.activeSectionId)
        }
    }

    private func documentRows(_ tail: String) throws -> [ImportedDocument] {
        var result: [ImportedDocument] = []
        try query("\(documentSelect) \(tail)", bind: { _ in }) { result.append(self.document(from: $0)) }
        return result
    }

    private func document(from stmt: OpaquePointer?) -> ImportedDocument {
        let audio: DocumentAudioMetadata?
        if let rawState = text(stmt, 19),
           let voice = text(stmt, 25),
           let model = text(stmt, 26) {
            let progress = double(stmt, 20) ?? 0
            let state: AudioGenerationState = switch rawState {
            case "preparing": .preparing
            case "generating": .generating(progress: progress)
            case "paused": .paused(progress: progress)
            case "ready": .ready
            case "failed": .failed(text(stmt, 29) ?? "Audio generation failed.")
            default: .none
            }
            audio = DocumentAudioMetadata(
                state: state,
                normalizedTextPath: text(stmt, 21) ?? "normalized.txt",
                manifestPath: text(stmt, 22) ?? "audio/manifest.json",
                duration: double(stmt, 23) ?? 0,
                byteCount: Int64(sqlite3_column_int64(stmt, 24)),
                voice: voice,
                model: model,
                generatedAt: text(stmt, 27).flatMap { iso.date(from: $0) },
                generationVersion: int(stmt, 28) ?? 1,
                updatedAt: date(stmt, 30))
        } else {
            audio = nil
        }
        return ImportedDocument(
            id: text(stmt, 0) ?? "",
            title: text(stmt, 1) ?? "Untitled",
            author: text(stmt, 2),
            sourceFilename: text(stmt, 3) ?? "document.pdf",
            sourceURL: text(stmt, 4),
            localSourcePath: text(stmt, 5),
            sourceFileHash: text(stmt, 6),
            pageCount: int(stmt, 7) ?? 0,
            importState: PDFImportState(rawValue: text(stmt, 8) ?? "provisional") ?? .provisional,
            checkpointPage: int(stmt, 9) ?? -1,
            importVersion: int(stmt, 10) ?? 1,
            warnings: decodeJSON([String].self, from: text(stmt, 11)) ?? [],
            sourceAvailability: PDFSourceAvailability(rawValue: text(stmt, 12) ?? "missing") ?? .missing,
            failureMessage: text(stmt, 13),
            createdAt: date(stmt, 14),
            updatedAt: date(stmt, 15),
            approvedAt: text(stmt, 16).flatMap { iso.date(from: $0) },
            isPinned: int(stmt, 17) == 1,
            activeSectionId: text(stmt, 18),
            audio: audio
        )
    }

    // MARK: Document audio

    /// Associate the latest resumable playlist state with the existing document.
    /// The manifest and chunks are committed to the filesystem first; this row is
    /// a compact library projection and can always be rebuilt from that manifest.
    public func upsertDocumentAudio(documentId: String, metadata: DocumentAudioMetadata) throws {
        let fields: (state: String, progress: Double, message: String?) = switch metadata.state {
        case .none: ("none", 0, nil)
        case .preparing: ("preparing", 0, nil)
        case .generating(let progress): ("generating", progress, nil)
        case .paused(let progress): ("paused", progress, nil)
        case .ready: ("ready", 1, nil)
        case .failed(let message): ("failed", 0, message)
        }
        try run("""
        INSERT INTO document_audio
          (document_id, state, progress, normalized_text_path, manifest_path,
           duration, byte_count, voice, model, generated_at,
           generation_version, error_message, updated_at)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(document_id) DO UPDATE SET
          state = excluded.state, progress = excluded.progress,
          normalized_text_path = excluded.normalized_text_path,
          manifest_path = excluded.manifest_path, duration = excluded.duration,
          byte_count = excluded.byte_count, voice = excluded.voice,
          model = excluded.model, generated_at = excluded.generated_at,
          generation_version = excluded.generation_version,
          error_message = excluded.error_message, updated_at = excluded.updated_at;
        """) { stmt in
            bindText(stmt, 1, documentId)
            bindText(stmt, 2, fields.state)
            bindDouble(stmt, 3, fields.progress)
            bindText(stmt, 4, metadata.normalizedTextPath)
            bindText(stmt, 5, metadata.manifestPath)
            bindDouble(stmt, 6, metadata.duration)
            bindInt(stmt, 7, Int(clamping: metadata.byteCount))
            bindText(stmt, 8, metadata.voice)
            bindText(stmt, 9, metadata.model)
            bindText(stmt, 10, metadata.generatedAt.map { iso.string(from: $0) })
            bindInt(stmt, 11, metadata.generationVersion)
            bindText(stmt, 12, fields.message)
            bindText(stmt, 13, iso.string(from: metadata.updatedAt))
        }
    }

    public func removeDocumentAudio(documentId: String) throws {
        try run("DELETE FROM document_audio WHERE document_id = ?;") {
            bindText($0, 1, documentId)
        }
    }

    // MARK: PDF blocks

    public func upsertBlock(_ block: DocumentBlock) throws {
        try upsertBlockRow(block)
    }

    /// Efficient page-checkpoint write; all blocks in the call commit atomically.
    public func upsertBlocks(_ blocks: [DocumentBlock]) throws {
        guard !blocks.isEmpty else { return }
        try exec("BEGIN IMMEDIATE;")
        do {
            for block in blocks { try upsertBlockRow(block) }
            try exec("COMMIT;")
        } catch {
            try? exec("ROLLBACK;")
            throw error
        }
    }

    public func replaceBlocks(documentId: String, with blocks: [DocumentBlock]) throws {
        try exec("BEGIN IMMEDIATE;")
        do {
            try run("DELETE FROM document_blocks WHERE document_id = ?;") { bindText($0, 1, documentId) }
            for block in blocks { try upsertBlockRow(block) }
            try exec("COMMIT;")
        } catch {
            try? exec("ROLLBACK;")
            throw error
        }
    }

    public func blocks(documentId: String, includeExcluded: Bool = true) throws -> [DocumentBlock] {
        var result: [DocumentBlock] = []
        let excludedClause = includeExcluded ? "" : " AND is_excluded = 0"
        try query("""
        \(blockSelect) WHERE document_id = ?\(excludedClause) ORDER BY ordinal ASC, id ASC;
        """, bind: { bindText($0, 1, documentId) }) { result.append(self.block(from: $0)) }
        return result
    }

    public func blocks(
        documentId: String,
        pageIndex: Int,
        includeExcluded: Bool = true
    ) throws -> [DocumentBlock] {
        var result: [DocumentBlock] = []
        let excludedClause = includeExcluded ? "" : " AND is_excluded = 0"
        try query("""
        \(blockSelect)
        WHERE document_id = ? AND page_start <= ? AND page_end >= ?\(excludedClause)
        ORDER BY ordinal ASC, id ASC;
        """, bind: { stmt in
            bindText(stmt, 1, documentId)
            bindInt(stmt, 2, pageIndex)
            bindInt(stmt, 3, pageIndex)
        }) { result.append(self.block(from: $0)) }
        return result
    }

    public func block(id: String) throws -> DocumentBlock? {
        var found: DocumentBlock?
        try query("\(blockSelect) WHERE id = ? LIMIT 1;", bind: { bindText($0, 1, id) }) {
            found = self.block(from: $0)
        }
        return found
    }

    /// Resolve a reader UTF-16 cursor to the final assembled block and its PDF
    /// geometry. Separator whitespace falls back to the preceding mapped block.
    public func sourceBlock(sectionId: String, charOffset: Int) throws -> DocumentBlock? {
        var found: DocumentBlock?
        try query("""
        \(blockSelect)
        WHERE section_id = ? AND canonical_start_utf16 <= ?
          AND canonical_start_utf16 + canonical_length_utf16 > ?
        ORDER BY canonical_start_utf16 DESC LIMIT 1;
        """, bind: { stmt in
            bindText(stmt, 1, sectionId)
            bindInt(stmt, 2, max(0, charOffset))
            bindInt(stmt, 3, max(0, charOffset))
        }) { found = self.block(from: $0) }
        if found == nil {
            try query("""
            \(blockSelect)
            WHERE section_id = ? AND canonical_start_utf16 <= ?
            ORDER BY canonical_start_utf16 DESC LIMIT 1;
            """, bind: { stmt in
                bindText(stmt, 1, sectionId)
                bindInt(stmt, 2, max(0, charOffset))
            }) { found = self.block(from: $0) }
        }
        return found
    }

    public func deleteBlock(id: String) throws {
        try run("DELETE FROM document_blocks WHERE id = ?;") { bindText($0, 1, id) }
    }

    /// Atomically collapse one proof block into another, retargeting any flags
    /// before the removed row's foreign key can null them. Ordinals after the
    /// removed row shift in one indexed SQL update rather than re-encoding every
    /// source geometry blob in a long document.
    public func mergeBlocks(
        keeping replacement: DocumentBlock,
        removingBlockID: String,
        removedOrdinal: Int
    ) throws {
        guard replacement.id != removingBlockID,
              removedOrdinal > replacement.ordinal else {
            throw SkimStoreError.coding("Invalid proof block merge")
        }
        try exec("BEGIN IMMEDIATE;")
        do {
            try upsertBlockRow(replacement)
            try run("UPDATE document_flags SET block_id = ? WHERE block_id = ?;") { stmt in
                bindText(stmt, 1, replacement.id)
                bindText(stmt, 2, removingBlockID)
            }
            try run("DELETE FROM document_blocks WHERE id = ? AND document_id = ?;") { stmt in
                bindText(stmt, 1, removingBlockID)
                bindText(stmt, 2, replacement.documentId)
            }
            try run("""
            UPDATE document_blocks
            SET ordinal = ordinal - 1
            WHERE document_id = ? AND ordinal > ?;
            """) { stmt in
                bindText(stmt, 1, replacement.documentId)
                bindInt(stmt, 2, removedOrdinal)
            }
            try exec("COMMIT;")
        } catch {
            try? exec("ROLLBACK;")
            throw error
        }
    }

    /// Atomically replace one block with two and shift only the following
    /// ordinal column. Source-region JSON for unrelated blocks is untouched.
    public func splitBlock(
        keeping first: DocumentBlock,
        inserting second: DocumentBlock
    ) throws {
        guard first.id != second.id,
              first.documentId == second.documentId,
              second.ordinal == first.ordinal + 1 else {
            throw SkimStoreError.coding("Invalid proof block split")
        }
        try exec("BEGIN IMMEDIATE;")
        do {
            try run("""
            UPDATE document_blocks
            SET ordinal = ordinal + 1
            WHERE document_id = ? AND ordinal >= ? AND id != ?;
            """) { stmt in
                bindText(stmt, 1, first.documentId)
                bindInt(stmt, 2, second.ordinal)
                bindText(stmt, 3, first.id)
            }
            try upsertBlockRow(first)
            try upsertBlockRow(second)
            try exec("COMMIT;")
        } catch {
            try? exec("ROLLBACK;")
            throw error
        }
    }

    private let blockSelect = """
    SELECT id, document_id, kind, extracted_text, reading_text, original_ordinal,
           ordinal, heading_level, page_start, page_end, extraction_confidence,
           is_excluded, review_status, source_regions_json, section_id,
           canonical_start_utf16, canonical_length_utf16, created_at, updated_at
    FROM document_blocks
    """

    private func upsertBlockRow(_ block: DocumentBlock) throws {
        let regions = try encodeJSON(block.sourceRegions)
        try run("""
        INSERT INTO document_blocks
          (id, document_id, kind, extracted_text, reading_text, original_ordinal,
           ordinal, heading_level, page_start, page_end, extraction_confidence,
           is_excluded, review_status, source_regions_json, section_id,
           canonical_start_utf16, canonical_length_utf16, created_at, updated_at)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
          kind = excluded.kind, extracted_text = excluded.extracted_text,
          reading_text = excluded.reading_text,
          ordinal = excluded.ordinal, heading_level = excluded.heading_level,
          page_start = excluded.page_start, page_end = excluded.page_end,
          extraction_confidence = excluded.extraction_confidence,
          is_excluded = excluded.is_excluded, review_status = excluded.review_status,
          source_regions_json = excluded.source_regions_json,
          section_id = excluded.section_id,
          canonical_start_utf16 = excluded.canonical_start_utf16,
          canonical_length_utf16 = excluded.canonical_length_utf16,
          updated_at = excluded.updated_at;
        """) { stmt in
            bindText(stmt, 1, block.id)
            bindText(stmt, 2, block.documentId)
            bindText(stmt, 3, block.kind.rawValue)
            bindText(stmt, 4, block.extractedText)
            bindText(stmt, 5, block.readingText)
            bindInt(stmt, 6, block.originalOrdinal)
            bindInt(stmt, 7, block.ordinal)
            bindInt(stmt, 8, block.headingLevel)
            bindInt(stmt, 9, block.pageStart)
            bindInt(stmt, 10, block.pageEnd)
            bindDouble(stmt, 11, block.extractionConfidence)
            bindInt(stmt, 12, block.isExcluded ? 1 : 0)
            bindText(stmt, 13, block.reviewStatus.rawValue)
            bindText(stmt, 14, regions)
            bindText(stmt, 15, block.sectionId)
            bindInt(stmt, 16, block.canonicalRange?.location)
            bindInt(stmt, 17, block.canonicalRange?.length)
            bindText(stmt, 18, iso.string(from: block.createdAt))
            bindText(stmt, 19, iso.string(from: block.updatedAt))
        }
    }

    private func block(from stmt: OpaquePointer?) -> DocumentBlock {
        let start = int(stmt, 15)
        let length = int(stmt, 16)
        return DocumentBlock(
            id: text(stmt, 0) ?? "",
            documentId: text(stmt, 1) ?? "",
            kind: DocumentBlockKind(rawValue: text(stmt, 2) ?? "paragraph") ?? .paragraph,
            extractedText: text(stmt, 3) ?? "",
            readingText: text(stmt, 4) ?? "",
            originalOrdinal: int(stmt, 5) ?? 0,
            ordinal: int(stmt, 6),
            headingLevel: int(stmt, 7),
            pageStart: int(stmt, 8) ?? 0,
            pageEnd: int(stmt, 9),
            extractionConfidence: double(stmt, 10) ?? 0,
            isExcluded: int(stmt, 11) == 1,
            reviewStatus: DocumentReviewStatus(rawValue: text(stmt, 12) ?? "unreviewed") ?? .unreviewed,
            sourceRegions: decodeJSON([SourceRegion].self, from: text(stmt, 13)) ?? [],
            sectionId: text(stmt, 14),
            canonicalRange: start.flatMap { location in length.map { UTF16TextRange(location: location, length: $0) } },
            createdAt: date(stmt, 17),
            updatedAt: date(stmt, 18)
        )
    }

    // MARK: PDF sections

    public func upsertSection(_ section: DocumentSection) throws {
        try upsertSectionRow(section)
    }

    public func sections(documentId: String) throws -> [DocumentSection] {
        var result: [DocumentSection] = []
        try query("\(sectionSelect) WHERE document_id = ? ORDER BY ordinal ASC, id ASC;",
                  bind: { bindText($0, 1, documentId) }) {
            result.append(self.section(from: $0))
        }
        return result
    }

    public func section(id: String) throws -> DocumentSection? {
        var found: DocumentSection?
        try query("\(sectionSelect) WHERE id = ? LIMIT 1;", bind: { bindText($0, 1, id) }) {
            found = self.section(from: $0)
        }
        return found
    }

    public func section(forReadItemId readItemId: String) throws -> DocumentSection? {
        var found: DocumentSection?
        try query("\(sectionSelect) WHERE read_item_id = ? LIMIT 1;",
                  bind: { bindText($0, 1, readItemId) }) { found = self.section(from: $0) }
        return found
    }

    public func firstSection(documentId: String) throws -> DocumentSection? {
        try sections(documentId: documentId).first
    }

    /// Explicit active section wins. Otherwise return the first incomplete child,
    /// then the first section for a fully completed document.
    /// Index reads by section, keeping the most recently updated read when two
    /// share a section. `read_items.section_id` carries no unique index, so a
    /// trapping `Dictionary(uniqueKeysWithValues:)` here would turn one stray
    /// duplicate row into a crash on every library refresh (every launch).
    static func newestReadBySection(_ reads: [ReadItem]) -> [String: ReadItem] {
        Dictionary(reads.compactMap { read in read.sectionId.map { ($0, read) } },
                   uniquingKeysWith: { a, b in a.updatedAt >= b.updatedAt ? a : b })
    }

    public func activeSection(documentId: String) throws -> DocumentSection? {
        let all = try sections(documentId: documentId)
        guard !all.isEmpty else { return nil }
        let reads = try readItems(documentId: documentId)
        let bySection = Self.newestReadBySection(reads)
        if let activeId = try document(id: documentId)?.activeSectionId,
           let active = all.first(where: { $0.id == activeId }),
           bySection[active.id]?.status != .completed {
            return active
        }
        return all.first { bySection[$0.id]?.status != .completed } ?? all[0]
    }

    public func replaceSections(documentId: String, with sections: [DocumentSection]) throws {
        try exec("BEGIN IMMEDIATE;")
        do {
            try run("DELETE FROM document_sections WHERE document_id = ?;") { bindText($0, 1, documentId) }
            for section in sections { try upsertSectionRow(section) }
            try exec("COMMIT;")
        } catch {
            try? exec("ROLLBACK;")
            throw error
        }
    }

    public func deleteSection(id: String) throws {
        try run("DELETE FROM document_sections WHERE id = ?;") { bindText($0, 1, id) }
    }

    private let sectionSelect = """
    SELECT id, document_id, read_item_id, title, ordinal, origin, block_ids_json,
           page_start, page_end, word_count, created_at, updated_at
    FROM document_sections
    """

    private func upsertSectionRow(_ section: DocumentSection) throws {
        let blockIds = try encodeJSON(section.blockIds)
        try run("""
        INSERT INTO document_sections
          (id, document_id, read_item_id, title, ordinal, origin, block_ids_json,
           page_start, page_end, word_count, created_at, updated_at)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
          read_item_id = excluded.read_item_id, title = excluded.title,
          ordinal = excluded.ordinal, origin = excluded.origin,
          block_ids_json = excluded.block_ids_json, page_start = excluded.page_start,
          page_end = excluded.page_end, word_count = excluded.word_count,
          updated_at = excluded.updated_at;
        """) { stmt in
            bindText(stmt, 1, section.id)
            bindText(stmt, 2, section.documentId)
            bindText(stmt, 3, section.readItemId)
            bindText(stmt, 4, section.title)
            bindInt(stmt, 5, section.ordinal)
            bindText(stmt, 6, section.origin.rawValue)
            bindText(stmt, 7, blockIds)
            bindInt(stmt, 8, section.pageStart)
            bindInt(stmt, 9, section.pageEnd)
            bindInt(stmt, 10, section.wordCount)
            bindText(stmt, 11, iso.string(from: section.createdAt))
            bindText(stmt, 12, iso.string(from: section.updatedAt))
        }
    }

    private func section(from stmt: OpaquePointer?) -> DocumentSection {
        DocumentSection(
            id: text(stmt, 0) ?? "",
            documentId: text(stmt, 1) ?? "",
            readItemId: text(stmt, 2),
            title: text(stmt, 3) ?? "Untitled",
            ordinal: int(stmt, 4) ?? 0,
            origin: DocumentSectionOrigin(rawValue: text(stmt, 5) ?? "automatic") ?? .automatic,
            blockIds: decodeJSON([String].self, from: text(stmt, 6)) ?? [],
            pageStart: int(stmt, 7) ?? 0,
            pageEnd: int(stmt, 8) ?? 0,
            wordCount: int(stmt, 9) ?? 0,
            createdAt: date(stmt, 10),
            updatedAt: date(stmt, 11)
        )
    }

    // MARK: PDF proof flags

    public func upsertFlag(_ flag: DocumentFlag) throws {
        try upsertFlagRow(flag)
    }

    private func upsertFlagRow(_ flag: DocumentFlag) throws {
        let region = try flag.sourceRegion.map(encodeJSON)
        try run("""
        INSERT INTO document_flags
          (id, document_id, block_id, kind, note, status, source_region_json,
           created_at, updated_at)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
          block_id = excluded.block_id, kind = excluded.kind, note = excluded.note,
          status = excluded.status, source_region_json = excluded.source_region_json,
          updated_at = excluded.updated_at;
        """) { stmt in
            bindText(stmt, 1, flag.id)
            bindText(stmt, 2, flag.documentId)
            bindText(stmt, 3, flag.blockId)
            bindText(stmt, 4, flag.kind.rawValue)
            bindText(stmt, 5, flag.note)
            bindText(stmt, 6, flag.status.rawValue)
            bindText(stmt, 7, region)
            bindText(stmt, 8, iso.string(from: flag.createdAt))
            bindText(stmt, 9, iso.string(from: flag.updatedAt))
        }
    }

    public func flags(documentId: String, status: DocumentFlagStatus? = nil) throws -> [DocumentFlag] {
        var result: [DocumentFlag] = []
        let filter = status == nil ? "" : " AND status = ?"
        try query("""
        SELECT id, document_id, block_id, kind, note, status, source_region_json,
               created_at, updated_at
        FROM document_flags WHERE document_id = ?\(filter) ORDER BY created_at ASC, id ASC;
        """, bind: { stmt in
            bindText(stmt, 1, documentId)
            if let status { bindText(stmt, 2, status.rawValue) }
        }) { stmt in
            result.append(DocumentFlag(
                id: self.text(stmt, 0) ?? "",
                documentId: self.text(stmt, 1) ?? "",
                blockId: self.text(stmt, 2),
                kind: DocumentFlagKind(rawValue: self.text(stmt, 3) ?? "other") ?? .other,
                note: self.text(stmt, 4),
                status: DocumentFlagStatus(rawValue: self.text(stmt, 5) ?? "unresolved") ?? .unresolved,
                sourceRegion: self.decodeJSON(SourceRegion.self, from: self.text(stmt, 6)),
                createdAt: self.date(stmt, 7),
                updatedAt: self.date(stmt, 8)
            ))
        }
        return result
    }

    public func setFlagStatus(id: String, status: DocumentFlagStatus, updatedAt: Date) throws {
        try run("UPDATE document_flags SET status = ?, updated_at = ? WHERE id = ?;") { stmt in
            bindText(stmt, 1, status.rawValue)
            bindText(stmt, 2, iso.string(from: updatedAt))
            bindText(stmt, 3, id)
        }
    }

    /// Resolve every open flag for a proof block and persist its reviewed state
    /// as one unit. The UI must never show a resolved card whose block update was
    /// rejected (or the reverse).
    public func resolveFlagsAndReviewBlock(
        _ block: DocumentBlock,
        updatedAt: Date
    ) throws {
        try exec("BEGIN IMMEDIATE;")
        do {
            try run("""
            UPDATE document_flags
            SET status = 'resolved', updated_at = ?
            WHERE block_id = ? AND status = 'unresolved';
            """) { stmt in
                bindText(stmt, 1, iso.string(from: updatedAt))
                bindText(stmt, 2, block.id)
            }
            try upsertBlockRow(block)
            try exec("COMMIT;")
        } catch {
            try? exec("ROLLBACK;")
            throw error
        }
    }

    public func deleteFlag(id: String) throws {
        try run("DELETE FROM document_flags WHERE id = ?;") { bindText($0, 1, id) }
    }

    // MARK: Document finalization and library

    /// Atomically replaces a document's approved sections, child reads, and the
    /// assembled block ranges used by Source Lens.
    public func finalizeDocument(
        _ document: ImportedDocument,
        sections: [DocumentSection],
        readItems: [ReadItem],
        assembledBlocks: [DocumentBlock],
        proofBlocks: [DocumentBlock]? = nil,
        flags: [DocumentFlag]? = nil
    ) throws {
        guard sections.allSatisfy({ $0.documentId == document.id }),
              readItems.allSatisfy({ $0.documentId == document.id }),
              assembledBlocks.allSatisfy({ $0.documentId == document.id }),
              proofBlocks?.allSatisfy({ $0.documentId == document.id }) ?? true,
              flags?.allSatisfy({ $0.documentId == document.id }) ?? true else {
            throw SkimStoreError.coding("Document finalization contains mismatched document identifiers")
        }
        try exec("BEGIN IMMEDIATE;")
        do {
            try upsertDocumentRow(document)
            try run("DELETE FROM document_sections WHERE document_id = ?;") { bindText($0, 1, document.id) }
            try run("DELETE FROM read_items WHERE document_id = ?;") { bindText($0, 1, document.id) }
            if flags != nil {
                try run("DELETE FROM document_flags WHERE document_id = ?;") {
                    bindText($0, 1, document.id)
                }
            }
            if let proofBlocks {
                // Ready-document revisions are drafted outside the approved
                // tables. Publish the exact surviving block set here so a merge
                // cannot leave its removed row behind after atomic approval.
                try run("DELETE FROM document_blocks WHERE document_id = ?;") {
                    bindText($0, 1, document.id)
                }
                for block in proofBlocks { try upsertBlockRow(block) }
            } else {
                try run("""
                UPDATE document_blocks
                SET section_id = NULL, canonical_start_utf16 = NULL, canonical_length_utf16 = NULL
                WHERE document_id = ?;
                """) { bindText($0, 1, document.id) }
            }
            for section in sections { try upsertSectionRow(section) }
            for item in readItems { try upsertReadItem(item) }
            for block in assembledBlocks { try upsertBlockRow(block) }
            if let flags {
                for flag in flags { try upsertFlagRow(flag) }
            }
            try exec("COMMIT;")
        } catch {
            try? exec("ROLLBACK;")
            throw error
        }
    }

    public func readItems(documentId: String) throws -> [ReadItem] {
        var result: [ReadItem] = []
        try query("""
        \(readItemSelect) WHERE document_id = ? ORDER BY section_ordinal ASC, id ASC;
        """, bind: { bindText($0, 1, documentId) }) {
            result.append(Self.readItem(from: $0, iso: self.iso))
        }
        return result
    }

    public func documentSummary(id: String) throws -> ImportedDocumentSummary? {
        guard let document = try document(id: id) else { return nil }
        let sections = try sections(documentId: id)
        let reads = try readItems(documentId: id)
        let bySection = Self.newestReadBySection(reads)
        let total = sections.reduce(0) { $0 + max(0, $1.wordCount) }
        var completedWords = 0
        var completedSections = 0
        for section in sections {
            guard let read = bySection[section.id] else { continue }
            if read.status == .completed {
                completedSections += 1
                completedWords += max(0, section.wordCount)
            } else {
                completedWords += min(max(0, read.lastTokenIndex), max(0, section.wordCount))
            }
        }
        return ImportedDocumentSummary(
            document: document,
            sections: sections,
            totalWordCount: total,
            completedWordCount: min(total, completedWords),
            completedSectionCount: completedSections
        )
    }

    public func documentSummaries() throws -> [ImportedDocumentSummary] {
        try readyDocuments().compactMap { try documentSummary(id: $0.id) }
    }

    // MARK: Comprehension

    /// Write a check and all its questions atomically. Used for both the initial
    /// batch and each user-requested "generate more" follow-up.
    public func insertCheck(_ check: ComprehensionCheck) throws {
        try exec("BEGIN;")
        do {
            try run("""
            INSERT INTO comprehension_checks
              (id, read_id, text_hash, model, prompt_version, generated_at, kind,
               parent_check_id, batch_index, completed_at, score)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """) { stmt in
                bindText(stmt, 1, check.id.uuidString)
                bindText(stmt, 2, check.readId)
                bindText(stmt, 3, check.textHash)
                bindText(stmt, 4, check.model)
                bindInt(stmt, 5, check.promptVersion)
                bindText(stmt, 6, iso.string(from: check.generatedAt))
                bindText(stmt, 7, check.kind.rawValue)
                bindText(stmt, 8, check.parentCheckId?.uuidString)
                bindInt(stmt, 9, check.batchIndex)
                bindText(stmt, 10, check.completedAt.map { iso.string(from: $0) })
                bindInt(stmt, 11, check.score)
            }
            for (ordinal, q) in check.questions.enumerated() {
                try run("""
                INSERT INTO comprehension_questions
                  (id, check_id, ordinal, question, choice_a, choice_b, choice_c, choice_d,
                   correct_choice, explanation, supporting_quote, type,
                   source_start_token_index, source_end_token_index, disputed)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
                """) { stmt in
                    bindText(stmt, 1, q.id.uuidString)
                    bindText(stmt, 2, check.id.uuidString)
                    bindInt(stmt, 3, ordinal)
                    bindText(stmt, 4, q.question)
                    bindText(stmt, 5, q.choices.a)
                    bindText(stmt, 6, q.choices.b)
                    bindText(stmt, 7, q.choices.c)
                    bindText(stmt, 8, q.choices.d)
                    bindText(stmt, 9, q.correctChoice.rawValue)
                    bindText(stmt, 10, q.explanation)
                    bindText(stmt, 11, q.supportingQuote)
                    bindText(stmt, 12, q.type.rawValue)
                    bindInt(stmt, 13, q.sourceStartTokenIndex)
                    bindInt(stmt, 14, q.sourceEndTokenIndex)
                    bindInt(stmt, 15, q.disputed ? 1 : 0)
                }
            }
            try exec("COMMIT;")
        } catch {
            try? exec("ROLLBACK;")
            throw error
        }
    }

    /// The cached initial check for a text under the current prompt version, if any.
    public func initialCheck(textHash: String, model: String, promptVersion: Int) throws -> ComprehensionCheck? {
        var id: String?
        try query("""
        SELECT id FROM comprehension_checks
        WHERE text_hash = ? AND model = ? AND prompt_version = ? AND kind = 'initial'
        ORDER BY generated_at DESC LIMIT 1;
        """, bind: { stmt in
            bindText(stmt, 1, textHash); bindText(stmt, 2, model); bindInt(stmt, 3, promptVersion)
        }, each: { stmt in id = Self.columnText(stmt, 0) })
        guard let id, let uuid = UUID(uuidString: id) else { return nil }
        return try loadCheck(id: uuid)
    }

    public func hasInitialCheck(textHash: String, model: String, promptVersion: Int) throws -> Bool {
        try initialCheck(textHash: textHash, model: model, promptVersion: promptVersion) != nil
    }

    /// All batches for a read (initial + follow-ups), oldest batch first.
    public func checks(forReadId readId: String) throws -> [ComprehensionCheck] {
        var ids: [UUID] = []
        try query("""
        SELECT id FROM comprehension_checks WHERE read_id = ? ORDER BY batch_index ASC, generated_at ASC;
        """, bind: { bindText($0, 1, readId) }, each: { stmt in
            if let s = Self.columnText(stmt, 0), let u = UUID(uuidString: s) { ids.append(u) }
        })
        return try ids.compactMap { try loadCheck(id: $0) }
    }

    public func nextBatchIndex(parentCheckId: UUID) throws -> Int {
        var maxIndex: Int = 0
        try query("""
        SELECT COALESCE(MAX(batch_index), 0) FROM comprehension_checks WHERE parent_check_id = ?;
        """, bind: { bindText($0, 1, parentCheckId.uuidString) },
             each: { maxIndex = Int(sqlite3_column_int64($0, 0)) })
        return maxIndex + 1
    }

    public func setQuestionDisputed(questionId: UUID, disputed: Bool) throws {
        try run("UPDATE comprehension_questions SET disputed = ? WHERE id = ?;") { stmt in
            bindInt(stmt, 1, disputed ? 1 : 0)
            bindText(stmt, 2, questionId.uuidString)
        }
    }

    public func recordAnswer(questionId: UUID, selectedChoice: ChoiceKey, isCorrect: Bool, answeredAt: Date) throws {
        try run("""
        INSERT INTO comprehension_answers (question_id, selected_choice, is_correct, answered_at)
        VALUES (?, ?, ?, ?)
        ON CONFLICT(question_id) DO UPDATE SET
          selected_choice = excluded.selected_choice,
          is_correct = excluded.is_correct,
          answered_at = excluded.answered_at;
        """) { stmt in
            bindText(stmt, 1, questionId.uuidString)
            bindText(stmt, 2, selectedChoice.rawValue)
            bindInt(stmt, 3, isCorrect ? 1 : 0)
            bindText(stmt, 4, iso.string(from: answeredAt))
        }
    }

    /// The user's answers for one check, as questionId → chosen key.
    public func answers(forCheckId checkId: UUID) throws -> [UUID: ChoiceKey] {
        var out: [UUID: ChoiceKey] = [:]
        try query("""
        SELECT a.question_id, a.selected_choice
        FROM comprehension_answers a
        JOIN comprehension_questions q ON q.id = a.question_id
        WHERE q.check_id = ?;
        """, bind: { bindText($0, 1, checkId.uuidString) }, each: { stmt in
            if let qs = Self.columnText(stmt, 0), let qid = UUID(uuidString: qs),
               let cs = Self.columnText(stmt, 1), let key = ChoiceKey(rawValue: cs) {
                out[qid] = key
            }
        })
        return out
    }

    public func markCheckCompleted(checkId: UUID, score: Int, completedAt: Date) throws {
        try run("UPDATE comprehension_checks SET score = ?, completed_at = ? WHERE id = ?;") { stmt in
            bindInt(stmt, 1, score)
            bindText(stmt, 2, iso.string(from: completedAt))
            bindText(stmt, 3, checkId.uuidString)
        }
    }

    private func loadCheck(id: UUID) throws -> ComprehensionCheck? {
        var check: ComprehensionCheck?
        try query("""
        SELECT id, read_id, text_hash, model, prompt_version, generated_at, kind,
               parent_check_id, batch_index, completed_at, score
        FROM comprehension_checks WHERE id = ? LIMIT 1;
        """, bind: { bindText($0, 1, id.uuidString) }, each: { stmt in
            check = ComprehensionCheck(
                id: UUID(uuidString: Self.columnText(stmt, 0) ?? "") ?? id,
                readId: Self.columnText(stmt, 1) ?? "",
                textHash: Self.columnText(stmt, 2) ?? "",
                model: Self.columnText(stmt, 3) ?? "",
                promptVersion: Int(sqlite3_column_int64(stmt, 4)),
                generatedAt: self.iso.date(from: Self.columnText(stmt, 5) ?? "") ?? Date(timeIntervalSince1970: 0),
                kind: ComprehensionGenerationKind(rawValue: Self.columnText(stmt, 6) ?? "initial") ?? .initial,
                parentCheckId: Self.columnText(stmt, 7).flatMap { UUID(uuidString: $0) },
                batchIndex: Int(sqlite3_column_int64(stmt, 8)),
                questions: [],
                completedAt: Self.columnText(stmt, 9).flatMap { self.iso.date(from: $0) },
                score: self.int(stmt, 10)
            )
        })
        guard var loaded = check else { return nil }
        loaded.questions = try loadQuestions(checkId: id)
        return loaded
    }

    private func loadQuestions(checkId: UUID) throws -> [ComprehensionQuestion] {
        var out: [ComprehensionQuestion] = []
        try query("""
        SELECT id, question, choice_a, choice_b, choice_c, choice_d, correct_choice,
               explanation, supporting_quote, type, source_start_token_index,
               source_end_token_index, disputed
        FROM comprehension_questions WHERE check_id = ? ORDER BY ordinal ASC;
        """, bind: { bindText($0, 1, checkId.uuidString) }, each: { stmt in
            out.append(ComprehensionQuestion(
                id: UUID(uuidString: Self.columnText(stmt, 0) ?? "") ?? UUID(),
                question: Self.columnText(stmt, 1) ?? "",
                choices: ComprehensionChoices(
                    a: Self.columnText(stmt, 2) ?? "", b: Self.columnText(stmt, 3) ?? "",
                    c: Self.columnText(stmt, 4) ?? "", d: Self.columnText(stmt, 5) ?? ""),
                correctChoice: ChoiceKey(rawValue: Self.columnText(stmt, 6) ?? "a") ?? .a,
                explanation: Self.columnText(stmt, 7) ?? "",
                supportingQuote: Self.columnText(stmt, 8) ?? "",
                type: QuestionType(rawValue: Self.columnText(stmt, 9) ?? "main_point") ?? .mainPoint,
                sourceStartTokenIndex: self.int(stmt, 10),
                sourceEndTokenIndex: self.int(stmt, 11),
                disputed: Int(sqlite3_column_int64(stmt, 12)) == 1
            ))
        })
        return out
    }

    // MARK: SQLite plumbing

    private func exec(_ sql: String) throws {
        var err: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(db, sql, nil, nil, &err) == SQLITE_OK else {
            let message = err.map { String(cString: $0) } ?? "unknown"
            sqlite3_free(err)
            throw SkimStoreError.exec(message)
        }
    }

    /// Prepare a statement, let `bind` set its parameters, run it to completion
    /// (one step), and finalize — for INSERT/UPDATE/DELETE.
    private func run(_ sql: String, bind: (OpaquePointer?) -> Void) throws {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw SkimStoreError.prepare(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        bind(stmt)
        let rc = sqlite3_step(stmt)
        guard rc == SQLITE_DONE || rc == SQLITE_ROW else {
            throw SkimStoreError.step(String(cString: sqlite3_errmsg(db)))
        }
    }

    /// Prepare a SELECT, bind it, and call `each` once per result row.
    private func query(
        _ sql: String,
        bind: (OpaquePointer?) -> Void,
        each: (OpaquePointer?) -> Void
    ) throws {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw SkimStoreError.prepare(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        bind(stmt)
        var result = sqlite3_step(stmt)
        while result == SQLITE_ROW {
            each(stmt)
            result = sqlite3_step(stmt)
        }
        guard result == SQLITE_DONE else {
            throw SkimStoreError.step(String(cString: sqlite3_errmsg(db)))
        }
    }

    // MARK: Bind / read helpers

    private func bindText(_ stmt: OpaquePointer?, _ idx: Int32, _ value: String?) {
        if let value { sqlite3_bind_text(stmt, idx, value, -1, SQLITE_TRANSIENT) }
        else { sqlite3_bind_null(stmt, idx) }
    }

    private func bindInt(_ stmt: OpaquePointer?, _ idx: Int32, _ value: Int?) {
        if let value { sqlite3_bind_int64(stmt, idx, Int64(value)) }
        else { sqlite3_bind_null(stmt, idx) }
    }

    private func bindDouble(_ stmt: OpaquePointer?, _ idx: Int32, _ value: Double?) {
        if let value { sqlite3_bind_double(stmt, idx, value) }
        else { sqlite3_bind_null(stmt, idx) }
    }

    private func text(_ stmt: OpaquePointer?, _ col: Int32) -> String? { Self.columnText(stmt, col) }
    private func int(_ stmt: OpaquePointer?, _ col: Int32) -> Int? {
        sqlite3_column_type(stmt, col) == SQLITE_NULL ? nil : Int(sqlite3_column_int64(stmt, col))
    }
    private func double(_ stmt: OpaquePointer?, _ col: Int32) -> Double? {
        sqlite3_column_type(stmt, col) == SQLITE_NULL ? nil : sqlite3_column_double(stmt, col)
    }
    private func date(_ stmt: OpaquePointer?, _ col: Int32) -> Date {
        iso.date(from: Self.columnText(stmt, col) ?? "") ?? Date(timeIntervalSince1970: 0)
    }

    private static func columnText(_ stmt: OpaquePointer?, _ col: Int32) -> String? {
        guard sqlite3_column_type(stmt, col) != SQLITE_NULL,
              let c = sqlite3_column_text(stmt, col) else { return nil }
        return String(cString: c)
    }

    private func encodeJSON<T: Encodable>(_ value: T) throws -> String {
        do {
            let data = try JSONEncoder().encode(value)
            guard let string = String(data: data, encoding: .utf8) else {
                throw SkimStoreError.coding("JSON was not valid UTF-8")
            }
            return string
        } catch let error as SkimStoreError {
            throw error
        } catch {
            throw SkimStoreError.coding(error.localizedDescription)
        }
    }

    private func decodeJSON<T: Decodable>(_ type: T.Type, from string: String?) -> T? {
        guard let string, let data = string.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
