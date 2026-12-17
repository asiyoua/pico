import AppKit
import SwiftUI
import XCTest

@testable import Pico

@MainActor
final class SettingsStoreTests: XCTestCase {
    private let keys = [
        "enabled", "hideAfter", "neverHide", "launchAtLogin", "textSize", "overlayPosition", "overlayEdgeDistance",
        "overlayBehavior", "uiLanguage", "translationSpeed", "speechEnabled", "speechTriggers", "speechVoiceIdentifier", "speechRate",
        "speechVolume", "autoSpeakPolicy", "excludedBundleIDs", "replaceOriginal", "copyTranslation",
        "replaceShortcutKeyCode", "replaceShortcutModifiers", "copyShortcutKeyCode", "copyShortcutModifiers",
        "translationTiming", "translateShortcutKeyCode", "translateShortcutModifiers",
        "pauseShortcutKeyCode", "pauseShortcutModifiers", "clipboardShortcutKeyCode", "clipboardShortcutModifiers",
        "sourceLanguage", "targetLanguage", "translationBackend", "llmModels", "llmFallbackTimeout", "historyRetention",
        "autoUpdateEnabled", "autoInstallUpdates", "historyPreviewLines", "recordHistory",
    ]

    func testHistoryGroupsPreserveRepeatedEntriesAcrossLocalMidnight() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 9 * 3600))
        let midnight = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 16)))
        func entry(_ id: Int64, _ offset: TimeInterval) -> TranslationHistoryEntry {
            TranslationHistoryEntry(
                id: id, createdAt: midnight.addingTimeInterval(offset), sourceLanguage: .chinese,
                targetLanguage: .english, sourceText: "明天见。", translatedText: "See you tomorrow.")
        }
        let entries = [entry(4, 60), entry(3, 60), entry(2, 0), entry(1, -1)]
        let groups = HistoryDayGroup.grouped(entries, calendar: calendar)
        XCTAssertEqual(groups.map(\.day), [midnight, calendar.startOfDay(for: entries[3].createdAt)])
        XCTAssertEqual(groups.map { $0.entries.map(\.id) }, [[4, 3, 2], [1]])
        XCTAssertEqual(groups.flatMap(\.entries), entries)
        XCTAssertEqual(groups.map { $0.displayRows.count }, [1, 1])
        XCTAssertEqual(groups[0].displayRows[0].times, entries.prefix(3).map(\.createdAt))
        XCTAssertTrue(HistoryDayGroup.grouped([]).isEmpty)
    }

    func testHistoryOnlyFoldsNeighborsWithIdenticalTextAndDirection() {
        let day = Date.now
        func entry(_ id: Int64, target: Language = .english, translation: String = "Good") -> TranslationHistoryEntry {
            TranslationHistoryEntry(
                id: id, createdAt: day, sourceLanguage: .chinese,
                targetLanguage: target, sourceText: "好", translatedText: translation)
        }
        let entries = [entry(6), entry(5), entry(4, target: .french), entry(3), entry(2, translation: "OK"), entry(1)]
        let group = HistoryDayGroup(day: day, entries: entries)
        XCTAssertEqual(group.displayRows.map(\.id), [6, 4, 3, 2, 1])
        XCTAssertEqual(group.displayRows.map { $0.times.count }, [2, 1, 1, 1, 1])
        XCTAssertEqual(group.entries, entries)
    }

    func testRecordingSwitchPreservesRetentionAndPersists() {
        let defaults = UserDefaults.standard
        let saved = snapshot(defaults)
        defer { restore(defaults, saved) }
        defaults.removeObject(forKey: "recordHistory")
        let store = SettingsStore()
        XCTAssertTrue(store.recordHistory)
        let retention = store.historyRetention
        store.onHistoryRetentionChanged = { XCTFail("Recording is independent of retention") }
        store.recordHistory = false
        XCTAssertFalse(SettingsStore().recordHistory)
        XCTAssertEqual(SettingsStore().historyRetention, retention)
    }

    func testHistoryPreviewRespectsTheThreeLineLimitWithoutChangingRetention() {
        let defaults = UserDefaults.standard
        let saved = snapshot(defaults)
        defer { restore(defaults, saved) }
        defaults.removeObject(forKey: "historyPreviewLines")
        defaults.set(HistoryRetention.thirtyDays.rawValue, forKey: "historyRetention")
        let store = SettingsStore()
        store.onHistoryRetentionChanged = { XCTFail("Preview settings must not prune history") }
        XCTAssertEqual(store.historyPreviewLines, .two)
        XCTAssertEqual(HistoryPreviewLines.allCases.map(\.rawValue), [1, 2, 3])
        for choice in HistoryPreviewLines.allCases {
            store.historyPreviewLines = choice
            XCTAssertEqual(SettingsStore().historyPreviewLines, choice)
        }
        XCTAssertEqual(SettingsStore().historyRetention, .thirtyDays)
        defaults.set(4, forKey: "historyPreviewLines")
        XCTAssertEqual(SettingsStore().historyPreviewLines, .two)
        XCTAssertEqual(L10n.historyLineCount(.one, .english), "1 Line")
        XCTAssertEqual(L10n.historyLineCount(.three, .chinese), "3 行")
    }

    func testHistoryToolbarAndTimeColumnInBothLanguages() {
        XCTAssertEqual(L10n.historyMore(.chinese), "更多历史记录操作")
        XCTAssertEqual(L10n.historyMore(.english), "More History Actions")
        XCTAssertEqual(L10n.historyTime(.chinese), "时间")
        XCTAssertEqual(L10n.historyTime(.english), "Time")
        XCTAssertTrue(L10n.historyCopyHint(.chinese).contains("右键"))
        XCTAssertTrue(L10n.historyCopyHint(.english).contains("Right-click"))
    }

    func testSpeedMenuReflectsStoredChoiceInBothLanguages() {
        XCTAssertEqual(TranslationSpeed.allCases.map { L10n.speedName($0.rawValue, .chinese) }, ["快速", "均衡", "舒缓"])
        XCTAssertEqual(TranslationSpeed.allCases.map { L10n.speedName($0.rawValue, .english) }, ["Fast", "Balanced", "Relaxed"])
        XCTAssertEqual(L10n.speedName(0, .chinese), L10n.speedBalanced(.chinese))
    }

    func testDisplayNamesAndRenamedBehaviorRawValue() {
        XCTAssertEqual(OverlayBehavior.stack.rawValue, "Stack Below")
        XCTAssertEqual(OverlayBehavior.replace.displayName(for: .chinese), "替换上一条")
        XCTAssertEqual(OverlayBehavior.stack.displayName(for: .chinese), "向下堆叠")
        XCTAssertEqual(OverlayBehavior.stack.displayName(for: .english), "Stack Below")
        XCTAssertEqual(OverlayPosition.topRight.displayName(for: .chinese), "右上")
        XCTAssertEqual(OverlayPosition.bottomCenter.displayName(for: .english), "Bottom Center")
        XCTAssertEqual(OverlayTextSize.small.displayName(for: .chinese), "小")
        XCTAssertEqual(OverlayTextSize.medium.displayName(for: .english), "Medium")
        XCTAssertEqual(L10n.groupSpeech(.chinese), "朗读")
        XCTAssertEqual(L10n.groupSpeech(.english), "Speech")
        XCTAssertEqual(L10n.readTranslationsAloud(.chinese), "朗读翻译结果")
        XCTAssertEqual(L10n.readTranslationsAloud(.english), "Read Translations Aloud")
        XCTAssertEqual(L10n.speechTimingAll(.chinese), "全部时机")
        XCTAssertEqual(L10n.speechTimingPause(.english), "On Pause")
        XCTAssertEqual(L10n.speechTimingSummary([.pause, .shortcut], .chinese), "超时翻译、快捷键触发翻译")
        XCTAssertEqual(L10n.speechTimingSummary(.all, .english), "All Translation Events")
        XCTAssertEqual(L10n.speechVoiceHint(.russian, .chinese), "朗读会使用此 Mac 上俄语的默认系统语音。")
        XCTAssertEqual(L10n.replaceOriginal(.chinese), "替换原文")
        XCTAssertEqual(L10n.replaceOriginal(.english), "Replace Original")
        XCTAssertEqual(L10n.copyTranslation(.chinese), "复制译文")
        XCTAssertEqual(L10n.copyTranslation(.english), "Copy Translation")
        XCTAssertEqual(L10n.replaceShortcut(.chinese), "替换快捷键")
        XCTAssertEqual(L10n.copyShortcut(.english), "Copy Shortcut")
        XCTAssertEqual(L10n.translationTiming(.chinese), "翻译时机")
        XCTAssertEqual(L10n.timingPause(.chinese), "超时翻译")
        XCTAssertEqual(L10n.timingCompleteSentence(.english), "Complete Sentence")
        XCTAssertEqual(L10n.timingShortcut(.chinese), "快捷键触发翻译")
        XCTAssertEqual(L10n.translateShortcut(.english), "Translation Shortcut")
        XCTAssertEqual(TranslationTiming.pause.displayName(for: .english), "On Pause")
        XCTAssertEqual(Language.chinese.speechLocaleIdentifier, "zh-CN")
        XCTAssertEqual(Language.english.speechLocaleIdentifier, "en-US")
        XCTAssertEqual(Language.japanese.speechLocaleIdentifier, "ja-JP")
        XCTAssertEqual(Language.russian.speechLocaleIdentifier, "ru-RU")
        XCTAssertEqual(Language.korean.speechLocaleIdentifier, "ko-KR")
        XCTAssertEqual(Language.french.speechLocaleIdentifier, "fr-FR")
        XCTAssertEqual(Language.german.speechLocaleIdentifier, "de-DE")
        XCTAssertEqual(Language.spanish.speechLocaleIdentifier, "es-ES")
        XCTAssertEqual(
            L10n.replaceOriginalHint(.chinese), "按下快捷键，把当前译文写回输入框。")
        XCTAssertEqual(
            L10n.replaceOriginalHint(.english), "Press the shortcut to replace the field with the current translation.")
        XCTAssertEqual(ReplaceShortcut.optionShiftLeftBracket.displayString, "⌥⇧[")
        XCTAssertEqual(ReplaceShortcut.optionShiftRightBracket.displayString, "⌥⇧]")
        XCTAssertFalse(ReplaceShortcut.optionShiftLeftBracket.displayString.contains("Key "))
        XCTAssertFalse(ReplaceShortcut.optionShiftRightBracket.displayString.contains("{"))
        XCTAssertFalse(ReplaceShortcut.optionShiftRightBracket.displayString.contains("}"))
        XCTAssertEqual(L10n.checkForUpdates(.chinese), "检查更新")
        XCTAssertEqual(L10n.checkForUpdates(.english), "Check for Updates")
        XCTAssertEqual(L10n.checkForUpdatesChecking(.chinese), "正在检查…")
        XCTAssertEqual(L10n.checkForUpdatesChecking(.english), "Checking…")
        XCTAssertEqual(L10n.checkForUpdatesUpToDate(.chinese), "已是最新版本")
        XCTAssertEqual(L10n.checkForUpdatesUpToDate(.english), "You’re up to date")
        XCTAssertEqual(L10n.checkForUpdatesFailed(.chinese), "检查更新失败")
        XCTAssertEqual(L10n.checkForUpdatesFailed(.english), "Couldn’t check for updates")
        XCTAssertEqual(L10n.version(.chinese, marketing: "0.1.0"), "版本 0.1.0")
        XCTAssertEqual(L10n.version(.english, marketing: "0.1.0"), "Version 0.1.0")
    }

    func testMenuLabelsKeepShortValuesCompactAndFitLongSelections() {
        _ = NSApplication.shared
        func size(_ title: String, swatch: Color? = nil) -> CGSize {
            NSHostingView(rootView: SettingsMenuLabel(title: title, swatch: swatch).fixedSize()).fittingSize
        }
        let short = size("中")
        XCTAssertEqual(short.width, 54, accuracy: 1)
        XCTAssertEqual(short.height, 26, accuracy: 0.5)
        XCTAssertEqual(size("绿色", swatch: .green).width, size("绿色").width + 15, accuracy: 1)
        for title in [
            "中文", "快速", "不朗读", "自动监听", "替换上一条",
            L10n.backendLocal(.chinese), L10n.backendLanguageModel(.english),
            L10n.speechTimingSummary([.completeSentence, .shortcut], .english),
            Language.japanese.englishName, Language.spanish.chineseName
        ] {
            let natural = NSHostingView(rootView: Text(verbatim: title).font(.system(size: 12.5)).fixedSize()).fittingSize
            let actual = size(title)
            XCTAssertEqual(actual.width, max(54, natural.width + 31), accuracy: 1, title)
            XCTAssertEqual(actual.height, 26, accuracy: 0.5, title)
        }
    }

    func testLanguageMenusUseEqualWidthsForTheSelectedPair() {
        _ = NSApplication.shared
        func width(_ title: String, _ other: String) -> CGFloat {
            let label = SettingsMenuLabel(title: title, matchingTitle: other)
            return NSHostingView(rootView: label.fixedSize()).fittingSize.width
        }
        XCTAssertLessThan(width("中文", "英语"), 60)
        XCTAssertEqual(width("中文", "西班牙语"), width("西班牙语", "中文"))
        XCTAssertEqual(width("Japanese", "French"), width("French", "Japanese"))
    }

    func testAboutFitsTheSmallSettingsWindowInBothLanguages() {
        _ = NSApplication.shared
        let defaults = UserDefaults.standard
        let saved = snapshot(defaults)
        defer { restore(defaults, saved) }
        let settings = SettingsStore()
        let updater = AutoUpdateController(settings: settings)
        updater.phase = .upToDate
        for language in UILanguage.allCases {
            settings.uiLanguage = language
            let view = AboutView(settings: settings, autoUpdater: updater, generateReport: {})
                .frame(width: 820 - 201 - 48)
                .fixedSize(horizontal: false, vertical: true)
            let height = NSHostingView(rootView: view).fittingSize.height
            // Leave room for the page heading and scroll view insets.
            XCTAssertLessThanOrEqual(height, 560 - 58 - 28)
        }
    }

    func testUpdateOptionsPersistIndependentlyAndMatchTheUpdater() {
        let defaults = UserDefaults.standard
        let saved = snapshot(defaults)
        defer { restore(defaults, saved) }
        let settings = SettingsStore()
        let updater = AutoUpdateController(settings: settings)
        settings.autoUpdateEnabled = false
        settings.autoInstallUpdates = true
        XCTAssertTrue(updater.autoInstallUpdatesPreference)
        XCTAssertFalse(SettingsStore().autoUpdateEnabled)
        updater.autoInstallUpdatesPreference = false
        settings.autoUpdateEnabled = true
        let reloaded = SettingsStore()
        XCTAssertTrue(reloaded.autoUpdateEnabled)
        XCTAssertFalse(reloaded.autoInstallUpdates)
    }

    func testUpdateActionsAndStatusFollowTheSamePhase() {
        let updater = AutoUpdateController(settings: SettingsStore())
        XCTAssertNil(updater.statusText(for: .chinese))
        for phase in [AutoUpdateController.Phase.checking, .downloading(progress: 0), .installing] {
            updater.phase = phase
            XCTAssertTrue(updater.isBusy)
            XCTAssertNotNil(updater.statusText(for: .english))
        }
        updater.phase = .downloading(progress: 0.5)
        XCTAssertEqual(updater.statusText(for: .chinese), "正在下载更新 50%")
        updater.phase = .failed("Offline")
        XCTAssertEqual(updater.statusText(for: .english), "Update failed: Offline")
        XCTAssertFalse(updater.isBusy)
        updater.phase = .available(version: "1.2.3")
        XCTAssertEqual(updater.statusText(for: .chinese), "发现新版本 1.2.3")
        updater.phase = .upToDate
        XCTAssertFalse(updater.isBusy)
        XCTAssertEqual(updater.statusText(for: .english), "Up to date")
    }

    func testSidebarMaterialUsesWindowBackdropAndSystemActivation() throws {
        _ = NSApplication.shared
        let host = NSHostingView(rootView: SettingsSidebarMaterial())
        host.frame = NSRect(x: 0, y: 0, width: 200, height: 600)
        host.layoutSubtreeIfNeeded()
        func sidebar(in view: NSView) -> NSVisualEffectView? {
            if let effect = view as? NSVisualEffectView, effect.material == .sidebar { return effect }
            for child in view.subviews {
                if let effect = sidebar(in: child) { return effect }
            }
            return nil
        }
        let effect = try XCTUnwrap(sidebar(in: host))
        XCTAssertEqual(effect.blendingMode, .behindWindow)
        XCTAssertEqual(effect.state, .followsWindowActiveState)
        XCTAssertEqual(effect.alphaValue, 1, "Only the native material should blend with the desktop")
    }

    func testSidebarHasDistinctSymbolsAndKeepFollowsChosenTheme() {
        let pages = SettingsView.Page.allCases
        XCTAssertEqual(Set(pages.map(\.systemImage)).count, pages.count)
        for page in pages {
            XCTAssertNotNil(NSImage(systemSymbolName: page.systemImage, accessibilityDescription: nil))
            let green = page.chipColors(theme: .green)
            let purple = page.chipColors(theme: .purple)
            XCTAssertEqual(green != purple, page == .kept)
        }
    }

    func testNavigationKeepsCollectionSeparateAndAllPagesAccessible() {
        let pages = SettingsView.Page.main
        XCTAssertEqual(pages, [.translation, .overlay, .kept, .history, .general])
        XCTAssertEqual(Set(pages + [.about]), Set(SettingsView.Page.allCases))
        XCTAssertEqual(pages.map { $0.title(.chinese) }, ["翻译", "悬浮窗", "Keep", "历史记录", "通用与隐私"])
        XCTAssertEqual(pages.last?.title(.english), "General & Privacy")
    }

    func testCollapsedKeepPreservesParagraphsWithoutBlankPreviewLines() {
        XCTAssertEqual(KeptText.preview("a\n\nb\n \n\nc"), "a\nb\nc")
        XCTAssertEqual(KeptText.preview("one line"), "one line")
        XCTAssertEqual(KeptText.preview("甲\n乙  丙"), "甲\n乙  丙")
        XCTAssertEqual(L10n.keptCount(1, .english), "1 entry")
        XCTAssertEqual(L10n.keptCount(2, .english), "2 entries")
        XCTAssertEqual(L10n.keptCount(2, .chinese), "2 条")
    }

    func testClipboardHintsOnlyDescribeSelectedMode() {
        XCTAssertTrue(L10n.clipboardHint(.hotkey, .chinese).contains("快捷键"))
        XCTAssertFalse(L10n.clipboardHint(.autoWatch, .chinese).contains("快捷键"))
        XCTAssertTrue(L10n.clipboardHint(.hotkey, .english).contains("shortcut"))
        XCTAssertFalse(L10n.clipboardHint(.autoWatch, .english).contains("shortcut"))
    }

    func testMigratesLegacyHideAfterAndBehavior() {
        let defaults = UserDefaults.standard
        let saved = snapshot(defaults)
        defer { restore(defaults, saved) }

        defaults.set(false, forKey: "launchAtLogin")
        defaults.set(3.5, forKey: "hideAfter")
        defaults.set("Keep Previous", forKey: "overlayBehavior")
        defaults.set(true, forKey: "neverHide")

        let store = SettingsStore()
        XCTAssertEqual(store.hideAfter, 5)
        XCTAssertEqual(store.overlayBehavior, .stack)
        XCTAssertTrue(store.neverHide)
        XCTAssertEqual(defaults.double(forKey: "hideAfter"), 5)
        XCTAssertEqual(defaults.string(forKey: "overlayBehavior"), "Stack Below")
        XCTAssertTrue(defaults.bool(forKey: "neverHide"))
    }

    func testClampsHideAfterInDidSet() {
        let defaults = UserDefaults.standard
        let saved = snapshot(defaults)
        defer { restore(defaults, saved) }

        defaults.set(false, forKey: "launchAtLogin")
        defaults.set(12.0, forKey: "hideAfter")
        let store = SettingsStore()
        store.hideAfter = 3
        XCTAssertEqual(store.hideAfter, 5)
        XCTAssertEqual(defaults.double(forKey: "hideAfter"), 5)
        store.hideAfter = 90
        XCTAssertEqual(store.hideAfter, 60)
    }

    func testFreshDefaults() {
        let defaults = UserDefaults.standard
        let saved = snapshot(defaults)
        defer { restore(defaults, saved) }

        for key in keys { defaults.removeObject(forKey: key) }
        let store = SettingsStore()
        XCTAssertEqual(store.hideAfter, 5)
        XCTAssertFalse(store.neverHide)
        XCTAssertEqual(store.overlayBehavior, .replace)
        XCTAssertEqual(store.textSize, .medium)
        XCTAssertEqual(store.overlayPosition, .bottomCenter)
        XCTAssertEqual(store.overlayEdgeDistance, 48)
        XCTAssertTrue(store.enabled)
        XCTAssertFalse(store.launchAtLogin)
        XCTAssertEqual(store.uiLanguage, .chinese)
        XCTAssertFalse(store.speechEnabled)
        XCTAssertEqual(store.speechTriggers, [])
        XCTAssertFalse(store.replaceOriginal)
        XCTAssertFalse(store.copyTranslation)
        XCTAssertEqual(store.replaceShortcut, .optionShiftLeftBracket)
        XCTAssertEqual(store.copyShortcut, .optionShiftRightBracket)
        XCTAssertEqual(store.translationTiming, .pause)
        XCTAssertEqual(store.translateShortcut, .controlShiftT)
        XCTAssertEqual(store.sourceLanguage, .chinese)
        XCTAssertEqual(store.targetLanguage, .english)
        XCTAssertEqual(store.translationBackend, .local)
        XCTAssertEqual(store.llmFallbackTimeout, 8)
        XCTAssertEqual(store.historyRetention, .sevenDays)
    }

    func testTranslationDirectionAndBackendPersist() {
        let defaults = UserDefaults.standard
        let saved = snapshot(defaults)
        defer { restore(defaults, saved) }

        for key in keys { defaults.removeObject(forKey: key) }
        defaults.set(false, forKey: "launchAtLogin")
        let store = SettingsStore()
        store.sourceLanguage = .english
        store.targetLanguage = .russian
        store.translationBackend = .languageModel
        store.llmFallbackTimeout = 12

        let reloaded = SettingsStore()
        XCTAssertEqual(reloaded.sourceLanguage, .english)
        XCTAssertEqual(reloaded.targetLanguage, .russian)
        XCTAssertEqual(reloaded.translationBackend, .languageModel)
        XCTAssertEqual(reloaded.llmFallbackTimeout, 12)
    }

    func testUILanguagePersistsAndDefaultsToChinese() {
        let defaults = UserDefaults.standard
        let saved = snapshot(defaults)
        defer { restore(defaults, saved) }

        defaults.removeObject(forKey: "uiLanguage")
        defaults.set(false, forKey: "launchAtLogin")
        let store = SettingsStore()
        XCTAssertEqual(store.uiLanguage, .chinese)

        store.uiLanguage = .english
        XCTAssertEqual(defaults.string(forKey: "uiLanguage"), "en")

        let reloaded = SettingsStore()
        XCTAssertEqual(reloaded.uiLanguage, .english)
    }

    func testTranslationSpeedPersistsAndInvalidValuesUseBalanced() {
        let defaults = UserDefaults.standard
        let saved = snapshot(defaults)
        defer { restore(defaults, saved) }

        defaults.set(700, forKey: "translationSpeed")
        let store = SettingsStore()
        XCTAssertEqual(store.translationSpeed, 700)
        store.translationSpeed = 300
        XCTAssertEqual(defaults.integer(forKey: "translationSpeed"), 300)

        defaults.set(999, forKey: "translationSpeed")
        let reloaded = SettingsStore()
        XCTAssertEqual(reloaded.translationSpeed, 450)
    }

    func testSpeechTriggersPersistAndLegacyVoiceKeysAreIgnored() {
        let defaults = UserDefaults.standard
        let saved = snapshot(defaults)
        defer { restore(defaults, saved) }

        for key in keys { defaults.removeObject(forKey: key) }
        defaults.set(false, forKey: "launchAtLogin")
        defaults.set("en-GB", forKey: "speechVoiceIdentifier")
        defaults.set(0.35, forKey: "speechRate")
        defaults.set(0.65, forKey: "speechVolume")
        defaults.set("Always", forKey: "autoSpeakPolicy")

        let store = SettingsStore()
        XCTAssertFalse(store.speechEnabled)
        XCTAssertEqual(store.speechTriggers, [])
        XCTAssertEqual(store.translationTiming, .pause)
        XCTAssertEqual(defaults.string(forKey: "speechVoiceIdentifier"), "en-GB")
        XCTAssertEqual(defaults.double(forKey: "speechRate"), 0.35)
        XCTAssertEqual(defaults.double(forKey: "speechVolume"), 0.65)
        XCTAssertEqual(defaults.string(forKey: "autoSpeakPolicy"), "Always")

        store.speechTriggers = [.pause, .shortcut]
        XCTAssertTrue(store.speechEnabled)

        let reloaded = SettingsStore()
        XCTAssertTrue(reloaded.speechEnabled)
        XCTAssertEqual(reloaded.speechTriggers, [.pause, .shortcut])
        XCTAssertEqual(reloaded.translationTiming, .pause)
        XCTAssertEqual(defaults.string(forKey: "speechVoiceIdentifier"), "en-GB")
        XCTAssertEqual(defaults.double(forKey: "speechRate"), 0.35)
        XCTAssertEqual(defaults.double(forKey: "speechVolume"), 0.65)
        XCTAssertEqual(defaults.string(forKey: "autoSpeakPolicy"), "Always")
    }

    func testLegacyEnabledSpeechMigratesToCompletedAndShortcutChoices() {
        let defaults = UserDefaults.standard
        let saved = snapshot(defaults)
        defer { restore(defaults, saved) }

        for key in keys { defaults.removeObject(forKey: key) }
        defaults.set(false, forKey: "launchAtLogin")
        defaults.set(true, forKey: "speechEnabled")

        let store = SettingsStore()
        XCTAssertTrue(store.speechEnabled)
        XCTAssertEqual(store.speechTriggers, [.completeSentence, .shortcut])
        XCTAssertEqual(defaults.integer(forKey: "speechTriggers"), 6)
    }

    func testReplaceAndCopySettingsPersistAndMissingKeysDefaultSafely() {
        let defaults = UserDefaults.standard
        let saved = snapshot(defaults)
        defer { restore(defaults, saved) }

        for key in keys { defaults.removeObject(forKey: key) }
        defaults.set(12.0, forKey: "hideAfter")
        defaults.set(false, forKey: "launchAtLogin")
        defaults.set(true, forKey: "speechEnabled")
        let store = SettingsStore()
        XCTAssertFalse(store.replaceOriginal)
        XCTAssertFalse(store.copyTranslation)
        XCTAssertEqual(store.replaceShortcut, .optionShiftLeftBracket)
        XCTAssertEqual(store.copyShortcut, .optionShiftRightBracket)
        XCTAssertEqual(store.translationTiming, .pause)
        XCTAssertEqual(store.translateShortcut, .controlShiftT)
        XCTAssertEqual(store.hideAfter, 12)
        XCTAssertTrue(store.speechEnabled)
        XCTAssertEqual(store.speechTriggers, [.completeSentence, .shortcut])

        store.replaceOriginal = true
        store.copyTranslation = true
        store.replaceShortcut = ReplaceShortcut(
            keyCode: ReplaceShortcut.cKeyCode,
            carbonModifiers: ReplaceShortcut.controlKeyFlag | ReplaceShortcut.optionKeyFlag)
        store.copyShortcut = ReplaceShortcut(
            keyCode: ReplaceShortcut.returnKeyCode,
            carbonModifiers: ReplaceShortcut.controlKeyFlag | ReplaceShortcut.commandKeyFlag)
        store.translationTiming = .completeSentence
        store.translateShortcut = ReplaceShortcut(
            keyCode: ReplaceShortcut.tKeyCode,
            carbonModifiers: ReplaceShortcut.controlKeyFlag | ReplaceShortcut.commandKeyFlag)

        let reloaded = SettingsStore()
        XCTAssertTrue(reloaded.replaceOriginal)
        XCTAssertTrue(reloaded.copyTranslation)
        XCTAssertEqual(reloaded.replaceShortcut.keyCode, ReplaceShortcut.cKeyCode)
        XCTAssertEqual(
            reloaded.replaceShortcut.carbonModifiers, ReplaceShortcut.controlKeyFlag | ReplaceShortcut.optionKeyFlag)
        XCTAssertEqual(reloaded.copyShortcut.keyCode, ReplaceShortcut.returnKeyCode)
        XCTAssertEqual(
            reloaded.copyShortcut.carbonModifiers, ReplaceShortcut.controlKeyFlag | ReplaceShortcut.commandKeyFlag)
        XCTAssertEqual(reloaded.translationTiming, .completeSentence)
        XCTAssertEqual(reloaded.translateShortcut.keyCode, ReplaceShortcut.tKeyCode)
        XCTAssertEqual(
            reloaded.translateShortcut.carbonModifiers,
            ReplaceShortcut.controlKeyFlag | ReplaceShortcut.commandKeyFlag)
        XCTAssertEqual(reloaded.hideAfter, 12)
        XCTAssertTrue(reloaded.speechEnabled)
        XCTAssertEqual(reloaded.speechTriggers, [.completeSentence, .shortcut])
    }

    func testDisabledActionsStillReserveTheirShortcuts() {
        let defaults = UserDefaults.standard
        let saved = snapshot(defaults)
        defer { restore(defaults, saved) }
        for key in keys { defaults.removeObject(forKey: key) }
        let store = SettingsStore()
        XCTAssertFalse(store.copyTranslation)
        XCTAssertTrue(store.shortcutIsAssigned(.optionShiftRightBracket))
        XCTAssertTrue(store.shortcutIsAssigned(.optionShiftV))
        XCTAssertTrue(store.shortcutIsAssigned(.controlShiftP))
        XCTAssertFalse(store.shortcutIsAssigned(.controlShiftReturn))
        store.pauseShortcut = .controlShiftReturn
        XCTAssertFalse(store.shortcutIsAssigned(.controlShiftP))
        XCTAssertTrue(store.shortcutIsAssigned(.controlShiftReturn))
    }

    func testMissingTimingDefaultsWithoutChangingReplaceCopy() {
        let defaults = UserDefaults.standard
        let saved = snapshot(defaults)
        defer { restore(defaults, saved) }

        for key in keys { defaults.removeObject(forKey: key) }
        defaults.set(true, forKey: "replaceOriginal")
        defaults.set(true, forKey: "copyTranslation")
        defaults.set(Int(ReplaceShortcut.cKeyCode), forKey: "replaceShortcutKeyCode")
        defaults.set(
            Int(ReplaceShortcut.controlKeyFlag | ReplaceShortcut.optionKeyFlag),
            forKey: "replaceShortcutModifiers")
        defaults.set(false, forKey: "launchAtLogin")

        let store = SettingsStore()
        XCTAssertTrue(store.replaceOriginal)
        XCTAssertTrue(store.copyTranslation)
        XCTAssertEqual(store.replaceShortcut.keyCode, ReplaceShortcut.cKeyCode)
        XCTAssertEqual(
            store.replaceShortcut.carbonModifiers, ReplaceShortcut.controlKeyFlag | ReplaceShortcut.optionKeyFlag)
        XCTAssertNotEqual(store.replaceShortcut, .optionShiftLeftBracket)
        XCTAssertEqual(store.copyShortcut, .optionShiftRightBracket)
        XCTAssertEqual(store.translationTiming, .pause)
        XCTAssertEqual(store.translateShortcut, .controlShiftT)
    }

    private func snapshot(_ defaults: UserDefaults) -> [String: Any?] {
        Dictionary(uniqueKeysWithValues: keys.map { ($0, defaults.object(forKey: $0)) })
    }

    private func restore(_ defaults: UserDefaults, _ saved: [String: Any?]) {
        for key in keys {
            if let value = saved[key], !(value is NSNull) {
                defaults.set(value, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }
    }
}

final class SpeechPolicyEvaluatorTests: XCTestCase {
    private let evaluator = SpeechPolicyEvaluator()

    func testDisabledIsSilentInEveryMode() {
        for timing in TranslationTiming.allCases {
            XCTAssertFalse(
                evaluator.shouldSpeak(speechEnabled: false, speechTriggers: .all, translationTiming: timing),
                "disabled auto-speak must stay silent in \(timing.rawValue)")
        }
    }

    func testSelectedPauseSpeaks() {
        XCTAssertTrue(evaluator.shouldSpeak(speechEnabled: true, speechTriggers: [.pause], translationTiming: .pause))
        XCTAssertFalse(
            evaluator.shouldSpeak(
                speechEnabled: true, speechTriggers: [.pause], translationTiming: .completeSentence))
    }

    func testSelectedCompleteSentenceSpeaks() {
        XCTAssertTrue(
            evaluator.shouldSpeak(
                speechEnabled: true, speechTriggers: [.completeSentence], translationTiming: .completeSentence))
        XCTAssertFalse(evaluator.shouldSpeak(speechEnabled: true, speechTriggers: [], translationTiming: .completeSentence))
    }

    func testAllSelectedSpeaksForEveryTiming() {
        for timing in TranslationTiming.allCases {
            XCTAssertTrue(evaluator.shouldSpeak(speechEnabled: true, speechTriggers: .all, translationTiming: timing))
        }
    }
}
