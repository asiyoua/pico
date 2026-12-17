import Combine
import Foundation
import SQLite3

struct KeptSentence: Identifiable, Equatable, Sendable {
    let id: Int64
    let createdAt: Date
    let sourceLanguage: Language
    let targetLanguage: Language
    let sourceText: String
    let translatedText: String
}

/// Sentences the user chose to keep. This is a separate file from the
/// translation log, so clearing history does not take the collection with it.
actor KeptSentenceStore {
    private let connection: KeptSQLiteDatabase
    private var database: OpaquePointer { connection.handle }

    init(databaseURL: URL) throws {
        try FileManager.default.createDirectory(
            at: databaseURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        var opened: OpaquePointer?
        let result = sqlite3_open_v2(
            databaseURL.path,
            &opened,
            SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX,
            nil)
        guard result == SQLITE_OK, let opened else {
            let message = opened.map { String(cString: sqlite3_errmsg($0)) } ?? "Unable to open kept sentences."
            if let opened { sqlite3_close(opened) }
            throw TranslationHistoryStoreError.unavailable(message)
        }
        connection = KeptSQLiteDatabase(opened)
        try Self.execute("PRAGMA journal_mode = WAL;", database: opened)
        try Self.execute("""
            CREATE TABLE IF NOT EXISTS kept_sentences (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                created_at REAL NOT NULL,
                source_language TEXT NOT NULL,
                target_language TEXT NOT NULL,
                source_text TEXT NOT NULL,
                translated_text TEXT NOT NULL
            );
            """, database: opened)
        try Self.execute("""
            CREATE UNIQUE INDEX IF NOT EXISTS kept_sentences_pair
            ON kept_sentences(source_text, translated_text);
            """, database: opened)
        try Self.execute("""
            CREATE TABLE IF NOT EXISTS kept_meta (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL
            );
            """, database: opened)
    }

    static func defaultDatabaseURL() throws -> URL {
        try TranslationHistoryStore.defaultDatabaseURL()
            .deletingLastPathComponent()
            .appendingPathComponent("kept-sentences.sqlite", isDirectory: false)
    }

    /// Copies rows previously flagged inside the translation log. Runs once.
    func importLegacyHistoryIfNeeded(from history: TranslationHistoryStore) async throws {
        if try meta("importedHistory") != nil { return }
        let rows = try await history.legacyKeptEntries()
        try Self.execute("BEGIN IMMEDIATE;", database: database)
        do {
            for row in rows {
                try keep(
                    sourceText: row.sourceText, translatedText: row.translatedText,
                    sourceLanguage: row.sourceLanguage, targetLanguage: row.targetLanguage,
                    now: row.createdAt)
            }
            try setMeta("importedHistory", value: "1")
            try Self.execute("COMMIT;", database: database)
        } catch {
            try? Self.execute("ROLLBACK;", database: database)
            throw error
        }
    }

    @discardableResult
    func keep(
        sourceText: String,
        translatedText: String,
        sourceLanguage: Language,
        targetLanguage: Language,
        now: Date = .now
    ) throws -> KeptSentence? {
        let source = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        let translation = translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty, !translation.isEmpty else { return nil }
        if let existing = try find(source: source, translation: translation) { return existing }
        let statement = try prepare("""
            INSERT INTO kept_sentences
                (created_at, source_language, target_language, source_text, translated_text)
            VALUES (?, ?, ?, ?, ?);
            """)
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_double(statement, 1, now.timeIntervalSince1970)
        bind(sourceLanguage.rawValue, to: statement, at: 2)
        bind(targetLanguage.rawValue, to: statement, at: 3)
        bind(source, to: statement, at: 4)
        bind(translation, to: statement, at: 5)
        try stepDone(statement)
        return KeptSentence(
            id: sqlite3_last_insert_rowid(database),
            createdAt: now,
            sourceLanguage: sourceLanguage,
            targetLanguage: targetLanguage,
            sourceText: source,
            translatedText: translation)
    }

    func remove(id: Int64) throws {
        let statement = try prepare("DELETE FROM kept_sentences WHERE id = ?;")
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_int64(statement, 1, id)
        try stepDone(statement)
    }

    func load() throws -> [KeptSentence] {
        let statement = try prepare("""
            SELECT id, created_at, source_language, target_language, source_text, translated_text
            FROM kept_sentences
            ORDER BY created_at DESC, id DESC;
            """)
        defer { sqlite3_finalize(statement) }
        var entries: [KeptSentence] = []
        while try nextRow(statement) {
            guard
                let sourceRaw = Self.columnText(statement, 2),
                let targetRaw = Self.columnText(statement, 3),
                let sourceLanguage = Language(rawValue: sourceRaw),
                let targetLanguage = Language(rawValue: targetRaw),
                let sourceText = Self.columnText(statement, 4),
                let translatedText = Self.columnText(statement, 5)
            else { continue }
            entries.append(KeptSentence(
                id: sqlite3_column_int64(statement, 0),
                createdAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 1)),
                sourceLanguage: sourceLanguage,
                targetLanguage: targetLanguage,
                sourceText: sourceText,
                translatedText: translatedText))
        }
        return entries
    }

    private func find(source: String, translation: String) throws -> KeptSentence? {
        let statement = try prepare("""
            SELECT id, created_at, source_language, target_language, source_text, translated_text
            FROM kept_sentences
            WHERE source_text = ? AND translated_text = ?
            LIMIT 1;
            """)
        defer { sqlite3_finalize(statement) }
        bind(source, to: statement, at: 1)
        bind(translation, to: statement, at: 2)
        guard try nextRow(statement) else { return nil }
        guard
            let sourceRaw = Self.columnText(statement, 2),
            let targetRaw = Self.columnText(statement, 3),
            let sourceLanguage = Language(rawValue: sourceRaw),
            let targetLanguage = Language(rawValue: targetRaw),
            let sourceText = Self.columnText(statement, 4),
            let translatedText = Self.columnText(statement, 5)
        else { return nil }
        return KeptSentence(
            id: sqlite3_column_int64(statement, 0),
            createdAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 1)),
            sourceLanguage: sourceLanguage,
            targetLanguage: targetLanguage,
            sourceText: sourceText,
            translatedText: translatedText)
    }

    private func meta(_ key: String) throws -> String? {
        let statement = try prepare("SELECT value FROM kept_meta WHERE key = ?;")
        defer { sqlite3_finalize(statement) }
        bind(key, to: statement, at: 1)
        guard try nextRow(statement) else { return nil }
        return Self.columnText(statement, 0)
    }

    private func setMeta(_ key: String, value: String) throws {
        let statement = try prepare("""
            INSERT INTO kept_meta (key, value) VALUES (?, ?)
            ON CONFLICT(key) DO UPDATE SET value = excluded.value;
            """)
        defer { sqlite3_finalize(statement) }
        bind(key, to: statement, at: 1)
        bind(value, to: statement, at: 2)
        try stepDone(statement)
    }

    private static func columnText(_ statement: OpaquePointer, _ column: Int32) -> String? {
        guard let value = sqlite3_column_text(statement, column) else { return nil }
        return String(cString: value)
    }

    private static func execute(_ sql: String, database: OpaquePointer) throws {
        guard sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK else {
            throw TranslationHistoryStoreError.unavailable(String(cString: sqlite3_errmsg(database)))
        }
    }

    private func prepare(_ sql: String) throws -> OpaquePointer {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw TranslationHistoryStoreError.unavailable(String(cString: sqlite3_errmsg(database)))
        }
        return statement
    }

    private func bind(_ value: String, to statement: OpaquePointer, at index: Int32) {
        sqlite3_bind_text(statement, index, value, -1, keptSQLiteTransient)
    }

    private func nextRow(_ statement: OpaquePointer) throws -> Bool {
        switch sqlite3_step(statement) {
        case SQLITE_ROW: return true
        case SQLITE_DONE: return false
        default: throw TranslationHistoryStoreError.unavailable(String(cString: sqlite3_errmsg(database)))
        }
    }

    private func stepDone(_ statement: OpaquePointer) throws {
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw TranslationHistoryStoreError.unavailable(String(cString: sqlite3_errmsg(database)))
        }
    }
}

@MainActor
final class KeptSentenceController: ObservableObject {
    @Published private(set) var entries: [KeptSentence] = [] {
        didSet { onEntriesChanged?(entries) }
    }
    var onEntriesChanged: (([KeptSentence]) -> Void)?
    @Published private(set) var errorMessage: String?
    @Published private(set) var migrationError: String?

    private let store: KeptSentenceStore?

    init(databaseURL: URL? = nil) {
        do {
            store = try KeptSentenceStore(databaseURL: databaseURL ?? KeptSentenceStore.defaultDatabaseURL())
        } catch {
            store = nil
            errorMessage = error.localizedDescription
        }
    }

    func prepare(from history: TranslationHistoryStore) async throws {
        guard let store else {
            // A broken Keep file must not block history when there is nothing to migrate.
            if try await history.legacyKeptEntries().isEmpty { return }
            throw TranslationHistoryStoreError.unavailable(errorMessage ?? "Unable to open kept sentences.")
        }
        do {
            try await store.importLegacyHistoryIfNeeded(from: history)
        } catch {
            migrationError = error.localizedDescription
            await reload()
            throw error
        }
        await reload()
    }

    func reload() async {
        guard let store else { return }
        do {
            entries = try await store.load()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func keep(
        sourceText: String,
        translatedText: String,
        sourceLanguage: Language,
        targetLanguage: Language
    ) {
        guard let store else { return }
        Task {
            do {
                guard let sentence = try await store.keep(
                    sourceText: sourceText,
                    translatedText: translatedText,
                    sourceLanguage: sourceLanguage,
                    targetLanguage: targetLanguage)
                else { return }
                if let index = entries.firstIndex(where: { $0.id == sentence.id }) {
                    entries[index] = sentence
                } else {
                    entries.insert(sentence, at: 0)
                }
                errorMessage = nil
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func remove(id: Int64) {
        guard let store else { return }
        Task {
            do {
                try await store.remove(id: id)
                entries.removeAll { $0.id == id }
                errorMessage = nil
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

private let keptSQLiteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

private final class KeptSQLiteDatabase: @unchecked Sendable {
    let handle: OpaquePointer
    init(_ handle: OpaquePointer) { self.handle = handle }
    deinit { sqlite3_close(handle) }
}
