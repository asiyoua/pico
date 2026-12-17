import Foundation
import SQLite3
import XCTest
@testable import Pico

final class KeptSentenceTests: XCTestCase {
    func testKeepRemembersTheFirstCopyAndRemoveDropsIt() async throws {
        let (store, cleanup) = try makeStore()
        defer { cleanup() }
        let first = try await store.keep(
            sourceText: " 甲 ", translatedText: "A", sourceLanguage: .chinese, targetLanguage: .english)
        let again = try await store.keep(
            sourceText: "甲", translatedText: "A", sourceLanguage: .chinese, targetLanguage: .english)
        XCTAssertEqual(again?.id, first?.id)
        let loaded = try await store.load()
        XCTAssertEqual(loaded.map(\.sourceText), ["甲"])
        XCTAssertEqual(loaded.map(\.translatedText), ["A"])

        try await store.remove(id: try XCTUnwrap(first).id)
        let afterRemove = try await store.load()
        XCTAssertTrue(afterRemove.isEmpty)
    }

    func testLegacyImportCopiesFlaggedRowsOnce() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let historyURL = directory.appendingPathComponent("history.sqlite")
        let history = try TranslationHistoryStore(databaseURL: historyURL)
        _ = try await history.record(
            sourceText: "甲", translatedText: "A", sourceLanguage: .chinese, targetLanguage: .english)
        _ = try await history.record(
            sourceText: "乙", translatedText: "B", sourceLanguage: .chinese, targetLanguage: .english)
        try markKept(source: "甲", in: historyURL)

        let store = try KeptSentenceStore(databaseURL: directory.appendingPathComponent("kept.sqlite"))
        try await store.importLegacyHistoryIfNeeded(from: history)
        let imported = try await store.load()
        XCTAssertEqual(imported.map(\.sourceText), ["甲"])

        try markKept(source: "乙", in: historyURL)
        try await store.importLegacyHistoryIfNeeded(from: history)
        let importedAgain = try await store.load()
        XCTAssertEqual(importedAgain.map(\.sourceText), ["甲"])
    }

    @MainActor
    func testImmediatePruneAndClearCannotEraseLegacyKeeps() async throws {
        let (history, cleanup) = try makeHistory()
        defer { cleanup() }
        let url = history.databaseURL
        _ = try await history.record(
            sourceText: "甲", translatedText: "A", sourceLanguage: .chinese, targetLanguage: .english,
            now: Date(timeIntervalSince1970: 1_000))
        try markKept(source: "甲", in: url)
        let keptURL = url.deletingLastPathComponent().appendingPathComponent("kept.sqlite")
        let kept = KeptSentenceController(databaseURL: keptURL)
        let controller = TranslationHistoryController(databaseURL: url, kept: kept)
        controller.performStartupMaintenance(retention: .oneDay)
        controller.reload(retention: .oneDay)
        let rows = try await controller.allEntries(retention: .oneDay)
        XCTAssertTrue(rows.isEmpty)
        XCTAssertEqual(kept.entries.map(\.sourceText), ["甲"])
        try await history.deleteAll()
        let reopened = try KeptSentenceStore(databaseURL: keptURL)
        let keptRows = try await reopened.load()
        XCTAssertEqual(keptRows.map(\.sourceText), ["甲"])
    }

    @MainActor
    func testFailedMigrationPreservesExpiredRowAndRefusesPartialExport() async throws {
        let (history, cleanup) = try makeHistory()
        defer { cleanup() }
        let url = history.databaseURL
        _ = try await history.record(
            sourceText: "甲", translatedText: "A", sourceLanguage: .chinese, targetLanguage: .english,
            now: Date(timeIntervalSince1970: 1_000))
        try markKept(source: "甲", in: url)
        // A directory cannot be opened as a Keep database.
        let broken = KeptSentenceController(databaseURL: url.deletingLastPathComponent())
        let controller = TranslationHistoryController(databaseURL: url, kept: broken)
        controller.performStartupMaintenance(retention: .oneDay)
        do {
            _ = try await controller.allEntries(retention: .oneDay)
            XCTFail("A failed import must not prune history or export a partial list")
        } catch {}
        let retained = try await history.legacyKeptEntries()
        XCTAssertEqual(retained.map(\.sourceText), ["甲"])

        let fresh = KeptSentenceController(databaseURL: url.deletingLastPathComponent().appendingPathComponent("kept.sqlite"))
        let restarted = TranslationHistoryController(databaseURL: url, kept: fresh)
        let rows = try await restarted.allEntries(retention: .oneDay)
        XCTAssertTrue(rows.isEmpty)
        XCTAssertEqual(fresh.entries.map(\.sourceText), ["甲"])
    }

    func testImportReadFailureIsRetryable() async throws {
        let (history, cleanup) = try makeHistory()
        defer { cleanup() }
        let url = history.databaseURL
        let store = try KeptSentenceStore(databaseURL: url.deletingLastPathComponent().appendingPathComponent("kept.sqlite"))
        _ = try await history.record(
            sourceText: "甲", translatedText: "A", sourceLanguage: .chinese, targetLanguage: .english)
        try markKept(source: "甲", in: url)
        var connection: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &connection), SQLITE_OK)
        defer { sqlite3_close(connection) }
        XCTAssertEqual(sqlite3_exec(connection, "ALTER TABLE translation_history RENAME COLUMN translated_text TO temporarily_unavailable", nil, nil, nil), SQLITE_OK)
        do {
            try await store.importLegacyHistoryIfNeeded(from: history)
            XCTFail("An unreadable history must not be marked as imported")
        } catch {}
        XCTAssertEqual(sqlite3_exec(connection, "ALTER TABLE translation_history RENAME COLUMN temporarily_unavailable TO translated_text", nil, nil, nil), SQLITE_OK)
        try await store.importLegacyHistoryIfNeeded(from: history)
        let entries = try await store.load()
        XCTAssertEqual(entries.map(\.sourceText), ["甲"])
    }

    private func makeHistory() throws -> (TranslationHistoryStore, () -> Void) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let history = try TranslationHistoryStore(databaseURL: directory.appendingPathComponent("history.sqlite"))
        return (history, { try? FileManager.default.removeItem(at: directory) })
    }

    private func makeStore() throws -> (KeptSentenceStore, () -> Void) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = try KeptSentenceStore(databaseURL: directory.appendingPathComponent("kept.sqlite"))
        return (store, { try? FileManager.default.removeItem(at: directory) })
    }

    private func markKept(source: String, in url: URL) throws {
        var database: OpaquePointer?
        guard sqlite3_open(url.path, &database) == SQLITE_OK, let database else {
            XCTFail("could not open history")
            return
        }
        defer { sqlite3_close(database) }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(
            database, "UPDATE translation_history SET kept = 1 WHERE source_text = ?;", -1, &statement, nil) == SQLITE_OK,
            let statement
        else {
            XCTFail("could not mark a history row")
            return
        }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_text(statement, 1, source, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        guard sqlite3_step(statement) == SQLITE_DONE else {
            XCTFail("update did not finish")
            return
        }
    }
}
