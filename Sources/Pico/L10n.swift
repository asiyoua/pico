import Foundation

enum UILanguage: String, CaseIterable, Identifiable {
    case chinese = "zh"
    case english = "en"

    var id: String { rawValue }

    var pickerLabel: String {
        switch self {
        case .chinese: return "中文"
        case .english: return "English"
        }
    }
}

enum L10n {
    static func truncatedClip(_ lang: UILanguage) -> String {
        lang == .chinese ? "仅翻译前 \(ClipboardExcerpt.limit) 个字符" : "First \(ClipboardExcerpt.limit) characters only"
    }
    static func welcome(_ lang: UILanguage) -> String { lang == .chinese ? "欢迎使用 Pico" : "Welcome to Pico" }
    static func welcomeIntro(_ lang: UILanguage) -> String {
        lang == .chinese ? "任选一种方式开始，译文会显示在浮窗里。" : "Choose how to translate. Results appear in a floating window."
    }
    static func liveInput(_ lang: UILanguage) -> String { lang == .chinese ? "打字翻译" : "Translate as You Type" }
    static func welcomeTyping(_ lang: UILanguage) -> String {
        lang == .chinese ? "允许辅助功能后，在备忘录里输入一句话试试。" : "Allow Accessibility, then try typing a sentence in Notes."
    }
    static func welcomeCopy(_ keys: String, _ lang: UILanguage) -> String {
        lang == .chinese ? "开启后复制文字，再按 \(keys)。无需辅助功能权限。" : "Turn on, copy text, then press \(keys). No Accessibility access needed."
    }
    static func welcomeDone(_ lang: UILanguage) -> String { lang == .chinese ? "开始使用" : "Get Started" }
    static func findText(_ lang: UILanguage) -> String { lang == .chinese ? "搜索原文或译文" : "Search originals and translations" }
    static func noMatches(_ lang: UILanguage) -> String { lang == .chinese ? "没有匹配的记录" : "No matches" }
    static func recordHistory(_ lang: UILanguage) -> String { lang == .chinese ? "记录翻译历史" : "Save Translation History" }
    static func notRecording(_ lang: UILanguage) -> String { lang == .chinese ? "不记录" : "Off" }
    static func selectHistory(_ lang: UILanguage) -> String { lang == .chinese ? "选择" : "Select" }
    static func selectHistoryScope(search: Bool, _ lang: UILanguage) -> String {
        if search { return lang == .chinese ? "全选搜索结果" : "Select All Results" }
        return lang == .chinese ? "全选当前列表" : "Select All Listed"
    }
    static func deselectHistory(_ lang: UILanguage) -> String { lang == .chinese ? "取消全选" : "Deselect All" }
    static func deleteSelected(_ count: Int, _ lang: UILanguage) -> String {
        lang == .chinese ? "删除所选（\(count)）" : "Delete Selected (\(count))"
    }
    static func confirmDeleteSelected(_ count: Int, _ lang: UILanguage) -> String {
        lang == .chinese ? "将从历史记录和每日备份中删除选中的 \(count) 条记录，无法撤销。Keep 中的收藏会保留。"
            : "Permanently delete \(count) selected \(count == 1 ? "entry" : "entries") from history and daily backups? Keep is unaffected."
    }
    static func deleteOne(_ lang: UILanguage) -> String { lang == .chinese ? "删除这条记录" : "Delete This Entry" }
    static func confirmDeleteOne(_ lang: UILanguage) -> String {
        lang == .chinese ? "从历史记录和每日备份中删除这一条？Keep 中的收藏会保留。" : "Delete this entry from history and daily backups? Keep is unaffected."
    }
    static func revisions(_ count: Int, _ lang: UILanguage) -> String {
        lang == .chinese ? "\(count) 个版本" : "\(count) versions"
    }

    // MARK: - Menu bar

    static func pause(_ lang: UILanguage) -> String {
        lang == .chinese ? "暂停" : "Pause"
    }
    static func resume(_ lang: UILanguage) -> String {
        lang == .chinese ? "继续" : "Resume"
    }
    static func menuSettings(_ lang: UILanguage) -> String {
        lang == .chinese ? "设置…" : "Settings…"
    }
    static func menuAbout(_ lang: UILanguage) -> String {
        lang == .chinese ? "关于 Pico" : "About Pico"
    }
    static func menuDiagnostics(_ lang: UILanguage) -> String {
        lang == .chinese ? "生成诊断报告" : "Generate Diagnostics Report"
    }
    static func quit(_ lang: UILanguage) -> String {
        lang == .chinese ? "退出" : "Quit"
    }

    // MARK: - Settings chrome

    static func settingsWindowTitle(_ lang: UILanguage) -> String {
        lang == .chinese ? "Pico 设置" : "Pico Settings"
    }
    static func tabGeneral(_ lang: UILanguage) -> String {
        lang == .chinese ? "通用与隐私" : "General & Privacy"
    }
    static func tabTranslation(_ lang: UILanguage) -> String {
        lang == .chinese ? "翻译" : "Translation"
    }
    static func tabOverlay(_ lang: UILanguage) -> String {
        lang == .chinese ? "悬浮窗" : "Overlay"
    }
    static func tabKept(_ lang: UILanguage) -> String {
        "Keep"
    }
    static func tabHistory(_ lang: UILanguage) -> String {
        lang == .chinese ? "历史记录" : "History"
    }
    static func tabAbout(_ lang: UILanguage) -> String {
        lang == .chinese ? "关于" : "About"
    }

    static func enableLiveTranslation(_ lang: UILanguage) -> String {
        lang == .chinese ? "启用实时翻译" : "Enable Live Translation"
    }
    static func launchAtLogin(_ lang: UILanguage) -> String {
        lang == .chinese ? "登录时启动" : "Launch at Login"
    }
    static func interfaceLanguage(_ lang: UILanguage) -> String {
        lang == .chinese ? "界面语言" : "Interface Language"
    }
    static func accessibility(_ lang: UILanguage) -> String {
        lang == .chinese ? "辅助功能" : "Accessibility"
    }
    static func permissionGranted(_ lang: UILanguage) -> String {
        lang == .chinese ? "✓ 已授权" : "✓ Granted"
    }
    static func openSystemSettings(_ lang: UILanguage) -> String {
        lang == .chinese ? "打开系统设置" : "Open System Settings"
    }

    static func translationBackend(_ lang: UILanguage) -> String {
        lang == .chinese ? "翻译方式" : "Translation Engine"
    }
    static func backendLocal(_ lang: UILanguage) -> String {
        lang == .chinese ? "macOS 本地翻译" : "macOS On-device"
    }
    static func backendLanguageModel(_ lang: UILanguage) -> String {
        lang == .chinese ? "大语言模型 API" : "Language Model API"
    }
    static func sourceLanguage(_ lang: UILanguage) -> String {
        lang == .chinese ? "源语言" : "Source Language"
    }
    static func targetLanguage(_ lang: UILanguage) -> String {
        lang == .chinese ? "目标语言" : "Target Language"
    }
    static func languagePair(_ source: Language, _ target: Language, _ lang: UILanguage) -> String {
        let sourceName = lang == .chinese ? source.chineseName : source.englishName
        let targetName = lang == .chinese ? target.chineseName : target.englishName
        return "\(sourceName) → \(targetName)"
    }
    static func modelSettings(_ lang: UILanguage) -> String {
        lang == .chinese ? "大语言模型" : "Language Models"
    }
    static func addModel(_ lang: UILanguage) -> String { lang == .chinese ? "添加模型" : "Add Model" }
    static func removeModel(_ lang: UILanguage) -> String { lang == .chinese ? "删除模型" : "Remove Model" }
    static func modelName(_ lang: UILanguage) -> String { lang == .chinese ? "名称" : "Name" }
    static func provider(_ lang: UILanguage) -> String { lang == .chinese ? "服务商" : "Provider" }
    static func providerName(_ provider: LLMProvider, _ lang: UILanguage) -> String {
        switch provider {
        case .openAICompatible: return lang == .chinese ? "OpenAI 兼容" : "OpenAI compatible"
        case .anthropic: return lang == .chinese ? "Claude（Anthropic）" : "Claude (Anthropic)"
        case .deepSeek: return "DeepSeek"
        case .glm: return lang == .chinese ? "GLM（智谱）" : "GLM (Zhipu)"
        case .custom: return lang == .chinese ? "自定义" : "Custom"
        }
    }
    static func endpointURL(_ lang: UILanguage) -> String { "API URL" }
    static func apiKey(_ lang: UILanguage) -> String { lang == .chinese ? "API 密钥" : "API Key" }
    static func modelID(_ lang: UILanguage) -> String { lang == .chinese ? "模型名称" : "Model ID" }
    static func prompt(_ lang: UILanguage) -> String { lang == .chinese ? "提示词" : "Prompt" }
    static func promptHint(_ lang: UILanguage) -> String {
        lang == .chinese
            ? "已填入默认系统提示词；每次请求会自动附加当前源语言、目标语言和待翻译文本。"
            : "The default system prompt is filled in. Each request also includes the selected languages and source text."
    }
    static func restoreDefaultPrompt(_ lang: UILanguage) -> String {
        lang == .chinese ? "恢复默认提示词" : "Restore Default Prompt"
    }
    static func thinkingMode(_ lang: UILanguage) -> String { lang == .chinese ? "思考模式" : "Reasoning Mode" }
    static func thinkingAutomatic(_ lang: UILanguage) -> String { lang == .chinese ? "自动" : "Automatic" }
    static func thinkingOff(_ lang: UILanguage) -> String { lang == .chinese ? "非思考" : "Non-thinking" }
    static func thinkingOn(_ lang: UILanguage) -> String { lang == .chinese ? "思考" : "Thinking" }
    static func failoverTimeout(_ lang: UILanguage) -> String { lang == .chinese ? "切换超时" : "Failover Timeout" }
    static func timeoutSeconds(_ lang: UILanguage, _ value: Int) -> String {
        lang == .chinese ? "超过 \(value) 秒切换" : "Switch after \(value) sec"
    }
    static func apiKeyKeychainHint(_ lang: UILanguage) -> String {
        lang == .chinese ? "API 密钥仅保存于此 Mac 的钥匙串。" : "API keys are stored only in this Mac's Keychain."
    }
    static func modelPlaceholder(_ lang: UILanguage) -> String { lang == .chinese ? "例如：DeepSeek 主模型" : "For example: Primary DeepSeek" }
    static func urlPlaceholder(_ lang: UILanguage) -> String { "https://api.example.com/v1" }
    static func modelIDPlaceholder(_ lang: UILanguage) -> String {
        lang == .chinese ? "服务返回的模型名" : "Name returned by the server"
    }
    static func localModelsLooking(_ lang: UILanguage) -> String {
        lang == .chinese ? "正在查看这台 Mac 上正在运行的模型。" : "Looking for models running on this Mac."
    }
    static func localModelsNone(_ lang: UILanguage) -> String {
        lang == .chinese
            ? "这台 Mac 上没有正在运行的模型服务。模型名称先空着，你来填。"
            : "No model server is running on this Mac. The model name stays empty for you to fill in."
    }
    static func addBlankModel(_ lang: UILanguage) -> String {
        lang == .chinese ? "手动添加" : "Add Manually"
    }
    static func addLocalModel(_ lang: UILanguage) -> String {
        lang == .chinese ? "添加本机模型" : "Add a Local Model"
    }
    static func addDiscoveredModel(_ lang: UILanguage, _ modelID: String) -> String {
        lang == .chinese ? "添加 \(modelID)" : "Add \(modelID)"
    }
    static func rescanLocalModels(_ lang: UILanguage) -> String {
        lang == .chinese ? "再查一次" : "Look Again"
    }
    static func discoveredModelItem(_ modelID: String, _ endpoint: String) -> String {
        "\(modelID) · \(endpoint)"
    }
    static func modelEnabled(_ lang: UILanguage) -> String { lang == .chinese ? "启用" : "Enabled" }
    static func llmTranslationPrivacy(_ lang: UILanguage) -> String {
        lang == .chinese ? "大模型模式会把输入内容发送到所选 API 服务商。" : "Language-model mode sends typed text to the selected API provider."
    }

    static func translationDirectionValue(_ lang: UILanguage) -> String {
        lang == .chinese ? "中文 → 英文" : "Chinese → English"
    }
    static func translationDirectionValue(_ source: Language, _ target: Language, _ lang: UILanguage) -> String {
        languagePair(source, target, lang)
    }
    static func translationSpeed(_ lang: UILanguage) -> String {
        lang == .chinese ? "翻译速度" : "Translation Speed"
    }
    static func translationTiming(_ lang: UILanguage) -> String {
        lang == .chinese ? "翻译时机" : "Translation Timing"
    }
    static func timingPause(_ lang: UILanguage) -> String {
        lang == .chinese ? "超时翻译" : "On Pause"
    }
    static func timingCompleteSentence(_ lang: UILanguage) -> String {
        lang == .chinese ? "完整句子翻译" : "Complete Sentence"
    }
    static func timingShortcut(_ lang: UILanguage) -> String {
        lang == .chinese ? "快捷键触发翻译" : "On Shortcut"
    }
    static func historyPreview(_ lang: UILanguage) -> String {
        lang == .chinese ? "预览" : "Preview"
    }
    static func historyLineCount(_ count: HistoryPreviewLines, _ lang: UILanguage) -> String {
        if lang == .chinese { return "\(count.rawValue) 行" }
        return count == .one ? "1 Line" : "\(count.rawValue) Lines"
    }
    static func historyOccurrences(_ count: Int, _ lang: UILanguage) -> String {
        lang == .chinese ? "共 \(count) 次，查看全文和时间" : "\(count) occurrences. Show full text and times."
    }
    static func historyKeep(_ saved: Bool, _ lang: UILanguage) -> String {
        if saved { return lang == .chinese ? "已存到 Keep" : "Saved to Keep" }
        return lang == .chinese ? "存到 Keep" : "Save to Keep"
    }
    static func historyShowFull(_ lang: UILanguage) -> String {
        lang == .chinese ? "查看全文" : "Show Full Text"
    }
    static func historyRetention(_ lang: UILanguage) -> String {
        lang == .chinese ? "保存期限" : "Retention"
    }
    static func historyRetentionName(_ value: HistoryRetention, _ lang: UILanguage) -> String {
        switch value {
        case .oneDay: return lang == .chinese ? "1 天" : "1 Day"
        case .sevenDays: return lang == .chinese ? "7 天" : "7 Days"
        case .thirtyDays: return lang == .chinese ? "30 天" : "30 Days"
        case .sixMonths: return lang == .chinese ? "6 个月" : "6 Months"
        case .forever: return lang == .chinese ? "永久" : "Forever"
        }
    }
    static func historyCopyHint(_ lang: UILanguage) -> String {
        lang == .chinese ? "右键点击时间，复制完整原文或译文" : "Right-click the time to copy the full original or translation."
    }
    static func historyTime(_ lang: UILanguage) -> String { lang == .chinese ? "时间" : "Time" }
    static func historyOriginal(_ lang: UILanguage) -> String { lang == .chinese ? "原文" : "Original" }
    static func historyTranslation(_ lang: UILanguage) -> String { lang == .chinese ? "译文" : "Translation" }
    static func historyIndex(_ lang: UILanguage) -> String { lang == .chinese ? "序号" : "No." }
    static func keptAction(_ lang: UILanguage) -> String { "Keep" }
    static func keptEmpty(_ lang: UILanguage) -> String {
        lang == .chinese ? "点悬浮窗上的 Keep，或右键点击历史记录收藏。" : "Click Keep on a card or right-click a history entry to save it."
    }
    static func keptRemove(_ lang: UILanguage) -> String { lang == .chinese ? "移出" : "Remove" }
    static func keptCount(_ count: Int, _ lang: UILanguage) -> String {
        lang == .chinese ? "\(count) 条" : (count == 1 ? "1 entry" : "\(count) entries")
    }
    static func copyOriginal(_ lang: UILanguage) -> String { lang == .chinese ? "复制原文" : "Copy Original" }
    static func keptOptions(_ lang: UILanguage) -> String { lang == .chinese ? "更多操作" : "More Actions" }
    static func copied(_ lang: UILanguage) -> String { lang == .chinese ? "已复制" : "Copied" }
    static func expandText(_ lang: UILanguage) -> String { lang == .chinese ? "展开全文" : "Show More" }
    static func collapseText(_ lang: UILanguage) -> String { lang == .chinese ? "收起" : "Show Less" }
    static func pauseShortcut(_ lang: UILanguage) -> String {
        lang == .chinese ? "暂停快捷键" : "Pause Shortcut"
    }
    static func protectedTerms(_ lang: UILanguage) -> String {
        lang == .chinese ? "不翻译的词" : "Untranslated Terms"
    }
    static func termCount(_ count: Int, _ lang: UILanguage) -> String {
        lang == .chinese ? "\(count) 个词" : (count == 1 ? "1 term" : "\(count) terms")
    }
    static func protectedTermsHint(_ lang: UILanguage) -> String {
        lang == .chinese ? "每行一个词，翻译时保留原样。" : "Enter one term per line to keep its original spelling."
    }
    static func importProtectedTerms(_ lang: UILanguage) -> String {
        lang == .chinese ? "导入" : "Import"
    }
    static func protectedTermsImportFailed(_ lang: UILanguage) -> String {
        lang == .chinese ? "这个文件读不了，请换成 UTF-8 文本。" : "Pico could not read that file. Use a UTF-8 text file."
    }
    static func historyMore(_ lang: UILanguage) -> String { lang == .chinese ? "更多历史记录操作" : "More History Actions" }
    static func historyExport(_ lang: UILanguage) -> String { lang == .chinese ? "导出历史记录" : "Export History" }
    static func historyExportMarkdown(_ lang: UILanguage) -> String { lang == .chinese ? "导出 Markdown" : "Export Markdown" }
    static func historyExportExcel(_ lang: UILanguage) -> String { lang == .chinese ? "导出 Excel" : "Export Excel" }
    static func historyExportTitle(_ lang: UILanguage) -> String {
        lang == .chinese ? "Pico 历史记录" : "Pico Translation History"
    }
    static func historyEmpty(_ lang: UILanguage) -> String {
        lang == .chinese ? "暂时没有已完成的翻译记录。" : "No completed translations yet."
    }
    static func historyTruncated(_ count: Int, _ lang: UILanguage) -> String {
        lang == .chinese
            ? "只显示最近 \(count) 条，导出包含全部记录。"
            : "Showing the most recent \(count); export includes everything."
    }
    /// 翻译失败时浮窗里的提示抬头
    static func translationFailed(_ lang: UILanguage) -> String {
        lang == .chinese ? "翻译失败" : "Translation failed"
    }
    static func translateShortcut(_ lang: UILanguage) -> String {
        lang == .chinese ? "翻译快捷键" : "Translation Shortcut"
    }
    static func speedName(_ milliseconds: Int, _ lang: UILanguage) -> String {
        switch TranslationSpeed(rawValue: milliseconds) ?? .balanced {
        case .fast: return speedFast(lang)
        case .balanced: return speedBalanced(lang)
        case .relaxed: return speedRelaxed(lang)
        }
    }
    static func speedFast(_ lang: UILanguage) -> String {
        lang == .chinese ? "快速" : "Fast"
    }
    static func speedBalanced(_ lang: UILanguage) -> String {
        lang == .chinese ? "均衡" : "Balanced"
    }
    static func speedRelaxed(_ lang: UILanguage) -> String {
        lang == .chinese ? "舒缓" : "Relaxed"
    }
    static func languageResources(_ lang: UILanguage) -> String {
        lang == .chinese ? "语言资源" : "Language Pack"
    }
    static func languagesReady(_ lang: UILanguage) -> String {
        lang == .chinese ? "中文 → 英文 · 已就绪 ✓" : "Chinese → English · Ready ✓"
    }
    static func languagesReady(_ source: Language, _ target: Language, _ lang: UILanguage) -> String {
        lang == .chinese ? "\(languagePair(source, target, lang)) · 已就绪 ✓" : "\(languagePair(source, target, lang)) · Ready ✓"
    }
    static func languagesUnsupported(_ lang: UILanguage) -> String {
        lang == .chinese ? "此 Mac 不支持中文 → 英文" : "Chinese → English is not supported on this Mac"
    }
    static func languagesUnsupported(_ source: Language, _ target: Language, _ lang: UILanguage) -> String {
        lang == .chinese ? "此 Mac 不支持 \(languagePair(source, target, lang))" : "\(languagePair(source, target, lang)) is not supported on this Mac"
    }
    static func downloadLanguage(_ lang: UILanguage) -> String {
        lang == .chinese ? "下载语言" : "Download Languages"
    }
    static func languagesChecking(_ lang: UILanguage) -> String {
        lang == .chinese ? "正在检查…" : "Checking…"
    }
    static func languagesPreparing(_ lang: UILanguage) -> String {
        lang == .chinese ? "正在准备下载…" : "Preparing download…"
    }
    static func languagesDownloading(_ lang: UILanguage) -> String {
        lang == .chinese ? "正在下载语言…" : "Downloading languages…"
    }
    static func languagesStillDownloading(_ lang: UILanguage) -> String {
        lang == .chinese ? "下载仍在进行，请稍后在系统设置中查看。" : "Download still in progress. Check Language & Region."
    }
    static func languagesStillDownloading(_ source: Language, _ target: Language, _ lang: UILanguage) -> String {
        lang == .chinese ? "\(languagePair(source, target, lang)) 仍在下载，请稍后查看系统设置。" : "\(languagePair(source, target, lang)) is still downloading. Check System Settings later."
    }
    static func languagesDownloadFailed(_ lang: UILanguage) -> String {
        lang == .chinese ? "语言下载未完成。" : "Language download was not completed."
    }
    static func groupActions(_ lang: UILanguage) -> String {
        lang == .chinese ? "译文操作" : "Translation Actions"
    }
    static func replaceOriginal(_ lang: UILanguage) -> String {
        lang == .chinese ? "替换原文" : "Replace Original"
    }
    static func replaceShortcut(_ lang: UILanguage) -> String {
        lang == .chinese ? "替换快捷键" : "Replace Shortcut"
    }
    static func copyTranslation(_ lang: UILanguage) -> String {
        lang == .chinese ? "复制译文" : "Copy Translation"
    }
    static func copyShortcut(_ lang: UILanguage) -> String {
        lang == .chinese ? "复制快捷键" : "Copy Shortcut"
    }
    static func shortcutUnavailable(_ lang: UILanguage) -> String {
        lang == .chinese ? "这个快捷键已被占用，请换一个。" : "This shortcut is already in use. Choose another one."
    }
    static func shortcutRecording(_ lang: UILanguage) -> String {
        lang == .chinese ? "按下快捷键…" : "Press a shortcut…"
    }
    static func replaceOriginalHint(_ lang: UILanguage) -> String {
        lang == .chinese
            ? "按下快捷键，把当前译文写回输入框。"
            : "Press the shortcut to replace the field with the current translation."
    }
    static func groupSpeech(_ lang: UILanguage) -> String {
        lang == .chinese ? "朗读" : "Speech"
    }
    static func readTranslationsAloud(_ lang: UILanguage) -> String {
        lang == .chinese ? "朗读翻译结果" : "Read Translations Aloud"
    }
    static func speechTimingAll(_ lang: UILanguage) -> String {
        lang == .chinese ? "全部时机" : "All Translation Events"
    }
    static func speechTimingNone(_ lang: UILanguage) -> String {
        lang == .chinese ? "不朗读" : "Never"
    }
    static func speechTimingPause(_ lang: UILanguage) -> String {
        lang == .chinese ? "超时翻译" : "On Pause"
    }
    static func speechTimingCompleteSentence(_ lang: UILanguage) -> String {
        lang == .chinese ? "完整句子翻译" : "Complete Sentence"
    }
    static func speechTimingShortcut(_ lang: UILanguage) -> String {
        lang == .chinese ? "快捷键触发翻译" : "On Shortcut"
    }
    static func speechTimingSummary(_ selection: SpeechTriggerSelection, _ lang: UILanguage) -> String {
        if selection.isEmpty { return speechTimingNone(lang) }
        if selection == .all { return speechTimingAll(lang) }
        return SpeechTrigger.allCases.compactMap { trigger in
            let triggerSelection = SpeechTriggerSelection(rawValue: trigger.rawValue)
            guard selection.contains(triggerSelection) else { return nil }
            switch trigger {
            case .pause: return speechTimingPause(lang)
            case .completeSentence: return speechTimingCompleteSentence(lang)
            case .shortcut: return speechTimingShortcut(lang)
            }
        }
        .joined(separator: lang == .chinese ? "、" : ", ")
    }
    static func speechVoiceHint(_ target: Language, _ lang: UILanguage) -> String {
        let languageName = lang == .chinese ? target.chineseName : target.englishName
        return lang == .chinese
            ? "朗读会使用此 Mac 上\(languageName)的默认系统语音。"
            : "Speech uses this Mac’s default \(languageName) system voice."
    }

    static func groupPosition(_ lang: UILanguage) -> String {
        lang == .chinese ? "位置" : "Position"
    }
    static func groupAppearance(_ lang: UILanguage) -> String {
        lang == .chinese ? "外观" : "Appearance"
    }
    static func groupBehavior(_ lang: UILanguage) -> String {
        lang == .chinese ? "行为" : "Behavior"
    }
    static func displayPosition(_ lang: UILanguage) -> String {
        lang == .chinese ? "显示位置" : "Placement"
    }
    static func textSize(_ lang: UILanguage) -> String {
        lang == .chinese ? "文字大小" : "Text Size"
    }
    static func edgeDistance(_ lang: UILanguage) -> String {
        lang == .chinese ? "屏幕边距" : "Screen Edge Spacing"
    }
    static func newTranslationBehavior(_ lang: UILanguage) -> String {
        lang == .chinese ? "新翻译出现时" : "When a new translation appears"
    }
    static func hideAfter(_ lang: UILanguage) -> String {
        lang == .chinese ? "隐藏时间" : "Hide After"
    }
    static func seconds(_ lang: UILanguage, _ value: Int) -> String {
        lang == .chinese ? "\(value) 秒" : "\(value) sec"
    }
    static func neverHide(_ lang: UILanguage) -> String {
        lang == .chinese ? "永不隐藏" : "Never hide"
    }
    static func previewOverlay(_ lang: UILanguage) -> String {
        lang == .chinese ? "预览悬浮窗" : "Preview Overlay"
    }

    // MARK: 使用技巧（悬浮窗页）

    // MARK: 辅助功能授权失效提醒

    static func reauthTitle(_ lang: UILanguage) -> String {
        lang == .chinese ? "需要重新授权辅助功能" : "Accessibility Permission Needed"
    }
    static func reauthWizardIntro(_ lang: UILanguage) -> String {
        lang == .chinese
            ? "打字实时翻译需要辅助功能授权。升级后旧授权记录会失效，光开关一下不够：点下方按钮自动移除失效记录（约 1 秒），再按两步重新添加，全程约 10 秒；设置与历史不受影响。"
            : "Live typing translation needs the Accessibility permission, and after an upgrade the old entry goes stale — flipping the switch is not enough. Click the button below to remove the stale entry automatically (about 1 second), then re-add it in two steps. Around 10 seconds total; settings and history are untouched."
    }
    static func reauthWizardRemove(_ lang: UILanguage) -> String {
        lang == .chinese ? "自动移除失效记录" : "Remove Stale Entry"
    }
    static func reauthWizardSteps(_ lang: UILanguage) -> String {
        lang == .chinese
            ? "已移除。还剩两步：\n2. 点下方按钮打开系统设置，在辅助功能列表点「＋」，在「应用程序」里选中 Pico 点「选取」\n3. 打开 Pico 的开关，几秒内自动恢复。"
            : "Removed. Two steps left:\n2. Click the button below to open System Settings. In the Accessibility list click ＋, pick Pico under Applications, click Open\n3. Turn Pico's switch on — it recovers within seconds."
    }
    static func reauthWizardOpenSettings(_ lang: UILanguage) -> String {
        lang == .chinese ? "2. 打开系统设置" : "2. Open System Settings"
    }
    static func reauthWizardRemoveFailed(_ lang: UILanguage) -> String {
        lang == .chinese
            ? "自动移除没有成功。请在辅助功能列表里单击选中 Pico 这一行，点列表下方的「−」移除，再点「＋」从「应用程序」重新添加并打开开关。"
            : "Automatic removal did not succeed. In the Accessibility list, click the Pico row to select it, remove it with the − button, re-add it with ＋ from Applications and turn the switch on."
    }
    static func reauthOpenSettings(_ lang: UILanguage) -> String {
        lang == .chinese ? "打开系统设置" : "Open System Settings"
    }
    static func reauthLater(_ lang: UILanguage) -> String {
        lang == .chinese ? "暂不" : "Not Now"
    }

    // MARK: 报告问题（诊断报告）

    static func diagnosticsRowLabel(_ lang: UILanguage) -> String {
        lang == .chinese ? "诊断报告" : "Diagnostics"
    }
    static func diagnosticsHint(_ lang: UILanguage) -> String {
        lang == .chinese ? "报告保存在本机，不会自动发送。" : "Saved on this Mac. Nothing is sent automatically."
    }
    static func diagnosticsButton(_ lang: UILanguage) -> String {
        lang == .chinese ? "生成报告" : "Generate Report"
    }
    static func diagnosticsSaveFailed(_ lang: UILanguage) -> String {
        lang == .chinese ? "无法保存诊断报告" : "Couldn’t Save the Diagnostics Report"
    }
    static func diagnosticsSaveHint(_ lang: UILanguage) -> String {
        lang == .chinese
            ? "请检查磁盘剩余空间，以及 Pico 是否可以写入桌面或下载文件夹。"
            : "Check available disk space and whether Pico can write to your Desktop or Downloads folder."
    }
    static func groupTips(_ lang: UILanguage) -> String {
        lang == .chinese ? "使用技巧" : "Tips"
    }
    static func tipMoveTitle(_ lang: UILanguage) -> String {
        lang == .chinese ? "移动卡片" : "Move a card"
    }
    static func tipMoveBody(_ lang: UILanguage) -> String {
        lang == .chinese ? "拖动卡片，Pico 会记住新位置" : "Drag the card. Pico remembers its new position."
    }
    static func tipResizeTitle(_ lang: UILanguage) -> String {
        lang == .chinese ? "调整高度" : "Resize a card"
    }
    static func tipResizeBody(_ lang: UILanguage) -> String {
        lang == .chinese ? "拖动长卡片底部的把手，双击把手还原" : "Drag the bottom handle on long cards. Double-click to reset."
    }
    static func tipScrollTitle(_ lang: UILanguage) -> String {
        lang == .chinese ? "阅读长文" : "Read long text"
    }
    static func tipScrollBody(_ lang: UILanguage) -> String {
        lang == .chinese ? "悬停时卡片不会隐藏，滚动可看全文" : "Hover to keep the card visible. Scroll to read the full text."
    }

    static func positionTopRight(_ lang: UILanguage) -> String {
        lang == .chinese ? "右上" : "Top Right"
    }
    static func positionBottomCenter(_ lang: UILanguage) -> String {
        lang == .chinese ? "底部居中" : "Bottom Center"
    }
    static func positionBottomRight(_ lang: UILanguage) -> String {
        lang == .chinese ? "右下" : "Bottom Right"
    }
    static func sizeSmall(_ lang: UILanguage) -> String {
        lang == .chinese ? "小" : "Small"
    }
    static func sizeMedium(_ lang: UILanguage) -> String {
        lang == .chinese ? "中" : "Medium"
    }
    static func sizeLarge(_ lang: UILanguage) -> String {
        lang == .chinese ? "大" : "Large"
    }
    static func behaviorReplace(_ lang: UILanguage) -> String {
        lang == .chinese ? "替换上一条" : "Replace Previous"
    }
    static func behaviorStack(_ lang: UILanguage) -> String {
        lang == .chinese ? "向下堆叠" : "Stack Below"
    }

    static func privacyExplanation(_ lang: UILanguage) -> String {
        lang == .chinese
            ? "Pico 不会读取或翻译以下应用内的文本。"
            : "Pico will not read or translate text inside these apps."
    }
    static func addApplication(_ lang: UILanguage) -> String {
        lang == .chinese ? "＋ 添加应用…" : "+ Add Application…"
    }
    static func unknownApp(_ lang: UILanguage) -> String {
        lang == .chinese ? "未知应用" : "Unknown App"
    }

    // MARK: - Overlay appearance

    static func overlayOpacity(_ lang: UILanguage) -> String {
        lang == .chinese ? "悬浮窗透明度" : "Overlay Transparency"
    }
    static func overlayTheme(_ lang: UILanguage) -> String {
        lang == .chinese ? "主题色" : "Accent Color"
    }
    static func overlaySurface(_ lang: UILanguage) -> String {
        lang == .chinese ? "背景效果" : "Background"
    }
    static func themeSystem(_ lang: UILanguage) -> String {
        lang == .chinese ? "跟随系统" : "System"
    }
    static func themeBlue(_ lang: UILanguage) -> String {
        lang == .chinese ? "蓝色" : "Blue"
    }
    static func themeGreen(_ lang: UILanguage) -> String {
        lang == .chinese ? "绿色" : "Green"
    }
    static func themePurple(_ lang: UILanguage) -> String {
        lang == .chinese ? "紫色" : "Purple"
    }
    static func themeOrange(_ lang: UILanguage) -> String {
        lang == .chinese ? "橙色" : "Orange"
    }
    static func themePink(_ lang: UILanguage) -> String {
        lang == .chinese ? "粉色" : "Pink"
    }
    static func surfaceFrost(_ lang: UILanguage) -> String {
        lang == .chinese ? "毛玻璃" : "Frosted"
    }
    static func surfaceGlass(_ lang: UILanguage) -> String {
        lang == .chinese ? "轻透玻璃" : "Thin Glass"
    }
    static func surfaceThick(_ lang: UILanguage) -> String {
        lang == .chinese ? "厚实" : "Thick"
    }
    static func surfaceSolid(_ lang: UILanguage) -> String {
        lang == .chinese ? "纯色" : "Solid"
    }

    // MARK: - Clipboard translation

    static func clipboardGroup(_ lang: UILanguage) -> String {
        lang == .chinese ? "剪贴板翻译" : "Clipboard Translation"
    }
    static func clipboardTranslate(_ lang: UILanguage) -> String {
        lang == .chinese ? "翻译复制的文字" : "Translate Copied Text"
    }
    static func clipboardTrigger(_ lang: UILanguage) -> String {
        lang == .chinese ? "触发方式" : "Trigger"
    }
    static func triggerHotkey(_ lang: UILanguage) -> String {
        lang == .chinese ? "快捷键" : "Hotkey"
    }
    static func triggerAuto(_ lang: UILanguage) -> String {
        lang == .chinese ? "自动监听" : "Auto Watch"
    }
    static func clipboardShortcut(_ lang: UILanguage) -> String {
        lang == .chinese ? "翻译快捷键" : "Hotkey"
    }
    static func clipboardHint(_ mode: ClipboardTriggerMode, _ lang: UILanguage) -> String {
        switch mode {
        case .autoWatch:
            return lang == .chinese ? "复制包含源语言的文字后自动翻译。" : "Text in the source language is translated when you copy it."
        case .hotkey:
            return lang == .chinese ? "复制文字后按快捷键翻译。" : "Copy text, then press the shortcut to translate it."
        }
    }

    // MARK: - Settings groups

    static func groupLaunchTitle(_ lang: UILanguage) -> String {
        lang == .chinese ? "通用" : "General"
    }
    static func groupLanguageTitle(_ lang: UILanguage) -> String {
        lang == .chinese ? "隐私与权限" : "Privacy & Permissions"
    }
    static func translationSwitch(_ lang: UILanguage) -> String {
        lang == .chinese ? "启用翻译" : "Enable Translation"
    }
    static func groupEngineTitle(_ lang: UILanguage) -> String {
        lang == .chinese ? "语言与引擎" : "Languages & Engine"
    }
    static func groupLanguagesTitle(_ lang: UILanguage) -> String {
        lang == .chinese ? "语言方向" : "Language Pair"
    }
    static func groupLiveInputTitle(_ lang: UILanguage) -> String {
        lang == .chinese ? "输入翻译" : "Live Input"
    }
    static func groupExcludedAppsTitle(_ lang: UILanguage) -> String {
        lang == .chinese ? "排除的应用" : "Excluded Apps"
    }

    // MARK: - Auto update

    static func autoUpdateGroupTitle(_ lang: UILanguage) -> String {
        lang == .chinese ? "软件更新" : "Software Update"
    }
    static func autoUpdateToggle(_ lang: UILanguage) -> String {
        lang == .chinese ? "自动检查更新" : "Check for Updates Automatically"
    }
    static func autoInstallToggle(_ lang: UILanguage) -> String {
        lang == .chinese ? "自动安装更新" : "Install Updates Automatically"
    }
    static func autoUpdateStatus(_ lang: UILanguage) -> String {
        lang == .chinese ? "状态" : "Status"
    }
    static func autoUpdateChecking(_ lang: UILanguage) -> String {
        lang == .chinese ? "正在检查更新…" : "Checking for updates…"
    }
    static func autoUpdateUpToDate(_ lang: UILanguage) -> String {
        lang == .chinese ? "已是最新版本" : "Up to date"
    }
    static func autoUpdateAvailable(_ lang: UILanguage, _ version: String) -> String {
        lang == .chinese ? "发现新版本 \(version)" : "New version \(version) available"
    }
    static func autoUpdateDownloading(_ lang: UILanguage) -> String {
        lang == .chinese ? "正在下载更新" : "Downloading update"
    }
    static func autoUpdateInstalling(_ lang: UILanguage) -> String {
        lang == .chinese ? "准备完成，即将重启安装…" : "Ready — restarting to install…"
    }
    static func autoUpdateFailed(_ lang: UILanguage) -> String {
        lang == .chinese ? "更新失败" : "Update failed"
    }
    static func updateWindowTitle(_ lang: UILanguage) -> String {
        lang == .chinese ? "Pico 更新" : "Pico Update"
    }
    static func updateAutoRestartNote(_ lang: UILanguage) -> String {
        lang == .chinese ? "下载完成后 Pico 会自动重启完成安装。" : "Pico restarts automatically to finish installing."
    }
    static func updateAvailableHeading(_ lang: UILanguage, _ version: String) -> String {
        lang == .chinese ? "Pico \(version) 可更新" : "Pico \(version) Is Available"
    }
    static func updateCurrentLine(_ lang: UILanguage, _ version: String) -> String {
        lang == .chinese ? "你当前使用的是 \(version)" : "You're currently on \(version)"
    }
    static func updateAutoInstallCheckbox(_ lang: UILanguage) -> String {
        lang == .chinese ? "自动下载并安装以后的更新" : "Automatically download and install future updates"
    }
    static func updateNotesEmpty(_ lang: UILanguage) -> String {
        lang == .chinese ? "这个版本没有写更新说明。" : "No notes were provided for this release."
    }
    static func updateSkipButton(_ lang: UILanguage) -> String {
        lang == .chinese ? "跳过此版本" : "Skip This Version"
    }
    static func updateRemindButton(_ lang: UILanguage) -> String {
        lang == .chinese ? "稍后提醒我" : "Remind Me Later"
    }
    static func updateInstallButton(_ lang: UILanguage) -> String {
        lang == .chinese ? "安装更新" : "Install Update"
    }
    static func updateRetryButton(_ lang: UILanguage) -> String {
        lang == .chinese ? "重试" : "Retry"
    }

    // MARK: - Install location

    static func installHealTitle(_ lang: UILanguage) -> String {
        lang == .chinese ? "把 Pico 移到「应用程序」文件夹" : "Move Pico to the Applications folder"
    }
    static func installHealBody(_ lang: UILanguage) -> String {
        lang == .chinese
            ? "Pico 正在从临时位置运行（磁盘映像或下载文件夹），这样每次打开都要在「隐私与安全性」里手动同意，辅助功能授权也会反复失效。\n移到「应用程序」文件夹后，这些授权一次永久有效。"
            : "Pico is running from a temporary location (a disk image or the Downloads folder). In this state macOS asks you to approve it under Privacy & Security on every launch, and the Accessibility grant keeps dropping.\nMove it to the Applications folder once and both approvals stick permanently."
    }
    static func installHealMoveButton(_ lang: UILanguage) -> String {
        lang == .chinese ? "移到应用程序" : "Move to Applications"
    }
    static func installHealLaterButton(_ lang: UILanguage) -> String {
        lang == .chinese ? "暂不" : "Not Now"
    }
    static func installHealMoving(_ lang: UILanguage) -> String {
        lang == .chinese ? "正在移动，稍后自动重启…" : "Moving — restarting automatically…"
    }
    static func installHealFailed(_ lang: UILanguage) -> String {
        lang == .chinese ? "移动失败" : "Move failed"
    }

    // MARK: - History safety

    static func historyClear(_ lang: UILanguage) -> String {
        lang == .chinese ? "清空历史" : "Clear History"
    }
    static func historyClearConfirm(_ lang: UILanguage) -> String {
        lang == .chinese ? "清空全部翻译历史后无法恢复。Keep 中的收藏会保留。" : "Clearing all translation history cannot be undone. Entries in Keep will be preserved."
    }
    static func historyClearAction(_ lang: UILanguage) -> String {
        lang == .chinese ? "全部删除" : "Delete All"
    }
    static func cancelAction(_ lang: UILanguage) -> String {
        lang == .chinese ? "取消" : "Cancel"
    }

    // MARK: - About

    static func productName(_ lang: UILanguage) -> String {
        "Pico"
    }
    static func version(
        _ lang: UILanguage,
        marketing: String? = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    ) -> String {
        let value = marketing ?? ""
        return lang == .chinese ? "版本 \(value)" : "Version \(value)"
    }
    static func checkForUpdates(_ lang: UILanguage) -> String {
        lang == .chinese ? "检查更新" : "Check for Updates"
    }
    static func checkForUpdatesChecking(_ lang: UILanguage) -> String {
        lang == .chinese ? "正在检查…" : "Checking…"
    }
    static func checkForUpdatesUpToDate(_ lang: UILanguage) -> String {
        lang == .chinese ? "已是最新版本" : "You’re up to date"
    }
    static func checkForUpdatesFailed(_ lang: UILanguage) -> String {
        lang == .chinese ? "检查更新失败" : "Couldn’t check for updates"
    }
    static func aboutBody(_ lang: UILanguage) -> String {
        lang == .chinese
            ? "输入或复制文字，在浮窗中查看译文。\n默认使用 macOS 本地翻译。"
            : "See translations as you type or copy text.\nText stays on your Mac by default."
    }
    static func aboutProjectTitle(_ lang: UILanguage) -> String {
        lang == .chinese ? "项目与支持" : "Project & Support"
    }
    static func aboutLicense(_ lang: UILanguage) -> String {
        lang == .chinese ? "MIT 开源许可证" : "MIT License"
    }
    static func aboutProjectRepo(_ lang: UILanguage) -> String {
        lang == .chinese ? "项目仓库" : "Repository"
    }
    static func aboutContactAuthor(_ lang: UILanguage) -> String {
        lang == .chinese ? "联系作者" : "Contact the Author"
    }
    static func aboutSupportAuthor(_ lang: UILanguage) -> String {
        lang == .chinese ? "支持作者" : "Support the Author"
    }
    static func supportSheetDesc(_ lang: UILanguage) -> String {
        lang == .chinese
            ? "喜欢的话，欢迎请作者喝杯茶。"
            : "If you enjoy Pico, feel free to buy the author a cup of tea."
    }
    static func supportSheetQuote(_ lang: UILanguage) -> String {
        lang == .chinese
            ? "愿每一次不经意的对照，\n都悄悄长成你的语感"
            : "May every quiet glance grow into your feel for the language"
    }
    static func supportSheetHint(_ lang: UILanguage) -> String {
        lang == .chinese ? "微信扫一扫 · 胡九思" : "Scan with WeChat · Hu Jiusi"
    }
    static func supportSheetClose(_ lang: UILanguage) -> String {
        lang == .chinese ? "关闭" : "Close"
    }
}
