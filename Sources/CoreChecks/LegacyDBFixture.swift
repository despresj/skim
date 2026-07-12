import Foundation
import SQLite3

/// Creates a SQLite file with the `read_items` schema as it existed before the
/// tokenizer-version / char-offset columns, plus one row — the fixture for the
/// additive-migration check. Raw SQLite on purpose: it must not share any schema
/// code with `SkimStore`.
func makeLegacyReadItemsDatabase(at path: String, rowId: String) throws {
    var db: OpaquePointer?
    guard sqlite3_open(path, &db) == SQLITE_OK, db != nil else {
        throw NSError(domain: "LegacyDBFixture", code: 1,
                      userInfo: [NSLocalizedDescriptionKey: "open failed"])
    }
    defer { sqlite3_close(db) }

    let statements = [
        """
        CREATE TABLE read_items (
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
            status TEXT NOT NULL DEFAULT 'active'
        );
        """,
        """
        INSERT INTO read_items
          (id, title, body, source, word_count, created_at, updated_at,
           last_token_index, last_wpm, reading_hand, status)
        VALUES
          ('\(rowId)', 'Legacy', 'legacy body words here', 'manual', 4,
           '2026-01-01T00:00:00.000Z', '2026-01-01T00:00:00.000Z',
           7, 400, 'right', 'active');
        """,
    ]
    for sql in statements {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
            let message = String(cString: sqlite3_errmsg(db))
            throw NSError(domain: "LegacyDBFixture", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: message])
        }
    }
}
