import AppKit
import ApplicationServices
import OSLog
import SwiftUI
@preconcurrency import Translation

/// Load the artwork itself. The host of a preview or test can be a directory.
@MainActor enum PicoLogo {
    static let image: NSImage = {
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let image = NSImage(contentsOf: url), image.isValid { return image }
        #if SWIFT_PACKAGE && DEBUG
        // SwiftPM's unbundled debug executable and XCTest do not contain app resources.
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        if let image = NSImage(contentsOf: root.appendingPathComponent("Resources/AppIcon.icns")),
           image.isValid { return image }
        #endif
        return NSImage(named: "AppIcon") ?? NSImage(systemSymbolName: "p.circle.fill", accessibilityDescription: "Pico")
            ?? NSImage(size: NSSize(width: 80, height: 80))
    }()
}

@main struct PicoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    var body: some Scene {
        MenuBarExtra("Pico", image: "MenuBarIcon") {
            MenuBarMenu(state: appDelegate.state)
        }.menuBarExtraStyle(.menu)
        Settings {
            SettingsView(state: appDelegate.state)
                .containerBackground(.clear, for: .window)
        }
        Window("Welcome to Pico", id: "welcome") { WelcomeView(state: appDelegate.state) }.defaultSize(
            width: 520, height: 335)
    }
}

struct MenuBarMenu: View {
    @ObservedObject var state: AppState
    @ObservedObject private var settings: SettingsStore
    @ObservedObject private var autoUpdater: AutoUpdateController

    init(state: AppState) {
        self.state = state
        self._settings = ObservedObject(wrappedValue: state.settings)
        self._autoUpdater = ObservedObject(wrappedValue: state.autoUpdater)
    }

    var body: some View {
        let lang = settings.uiLanguage
        Button("\(state.enabled ? L10n.pause(lang) : L10n.resume(lang)) \(settings.pauseShortcut.displayString)") {
            state.toggle()
        }
        Button(L10n.menuSettings(lang)) { state.presentSettings() }
        Divider()
        Button(L10n.menuAbout(lang)) { state.presentSettings(page: .about) }
        Menu(L10n.autoUpdateGroupTitle(lang)) {
            Button(L10n.checkForUpdates(lang) + "…") {
                state.presentSettings(page: .about)
                autoUpdater.checkManually()
            }
            .disabled(autoUpdater.isBusy)
            Divider()
            Toggle(L10n.autoUpdateToggle(lang), isOn: $settings.autoUpdateEnabled)
                .disabled(autoUpdater.isBusy)
            Toggle(L10n.autoInstallToggle(lang), isOn: $settings.autoInstallUpdates)
                .disabled(autoUpdater.isBusy)
        }
        Button(L10n.menuDiagnostics(lang)) { state.generateDiagnosticsReport() }
            .help(L10n.diagnosticsHint(lang))
        Divider()
        Button(L10n.quit(lang)) { NSApp.terminate(nil) }
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    let state: AppState
    override init() {
        state = AppState()
        super.init()
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        installEditingMenu()
        state.startTranslationHost()
        state.presentUpgradeIfNeeded()
    }

    /// Pico 以 LSUIElement 运行（只在菜单栏露面，不占 Dock）。这类应用没有
    /// 系统给的主菜单，而 AppKit 的 ⌘C/⌘V/⌘X/⌘A/⌘Z 全靠主菜单里的快捷键
    /// 派发——缺了它，设置窗里的 API Key、接口地址、系统提示词就只能手敲。
    /// 这份菜单不会显示在任何地方，只为把这些快捷键接回文本框。
    @objc private func findInSettings() {
        guard state.settingsPage == .history || state.settingsPage == .kept else { return }
        state.findRequest += 1
    }

    private func installEditingMenu() {
        let editMenu = NSMenu(title: "Edit")
        let items: [(String, Selector, String, NSEvent.ModifierFlags)] = [
            ("Undo", Selector(("undo:")), "z", .command),
            ("Redo", Selector(("redo:")), "z", [.command, .shift]),
            ("Cut", #selector(NSText.cut(_:)), "x", .command),
            ("Copy", #selector(NSText.copy(_:)), "c", .command),
            ("Paste", #selector(NSText.paste(_:)), "v", .command),
            ("Select All", #selector(NSText.selectAll(_:)), "a", .command),
        ]
        for (title, action, key, modifiers) in items {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            editMenu.addItem(item)
        }
        // 关掉设置/欢迎窗用 ⌘W，退出用 ⌘Q：菜单栏菜单之外的习惯路径
        let windowItems: [(String, Selector, String)] = [
            ("Close", #selector(NSWindow.performClose(_:)), "w"),
            ("Quit Pico", #selector(NSApplication.terminate(_:)), "q"),
        ]
        for (title, action, key) in windowItems {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            editMenu.addItem(item)
        }
        let find = NSMenuItem(title: "Find", action: #selector(findInSettings), keyEquivalent: "f")
        find.target = self
        editMenu.addItem(find)
        let editItem = NSMenuItem()
        editItem.submenu = editMenu
        let mainMenu = NSMenu()
        mainMenu.addItem(editItem)
        NSApp.mainMenu = mainMenu
    }
}

@MainActor final class AppState: ObservableObject {
    private let logger = Logger(subsystem: "app.pico", category: "runtime")
    @Published var findRequest = 0
    @Published var settingsPage: SettingsView.Page = .translation
    @Published var enabled: Bool
    private var menuBarWatchdog: Timer?
    private var menuBarHealAttempts = 0
    @Published var translation = ""
    @Published var permissionGranted: Bool
    @Published var showWelcome: Bool
    var settings: SettingsStore
    let permission = AccessibilityPermissionManager()
    let monitor = AccessibilityMonitor()
    let input = InputCoordinator()
    let llmRouter: LLMModelRouter
    let translationService: TranslationService
    let coordinator: TranslationCoordinator
    let translationHolder: TranslationSessionHolder
    let history: TranslationHistoryController
    let kept: KeptSentenceController
    let overlay = OverlayCoordinator()
    let speech: SpeechPerforming
    let pasteboardWatcher = PasteboardWatcher()
    let autoUpdater: AutoUpdateController
    private let speechPolicy = SpeechPolicyEvaluator()
    private let hotKey = GlobalHotKey.shared
    private var revisionTracker = HistoryRevisionTracker()
    private var currentSession: InputSessionID?
    private var pendingAction: PendingTranslationAction?
    private var welcomeWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var installHealWindow: NSWindow?
    private var reauthWindow: NSWindow?
    private var reauthDismissedThisSession = false
    private let permissionWatchdog = AccessibilityPermissionWatchdog()
    private var translationHostWindow: TranslationHostWindowController?
    init() {
        let store = SettingsStore()
        let enabledValue = store.enabled
        let trustedValue = AXIsProcessTrusted()
        let welcomeValue = !UserDefaults.standard.bool(forKey: "onboardingComplete")
        let holder = TranslationSessionHolder()
        let router = LLMModelRouter(models: store.llmModels, timeoutSeconds: store.llmFallbackTimeout)
        let service = TranslationService(
            localEngine: HostedTranslationEngine(holder: holder),
            llmRouter: router,
            backend: store.translationBackend,
            models: store.llmModels,
            timeoutSeconds: store.llmFallbackTimeout)
        let keptController = KeptSentenceController()
        let historyController = TranslationHistoryController(kept: keptController)
        settings = store
        autoUpdater = AutoUpdateController(settings: store)
        enabled = enabledValue
        permissionGranted = trustedValue
        showWelcome = welcomeValue
        translationHolder = holder
        llmRouter = router
        translationService = service
        coordinator = TranslationCoordinator(
            engine: service, sourceLanguage: store.sourceLanguage, targetLanguage: store.targetLanguage)
        history = historyController
        kept = keptController
        speech = SpeechService()
        NSLog("Pico startup trusted=%@ enabled=%@", String(trustedValue), String(enabledValue))
        DiagnosticLog.write("startup trusted=\(trustedValue) enabled=\(enabledValue)")
        logger.info("startup trusted=\(trustedValue, privacy: .public) enabled=\(enabledValue, privacy: .public)")
        input.isEnabled = enabled
        input.delayMilliseconds = settings.translationSpeed
        input.sourceLanguage = settings.sourceLanguage
        input.timing = settings.translationTiming
        overlay.hideAfter = settings.hideAfter
        overlay.neverHide = settings.neverHide
        overlay.textSize = settings.textSize
        overlay.position = settings.overlayPosition
        overlay.edgeDistance = settings.overlayEdgeDistance
        overlay.behavior = settings.overlayBehavior
        overlay.cardOpacity = settings.overlayOpacity
        overlay.theme = settings.overlayTheme
        overlay.surface = settings.overlaySurface
        monitor.onSnapshot = { [weak self] snapshot, session, screen in
            self?.input.handle(snapshot, session: session, screen: screen)
        }
        monitor.onFocusChanged = { [weak self] in self?.input.reset() }
        input.excludedBundleIDs = settings.excludedBundleIDs
        monitor.excludedBundleIDs = settings.excludedBundleIDs
        monitor.sourceLanguage = settings.sourceLanguage
        settings.onTranslationSettingsChanged = { [weak self] in self?.applyTranslationSettings() }
        settings.onClipboardSettingsChanged = { [weak self] in self?.applyClipboardSettings() }
        settings.onAutoUpdateChanged = { [weak self] in self?.autoUpdater.startMonitoring() }
        overlay.interfaceLanguage = settings.uiLanguage
        overlay.onCopyToPasteboard = { [weak self] _ in self?.pasteboardWatcher.resyncBaseline() }
        kept.onEntriesChanged = { [weak self] entries in self?.overlay.updateKeptSentences(entries) }
        overlay.onKeepSentence = { [weak self] source, translation, sourceLanguage, targetLanguage in
            self?.kept.keep(
                sourceText: source,
                translatedText: translation,
                sourceLanguage: sourceLanguage,
                targetLanguage: targetLanguage)
        }
        pasteboardWatcher.onCopy = { [weak self] text in self?.translateCopiedText(text, autoTriggered: true) }
        settings.onHistoryRetentionChanged = { [weak self] in
            guard let self else { return }
            self.history.reload(retention: self.settings.historyRetention)
        }
        settings.onProtectedTermsChanged = { [weak self] in self?.applyProtectedTerms() }
        applyProtectedTerms()
        input.onSentence = { [weak self] text, sentenceKey, session, screen, snapshot in
            self?.translate(text, sentenceKey: sentenceKey, session: session, screen: screen, snapshot: snapshot)
        }
        input.onEmpty = { [weak self] in
            self?.clearPendingAction()
            // 焦点变化/输入清空走这里：只清未钉住的卡，钉住的随显式关闭消失
            self?.overlay.hideUnpinned()
            self?.speech.stop()
            Task { await self?.coordinator.cancel() }
        }
        if permissionGranted && enabled {
            monitor.start()
            DiagnosticLog.write("accessibility monitor started")
            logger.info("accessibility monitor started")
        } else {
            DiagnosticLog.write("accessibility monitor skipped")
            logger.info("accessibility monitor skipped")
        }
        // 常驻授权观察器：状态跃迁时回调。restored=更新状态、收起提醒窗、
        // 按开关恢复监控；lost=停下监控（会话中不弹窗，下次启动或打开主开关
        // 才提醒）。会话中授权再死（系统设置里被手动关掉、策略重置）也能
        // 在重勾后自动恢复——老版轮询恢复后即退出，存在这个缺口。
        permissionWatchdog.onRestored = { [weak self] in
            guard let self else { return }
            permissionGranted = true
            reauthWindow?.orderOut(nil)
            reauthWindow = nil
            guard enabled else { return }
            monitor.start()
            DiagnosticLog.write("accessibility permission restored, starting monitor")
            logger.info("accessibility permission restored, starting monitor")
        }
        permissionWatchdog.onLost = { [weak self] in
            guard let self else { return }
            permissionGranted = false
            monitor.stop()
            DiagnosticLog.write("accessibility permission lost")
            logger.info("accessibility permission lost")
        }
        permissionWatchdog.start()
        hotKey.onAction = { [weak self] action in
            switch action {
            case .replace: self?.handleReplaceHotKey()
            case .copy: self?.handleCopyHotKey()
            case .translate: self?.handleTranslateHotKey()
            case .clipboard: self?.handleClipboardHotKey()
            case .pause: self?.toggle()
            }
        }
        refreshHotKeys()
        applyTranslationSettings()
        applyClipboardSettings()
        autoUpdater.startMonitoring()
        history.performStartupMaintenance(retention: settings.historyRetention)
        history.reload(retention: settings.historyRetention)
        DiagnosticLog.write("init showWelcome=\(showWelcome) onboarded=\(UserDefaults.standard.bool(forKey: "onboardingComplete"))")
        if showWelcome {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(250))
                DiagnosticLog.write("welcome task firing")
                self?.presentWelcome()
            }
        }
        // 从磁盘映像/下载文件夹运行时提示一键搬到「应用程序」，避免授权反复失效
        if InstallHealer.shouldPrompt() {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(4.5))
                self?.presentInstallHeal()
            }
        }
        // 授权失效提醒：曾授权过、现在掉了的用户会在启动几秒后看到提示窗
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(5.5))
            self?.maybePresentReauth()
        }
    }
    func startTranslationHost() {
        guard translationHostWindow == nil else { return }
        translationHostWindow = TranslationHostWindowController(holder: translationHolder, settings: settings)
        startMenuBarWatchdog()
    }

    /// 系统在菜单栏拥挤或创建时机不巧时，会把状态项停到屏幕外（负坐标）。
    /// 看门狗检测到后移除并重建状态项，让系统重新分配一个可见位置。
    func startMenuBarWatchdog() {
        menuBarWatchdog?.invalidate()
        menuBarWatchdog = Timer.scheduledTimer(withTimeInterval: 8, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.healMenuBarExtraIfNeeded() }
        }
    }

    private func healMenuBarExtraIfNeeded() {
        guard enabled else { return }
        guard let screen = NSScreen.main else { return }
        // 菜单栏条带：屏幕顶部 24pt
        let barFrame = NSRect(x: 0, y: screen.frame.maxY - 24, width: screen.frame.width, height: 24)
        let statusWindows = NSApp.windows.filter { $0.level == .statusBar }
        guard !statusWindows.isEmpty else { return }
        let misplaced = statusWindows.contains { !barFrame.intersects($0.frame) }
        if misplaced {
            // 把状态项放回条带内、时钟左侧
            var x = screen.frame.maxX - 24 - 8
            for window in statusWindows.reversed() {
                let w = window.frame.width
                window.setFrame(NSRect(x: x - w, y: barFrame.minY, width: w, height: 24), display: true)
                x -= w + 8
            }
            menuBarHealAttempts += 1
        } else {
            menuBarHealAttempts = 0
        }
    }

    /// Applies a settings edit to the running pipeline. Direction, engine,
    /// prompt/model order, and timeout all take effect on the next request;
    /// existing work is invalidated so stale output cannot overwrite it.
    func applyTranslationSettings() {
        let source = settings.sourceLanguage
        let target = settings.targetLanguage
        let backend = settings.translationBackend
        let timeout = settings.llmFallbackTimeout
        let models = settings.llmModels
        input.setSourceLanguage(source)
        monitor.sourceLanguage = source
        translationHolder.configure(source: source, target: target)
        currentSession = nil
        clearPendingAction()
        overlay.hideUnpinned()
        speech.stop()
        let coordinator = coordinator
        let service = translationService
        Task {
            await coordinator.cancel()
            await coordinator.setDirection(from: source, to: target)
            await service.configure(backend: backend, models: models, timeoutSeconds: timeout)
            await coordinator.clearCache()
        }
    }
    func toggle() {
        enabled.toggle()
        settings.enabled = enabled
        input.isEnabled = enabled
        if enabled {
            permissionGranted = AXIsProcessTrusted()
            monitor.start()
            refreshHotKeys()
            maybePresentReauth()
        } else {
            input.reset()
            monitor.stop()
            clearPendingAction()
            refreshHotKeys()
            Task { await coordinator.cancel() }
            speech.stop()
            overlay.hide()
        }
        applyClipboardSettings()
    }
    func requestPermission() {
        permission.request()
        permissionGranted = AXIsProcessTrusted()
        if permissionGranted && enabled { monitor.start() }
    }
    func showOverlayTest() { overlay.show("This is a position preview.", on: NSScreen.main) }

    /// 「报告问题」：一键在本机生成脱敏诊断文件（桌面），并在访达中显示。
    /// 不做任何网络上传，文件由用户亲手发给作者。
    func generateDiagnosticsReport() {
        let snapshot = DiagnosticsSnapshot(
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown",
            appBuild: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown",
            bundleID: Bundle.main.bundleIdentifier ?? "unknown",
            installPath: Bundle.main.bundlePath,
            installNeedsHealing: InstallHealer.needsHealing(bundlePath: Bundle.main.bundlePath),
            osVersion: DiagnosticsReport.osVersion(),
            hardwareModel: DiagnosticsReport.hardwareModel(),
            machine: DiagnosticsReport.machine(),
            accessibilityTrusted: AXIsProcessTrusted(),
            monitorRunning: monitor.isRunning,
            probeLine: monitor.diagnosticProbe(),
            weChatVersion: DiagnosticsReport.weChatVersion(),
            enabled: enabled,
            timingRaw: settings.translationTiming.rawValue,
            speedMilliseconds: settings.translationSpeed,
            sourceLanguage: settings.sourceLanguage.rawValue,
            targetLanguage: settings.targetLanguage.rawValue,
            backendRaw: settings.translationBackend.rawValue,
            llmModelCount: settings.llmModels.count,
            uiLanguage: settings.uiLanguage.rawValue,
            clipboardEnabled: settings.clipboardTranslationEnabled,
            clipboardTriggerRaw: settings.clipboardTriggerMode.rawValue,
            excludedBundleIDs: settings.excludedBundleIDs.sorted(),
            generatedAt: Date())
        let content = DiagnosticsReport.render(
            snapshot: snapshot, recentLog: DiagnosticLog.recentLines(),
            debugLogExists: DiagnosticLog.debugFileExists(),
            debugLogTail: DiagnosticLog.debugFileTail())
        guard let url = DiagnosticsReport.write(content) else {
            DiagnosticLog.write("diagnostics report write failed")
            let alert = NSAlert()
            alert.messageText = L10n.diagnosticsSaveFailed(settings.uiLanguage)
            alert.informativeText = L10n.diagnosticsSaveHint(settings.uiLanguage)
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
            return
        }
        DiagnosticLog.write("diagnostics report written \(url.lastPathComponent)")
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
    func finishOnboarding() {
        UserDefaults.standard.set(true, forKey: "onboardingComplete")
        showWelcome = false
        welcomeWindow?.close()
        welcomeWindow = nil
    }
    func presentSettings(page: SettingsView.Page? = nil) {
        if let page { settingsPage = page }
        if let settingsWindow {
            updateSettingsWindowTitle()
            settingsWindow.orderFrontRegardless()
            settingsWindow.makeKey()
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 840, height: 700),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        // Extend the sidebar beneath the window controls without losing content height.
        let frameSize = window.frame.size
        window.styleMask.insert(.fullSizeContentView)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isOpaque = false
        window.backgroundColor = .clear
        window.title = L10n.settingsWindowTitle(settings.uiLanguage)
        let hosting = NSHostingView(rootView: SettingsView(state: self))
        hosting.sizingOptions = .minSize
        window.contentView = hosting
        window.contentMinSize = NSSize(width: 760, height: 520)
        window.setContentSize(frameSize)
        centerOnMainScreen(window)
        window.isReleasedWhenClosed = false
        window.orderFrontRegardless()
        window.makeKey()
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow = window
    }
    /// macOS 26: center() can land a window off-screen (seen on the overlay
    /// prompt); pin the window to the main screen center explicitly.
    private func centerOnMainScreen(_ window: NSWindow) {
        window.center()
        guard let screen = NSScreen.main else { return }
        var frame = window.frame
        frame.origin.x = screen.frame.midX - frame.width / 2
        frame.origin.y = screen.frame.midY - frame.height / 2
        window.setFrameOrigin(frame.origin)
    }

    func updateSettingsWindowTitle() {
        settingsWindow?.title = L10n.settingsWindowTitle(settings.uiLanguage)
        overlay.interfaceLanguage = settings.uiLanguage
        overlay.refreshAppearance()
    }
    private var upgradePanel: NSPanel?

    func presentUpgradeIfNeeded() {
        let version = autoUpdater.currentVersion
        let canPresent = !InstallHealer.needsHealing() && NSScreen.main != nil && (!enabled || AXIsProcessTrusted())
        guard UpgradeCelebration.recordLaunch(
            version: version, onboarded: !showWelcome, canPresent: canPresent
        ) else { return }
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 392, height: 212),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.contentView = NSHostingView(rootView: UpgradeCelebrationView(
            version: version, language: settings.uiLanguage, dismiss: { [weak self] in self?.dismissUpgrade() }))
        centerOnMainScreen(panel)
        upgradePanel = panel
        panel.orderFrontRegardless()
        Task { @MainActor [weak self, weak panel] in
            try? await Task.sleep(for: .seconds(7))
            if self?.upgradePanel === panel { self?.dismissUpgrade() }
        }
    }

    private func dismissUpgrade() {
        upgradePanel?.close()
        upgradePanel = nil
    }

    private func presentWelcome() {
        DiagnosticLog.write("presentWelcome called")
        guard welcomeWindow == nil else { return }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 335), styleMask: [.titled, .closable],
            backing: .buffered, defer: false)
        window.title = L10n.welcome(settings.uiLanguage)
        window.contentView = NSHostingView(rootView: WelcomeView(state: self))
        centerOnMainScreen(window)
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        welcomeWindow = window
    }

    /// 非阻塞安装位置提示窗。只用 orderFrontRegardless 展示、不抢键盘
    /// 焦点（窗口曾被误按键触发默认按钮），并按主屏显式居中（macOS 26
    /// 上 center() 会把窗放去屏外）。
    private func presentInstallHeal() {
        guard installHealWindow == nil else { return }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 210), styleMask: [.titled, .closable],
            backing: .buffered, defer: false)
        window.title = L10n.installHealTitle(settings.uiLanguage)
        let controller = InstallHealController()
        controller.onDismiss = { [weak self] in
            self?.installHealWindow?.orderOut(nil)
            self?.installHealWindow = nil
        }
        window.contentView = NSHostingView(
            rootView: InstallHealView(controller: controller, lang: settings.uiLanguage)
                .frame(width: 400, height: 182))
        window.center()
        if let screen = NSScreen.main ?? NSScreen.screens.first {
            var frame = window.frame
            frame.origin.x = screen.frame.midX - frame.width / 2
            frame.origin.y = screen.frame.midY - frame.height / 2
            window.setFrameOrigin(frame.origin)
        }
        window.isReleasedWhenClosed = false
        // 浮在普通窗口之上但不抢键盘焦点；orderFrontRegardless 的默认 z 序
        // 会被前台应用的窗口整个挡住
        window.level = .floating
        window.orderFrontRegardless()
        installHealWindow = window
    }
    private func translate(
        _ text: String, sentenceKey: String, session: InputSessionID, screen: NSScreen?, snapshot: TextSnapshot
    ) {
        let sourceLanguage = settings.sourceLanguage
        let targetLanguage = settings.targetLanguage
        currentSession = session
        let previous = pendingAction
        let sameSentence = previous?.sentenceKey == sentenceKey && previous?.session == session
        var sourceWithTerminator: String?
        if settings.replaceOriginal {
            sourceWithTerminator = FieldReplacement.evaluate(fieldText: snapshot.text, source: text)?
                .sourceWithTerminator
        }
        pendingAction = PendingTranslationAction(
            text: nil,
            sourceText: text,
            sourceWithTerminator: sourceWithTerminator,
            session: session,
            sentenceKey: sentenceKey,
            applyReplaceWhenReady: sameSentence && previous?.applyReplaceWhenReady == true,
            applyCopyWhenReady: sameSentence && previous?.applyCopyWhenReady == true)
        DiagnosticLog.write("translation requested length=\(text.count)")
        logger.info("translation requested length=\(text.count, privacy: .public)")
        let coordinator = coordinator
        Task { [weak self, coordinator] in
            let outcome = await coordinator.attempt(text)
            guard case let .translated(result) = outcome else {
                await MainActor.run {
                    DiagnosticLog.write("translation returned no result")
                    self?.logger.info("translation returned no result")
                    if case let .failed(message) = outcome {
                        self?.presentTranslationFailure(message, on: screen)
                    }
                }
                return
            }
            await MainActor.run {
                self?.acceptTranslationResult(
                    result,
                    sourceText: text,
                    sourceLanguage: sourceLanguage,
                    targetLanguage: targetLanguage,
                    key: sentenceKey,
                    session: session,
                    screen: screen,
                    avoid: snapshot.fieldFrame)
            }
        }
    }
    private func acceptTranslationResult(
        _ result: String,
        sourceText: String,
        sourceLanguage: Language,
        targetLanguage: Language,
        key sentenceKey: String,
        session: InputSessionID,
        screen: NSScreen?,
        avoid: NSRect?,
        clipboard: ClipboardExcerpt? = nil
    ) {
        guard currentSession == session, enabled else {
            DiagnosticLog.write("translation discarded stale session")
            logger.info("translation discarded stale session")
            return
        }
        translation = result
        if pendingAction?.session == session, pendingAction?.sentenceKey == sentenceKey {
            pendingAction?.text = result
        } else {
            pendingAction = PendingTranslationAction(
                text: result, sourceText: sourceText, sourceWithTerminator: nil, session: session, sentenceKey: sentenceKey)
        }
        if settings.recordHistory {
            let typing = clipboard == nil && settings.translationTiming != .shortcut
            let revision = revisionTracker.group(key: typing ? sentenceKey : nil, text: sourceText)
            history.record(
                sourceText: sourceText, translatedText: result, sourceLanguage: sourceLanguage,
                targetLanguage: targetLanguage, revisionID: revision, retention: settings.historyRetention)
        } else {
            revisionTracker = HistoryRevisionTracker()
        }
        DiagnosticLog.write("translation result accepted length=\(result.count)")
        logger.info("translation result accepted length=\(result.count, privacy: .public)")
        overlay.show(
            result, key: sentenceKey, on: screen, avoid: avoid, source: sourceText,
            sourceLanguage: sourceLanguage, targetLanguage: targetLanguage, truncated: clipboard?.truncated == true)
        if clipboard == nil { speakIfAllowed(result) }
        if pendingAction?.applyReplaceWhenReady == true { applyPendingReplace() }
        if pendingAction?.applyCopyWhenReady == true { applyPendingCopy() }
    }
    /// 翻译失败时在浮窗里说一声。失败原本只写进诊断日志，用户那边就是
    /// 「打了字什么也没发生」——API Key 填错、语言包没装、服务商报错，
    /// 表现完全一样，无从判断。
    ///
    /// 同一条原因 30 秒内只提示一次：连不上服务商时每个停顿都会失败一次，
    /// 不节流就成了刷屏。
    private func presentTranslationFailure(_ message: String, on screen: NSScreen?) {
        let now = Date()
        if lastFailureMessage == message, now.timeIntervalSince(lastFailureShownAt) < 30 { return }
        lastFailureMessage = message
        lastFailureShownAt = now
        DiagnosticLog.write("translation failed surfaced length=\(message.count)")
        logger.info("translation failed surfaced")
        overlay.show(
            "\(L10n.translationFailed(settings.uiLanguage))：\(message)",
            key: Self.failureOverlayKey, on: screen)
    }
    private static let failureOverlayKey = "pico.translation-failure"
    private var lastFailureMessage: String?
    private var lastFailureShownAt = Date.distantPast

    private func speakIfAllowed(_ text: String) {
        guard speechPolicy.shouldSpeak(
            speechEnabled: settings.speechEnabled,
            speechTriggers: settings.speechTriggers,
            translationTiming: settings.translationTiming)
        else {
            DiagnosticLog.write("speech skipped")
            return
        }
        DiagnosticLog.write("speech speaking length=\(text.count)")
        speech.speak(text, language: settings.targetLanguage)
    }
    /// 授权失效提醒：走过引导的老用户如果当前没有辅助功能授权（系统更新、
    /// 重装或换签名都可能吊销），启动几秒后主动弹窗指路，避免打字翻译静默
    /// 失效没人发现。纯新用户走欢迎窗，不弹这个。
    func maybePresentReauth() {
        let trusted = AXIsProcessTrusted()
        let onboarded = UserDefaults.standard.bool(forKey: "onboardingComplete")
        let status = "reauth check enabled=\(enabled) onboarded=\(onboarded) trusted=\(trusted) dismissed=\(reauthDismissedThisSession)"
        DiagnosticLog.write(status)
        logger.info("\(status, privacy: .public)")
        guard ReauthGate.shouldPrompt(
            masterEnabled: enabled, onboardingComplete: onboarded,
            dismissedThisSession: reauthDismissedThisSession, currentlyTrusted: trusted)
        else { return }
        // TCC 在启动初期偶发抖动：3 秒后复核仍失败才弹，防止已授权用户被误打扰
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self, !Task.isCancelled else { return }
            if AXIsProcessTrusted() {
                DiagnosticLog.write("reauth check: trust recovered during confirmation")
                logger.info("reauth check: trust recovered during confirmation")
                return
            }
            self.presentReauth()
        }
    }

    private func presentReauth() {
        guard reauthWindow == nil else { return }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 258), styleMask: [.titled, .closable],
            backing: .buffered, defer: false)
        window.title = L10n.reauthTitle(settings.uiLanguage)
        let controller = ReauthController()
        controller.onDismiss = { [weak self] in
            self?.reauthDismissedThisSession = true
            self?.reauthWindow?.orderOut(nil)
            self?.reauthWindow = nil
            DiagnosticLog.write("reauth prompt dismissed")
        }
        window.contentView = NSHostingView(
            rootView: ReauthView(controller: controller, lang: settings.uiLanguage)
                .frame(width: 400, height: 230))
        centerOnMainScreen(window)
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.orderFrontRegardless()
        reauthWindow = window
        DiagnosticLog.write("reauth prompt presented")
        NSLog("Pico reauth prompt presented")
    }

    func setReplaceOriginal(_ enabled: Bool) {
        settings.replaceOriginal = enabled
        refreshHotKeys()
    }

    func setCopyTranslation(_ enabled: Bool) {
        settings.copyTranslation = enabled
        refreshHotKeys()
    }

    func setReplaceShortcut(_ shortcut: ReplaceShortcut) {
        settings.replaceShortcut = shortcut
        refreshHotKeys()
    }

    func setCopyShortcut(_ shortcut: ReplaceShortcut) {
        settings.copyShortcut = shortcut
        refreshHotKeys()
    }

    func setTranslationTiming(_ timing: TranslationTiming) {
        settings.translationTiming = timing
        input.timing = timing
        refreshHotKeys()
    }

    func setTranslateShortcut(_ shortcut: ReplaceShortcut) {
        settings.translateShortcut = shortcut
        refreshHotKeys()
    }

    private func refreshHotKeys() {
        hotKey.set(.replace, shortcut: enabled && settings.replaceOriginal ? settings.replaceShortcut : nil)
        hotKey.set(.copy, shortcut: enabled && settings.copyTranslation ? settings.copyShortcut : nil)
        hotKey.set(
            .translate,
            shortcut: enabled && settings.translationTiming == .shortcut ? settings.translateShortcut : nil)
        hotKey.set(
            .clipboard,
            shortcut: enabled && settings.clipboardTranslationEnabled ? settings.clipboardShortcut : nil)
        hotKey.set(.pause, shortcut: settings.pauseShortcut)
    }

    func setPauseShortcut(_ shortcut: ReplaceShortcut) {
        settings.pauseShortcut = shortcut
        refreshHotKeys()
    }

    func applyProtectedTerms() {
        let terms = ProtectedTermList.parse(settings.protectedTermsText)
        input.protectedTerms = terms
        monitor.protectedTerms = terms
        let coordinator = coordinator
        Task { await coordinator.setProtectedTerms(terms) }
    }

    /// Keeps the pasteboard watcher and the clipboard hotkey in sync with the
    /// clipboard settings and the app's master switch.
    func applyClipboardSettings() {
        let active = enabled && settings.clipboardTranslationEnabled
        if active && settings.clipboardTriggerMode == .autoWatch {
            pasteboardWatcher.start()
        } else {
            pasteboardWatcher.stop()
        }
        refreshHotKeys()
    }

    private func handleClipboardHotKey() {
        translateCopiedText(autoTriggered: false)
    }

    /// Translates the current clipboard content (hotkey) or the freshly
    /// copied text (auto watch). Auto mode only fires for text in the
    /// configured source language so code and links stay quiet.
    func translateCopiedText(_ rawText: String? = nil, autoTriggered: Bool) {
        guard enabled, settings.clipboardTranslationEnabled else { return }
        // 快捷键路径自己读剪贴板，密码管理器的隐私标记在这里也要认
        if rawText == nil,
            PasteboardPrivacyMarker.shouldSkipCurrentPasteboard(markers: PasteboardPrivacyMarker.explicit) {
            DiagnosticLog.write("clipboard hotkey skipped private marker")
            return
        }
        guard var text = (rawText ?? NSPasteboard.general.string(forType: .string))?
            .trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty
        else { return }
        let clip = ClipboardExcerpt(text)
        text = clip.text
        if autoTriggered {
            // 黑名单应用保持完全静音：前台是排除应用时不触发剪贴板翻译
            if let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
                settings.excludedBundleIDs.contains(front) {
                return
            }
            guard LanguageTextDetector().contains(text, language: settings.sourceLanguage) else { return }
        }
        // 微信读书等阅读器复制出来的选区没有换行，先按句子重建段落，
        // 译文才能保持分段可读。
        text = TextParagraphing.restoreParagraphBreaks(text)
        let session = InputSessionID(pid: ProcessInfo.processInfo.processIdentifier)
        let sentenceKey = "clipboard:\(text)"
        currentSession = session
        pendingAction = PendingTranslationAction(
            text: nil, sourceText: text, sourceWithTerminator: nil, session: session, sentenceKey: sentenceKey)
        DiagnosticLog.write("clipboard translation requested length=\(text.count)")
        logger.info("clipboard translation requested length=\(text.count, privacy: .public)")
        let coordinator = coordinator
        Task { [weak self, coordinator] in
            let outcome = await coordinator.attempt(text)
            guard case let .translated(result) = outcome else {
                await MainActor.run {
                    if case let .failed(message) = outcome {
                        self?.presentTranslationFailure(message, on: NSScreen.main)
                    }
                }
                return
            }
            await MainActor.run {
                guard let self else { return }
                self.acceptTranslationResult(
                    result,
                    sourceText: text,
                    sourceLanguage: self.settings.sourceLanguage,
                    targetLanguage: self.settings.targetLanguage,
                    key: sentenceKey,
                    session: session,
                    screen: NSScreen.main,
                    avoid: nil,
                    clipboard: clip)
            }
        }
    }

    private func handleTranslateHotKey() {
        guard enabled, settings.translationTiming == .shortcut else { return }
        guard let captured = monitor.snapshotNow() else { return }
        input.translateNow(captured.snapshot, session: captured.session, screen: captured.screen)
    }

    private func handleReplaceHotKey() {
        guard enabled, settings.replaceOriginal else { return }
        if pendingAction?.text != nil, pendingAction?.sourceWithTerminator != nil {
            applyPendingReplace()
        } else if pendingAction != nil {
            pendingAction?.applyReplaceWhenReady = true
        }
    }

    private func handleCopyHotKey() {
        guard enabled, settings.copyTranslation else { return }
        if pendingAction?.text != nil {
            applyPendingCopy()
        } else if pendingAction != nil {
            pendingAction?.applyCopyWhenReady = true
        }
    }

    private func applyPendingReplace() {
        guard enabled, settings.replaceOriginal else { return }
        guard var pending = pendingAction, let translation = pending.text,
            let source = pending.sourceWithTerminator
        else { return }
        if monitor.replace(sourceWithTerminator: source, translation: translation) {
            pending.sourceWithTerminator = nil
            pending.applyReplaceWhenReady = false
            pendingAction = pending
        }
    }

    private func applyPendingCopy() {
        guard enabled, settings.copyTranslation else { return }
        _ = TranslationClipboard.copy(pendingAction?.text)
        pasteboardWatcher.resyncBaseline()
        pendingAction?.applyCopyWhenReady = false
    }

    private func clearPendingAction() {
        revisionTracker = HistoryRevisionTracker()
        pendingAction = nil
        translation = ""
    }

    deinit {
        // 授权观察器的 Task 持弱引用，应用退出时随 self 释放自行结束
        let watcher = pasteboardWatcher
        Task { @MainActor in watcher.stop() }
    }
}

struct ClipboardExcerpt {
    static let limit = 2000
    let text: String
    let truncated: Bool
    init(_ input: String) {
        let prefix = input.prefix(Self.limit)
        text = String(prefix)
        truncated = prefix.endIndex != input.endIndex
    }
}

private struct PendingTranslationAction {
    var text: String?
    var sourceText: String = ""
    var sourceWithTerminator: String?
    var session: InputSessionID
    var sentenceKey: String
    var applyReplaceWhenReady = false
    var applyCopyWhenReady = false
}

struct AboutView: View {
    @ObservedObject var settings: SettingsStore
    @ObservedObject var autoUpdater: AutoUpdateController
    let generateReport: () -> Void
    @State private var showingSupportSheet = false

    private var language: UILanguage { settings.uiLanguage }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            overview
            updateGroup
            projectGroup
        }
        .sheet(isPresented: $showingSupportSheet) {
            SupportAuthorSheet(language: language)
        }
    }

    private var overview: some View {
        HStack(spacing: 14) {
            Image(nsImage: PicoLogo.image)
                .resizable()
                .frame(width: 96, height: 96)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.productName(language))
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                Text(L10n.aboutBody(language))
                    .foregroundStyle(.secondary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button {
                showingSupportSheet = true
            } label: {
                Label(L10n.aboutSupportAuthor(language), systemImage: "heart")
            }
            .fixedSize()
        }
        .padding(.trailing, 16)
        .padding(.vertical, 8)
    }

    private var updateGroup: some View {
        SettingsGroup(title: L10n.autoUpdateGroupTitle(language)) {
            SettingsRow(label: L10n.version(language)) {
                if let status = autoUpdater.statusText(for: language) {
                    HStack(spacing: 5) {
                        if autoUpdater.phase == .upToDate {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                                .accessibilityHidden(true)
                        }
                        Text(status)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.trailing)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Button(L10n.checkForUpdates(language)) {
                    autoUpdater.checkManually()
                }
                .disabled(autoUpdater.isBusy)
                .fixedSize()
            }
            SettingsRow(label: L10n.autoUpdateToggle(language)) {
                Toggle(L10n.autoUpdateToggle(language), isOn: $settings.autoUpdateEnabled)
                    .labelsHidden()
                    .controlSize(.small)
                    .disabled(autoUpdater.isBusy)
            }
            SettingsRow(label: L10n.autoInstallToggle(language), divider: false) {
                Toggle(L10n.autoInstallToggle(language), isOn: $settings.autoInstallUpdates)
                    .labelsHidden()
                    .controlSize(.small)
                    .disabled(autoUpdater.isBusy)
            }
        }
        .toggleStyle(.switch)
    }

    private var projectGroup: some View {
        SettingsGroup(title: L10n.aboutProjectTitle(language)) {
            SettingsRow(label: L10n.aboutProjectRepo(language), subtitle: L10n.aboutLicense(language)) {
                aboutLink("github.com/asiyoua/pico", destination: "https://github.com/asiyoua/pico")
            }
            SettingsRow(label: L10n.aboutContactAuthor(language)) {
                aboutLink("xinzhu400@gmail.com", destination: "mailto:xinzhu400@gmail.com")
            }
            SettingsRow(
                label: L10n.diagnosticsRowLabel(language), subtitle: L10n.diagnosticsHint(language), divider: false
            ) {
                Button(L10n.diagnosticsButton(language), action: generateReport)
                    .accessibilityLabel(L10n.menuDiagnostics(language))
            }
        }
    }

    @ViewBuilder
    private func aboutLink(_ title: String, destination: String) -> some View {
        if let url = URL(string: destination) {
            Link(destination: url) {
                HStack(spacing: 5) {
                    Text(verbatim: title)
                    Image(systemName: "arrow.up.right")
                        .font(.caption.weight(.semibold))
                        .accessibilityHidden(true)
                }
            }
            .fixedSize()
        }
    }
}

private struct SupportAuthorSheet: View {
    let language: UILanguage
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 14) {
            Text(L10n.aboutSupportAuthor(language))
                .font(.headline)
            Text(L10n.supportSheetDesc(language))
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 10) {
                Image("WeChatPayQR")
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: 196, height: 196)
                Text(L10n.supportSheetQuote(language))
                    .font(.caption)
                    .foregroundStyle(Color(nsColor: .darkGray))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 196)
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)
            .padding(.bottom, 14)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.black.opacity(0.08), lineWidth: 1)
            }
            Button(L10n.supportSheetClose(language)) {
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
            .padding(.top, 2)
        }
        .padding(24)
        .frame(width: 320)
    }
}

enum AddExcludedAppView {
    @MainActor static func openPanel(state: AppState) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.applicationBundle]
        panel.begin { response in
            guard response == .OK, let url = panel.url, let bundleID = Bundle(url: url)?.bundleIdentifier else {
                return
            }
            state.settings.excludedBundleIDs.insert(bundleID)
            state.input.excludedBundleIDs = state.settings.excludedBundleIDs
            state.monitor.excludedBundleIDs = state.settings.excludedBundleIDs
        }
    }
}

struct WelcomeView: View {
    @ObservedObject var state: AppState
    @ObservedObject private var settings: SettingsStore

    init(state: AppState) {
        self.state = state
        _settings = ObservedObject(wrappedValue: state.settings)
    }

    var body: some View {
        let lang = settings.uiLanguage
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(nsImage: PicoLogo.image)
                    .resizable().frame(width: 58, height: 58)
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.welcome(lang)).font(.title.bold())
                    Text(L10n.welcomeIntro(lang)).foregroundStyle(.secondary)
                }
            }
            VStack(spacing: 0) {
                SettingsRow(label: L10n.liveInput(lang), subtitle: L10n.welcomeTyping(lang)) {
                    if state.permissionGranted {
                        Text(L10n.permissionGranted(lang)).foregroundStyle(.secondary)
                    } else {
                        Button(L10n.openSystemSettings(lang)) { state.requestPermission() }
                    }
                }
                SettingsRow(label: L10n.clipboardGroup(lang), subtitle: L10n.welcomeCopy(settings.clipboardShortcut.displayString, lang), divider: false) {
                    Toggle(L10n.clipboardGroup(lang), isOn: $settings.clipboardTranslationEnabled)
                        .labelsHidden().toggleStyle(.switch).controlSize(.small)
                }
            }
            .padding(.vertical, 6)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
            if settings.translationBackend == .local {
                LanguageResourceRow(language: lang, sourceLanguage: settings.sourceLanguage,
                                    targetLanguage: settings.targetLanguage)
            }
            Spacer(minLength: 0)
            HStack {
                Button(L10n.menuSettings(lang)) { state.presentSettings() }
                Spacer()
                Button(L10n.welcomeDone(lang)) { state.finishOnboarding() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(26)
    }
}

struct TranslationHostView: View {
    let holder: TranslationSessionHolder
    @ObservedObject var settings: SettingsStore
    @State private var configuration: TranslationSession.Configuration

    init(holder: TranslationSessionHolder, settings: SettingsStore) {
        self.holder = holder
        self.settings = settings
        _configuration = State(
            initialValue: TranslationSession.Configuration(
                source: settings.sourceLanguage.locale, target: settings.targetLanguage.locale))
    }

    var body: some View {
        let source = settings.sourceLanguage
        let target = settings.targetLanguage
        Color.clear
            .frame(width: 1, height: 1)
            .onChange(of: settings.sourceLanguage) { _, _ in resetConfiguration() }
            .onChange(of: settings.targetLanguage) { _, _ in resetConfiguration() }
            .translationTask(configuration) { session in
                holder.attach(session, source: source, target: target)
            }
    }

    private func resetConfiguration() {
        holder.configure(source: settings.sourceLanguage, target: settings.targetLanguage)
        configuration = TranslationSession.Configuration(
            source: settings.sourceLanguage.locale, target: settings.targetLanguage.locale)
    }
}

@MainActor final class TranslationHostWindowController {
    private let window: NSWindow

    init(holder: TranslationSessionHolder, settings: SettingsStore) {
        let panel = NSPanel(
            contentRect: NSRect(x: -2000, y: -2000, width: 8, height: 8),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isFloatingPanel = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isExcludedFromWindowsMenu = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.hasShadow = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.alphaValue = 0.01
        panel.ignoresMouseEvents = true
        panel.contentView = NSHostingView(rootView: TranslationHostView(holder: holder, settings: settings))
        panel.orderFrontRegardless()
        window = panel
    }
}
