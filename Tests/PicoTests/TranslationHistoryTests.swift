import Foundation
import XCTest
@testable import Pico

final class TranslationHistoryTests: XCTestCase {
    func testRetentionPrunesExpiredRowsWhenRecording() async throws {
        let (store, cleanup) = try makeStore()
        defer { cleanup() }
        let calendar = Calendar(identifier: .gregorian)
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 9, day: 9, hour: 12)))
        let old = try XCTUnwrap(calendar.date(byAdding: .hour, value: -25, to: now))

        _ = try await store.record(
            sourceText: "expired", translatedText: "过期", sourceLanguage: .english, targetLanguage: .chinese,
            now: old)
        _ = try await store.record(
            sourceText: "fresh", translatedText: "新鲜", sourceLanguage: .english, targetLanguage: .chinese,
            now: now)
        let entries = try await store.load(retention: .oneDay, now: now)

        XCTAssertEqual(entries.map(\.sourceText), ["fresh"])
    }

    func testRecordReturnsOnlyTheInsertedRow() async throws {
        let (store, cleanup) = try makeStore()
        defer { cleanup() }
        _ = try await store.record(
            sourceText: "one", translatedText: "一", sourceLanguage: .english, targetLanguage: .chinese)

        let entry = try await store.record(
            sourceText: "two", translatedText: "二", sourceLanguage: .english, targetLanguage: .chinese)

        // 记录不再回读整张表：返回的就是刚插进去的那一条
        XCTAssertEqual(entry?.sourceText, "two")
        XCTAssertEqual(entry?.translatedText, "二")
        let all = try await store.loadAll(retention: .forever)
        XCTAssertEqual(all.count, 2)
    }

    func testRecordPathStillEnforcesRetentionOverALongSession() async throws {
        let (store, cleanup) = try makeStore()
        defer { cleanup() }
        let calendar = Calendar(identifier: .gregorian)
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 9, day: 9, hour: 12)))
        let old = try XCTUnwrap(calendar.date(byAdding: .hour, value: -30, to: start))
        _ = try await store.record(
            sourceText: "expired", translatedText: "过期", sourceLanguage: .english, targetLanguage: .chinese,
            now: old)
        _ = try await store.record(
            sourceText: "fresh", translatedText: "新鲜", sourceLanguage: .english, targetLanguage: .chinese,
            now: start)

        // 应用一直开着、谁也没打开历史面板：到点了照样清
        try await store.pruneIfDue(retention: .oneDay, now: start)

        let entries = try await store.loadAll(retention: .forever, now: start)
        XCTAssertEqual(entries.map(\.sourceText), ["fresh"])
    }

    func testPruneIfDueDoesNotRunOnEveryRecord() async throws {
        let (store, cleanup) = try makeStore()
        defer { cleanup() }
        let calendar = Calendar(identifier: .gregorian)
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 9, day: 9, hour: 12)))
        let old = try XCTUnwrap(calendar.date(byAdding: .hour, value: -30, to: now))
        _ = try await store.record(
            sourceText: "expired", translatedText: "过期", sourceLanguage: .english, targetLanguage: .chinese,
            now: old)

        try await store.pruneIfDue(retention: .oneDay, now: now)
        _ = try await store.record(
            sourceText: "later", translatedText: "之后", sourceLanguage: .english, targetLanguage: .chinese,
            now: now)
        // 同一小时内的第二次调用应当直接跳过，不再打一遍 DELETE
        try await store.pruneIfDue(retention: .oneDay, now: now.addingTimeInterval(60))

        let entries = try await store.loadAll(retention: .forever, now: now)
        XCTAssertEqual(entries.map(\.sourceText), ["later"])
    }

    func testLoadIsCappedWhileExportReadsEverything() async throws {
        let (store, cleanup) = try makeStore()
        defer { cleanup() }
        let limit = TranslationHistoryStore.displayLimit
        let base = Date(timeIntervalSince1970: 1_789_000_000)
        for index in 0..<(limit + 25) {
            _ = try await store.record(
                sourceText: "source \(index)", translatedText: "译文 \(index)",
                sourceLanguage: .english, targetLanguage: .chinese,
                now: base.addingTimeInterval(Double(index)))
        }

        let panel = try await store.load(retention: .forever)
        let export = try await store.loadAll(retention: .forever)

        XCTAssertEqual(panel.count, limit)
        XCTAssertEqual(export.count, limit + 25)
        // 面板拿到的是最新的那一批
        XCTAssertEqual(panel.first?.sourceText, "source \(limit + 24)")
    }

    func testSixMonthRetentionUsesCalendarMonths() async throws {
        let (store, cleanup) = try makeStore()
        defer { cleanup() }
        let calendar = Calendar(identifier: .gregorian)
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 9, day: 9, hour: 12)))
        let justInside = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 12)))
        let expired = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 12)))

        _ = try await store.record(
            sourceText: "inside", translatedText: "保留", sourceLanguage: .english, targetLanguage: .chinese,
            now: justInside)
        _ = try await store.record(
            sourceText: "expired", translatedText: "删除", sourceLanguage: .english, targetLanguage: .chinese,
            now: expired)

        let entries = try await store.load(retention: .sixMonths, now: now)
        XCTAssertEqual(entries.map(\.sourceText), ["inside"])
    }

    func testHistoryStoresTheLanguagesUsedForThatTranslation() async throws {
        let (store, cleanup) = try makeStore()
        defer { cleanup() }

        _ = try await store.record(
            sourceText: "Привет", translatedText: "你好", sourceLanguage: .russian, targetLanguage: .chinese)
        let entries = try await store.load(retention: .forever)

        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0].sourceLanguage, .russian)
        XCTAssertEqual(entries[0].targetLanguage, .chinese)
        XCTAssertEqual(entries[0].sourceText, "Привет")
        XCTAssertEqual(entries[0].translatedText, "你好")
    }

    func testWhitespaceOnlyHistoryIsNotRecorded() async throws {
        let (store, cleanup) = try makeStore()
        defer { cleanup() }

        let recorded = try await store.record(
            sourceText: " \n ", translatedText: "译文", sourceLanguage: .chinese, targetLanguage: .english)
        let entries = try await store.load(retention: .forever)

        XCTAssertNil(recorded)
        XCTAssertTrue(entries.isEmpty)
    }

    func testDeleteAllRemovesEveryRowAndEverySnapshot() async throws {
        let (store, cleanup) = try makeStore()
        defer { cleanup() }
        _ = try await store.record(
            sourceText: "one", translatedText: "一", sourceLanguage: .english, targetLanguage: .chinese)
        _ = try await store.record(
            sourceText: "two", translatedText: "二", sourceLanguage: .english, targetLanguage: .chinese)
        try await store.backupDaily()
        XCTAssertFalse(try snapshotNames(in: store).isEmpty, "precondition: a snapshot exists")

        try await store.deleteAll()

        let entries = try await store.load(retention: .forever)
        XCTAssertTrue(entries.isEmpty)
        // 「一键清空」要连备份一起清：留着备份等于内容还在盘上
        XCTAssertTrue(try snapshotNames(in: store).isEmpty)
    }

    func testStartupMaintenanceSnapshotsOnlyRetainedRows() async throws {
        let (store, cleanup) = try makeStore()
        defer { cleanup() }
        let calendar = Calendar(identifier: .gregorian)
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 9, day: 9, hour: 12)))
        let old = try XCTUnwrap(calendar.date(byAdding: .day, value: -3, to: now))
        _ = try await store.record(
            sourceText: "expired", translatedText: "过期", sourceLanguage: .english, targetLanguage: .chinese,
            now: old)
        _ = try await store.record(
            sourceText: "fresh", translatedText: "新鲜", sourceLanguage: .english, targetLanguage: .chinese,
            now: now)

        try await store.startupMaintenance(retention: .oneDay, now: now)

        // 快照是在删除过期行之后拍的，所以里面不该有过期内容
        let names = try snapshotNames(in: store)
        let snapshot = try XCTUnwrap(names.first)
        let restored = try TranslationHistoryStore(
            databaseURL: store.backupsDirectoryURL.appendingPathComponent(snapshot))
        let rows = try await restored.loadAll(retention: .forever)
        XCTAssertEqual(rows.map(\.sourceText), ["fresh"])
    }

    func testPruneDropsSnapshotsOlderThanRetention() async throws {
        let (store, cleanup) = try makeStore()
        defer { cleanup() }
        let calendar = Calendar(identifier: .gregorian)
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 9, day: 9, hour: 12)))
        let stale = try XCTUnwrap(calendar.date(byAdding: .day, value: -30, to: now))
        try FileManager.default.createDirectory(at: store.backupsDirectoryURL, withIntermediateDirectories: true)
        for date in [stale, now] {
            let name = "history-\(TranslationHistoryStore.snapshotDateFormatter.string(from: date)).sqlite"
            try Data().write(to: store.backupsDirectoryURL.appendingPathComponent(name))
        }

        try await store.prune(retention: .sevenDays, now: now)

        // 保留期之外的快照与过期行同去同留
        let names = try snapshotNames(in: store)
        XCTAssertEqual(names.count, 1)
        XCTAssertEqual(
            names.first, "history-\(TranslationHistoryStore.snapshotDateFormatter.string(from: now)).sqlite")
    }

    func testForeverRetentionKeepsSnapshotsUpToTheCap() async throws {
        let (store, cleanup) = try makeStore()
        defer { cleanup() }
        let calendar = Calendar(identifier: .gregorian)
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 9, day: 9, hour: 12)))
        try FileManager.default.createDirectory(at: store.backupsDirectoryURL, withIntermediateDirectories: true)
        for offset in 0..<10 {
            let date = try XCTUnwrap(calendar.date(byAdding: .day, value: -offset, to: now))
            let name = "history-\(TranslationHistoryStore.snapshotDateFormatter.string(from: date)).sqlite"
            try Data().write(to: store.backupsDirectoryURL.appendingPathComponent(name))
        }

        try await store.prune(retention: .forever, now: now)

        XCTAssertEqual(try snapshotNames(in: store).count, 7)
    }

    private func snapshotNames(in store: TranslationHistoryStore) throws -> [String] {
        let contents = (try? FileManager.default.contentsOfDirectory(atPath: store.backupsDirectoryURL.path)) ?? []
        return contents.filter { $0.hasPrefix("history-") && $0.hasSuffix(".sqlite") }.sorted()
    }

    func testMarkKeptFlagsNewestRowAndALaterInsert() async throws {
        let (store, cleanup) = try makeStore()
        defer { cleanup() }
        _ = try await store.record(
            sourceText: "甲", translatedText: "A", sourceLanguage: .chinese, targetLanguage: .english)
        _ = try await store.record(
            sourceText: "甲", translatedText: "A", sourceLanguage: .chinese, targetLanguage: .english)
        let marked = try await store.markKept(sourceText: "甲", translatedText: "A")
        let id = try XCTUnwrap(marked)
        let kept = try await store.load(retention: .forever).filter(\.kept)
        XCTAssertEqual(kept.map(\.id), [id])

        let missing = try await store.markKept(sourceText: "乙", translatedText: "B")
        XCTAssertNil(missing)
        let later = try await store.record(
            sourceText: "乙", translatedText: "B", sourceLanguage: .chinese, targetLanguage: .english)
        XCTAssertEqual(later?.kept, true)
    }

    func testMarkdownExportGroupsByDateAndEscapesCells() {
        let entries = [
            TranslationHistoryEntry(
                id: 1,
                createdAt: Date(timeIntervalSince1970: 1_789_000_000),
                sourceLanguage: .english,
                targetLanguage: .chinese,
                sourceText: "first|line\nsecond",
                translatedText: "译文"),
        ]

        let output = TranslationHistoryExporter.markdown(entries, language: .chinese)

        XCTAssertTrue(output.contains("| 序号 | 原文 | 译文 | 留下 |"))
        XCTAssertTrue(output.contains("first\\|line<br>second"))
        XCTAssertFalse(output.contains("条"))
    }

    func testExcelExportWritesOpenXMLWorkbookAndProtectsFormulaText() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let url = directory.appendingPathComponent("history.xlsx")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let entries = [
            TranslationHistoryEntry(
                id: 1,
                createdAt: Date(),
                sourceLanguage: .english,
                targetLanguage: .chinese,
                sourceText: "=SUM(A1:A2)",
                translatedText: "公式"),
        ]

        try TranslationHistoryExporter.export(entries, format: .excel, language: .chinese, to: url)
        let data = try Data(contentsOf: url)
        let contents = String(decoding: data, as: UTF8.self)

        XCTAssertEqual(Array(data.prefix(2)), [0x50, 0x4B])
        XCTAssertTrue(contents.contains("xl/worksheets/sheet1.xml"))
        XCTAssertTrue(contents.contains("&apos;=SUM(A1:A2)"))
    }

    private func makeStore() throws -> (TranslationHistoryStore, () -> Void) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = try TranslationHistoryStore(databaseURL: directory.appendingPathComponent("history.sqlite"))
        return (store, { try? FileManager.default.removeItem(at: directory) })
    }
    func testDailyBackupCreatesSnapshotWithRows() async throws {
        let (store, cleanup) = try makeStore()
        defer { cleanup() }
        _ = try await store.record(
            sourceText: "备份验证", translatedText: "backup check", sourceLanguage: .chinese,
            targetLanguage: .english)

        try await store.backupDaily()

        let directory = store.databaseURL.deletingLastPathComponent()
            .appendingPathComponent("backups", isDirectory: true)
        let contents = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        XCTAssertTrue(contents.contains { $0.hasPrefix("history-") && $0.hasSuffix(".sqlite") })

        // The snapshot must be a readable database containing the row.
        let backupFile = directory.appendingPathComponent(contents.first { $0.hasPrefix("history-") }!, isDirectory: false).path
        let restored = try TranslationHistoryStore(databaseURL: URL(fileURLWithPath: backupFile))
        let rows = try await restored.load(retention: .forever)
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?.sourceText, "备份验证")
    }

}
