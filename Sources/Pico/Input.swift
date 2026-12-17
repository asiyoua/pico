@preconcurrency import AppKit
@preconcurrency import ApplicationServices
@preconcurrency import Foundation
import OSLog

public struct InputSessionID: Hashable, Sendable {
    public let pid: pid_t
    public let token: UUID
    public init(pid: pid_t, token: UUID = UUID()) {
        self.pid = pid
        self.token = token
    }
}

@MainActor final class InputDebouncer {
    private var task: Task<Void, Never>?
    var delay: Duration = .milliseconds(450)
    func submit(_ snapshot: TextSnapshot, action: @escaping @MainActor (TextSnapshot) -> Void) {
        task?.cancel()
        task = Task { [delay] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            action(snapshot)
        }
    }
    func cancel() {
        task?.cancel()
        task = nil
    }
}

@MainActor final class InputCoordinator {
    private let logger = Logger(subsystem: "app.pico", category: "pipeline")
    private let extractor = SentenceExtractor(), detector = LanguageTextDetector(), debouncer = InputDebouncer()
    private var lastSentence = "", session: InputSessionID?
    var isEnabled = true
    var sourceLanguage: Language = .chinese
    var excludedBundleIDs: Set<String> = []
    var protectedTerms: [String] = []
    var delayMilliseconds: Int {
        get {
            Int(
                debouncer.delay.components.seconds * 1000 + debouncer.delay.components.attoseconds
                    / 1_000_000_000_000_000)
        }
        set { debouncer.delay = .milliseconds(newValue) }
    }
    var timing: TranslationTiming = .pause {
        didSet {
            if timing != .pause { debouncer.cancel() }
        }
    }
    var onSentence: ((String, String, InputSessionID, NSScreen?, TextSnapshot) -> Void)?, onEmpty: (() -> Void)?
    func setSourceLanguage(_ language: Language) {
        sourceLanguage = language
        reset()
    }
    func handle(_ snapshot: TextSnapshot, session: InputSessionID, screen: NSScreen?) {
        DiagnosticLog.write(
            "snapshot received bundle=\(snapshot.bundleIdentifier ?? "unknown") length=\(snapshot.text.count)")
        logger.info(
            "snapshot received bundle=\(snapshot.bundleIdentifier ?? "unknown", privacy: .public) length=\(snapshot.text.count, privacy: .public)"
        )
        guard isEnabled else { return }
        if excludedBundleIDs.contains(snapshot.bundleIdentifier ?? "") {
            logger.info("snapshot ignored excluded app")
            reset()
            return
        }
        self.session = session
        if snapshot.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            debouncer.cancel()
            lastSentence = ""
            onEmpty?()
            return
        }
        switch timing {
        case .pause:
            debouncer.submit(snapshot) { [weak self] snapshot in
                guard let self, self.session == session else { return }
                self.emit(snapshot, session: session, screen: screen)
            }
        case .completeSentence:
            debouncer.cancel()
            if extractor.isComplete(snapshot, terms: protectedTerms) {
                emit(snapshot, session: session, screen: screen)
            }
        case .shortcut:
            debouncer.cancel()
        }
    }
    func translateNow(_ snapshot: TextSnapshot, session: InputSessionID, screen: NSScreen?) {
        guard isEnabled else { return }
        self.session = session
        emit(snapshot, session: session, screen: screen, force: true)
    }
    func reset() {
        debouncer.cancel()
        session = nil
        lastSentence = ""
        onEmpty?()
    }

    private func emit(
        _ snapshot: TextSnapshot, session: InputSessionID, screen: NSScreen?, force: Bool = false
    ) {
        let sentence = extractor.extract(from: snapshot, terms: protectedTerms)
        DiagnosticLog.write(
            "debounce fired sentenceLength=\(sentence.count) source=\(sourceLanguage.rawValue) matches=\(detector.contains(sentence, language: sourceLanguage))")
        logger.info(
            "debounce fired sentenceLength=\(sentence.count, privacy: .public) source=\(self.sourceLanguage.rawValue, privacy: .public) matches=\(self.detector.contains(sentence, language: self.sourceLanguage), privacy: .public)"
        )
        guard !sentence.isEmpty, detector.contains(sentence, language: sourceLanguage) else { return }
        if !force, sentence == lastSentence { return }
        lastSentence = sentence
        let nsText = snapshot.text as NSString
        let sentenceRange = nsText.range(of: sentence, options: .backwards)
        // Scope the key to this input session: the first sentence in every
        // field has an empty text prefix, and without the token those fields
        // would all share one key and replace each other's overlay.
        let prefix = sentenceRange.location == NSNotFound ? sentence : nsText.substring(to: sentenceRange.location)
        let sentenceKey = "\(session.token.uuidString):\(prefix)"
        onSentence?(sentence, sentenceKey, session, screen, snapshot)
    }
}

@MainActor final class AccessibilityMonitor {
    private let logger = Logger(subsystem: "app.pico", category: "accessibility")
    var onSnapshot: ((TextSnapshot, InputSessionID, NSScreen?) -> Void)?
    var excludedBundleIDs: Set<String> = []
    var sourceLanguage: Language = .chinese
    var protectedTerms: [String] = []
    var onFocusChanged: (() -> Void)?
    private var appObserver: NSObjectProtocol?, elementObserver: AXObserver?, pollTimer: Timer?, focused: AXUIElement?,
        lastText: String?, lastGoodText: String?, lastSelectedRange: NSRange?, session = InputSessionID(pid: 0)
    private var focusedApp: AXUIElement?
    /// Screen frame of the focused text field, read once per focus change.
    /// Reading it on every snapshot costs extra AX round-trips on every
    /// keystroke, which is noticeable against slow accessibility apps.
    private var focusedFieldFrame: NSRect?
    private(set) var isRunning = false
    /// AX 调用默认可阻塞 6 秒，而读取全在主线程上：目标应用一卡，Pico 整
    /// 个界面跟着冻。轮询读取够不上一秒，超时按 1 秒封顶。
    private static let messagingTimeout: Float = 1.0
    /// 已经打开过 AXEnhancedUserInterface 的应用，退出或切走时要还原。
    private var nudgedApps: [pid_t: AXUIElement] = [:]
    /// 最近一次前台的非 Pico 应用，是诊断探针的目标（设置窗打开时 Pico 自己才是前台应用）。
    private(set) var lastExternalApp: (pid: pid_t, bundleID: String)?
    private var lastResolvedProbe = Date.distantPast
    func start() {
        guard AXIsProcessTrusted() else {
            DiagnosticLog.write("AX trust check failed")
            NSLog("Pico AX trust check failed")
            logger.error("AX trust check failed")
            return
        }
        guard !isRunning else { return }
        isRunning = true
        DiagnosticLog.write("monitor starting")
        NSLog("Pico monitor starting")
        logger.info("monitor starting")
        appObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.async { [weak self] in self?.focusApplication(NSWorkspace.shared.frontmostApplication) }
        }
        focusApplication(NSWorkspace.shared.frontmostApplication)
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.readSnapshot() }
        }
    }
    func stop() {
        if let appObserver { NSWorkspace.shared.notificationCenter.removeObserver(appObserver) }
        appObserver = nil
        pollTimer?.invalidate()
        pollTimer = nil
        removeObserver()
        restoreNudgedApps()
        isRunning = false
    }

    deinit {
        // 暂停或退出时把推过的应用还原，别把 AXEnhancedUserInterface 留在
        // 别人家开着
        for (_, appElement) in nudgedApps {
            AXUIElementSetAttributeValue(appElement, "AXEnhancedUserInterface" as CFString, kCFBooleanFalse)
        }
    }
    private func focusApplication(_ app: NSRunningApplication?) {
        guard let app else { return }
        removeObserver()
        let pid = app.processIdentifier
        session = InputSessionID(pid: pid)
        if app.bundleIdentifier != Bundle.main.bundleIdentifier {
            lastExternalApp = (pid: pid, bundleID: app.bundleIdentifier ?? "unknown")
        }
        DiagnosticLog.write("focused app pid=\(pid) bundle=\(app.bundleIdentifier ?? "unknown")")
        logger.info(
            "focused app pid=\(pid, privacy: .public) bundle=\(app.bundleIdentifier ?? "unknown", privacy: .public)")
        onFocusChanged?()
        // Never translate text typed into Pico's own search or settings fields.
        guard pid != ProcessInfo.processInfo.processIdentifier else { return }
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, Self.messagingTimeout)
        focusedApp = appElement
        observe(appElement, app: appElement, appInfo: app)
        refreshFocusedElement(app: app)
    }

    /// Chromium 系（Chrome、Edge、WPS…）把无障碍树按需构建，不推一把读不到
    /// 文本。代价是 AXEnhancedUserInterface 会改变宿主应用的窗口行为（尺寸
    /// 和动画异常是这个开关的老毛病），所以只在确实读不到文本元素时才对这
    /// 个应用打开一次，并在切走和停止时还原——原先是每切一个应用就无条件
    /// 打开，而且从不还原。
    private func nudgeAccessibilityTree(pid: pid_t, appElement: AXUIElement) {
        guard nudgedApps[pid] == nil else { return }
        nudgedApps[pid] = appElement
        AXUIElementSetAttributeValue(appElement, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(appElement, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        DiagnosticLog.write("accessibility tree nudged pid=\(pid)")
    }

    /// 还原被推过的应用。AXManualAccessibility 不回退（它只是让应用开始
    /// 汇报，不改变窗口行为），会惹事的是 AXEnhancedUserInterface。
    private func restoreNudgedApps() {
        for (_, appElement) in nudgedApps {
            AXUIElementSetAttributeValue(appElement, "AXEnhancedUserInterface" as CFString, kCFBooleanFalse)
        }
        nudgedApps.removeAll()
    }
    private func refreshFocusedElement(app: NSRunningApplication) {
        guard !excludedBundleIDs.contains(app.bundleIdentifier ?? "") else {
            focused = nil
            focusedFieldFrame = nil
            lastGoodText = nil
            return
        }
        guard let focusedApp else { return }
        var value: CFTypeRef?
        _ = AXUIElementCopyAttributeValue(focusedApp, kAXFocusedUIElementAttribute as CFString, &value)
        var element: AXUIElement? = value == nil ? nil : (value! as! AXUIElement)
        if element == nil {
            let system = AXUIElementCreateSystemWide()
            AXUIElementSetMessagingTimeout(system, Self.messagingTimeout)
            var hit: AXUIElement?
            // AX position APIs take top-left-origin global coordinates, while
            // NSEvent.mouseLocation is bottom-left-origin; convert before the
            // hit test or the fallback probes the mirrored point.
            let mouse = NSEvent.mouseLocation
            let desktopTop = NSScreen.screens.map { $0.frame.maxY }.max() ?? mouse.y
            let result = AXUIElementCopyElementAtPosition(system, Float(mouse.x), Float(desktopTop - mouse.y), &hit)
            if result == .success {
                element = hit
                DiagnosticLog.write("focused fallback elementAtPosition bundle=\(app.bundleIdentifier ?? "unknown")")
            } else {
                DiagnosticLog.write(
                    "focused element unavailable bundle=\(app.bundleIdentifier ?? "unknown") status=\(result.rawValue)")
            }
        }
        guard let element else {
            focused = nil
            focusedFieldFrame = nil
            lastGoodText = nil
            return
        }
        logElementDetails(element, prefix: "focused element bundle=\(app.bundleIdentifier ?? "unknown")")
        var resolved = resolveTextElement(from: element, depth: 5)
        if resolved == nil {
            // 读不到文本元素：推一把这个应用的无障碍树再试。树是异步建的，
            // 这次多半还是空，readSnapshot 每 2 秒的重探会接上。
            nudgeAccessibilityTree(pid: app.processIdentifier, appElement: focusedApp)
            resolved = resolveTextElement(from: element, depth: 5)
        }
        if let resolved {
            AXUIElementSetMessagingTimeout(resolved, Self.messagingTimeout)
            if let focused, !CFEqual(focused, resolved) {
                lastGoodText = nil
                lastText = nil
                lastSelectedRange = nil
            }
            focused = resolved
            focusedFieldFrame = readElementFrame(resolved)
            logElementDetails(resolved, prefix: "resolved text element")
            observeValue(on: resolved)
        } else {
            focused = nil
            focusedFieldFrame = nil
            lastGoodText = nil
            DiagnosticLog.write("no supported text element found bundle=\(app.bundleIdentifier ?? "unknown")")
        }
    }
    private func resolveTextElement(from element: AXUIElement, depth: Int) -> AXUIElement? {
        if isSupportedEditable(element) { return element }
        guard depth > 0 else { return nil }
        var children: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children) == .success,
            let list = children as? [AXUIElement]
        else { return nil }
        for child in list { if let match = resolveTextElement(from: child, depth: depth - 1) { return match } }
        return nil
    }
    private func isSupportedEditable(_ element: AXUIElement) -> Bool {
        var role: CFTypeRef?
        var subrole: CFTypeRef?
        var editable: CFTypeRef?
        _ = AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
        _ = AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subrole)
        _ = AXUIElementCopyAttributeValue(element, "AXEditable" as CFString, &editable)
        let roleString = role as? String ?? ""
        let subroleString = subrole as? String ?? ""
        if subroleString == kAXSecureTextFieldSubrole as String || subroleString == "AXPasswordField" { return false }
        return (editable as? Bool == true)
            || [kAXTextFieldRole as String, kAXTextAreaRole as String, kAXComboBoxRole as String].contains(roleString)
    }
    private func observe(_ element: AXUIElement, app: AXUIElement, appInfo: NSRunningApplication) {
        let result = AXObserverCreate(appInfo.processIdentifier, callback, &elementObserver)
        guard result == .success, let observer = elementObserver else { return }
        AXObserverAddNotification(
            observer, app, kAXFocusedUIElementChangedNotification as CFString, Unmanaged.passUnretained(self).toOpaque()
        )
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }
    private func observeValue(on element: AXUIElement) {
        guard let observer = elementObserver else { return }
        AXObserverAddNotification(
            observer, element, kAXValueChangedNotification as CFString, Unmanaged.passUnretained(self).toOpaque())
    }
    private func removeObserver() {
        if let observer = elementObserver {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        elementObserver = nil
        focused = nil
        focusedApp = nil
        focusedFieldFrame = nil
        lastText = nil
        lastGoodText = nil
        lastSelectedRange = nil
    }
    func snapshotNow() -> (snapshot: TextSnapshot, session: InputSessionID, screen: NSScreen?)? {
        let captured = readFocusedText(force: true)
        let live = captured?.snapshot ?? TextSnapshot(
            pid: session.pid, bundleIdentifier: nil, text: "", selectedRange: nil)
        let resolved = ShortcutSnapshotRecovery.resolve(
            live: live, lastGoodText: lastGoodText, sourceLanguage: sourceLanguage, terms: protectedTerms)
        guard !resolved.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return (resolved, captured?.session ?? session, captured?.screen ?? NSScreen.main)
    }
    /// 诊断探针：检查最近前台的非 Pico 应用现在能否读到文本元素。只报结论
    /// 与角色名，绝不带走文本内容。这是「打字翻译没反应」类问题的第一线索：
    /// 授权掉了什么都没得读；微信 4.1.5+/自绘应用则读不到文本元素。
    func diagnosticProbe() -> String {
        guard let target = lastExternalApp else { return "probe result=no_external_app_tracked" }
        guard NSRunningApplication(processIdentifier: target.pid) != nil else {
            return "probe target=\(target.bundleID) result=app_not_running"
        }
        let appElement = AXUIElementCreateApplication(target.pid)
        // 目标应用若挂起，AX 调用默认可阻塞 6 秒；探针限 2 秒防设置窗被卡住
        AXUIElementSetMessagingTimeout(appElement, 2.0)
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(
            appElement, kAXFocusedUIElementAttribute as CFString, &value)
        guard status == .success, let focusedElement = value else {
            return "probe target=\(target.bundleID) result=no_focused_element status=\(status.rawValue)"
        }
        guard let textElement = resolveTextElement(from: focusedElement as! AXUIElement, depth: 5)
        else {
            return
                "probe target=\(target.bundleID) result=no_text_element (app may not expose accessibility, e.g. WeChat 4.1.5+)"
        }
        var role: CFTypeRef?
        _ = AXUIElementCopyAttributeValue(textElement, kAXRoleAttribute as CFString, &role)
        return "probe target=\(target.bundleID) result=text_element_found role=\(role as? String ?? "unknown")"
    }

    func readSnapshot() {
        // Chromium apps build their AX tree asynchronously after the nudge;
        // keep re-probing while no text element has been resolved yet.
        if focused == nil, Date().timeIntervalSince(lastResolvedProbe) > 2,
            let app = NSWorkspace.shared.frontmostApplication {
            lastResolvedProbe = Date()
            refreshFocusedElement(app: app)
        }
        _ = readFocusedText(force: false)
    }
    private func readFocusedText(force: Bool) -> (snapshot: TextSnapshot, session: InputSessionID, screen: NSScreen?)?
    {
        guard let app = NSWorkspace.shared.frontmostApplication,
            app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
            !excludedBundleIDs.contains(app.bundleIdentifier ?? "")
        else { return nil }
        guard let element = focused else { return nil }
        guard let live = readElementText(element) else { return nil }
        let text = live.text
        let selected = live.selected
        let hasContent = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if !hasContent {
            guard force else { return nil }
        } else {
            if !force, text == lastText, selected == lastSelectedRange { return nil }
            lastGoodText = text
            lastText = text
            lastSelectedRange = selected
        }
        DiagnosticLog.write("AXValue read success length=\(text.count)")
        logger.info("AXValue read success length=\(text.count, privacy: .public)")
        let screen = NSScreen.main
        let snapshot = TextSnapshot(
            pid: session.pid, bundleIdentifier: app.bundleIdentifier, text: text, selectedRange: selected,
            fieldFrame: focusedFieldFrame)
        if !force {
            onSnapshot?(snapshot, session, screen)
        }
        return (snapshot, session, screen)
    }

    private func readElementText(_ element: AXUIElement) -> (text: String, selected: NSRange?)? {
        var selected: NSRange?
        var range: CFTypeRef?
        _ = AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &range)
        if let range {
            var r = CFRange()
            let ax = range as! AXValue
            if AXValueGetValue(ax, .cfRange, &r) { selected = NSRange(location: r.location, length: r.length) }
        }
        var value: CFTypeRef?
        let valueStatus = AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &value)
        if valueStatus == .success, let text = value as? String,
            !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            return (text, selected)
        }
        if let ranged = stringForFullRange(element) {
            return (ranged, selected)
        }
        if valueStatus == .success, let text = value as? String {
            return (text, selected)
        }
        return nil
    }

    /// Screen-space frame (Cocoa coordinates) of the element. AX reports the
    /// position in top-left-origin global coordinates, so the y axis is
    /// converted against the desktop height before use by overlay placement.
    private func readElementFrame(_ element: AXUIElement) -> NSRect? {
        var positionRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        let positionStatus = AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &positionRef)
        let sizeStatus = AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef)
        guard positionStatus == .success, sizeStatus == .success, let positionRef, let sizeRef else { return nil }
        var origin = CGPoint.zero
        var size = CGSize.zero
        let readOrigin = AXValueGetValue(positionRef as! AXValue, .cgPoint, &origin)
        let readSize = AXValueGetValue(sizeRef as! AXValue, .cgSize, &size)
        guard readOrigin, readSize else { return nil }
        guard size.width > 0, size.height > 0 else { return nil }
        let desktopTop = NSScreen.screens.map { $0.frame.maxY }.max() ?? 0
        return NSRect(x: origin.x, y: desktopTop - origin.y - size.height, width: size.width, height: size.height)
    }

    private func stringForFullRange(_ element: AXUIElement) -> String? {        var countRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXNumberOfCharactersAttribute as CFString, &countRef) == .success
        else { return nil }
        let count: Int
        if let number = countRef as? NSNumber {
            count = number.intValue
        } else {
            return nil
        }
        guard count > 0 else { return nil }
        var range = CFRange(location: 0, length: count)
        guard let axRange = AXValueCreate(.cfRange, &range) else { return nil }
        var stringRef: CFTypeRef?
        let status = AXUIElementCopyParameterizedAttributeValue(
            element, kAXStringForRangeParameterizedAttribute as CFString, axRange, &stringRef)
        guard status == .success, let text = stringRef as? String,
            !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        return text
    }

    func replace(sourceWithTerminator: String, translation: String) -> Bool {
        guard let element = focused else { return false }
        var value: CFTypeRef?
        let read = AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &value)
        let current = read == .success ? value as? String : nil
        return FocusedFieldReplacer.replace(
            currentText: current, sourceWithTerminator: sourceWithTerminator, translation: translation
        ) { text, caret in
            let write = AXUIElementSetAttributeValue(element, kAXValueAttribute as CFString, text as CFTypeRef)
            guard write == .success else { return false }
            var range = CFRange(location: caret, length: 0)
            if let axRange = AXValueCreate(.cfRange, &range) {
                _ = AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, axRange)
            }
            lastText = text
            lastGoodText = text
            lastSelectedRange = NSRange(location: caret, length: 0)
            return true
        }
    }
    private func logElementDetails(_ element: AXUIElement, prefix: String = "AX element") {
        // 只记角色与子角色：完整属性列表一条就两 KB，会把诊断日志环挤满
        var role: CFTypeRef?
        var subrole: CFTypeRef?
        _ = AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
        _ = AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subrole)
        DiagnosticLog.write(
            "\(prefix) role=\(role as? String ?? "unknown") subrole=\(subrole as? String ?? "unknown")"
        )
    }
}

private func callback(
    _ observer: AXObserver?, _ element: AXUIElement?, _ notification: CFString?, _ refcon: UnsafeMutableRawPointer?
) {
    guard let refcon else { return }
    let address = UInt(bitPattern: refcon)
    let name = notification as String? ?? ""
    MainActor.assumeIsolated {
        Unmanaged<AccessibilityMonitor>.fromOpaque(UnsafeMutableRawPointer(bitPattern: address)!).takeUnretainedValue()
            .readForCallback(name)
    }
}
extension AccessibilityMonitor {
    fileprivate func readForCallback(_ name: String) {
        if name == kAXFocusedUIElementChangedNotification as String,
            let app = NSRunningApplication(processIdentifier: session.pid)
        {
            refreshFocusedElement(app: app)
        } else {
            readSnapshot()
        }
    }
}

enum TranslationClipboard {
    static func copy(_ text: String?) -> Bool {
        copy(text, using: SystemPasteboard())
    }

    static func copy(_ text: String?, using pasteboard: PasteboardWriting) -> Bool {
        guard let text, !text.isEmpty else { return false }
        pasteboard.writeString(text)
        return true
    }
}

protocol PasteboardWriting {
    func writeString(_ text: String)
}

/// 剪贴板隐私标记（nspasteboard.org 的跨应用约定）。密码管理器复制密码时
/// 打 ConcealedType，一次性内容打 TransientType，程序生成的内容打
/// AutoGeneratedType。读剪贴板的工具按约定要跳过它们——否则 1Password 里
/// 复制的一条密码会被 Pico 读走、发往翻译 API、再明文写进历史库。
enum PasteboardPrivacyMarker {
    static let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
    static let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
    static let autoGenerated = NSPasteboard.PasteboardType("org.nspasteboard.AutoGeneratedType")

    /// 自动监听跳过全部三类：用户没有表达任何翻译意图，不该碰。
    static let automatic: Set<NSPasteboard.PasteboardType> = [concealed, transient, autoGenerated]
    /// 快捷键是用户指名要翻译，临时内容照翻；密码仍然不碰。
    static let explicit: Set<NSPasteboard.PasteboardType> = [concealed]

    static func shouldSkip(types: [NSPasteboard.PasteboardType], markers: Set<NSPasteboard.PasteboardType>) -> Bool {
        types.contains { markers.contains($0) }
    }

    @MainActor
    static func shouldSkipCurrentPasteboard(markers: Set<NSPasteboard.PasteboardType>) -> Bool {
        guard let item = NSPasteboard.general.pasteboardItems?.first else { return false }
        return shouldSkip(types: item.types, markers: markers)
    }
}

/// Watches the general pasteboard for user copies. Polling `changeCount` is
/// a cheap integer comparison; the string is read only when it actually
/// changed. Used by the clipboard translation trigger.
@MainActor final class PasteboardWatcher {
    var onCopy: ((String) -> Void)?
    private var timer: Timer?
    private var lastChangeCount = NSPasteboard.general.changeCount

    func start(interval: TimeInterval = 0.25) {
        guard timer == nil else { return }
        resyncBaseline()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.check() }
        }
    }
    func stop() {
        timer?.invalidate()
        timer = nil
    }
    /// Aligns the baseline with the current pasteboard so an app-initiated
    /// copy (the overlay copy button) does not trigger a translation.
    func resyncBaseline() {
        lastChangeCount = NSPasteboard.general.changeCount
    }
    private func check() {
        let pasteboard = NSPasteboard.general
        guard pasteboard.changeCount != lastChangeCount else { return }
        lastChangeCount = pasteboard.changeCount
        // 基线已经推进，带隐私标记的这一轮直接放过，不读内容
        guard !PasteboardPrivacyMarker.shouldSkipCurrentPasteboard(markers: PasteboardPrivacyMarker.automatic)
        else {
            DiagnosticLog.write("clipboard skipped private marker")
            return
        }
        guard let text = pasteboard.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty
        else { return }
        onCopy?(text)
    }
}

struct SystemPasteboard: PasteboardWriting {
    func writeString(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }
}
