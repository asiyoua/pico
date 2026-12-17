import Foundation
import SQLite3
import Combine

enum HistoryRetention: String, CaseIterable, Identifiable, Sendable {
    case oneDay = "1d"
    case sevenDays = "7d"
    case thirtyDays = "30d"
    case sixMonths = "6mo"
    case forever

    var id: String { rawValue }

    func cutoffDate(now: Date, calendar: Calendar = .current) -> Date? {
        switch self {
        case .oneDay: return calendar.date(byAdding: .day, value: -1, to: now)
        case .sevenDays: return calendar.date(byAdding: .day, value: -7, to: now)
        case .thirtyDays: return calendar.date(byAdding: .day, value: -30, to: now)
        case .sixMonths: return calendar.date(byAdding: .month, value: -6, to: now)
        case .forever: return nil
        }
    }
}

struct TranslationHistoryEntry: Identifiable, Equatable, Sendable {
    let id: Int64
    let createdAt: Date
    let sourceLanguage: Language
    let targetLanguage: Language
    let sourceText: String
    let translatedText: String
    var revisionID: String? = nil

    func matches(_ query: String) -> Bool {
        sourceText.localizedStandardContains(query) || translatedText.localizedStandardContains(query)
    }
}

/// Persist only a random group id. The input key can include other text in the field.
struct HistoryRevisionTracker {
    private var last: (key: String, text: String, time: Date, id: String)?

    /// During composition the input method replaces a trailing syllable sequence
    /// with Han characters. Do not treat arbitrary edits to a shared prefix as IME.
    static func isCompositionEdit(from previous: String, to current: String, elapsed: TimeInterval) -> Bool {
        guard (0...4).contains(elapsed) else { return false }
        func isLetter(_ c: Character) -> Bool { c.isASCII && c.isLowercase }
        func isHan(_ c: Character) -> Bool {
            c.unicodeScalars.first.map { (0x3400...0x9fff).contains($0.value) } ?? false
        }
        func composing(_ draft: String, alongside other: String, retry: Bool) -> Bool {
            let suffix = draft.reversed().prefix(33).prefix { isLetter($0) || $0 == "'" }
            guard (3...32).contains(suffix.count), suffix.contains("'"),
                  suffix.first != "'", suffix.last != "'" else { return false }
            let stem = draft.dropLast(suffix.count)
            guard stem.count >= 2, stem.suffix(2).allSatisfy(isHan), other.hasPrefix(stem) else { return false }
            let rest = other.dropFirst(stem.count)
            guard let first = rest.first else { return false }
            if !retry { return isHan(first) }
            // The IME may reopen a candidate or replace an incomplete syllable.
            return rest.count <= 4 && (rest.allSatisfy(isHan) || rest.allSatisfy(isLetter))
        }
        return composing(previous, alongside: current, retry: false)
            || (elapsed <= 1.5 && composing(current, alongside: previous, retry: true))
    }

    mutating func group(key: String?, text: String, now: Date = .now) -> String? {
        guard let key else { last = nil; return nil }
        var id = UUID().uuidString
        if let last, last.key == key, (0...90).contains(now.timeIntervalSince(last.time)),
            text.hasPrefix(last.text) || last.text.hasPrefix(text) ||
            Self.isCompositionEdit(from: last.text, to: text, elapsed: now.timeIntervalSince(last.time)) {
            id = last.id
        }
        last = (key, text, now, id)
        return id
    }
}

enum HistoryExportFormat: String, CaseIterable, Identifiable {
    case markdown
    case excel

    var id: String { rawValue }
    var fileExtension: String { self == .markdown ? "md" : "xlsx" }
}

enum TranslationHistoryStoreError: LocalizedError {
    case unavailable(String)
    case invalidLanguage

    var errorDescription: String? {
        switch self {
        case .unavailable(let message): return message
        case .invalidLanguage: return "The saved history record has an unsupported language."
        }
    }
}

/// Owns the on-device SQLite database. Translation content never leaves this
/// store unless the user explicitly exports it or chooses an API translator.
actor TranslationHistoryStore {
    private let connection: SQLiteDatabase
    private var database: OpaquePointer { connection.handle }
    nonisolated let databaseURL: URL

    /// 历史面板一次加载的条数上限。全表 SELECT 曾经挂在「每翻一句」的热
    /// 路径上，五万条时单次查询就要几十毫秒，还要在主线程建同样多的
    /// 字符串。面板只看得到最近的内容，导出另走 `loadAll`。
    static let displayLimit = 500

    nonisolated var backupsDirectoryURL: URL {
        databaseURL.deletingLastPathComponent().appendingPathComponent("backups", isDirectory: true)
    }

    init(databaseURL: URL) throws {
        self.databaseURL = databaseURL
        try FileManager.default.createDirectory(
            at: databaseURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        var opened: OpaquePointer?
        let result = sqlite3_open_v2(
            databaseURL.path,
            &opened,
            SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX,
            nil)
        guard result == SQLITE_OK, let opened else {
            let message = opened.map { String(cString: sqlite3_errmsg($0)) } ?? "Unable to open history database."
            if let opened { sqlite3_close(opened) }
            throw TranslationHistoryStoreError.unavailable(message)
        }
        connection = SQLiteDatabase(opened)
        try Self.execute("PRAGMA journal_mode = WAL;", database: opened)
        try Self.execute("""
            CREATE TABLE IF NOT EXISTS translation_history (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                created_at REAL NOT NULL,
                source_language TEXT NOT NULL,
                target_language TEXT NOT NULL,
                source_text TEXT NOT NULL,
                translated_text TEXT NOT NULL,
                kept INTEGER NOT NULL DEFAULT 0
            );
            """, database: opened)
        try Self.ensureHistoryColumns(database: opened)
        try Self.execute(
            "CREATE INDEX IF NOT EXISTS translation_history_created_at ON translation_history(created_at DESC);",
            database: opened)
    }

    static func defaultDatabaseURL(fileManager: FileManager = .default) throws -> URL {
        let support = try fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true)
        return support
            .appendingPathComponent("Pico", isDirectory: true)
            .appendingPathComponent("translation-history.sqlite", isDirectory: false)
    }

    /// Inserts one translation and returns just that row. Callers that keep a
    /// list on screen prepend the result instead of re-reading the table: the
    /// insert happens on every typing pause, so anything proportional to the
    /// table size does not belong here.
    @discardableResult
    func record(
        sourceText: String,
        translatedText: String,
        sourceLanguage: Language,
        targetLanguage: Language,
        revisionID: String? = nil,
        now: Date = .now
    ) throws -> TranslationHistoryEntry? {
        let source = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        let translation = translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty, !translation.isEmpty else { return nil }

        let statement = try prepare("""
            INSERT INTO translation_history
                (created_at, source_language, target_language, source_text, translated_text, kept, revision_id)
            VALUES (?, ?, ?, ?, ?, ?, ?);
            """)
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_double(statement, 1, now.timeIntervalSince1970)
        bind(sourceLanguage.rawValue, to: statement, at: 2)
        bind(targetLanguage.rawValue, to: statement, at: 3)
        bind(source, to: statement, at: 4)
        bind(translation, to: statement, at: 5)
        sqlite3_bind_int(statement, 6, 0)
        if let revisionID { bind(revisionID, to: statement, at: 7) }
        try stepDone(statement)
        return TranslationHistoryEntry(
            id: sqlite3_last_insert_rowid(database),
            createdAt: now,
            sourceLanguage: sourceLanguage,
            targetLanguage: targetLanguage,
            sourceText: source,
            translatedText: translation, revisionID: revisionID)
    }

    /// Newest rows for the history panel, capped at ``displayLimit``.
    func load(retention: HistoryRetention, now: Date = .now) throws -> [TranslationHistoryEntry] {
        try load(retention: retention, limit: Self.displayLimit, now: now)
    }

    /// Every retained row, used by export so a capped panel never produces a
    /// truncated file.
    func loadAll(retention: HistoryRetention, now: Date = .now) throws -> [TranslationHistoryEntry] {
        try load(retention: retention, limit: nil, now: now)
    }

    func load(retention: HistoryRetention, limit: Int?, now: Date = .now, query: String = "") throws -> [TranslationHistoryEntry] {
        try prune(retention: retention, now: now)
        let statement = try prepare("""
            SELECT id, created_at, source_language, target_language, source_text, translated_text, revision_id
            FROM translation_history
            ORDER BY created_at DESC, id DESC
            \(limit == nil ? "" : "LIMIT ?");
            """)
        defer { sqlite3_finalize(statement) }
        if let limit { sqlite3_bind_int(statement, 1, Int32(max(0, limit))) }

        var entries: [TranslationHistoryEntry] = []
        var result = sqlite3_step(statement)
        while result == SQLITE_ROW {
            // Rows written by an older build may carry a language code this
            // version does not know. Skip those instead of failing the whole
            // history, which would hide every readable record behind an error.
            try Task.checkCancellation()
            if let entry = self.entry(from: statement), query.isEmpty || entry.matches(query) {
                entries.append(entry)
            }
            result = sqlite3_step(statement)
        }
        if result != SQLITE_DONE {
            throw databaseError()
        }
        return entries
    }

    /// Read the original Keep flags before any retention policy can remove them.
    func legacyKeptEntries() throws -> [TranslationHistoryEntry] {
        let statement = try prepare("""
            SELECT id, created_at, source_language, target_language, source_text, translated_text, revision_id
            FROM translation_history WHERE kept = 1 ORDER BY id ASC;
            """)
        defer { sqlite3_finalize(statement) }
        var rows: [TranslationHistoryEntry] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW:
                guard let row = entry(from: statement) else { throw TranslationHistoryStoreError.invalidLanguage }
                rows.append(row)
            case SQLITE_DONE: return rows
            default: throw databaseError()
            }
        }
    }

    private func entry(from statement: OpaquePointer) -> TranslationHistoryEntry? {
        guard
            let sourceRaw = sqliteString(statement, column: 2),
            let targetRaw = sqliteString(statement, column: 3),
            let sourceLanguage = Language(rawValue: sourceRaw),
            let targetLanguage = Language(rawValue: targetRaw),
            let sourceText = sqliteString(statement, column: 4),
            let translatedText = sqliteString(statement, column: 5)
        else { return nil }
        return TranslationHistoryEntry(
            id: sqlite3_column_int64(statement, 0),
            createdAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 1)),
            sourceLanguage: sourceLanguage,
            targetLanguage: targetLanguage,
            sourceText: sourceText,
            translatedText: translatedText, revisionID: sqliteString(statement, column: 6))
    }

    private static func ensureHistoryColumns(database: OpaquePointer) throws {
        let info = try prepareStatic("PRAGMA table_info(translation_history);", database: database)
        defer { sqlite3_finalize(info) }
        var columns = Set<String>()
        while sqlite3_step(info) == SQLITE_ROW {
            if let name = sqlite3_column_text(info, 1) { columns.insert(String(cString: name)) }
        }
        if !columns.contains("kept") {
            try execute("ALTER TABLE translation_history ADD COLUMN kept INTEGER NOT NULL DEFAULT 0;", database: database)
        }
        if !columns.contains("revision_id") {
            try execute("ALTER TABLE translation_history ADD COLUMN revision_id TEXT;", database: database)
        }
    }

    private static func prepareStatic(_ sql: String, database: OpaquePointer) throws -> OpaquePointer {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw TranslationHistoryStoreError.unavailable(String(cString: sqlite3_errmsg(database)))
        }
        return statement
    }

    /// Launch-time housekeeping, in an order the retention promise depends on:
    /// expired rows go first, the snapshot is taken from the already-pruned
    /// database, and expired snapshots are swept last. Taking the snapshot
    /// before pruning is what used to leave a month of text in `backups/`
    /// while the panel claimed a 7-day window.
    func startupMaintenance(retention: HistoryRetention, now: Date = .now) throws {
        try prune(retention: retention, now: now)
        try backupDaily(retention: retention, now: now)
    }

    /// Once per launch, snapshots the whole database into a `backups/` folder
    /// next to the live file (one file per day, newest 7 kept). VACUUM INTO
    /// writes a consistent compact copy, so even if the live database is ever
    /// deleted or corrupted externally, at most one day of history is at risk.
    func backupDaily(retention: HistoryRetention = .forever, now: Date = .now) throws {
        let directory = backupsDirectoryURL
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let target = directory.appendingPathComponent(
            "history-\(Self.snapshotDateFormatter.string(from: now)).sqlite")
        try? FileManager.default.removeItem(at: target)
        let statement = try prepare("VACUUM INTO ?;")
        sqlite3_bind_text(statement, 1, (target.path as NSString).utf8String, -1, sqliteTransient)
        defer { sqlite3_finalize(statement) }
        try stepDone(statement)
        pruneBackups(retention: retention, now: now)
    }

    /// 记录路径不再回读整表，顺带触发的清理也就没了：保留期是按时间走的，
    /// 长会话里没人清，过期内容会一直堆到下次启动。这里每小时最多清一次，
    /// 既不让它堆着，也不把 DELETE 压回每次输入停顿。
    func pruneIfDue(
        retention: HistoryRetention, now: Date = .now, interval: TimeInterval = 3600
    ) throws {
        guard retention.cutoffDate(now: now) != nil else { return }
        guard now.timeIntervalSince(lastPruneAt) >= interval else { return }
        try prune(retention: retention, now: now)
    }

    private var lastPruneAt = Date.distantPast

    func prune(retention: HistoryRetention, now: Date = .now) throws {
        lastPruneAt = now
        pruneBackups(retention: retention, now: now)
        guard let cutoff = retention.cutoffDate(now: now) else { return }
        let statement = try prepare("DELETE FROM translation_history WHERE created_at < ?;")
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_double(statement, 1, cutoff.timeIntervalSince1970)
        try stepDone(statement)
    }

    /// Snapshots are text too: a snapshot older than the retention window
    /// holds content the user was told is gone, so it goes with the rows.
    /// The newest-seven cap still applies inside the window.
    func pruneBackups(retention: HistoryRetention, now: Date = .now, keeping maximum: Int = 7) {
        let directory = backupsDirectoryURL
        let fileManager = FileManager.default
        var names = ((try? fileManager.contentsOfDirectory(atPath: directory.path)) ?? [])
            .filter { $0.hasPrefix("history-") && $0.hasSuffix(".sqlite") }
            .sorted()
        if let cutoff = retention.cutoffDate(now: now) {
            let cutoffDay = Calendar.current.startOfDay(for: cutoff)
            names.removeAll { name in
                // 日期解析不出来的文件一律当作过期：宁可丢一份备份，
                // 也不留一份说不清年龄的历史原文
                guard let day = Self.snapshotDate(fromFileName: name), day >= cutoffDay else {
                    try? fileManager.removeItem(at: directory.appendingPathComponent(name))
                    return true
                }
                return false
            }
        }
        while names.count > maximum, let oldest = names.first {
            try? fileManager.removeItem(at: directory.appendingPathComponent(oldest))
            names.removeFirst()
        }
    }

    func delete(_ entry: TranslationHistoryEntry) throws {
        try delete([entry])
    }

    /// Reuse one statement and transaction per database. Match the
    /// timestamp too, as an old snapshot could have a different sequence of ids.
    func delete(_ batch: [TranslationHistoryEntry]) throws {
        guard !batch.isEmpty else { return }
        func erase(from db: OpaquePointer) throws {
            try Self.execute("PRAGMA secure_delete = ON;", database: db)
            let stmt = try Self.prepareStatic(
                "DELETE FROM translation_history WHERE id = ? AND abs(created_at - ?) < 0.00001;", database: db)
            defer { sqlite3_finalize(stmt) }
            try Self.execute("BEGIN IMMEDIATE;", database: db)
            do {
                for entry in batch {
                    guard sqlite3_reset(stmt) == SQLITE_OK,
                          sqlite3_bind_int64(stmt, 1, entry.id) == SQLITE_OK,
                          sqlite3_bind_double(stmt, 2, entry.createdAt.timeIntervalSince1970) == SQLITE_OK,
                          sqlite3_step(stmt) == SQLITE_DONE else {
                        throw TranslationHistoryStoreError.unavailable(String(cString: sqlite3_errmsg(db)))
                    }
                }
                try Self.execute("COMMIT;", database: db)
            } catch {
                try? Self.execute("ROLLBACK;", database: db)
                throw error
            }
        }
        if FileManager.default.fileExists(atPath: backupsDirectoryURL.path) {
            for url in try FileManager.default.contentsOfDirectory(
                at: backupsDirectoryURL, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            where Self.snapshotDate(fromFileName: url.lastPathComponent) != nil {
                let flags = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                guard flags.isRegularFile == true, flags.isSymbolicLink != true else { continue }
                var handle: OpaquePointer?
                defer { sqlite3_close(handle) }
                guard sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK, let db = handle else {
                    throw TranslationHistoryStoreError.unavailable(url.lastPathComponent)
                }
                try erase(from: db)
            }
        }
        try erase(from: database)
    }

    /// Removes every row and vacuums so deleted text leaves no residue in
    /// free pages of the database file. Snapshots go too — leaving them was
    /// the gap between 「一键清空」 and what stayed on disk.
    func deleteAll() throws {
        let statement = try prepare("DELETE FROM translation_history;")
        defer { sqlite3_finalize(statement) }
        try stepDone(statement)
        try Self.execute("VACUUM;", database: database)
        deleteAllBackups()
    }

    func deleteAllBackups() {
        let fileManager = FileManager.default
        let directory = backupsDirectoryURL
        for name in (try? fileManager.contentsOfDirectory(atPath: directory.path)) ?? []
        where name.hasPrefix("history-") && name.hasSuffix(".sqlite") {
            try? fileManager.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    nonisolated static let snapshotDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    nonisolated static func snapshotDate(fromFileName name: String) -> Date? {
        guard name.hasPrefix("history-"), name.hasSuffix(".sqlite") else { return nil }
        let stamp = name.dropFirst("history-".count).dropLast(".sqlite".count)
        return snapshotDateFormatter.date(from: String(stamp))
    }

    private static func execute(_ sql: String, database: OpaquePointer) throws {
        var error: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(database, sql, nil, nil, &error) == SQLITE_OK else {
            let message = error.map { String(cString: $0) } ?? String(cString: sqlite3_errmsg(database))
            sqlite3_free(error)
            throw TranslationHistoryStoreError.unavailable(message)
        }
    }

    private func prepare(_ sql: String) throws -> OpaquePointer {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw databaseError()
        }
        return statement
    }

    private func bind(_ value: String, to statement: OpaquePointer, at index: Int32) {
        sqlite3_bind_text(statement, index, value, -1, sqliteTransient)
    }

    private func stepDone(_ statement: OpaquePointer) throws {
        guard sqlite3_step(statement) == SQLITE_DONE else { throw databaseError() }
    }

    private func sqliteString(_ statement: OpaquePointer, column: Int32) -> String? {
        guard let value = sqlite3_column_text(statement, column) else { return nil }
        return String(cString: value)
    }

    private func databaseError() -> TranslationHistoryStoreError {
        TranslationHistoryStoreError.unavailable(String(cString: sqlite3_errmsg(database)))
    }
}

@MainActor
final class TranslationHistoryController: ObservableObject {
    @Published private(set) var entries: [TranslationHistoryEntry] = []
    @Published private(set) var errorMessage: String?

    private let store: TranslationHistoryStore?
    // Loading, exporting and recording can also prune. All paths wait for the
    // same import, including a clear request made immediately after launch.
    private let migration: Task<Void, Error>?

    /// True while the panel is showing a capped slice of a larger table, so
    /// the UI can say so instead of implying the rest was deleted.
    @Published private(set) var isTruncated = false

    init(databaseURL: URL? = nil, kept: KeptSentenceController) {
        do {
            let history = try TranslationHistoryStore(databaseURL: databaseURL ?? TranslationHistoryStore.defaultDatabaseURL())
            store = history
            migration = Task { try await kept.prepare(from: history) }
        } catch {
            store = nil
            migration = nil
            errorMessage = error.localizedDescription
            Task { await kept.reload() }
        }
    }

    /// Prune expired rows and snapshot the database, once per launch.
    func performStartupMaintenance(retention: HistoryRetention) {
        guard let store else { return }
        Task {
            do {
                try await migration?.value
                try await store.startupMaintenance(retention: retention)
            } catch {
                DiagnosticLog.write("history maintenance failed")
            }
        }
    }

    func reload(retention: HistoryRetention) {
        guard let store else { return }
        Task {
            do {
                try await migration?.value
                let loaded = try await store.load(retention: retention)
                entries = loaded
                isTruncated = loaded.count >= TranslationHistoryStore.displayLimit
                errorMessage = nil
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// Appends one row and mirrors it into the on-screen list. The table is
    /// never re-read here: this runs on every translation.
    func record(
        sourceText: String,
        translatedText: String,
        sourceLanguage: Language,
        targetLanguage: Language,
        revisionID: String? = nil,
        retention: HistoryRetention
    ) {
        guard let store else { return }
        Task {
            do {
                guard let entry = try await store.record(
                    sourceText: sourceText,
                    translatedText: translatedText,
                    sourceLanguage: sourceLanguage,
                    targetLanguage: targetLanguage, revisionID: revisionID)
                else { return }
                entries.insert(entry, at: 0)
                if entries.count > TranslationHistoryStore.displayLimit {
                    entries.removeLast(entries.count - TranslationHistoryStore.displayLimit)
                    isTruncated = true
                }
                errorMessage = nil
                // 保留期清理：每小时最多一次，顺带把列表里过期的那几条摘掉
                try await migration?.value
                try? await store.pruneIfDue(retention: retention)
                if let cutoff = retention.cutoffDate(now: .now) {
                    entries.removeAll { $0.createdAt < cutoff }
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// Every retained row, for export. The panel keeps only the newest slice,
    /// so exporting what is on screen would silently drop the rest.
    func allEntries(retention: HistoryRetention) async throws -> [TranslationHistoryEntry] {
        guard let store else {
            throw TranslationHistoryStoreError.unavailable(errorMessage ?? "Unable to open history database.")
        }
        try await migration?.value
        return try await store.loadAll(retention: retention)
    }

    func search(_ query: String, retention: HistoryRetention) async throws -> [TranslationHistoryEntry] {
        guard let store else { throw TranslationHistoryStoreError.unavailable(errorMessage ?? "History unavailable") }
        try await migration?.value
        return try await store.load(retention: retention, limit: nil, query: query)
    }

    @Published private(set) var deletionCount = 0

    func delete(_ batch: [TranslationHistoryEntry], retention: HistoryRetention) {
        guard let store, !batch.isEmpty else { return }
        Task {
            do {
                try await migration?.value
                try await store.delete(batch)
                let ids = Set(batch.map(\.id))
                entries.removeAll { ids.contains($0.id) }
                deletionCount += 1
                reload(retention: retention)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// Deletes every history row immediately, on explicit user request.
    /// Daily snapshots go with them.
    func clearAll() {
        guard let store else { return }
        Task {
            do {
                try await migration?.value
                try await store.deleteAll()
                entries = []
                isTruncated = false
                errorMessage = nil
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

enum TranslationHistoryExporter {
    static func export(
        _ entries: [TranslationHistoryEntry],
        format: HistoryExportFormat,
        language: UILanguage,
        to url: URL
    ) throws {
        switch format {
        case .markdown:
            try Data(markdown(entries, language: language).utf8).write(to: url, options: .atomic)
        case .excel:
            try xlsx(entries, language: language, to: url)
        }
    }

    static func markdown(_ entries: [TranslationHistoryEntry], language: UILanguage) -> String {
        var output = "# \(L10n.historyExportTitle(language))\n"
        for group in dayGroups(entries) {
            output += "\n## \(dayString(group.day))\n\n"
            output += "| \(L10n.historyIndex(language)) | \(L10n.historyOriginal(language)) | \(L10n.historyTranslation(language)) |\n"
            output += "| --- | --- | --- |\n"
            for (index, entry) in group.entries.enumerated() {
                output += "| \(index + 1) | \(markdownCell(entry.sourceText)) | \(markdownCell(entry.translatedText)) |\n"
            }
        }
        return output
    }

    private static func xlsx(_ entries: [TranslationHistoryEntry], language: UILanguage, to url: URL) throws {
        var rows: [[String]] = [[L10n.historyExportTitle(language), "", ""]]
        for group in dayGroups(entries) {
            rows.append([dayString(group.day), "", ""])
            rows.append([L10n.historyIndex(language), L10n.historyOriginal(language), L10n.historyTranslation(language)])
            for (index, entry) in group.entries.enumerated() {
                rows.append([String(index + 1), excelCell(entry.sourceText), excelCell(entry.translatedText)])
            }
        }
        let archive = [
            StoredZipEntry(name: "[Content_Types].xml", data: Data(contentTypes.utf8)),
            StoredZipEntry(name: "_rels/.rels", data: Data(rootRelationships.utf8)),
            StoredZipEntry(name: "xl/workbook.xml", data: Data(workbook.utf8)),
            StoredZipEntry(name: "xl/_rels/workbook.xml.rels", data: Data(workbookRelationships.utf8)),
            StoredZipEntry(name: "xl/worksheets/sheet1.xml", data: Data(worksheet(rows).utf8)),
        ]
        try StoredZipArchive.write(entries: archive, to: url)
    }

    private static func dayGroups(_ entries: [TranslationHistoryEntry]) -> [(day: Date, entries: [TranslationHistoryEntry])] {
        let calendar = Calendar.current
        var groups: [(day: Date, entries: [TranslationHistoryEntry])] = []
        for entry in entries {
            let day = calendar.startOfDay(for: entry.createdAt)
            if let last = groups.indices.last, calendar.isDate(groups[last].day, inSameDayAs: day) {
                groups[last].entries.append(entry)
            } else {
                groups.append((day, [entry]))
            }
        }
        return groups
    }

    private static func dayString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private static func markdownCell(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "|", with: "\\|")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\n", with: "<br>")
    }

    private static func excelCell(_ value: String) -> String {
        guard let first = value.trimmingCharacters(in: .whitespacesAndNewlines).first,
            ["=", "+", "-", "@"].contains(first)
        else { return value }
        return "'\(value)"
    }

    private static func worksheet(_ rows: [[String]]) -> String {
        let rowXML = rows.enumerated().map { rowIndex, values in
            let cells = values.enumerated().map { columnIndex, value in
                let reference = "\(columnName(columnIndex + 1))\(rowIndex + 1)"
                return "<c r=\"\(reference)\" t=\"inlineStr\"><is><t xml:space=\"preserve\">\(xml(value))</t></is></c>"
            }.joined()
            return "<row r=\"\(rowIndex + 1)\">\(cells)</row>"
        }.joined()
        return """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
              <cols><col min="1" max="1" width="10" customWidth="1"/><col min="2" max="3" width="56" customWidth="1"/></cols>
              <sheetData>\(rowXML)</sheetData>
            </worksheet>
            """
    }

    private static func columnName(_ number: Int) -> String {
        String(UnicodeScalar(64 + number)!)
    }

    private static func xml(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    private static let contentTypes = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
          <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
          <Default Extension="xml" ContentType="application/xml"/>
          <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
          <Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
        </Types>
        """

    private static let rootRelationships = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
        </Relationships>
        """

    private static let workbook = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
          <sheets><sheet name="History" sheetId="1" r:id="rId1"/></sheets>
        </workbook>
        """

    private static let workbookRelationships = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
        </Relationships>
        """
}

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

private final class SQLiteDatabase: @unchecked Sendable {
    let handle: OpaquePointer

    init(_ handle: OpaquePointer) { self.handle = handle }

    deinit { sqlite3_close(handle) }
}

private struct StoredZipEntry {
    let name: String
    let data: Data
}

/// A deliberately small ZIP writer for the uncompressed Open XML spreadsheet
/// package. It avoids adding a network dependency merely to export `.xlsx`.
private enum StoredZipArchive {
    static func write(entries: [StoredZipEntry], to url: URL) throws {
        var archive = Data()
        var centralDirectory = Data()

        for entry in entries {
            let offset = UInt32(archive.count)
            let name = Data(entry.name.utf8)
            let checksum = crc32(entry.data)

            archive.appendLittleEndian(UInt32(0x0403_4B50))
            archive.appendLittleEndian(UInt16(20))
            archive.appendLittleEndian(UInt16(0))
            archive.appendLittleEndian(UInt16(0))
            archive.appendLittleEndian(UInt16(0))
            archive.appendLittleEndian(UInt16(0))
            archive.appendLittleEndian(checksum)
            archive.appendLittleEndian(UInt32(entry.data.count))
            archive.appendLittleEndian(UInt32(entry.data.count))
            archive.appendLittleEndian(UInt16(name.count))
            archive.appendLittleEndian(UInt16(0))
            archive.append(name)
            archive.append(entry.data)

            centralDirectory.appendLittleEndian(UInt32(0x0201_4B50))
            centralDirectory.appendLittleEndian(UInt16(20))
            centralDirectory.appendLittleEndian(UInt16(20))
            centralDirectory.appendLittleEndian(UInt16(0))
            centralDirectory.appendLittleEndian(UInt16(0))
            centralDirectory.appendLittleEndian(UInt16(0))
            centralDirectory.appendLittleEndian(UInt16(0))
            centralDirectory.appendLittleEndian(checksum)
            centralDirectory.appendLittleEndian(UInt32(entry.data.count))
            centralDirectory.appendLittleEndian(UInt32(entry.data.count))
            centralDirectory.appendLittleEndian(UInt16(name.count))
            centralDirectory.appendLittleEndian(UInt16(0))
            centralDirectory.appendLittleEndian(UInt16(0))
            centralDirectory.appendLittleEndian(UInt16(0))
            centralDirectory.appendLittleEndian(UInt16(0))
            centralDirectory.appendLittleEndian(UInt32(0))
            centralDirectory.appendLittleEndian(offset)
            centralDirectory.append(name)
        }

        let centralOffset = UInt32(archive.count)
        archive.append(centralDirectory)
        archive.appendLittleEndian(UInt32(0x0605_4B50))
        archive.appendLittleEndian(UInt16(0))
        archive.appendLittleEndian(UInt16(0))
        archive.appendLittleEndian(UInt16(entries.count))
        archive.appendLittleEndian(UInt16(entries.count))
        archive.appendLittleEndian(UInt32(centralDirectory.count))
        archive.appendLittleEndian(centralOffset)
        archive.appendLittleEndian(UInt16(0))
        try archive.write(to: url, options: .atomic)
    }

    private static func crc32(_ data: Data) -> UInt32 {
        var result: UInt32 = 0xFFFF_FFFF
        for byte in data {
            result ^= UInt32(byte)
            for _ in 0..<8 {
                result = result & 1 == 1 ? (result >> 1) ^ 0xEDB8_8320 : result >> 1
            }
        }
        return ~result
    }
}

private extension Data {
    mutating func appendLittleEndian<T: FixedWidthInteger>(_ value: T) {
        var littleEndian = value.littleEndian
        Swift.withUnsafeBytes(of: &littleEndian) { append(contentsOf: $0) }
    }
}
