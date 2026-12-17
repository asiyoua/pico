import AppKit
import SwiftUI
import UniformTypeIdentifiers
@preconcurrency import Translation

// MARK: - Layout primitives

/// A settings row: leading title (with optional subtitle) and a trailing
/// control. Draws a hairline separator under itself unless suppressed for
/// the last row of a group.
struct SettingsRow<Control: View>: View {
    @Environment(\.colorSchemeContrast) private var contrast
    let label: String
    var subtitle: String? = nil
    var divider: Bool = true
    @ViewBuilder var control: () -> Control

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 12)
            control()
        }
        .padding(.horizontal, 16)
        .frame(minHeight: MenuMetrics.height)
        .padding(.vertical, 7)
        .overlay(alignment: .bottom) {
            if divider {
                Divider().opacity(contrast == .increased ? 1 : 0.55).padding(.horizontal, 16)
            }
        }
    }
}

private extension EnvironmentValues {
    @Entry var picoAccent: Color = .accentColor
}

/// Keep uses a light wash of color. Settings groups use the plain system surface.
private struct SettingsSurface: View {
    var accent: Color? = nil
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        shape.fill(Color(nsColor: .controlBackgroundColor))
            .overlay {
                if accent == nil {
                    shape.fill(Color.primary.opacity(scheme == .dark ? 0.055 : 0.03))
                } else if let accent, !reduceTransparency {
                    shape.fill(LinearGradient(
                        colors: [accent.opacity(scheme == .dark ? 0.12 : 0.055), .clear],
                        startPoint: .topLeading, endPoint: UnitPoint(x: 0.65, y: 0.5)))
                }
            }
            .overlay {
                if contrast == .increased || accent != nil {
                    shape.strokeBorder(Color.primary.opacity(contrast == .increased ? 0.38 : scheme == .dark ? 0.16 : 0.10))
                }
            }
            .allowsHitTesting(false)
    }
}

private struct SectionTitle: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.body.weight(.semibold))
            .accessibilityAddTraits(.isHeader)
    }
}

struct SettingsGroup<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            SectionTitle(title: title)
            VStack(alignment: .leading, spacing: 0) {
                content()
            }
            .background { SettingsSurface() }
        }
    }
}

/// The full row opens details, including from the keyboard.
struct SettingsDisclosure<Content: View>: View {
    let title: String
    let detail: String
    @Binding var isExpanded: Bool
    @ViewBuilder var content: () -> Content

    var body: some View {
        Button {
            isExpanded.toggle()
        } label: {
            HStack(spacing: 8) {
                Text(title)
                Spacer()
                Text(detail).foregroundStyle(.secondary)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isExpanded ? .isSelected : [])
        if isExpanded { content() }
    }
}

struct TipRow: View {
    let title: String
    let detail: String
    var divider: Bool = true

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(title).fixedSize()
            Spacer(minLength: 0)
            Text(detail)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) {
            if divider { Divider().padding(.horizontal, 16) }
        }
        .accessibilityElement(children: .combine)
    }
}

private enum MenuMetrics {
    static let height: CGFloat = 26
    static let minimumWidth: CGFloat = 54
    static let indicatorWidth: CGFloat = 20
}

/// Only the indicator has a background. The entire label stays clickable.
struct SettingsMenuLabel: View {
    let title: String
    var symbol: String? = nil
    var swatch: Color? = nil
    var matchingTitle: String? = nil

    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.appearsActive) private var active
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false

    var body: some View {
        let tint = contrast == .increased ? 0.22 : (scheme == .dark ? 0.12 : 0.065)
        HStack(spacing: 11) {
            HStack(spacing: 5) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 12))
                        .accessibilityHidden(true)
                }
                if let swatch {
                    Circle().fill(swatch).frame(width: 10, height: 10).accessibilityHidden(true)
                }
                ZStack(alignment: .trailing) {
                    // The two language menus share the wider of their current titles.
                    if let matchingTitle {
                        Text(verbatim: matchingTitle).hidden().accessibilityHidden(true)
                    }
                    Text(verbatim: title)
                }
                .lineLimit(1)
            }
            Image(systemName: symbol == nil ? "chevron.up.chevron.down" : "chevron.down")
                .font(.system(size: 9, weight: .semibold))
                .frame(width: MenuMetrics.indicatorWidth, height: MenuMetrics.indicatorWidth)
                .background(Color.primary.opacity(tint + (active && enabled && hovering ? 0.06 : 0)), in: Circle())
                .accessibilityHidden(true)
        }
        .font(.system(size: 12.5))
        .frame(minWidth: MenuMetrics.minimumWidth, alignment: .trailing)
        .frame(height: MenuMetrics.height)
        .contentShape(Rectangle())
        .opacity(active ? 1 : 0.75)
        .onHover { hovering = $0 }
    }
}

/// Keep native menu tracking, keyboard navigation and selection marks.
/// The closed control has the same metrics for actions and single/multiple choices.
private struct SettingsMenu<Content: View>: View {
    let title: String
    var symbol: String? = nil
    var swatch: Color? = nil
    var matchingTitle: String? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        Menu {
            content()
        } label: {
            SettingsMenuLabel(title: title, symbol: symbol, swatch: swatch, matchingTitle: matchingTitle)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .controlSize(.regular)
        .fixedSize()
    }
}

private struct TrailingPicker<Selection: Hashable, Options: View>: View {
    let name: String
    let value: String
    var swatch: Color? = nil
    var matchingTitle: String? = nil
    @Binding var selection: Selection
    @ViewBuilder var content: () -> Options

    var body: some View {
        SettingsMenu(title: value, swatch: swatch, matchingTitle: matchingTitle) {
            Picker(name, selection: $selection) { content() }
                .labelsHidden()
                .pickerStyle(.inline)
        }
        .accessibilityLabel(name)
        .accessibilityValue(value)
    }
}

struct ExcludedAppRow: View {
    let bundleID: String
    let language: UILanguage
    let remove: () -> Void
    private var appURL: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }

    var body: some View {
        HStack(spacing: 10) {
            if let appURL {
                Image(nsImage: NSWorkspace.shared.icon(forFile: appURL.path))
                    .resizable()
                    .frame(width: 24, height: 24)
            } else {
                Image(systemName: "app")
                    .frame(width: 24, height: 24)
                    .foregroundStyle(.secondary)
            }
            Text(appURL.map { FileManager.default.displayName(atPath: $0.path) } ?? L10n.unknownApp(language))
            Spacer()
            Button(action: remove) {
                Image(systemName: "minus")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 18, height: 18)
                    .background(Circle().fill(Color.secondary.opacity(0.18)))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}

struct ShortcutRecorderButton: View {
    let language: UILanguage
    let shortcut: ReplaceShortcut
    let isAssigned: (ReplaceShortcut) -> Bool
    let onCommit: (ReplaceShortcut) -> Void
    @State private var showConflict = false
    @State private var recording = false

    var body: some View {
        Button(recording ? L10n.shortcutRecording(language) : shortcut.displayString) {
            recording = true
        }
        .controlSize(.regular)
        .alert(L10n.shortcutUnavailable(language), isPresented: $showConflict) {}
        .background {
            ShortcutKeyMonitor(isActive: $recording) { event in
                if UInt32(event.keyCode) == ReplaceShortcut.escapeKeyCode {
                    recording = false
                    return
                }
                if let recorded = ReplaceShortcut.from(event: event) {
                    recording = false
                    guard recorded != shortcut else { return }
                    guard !isAssigned(recorded), GlobalHotKey.shared.canRegister(recorded) else {
                        showConflict = true
                        return
                    }
                    onCommit(recorded)
                }
            }
        }
    }
}

private struct ShortcutKeyMonitor: NSViewRepresentable {
    @Binding var isActive: Bool
    var onKeyDown: (NSEvent) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        context.coordinator.install()
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.isActive = isActive
        context.coordinator.onKeyDown = onKeyDown
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.remove()
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var isActive = false
        var onKeyDown: ((NSEvent) -> Void)?
        private var monitor: Any?

        func install() {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, self.isActive else { return event }
                self.onKeyDown?(event)
                return nil
            }
        }

        func remove() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }
}

private struct ModelOrderDropDelegate: DropDelegate {
    let targetID: UUID
    @Binding var models: [LLMModelConfiguration]
    @Binding var draggedID: UUID?

    func dropEntered(info: DropInfo) {
        guard let draggedID, draggedID != targetID,
            let from = models.firstIndex(where: { $0.id == draggedID }),
            let to = models.firstIndex(where: { $0.id == targetID })
        else { return }
        withAnimation(.snappy) {
            models.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        draggedID = nil
        return true
    }
}

/// Editable row for one provider in the user-defined fail-over order.
struct LLMModelEditor: View {
    @State private var draft: LLMModelConfiguration
    @State private var isExpanded = false
    let language: UILanguage
    let save: (LLMModelConfiguration) -> Void
    let remove: () -> Void

    init(
        model: LLMModelConfiguration,
        language: UILanguage,
        save: @escaping (LLMModelConfiguration) -> Void,
        remove: @escaping () -> Void
    ) {
        var initialDraft = model
        if initialDraft.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            initialDraft.systemPrompt = LLMTranslationPrompt.defaultSystemPrompt
        }
        _draft = State(initialValue: initialDraft)
        self.language = language
        self.save = save
        self.remove = remove
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(.snappy) { isExpanded.toggle() }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "line.3.horizontal")
                        .foregroundStyle(.tertiary)
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 10)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(draft.name.isEmpty ? L10n.modelPlaceholder(language) : draft.name)
                            .font(.subheadline.weight(.semibold))
                        if !draft.model.isEmpty {
                            Text(draft.model)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Circle()
                        .fill(draft.enabled ? Color.green : Color.secondary.opacity(0.35))
                        .frame(width: 8, height: 8)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(draft.name.isEmpty ? L10n.modelPlaceholder(language) : draft.name)

            if isExpanded {
                Divider()
                VStack(alignment: .leading, spacing: 10) {
                    LabeledField(label: L10n.modelName(language)) {
                        TextField(L10n.modelPlaceholder(language), text: $draft.name).textFieldStyle(.roundedBorder)
                    }
                    LabeledField(label: L10n.provider(language)) {
                        TrailingPicker(
                            name: L10n.provider(language), value: L10n.providerName(draft.provider, language),
                            selection: Binding(
                                get: { draft.provider },
                                set: { draft.selectProvider($0) }
                            )) {
                            ForEach(LLMProvider.allCases) { provider in
                                Text(L10n.providerName(provider, language)).tag(provider)
                            }
                        }
                    }
                    LabeledField(label: L10n.endpointURL(language)) {
                        TextField(L10n.urlPlaceholder(language), text: $draft.baseURL).textFieldStyle(.roundedBorder)
                    }
                    LabeledField(label: L10n.apiKey(language)) {
                        SecureField("", text: $draft.apiKey).textFieldStyle(.roundedBorder)
                    }
                    LabeledField(label: L10n.modelID(language)) {
                        TextField(L10n.modelIDPlaceholder(language), text: $draft.model).textFieldStyle(.roundedBorder)
                    }
                    LabeledField(label: L10n.thinkingMode(language)) {
                        Picker("", selection: $draft.thinking) {
                            ForEach(LLMThinkingMode.allCases) { mode in
                                Text(thinkingName(mode)).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                    LabeledField(label: L10n.prompt(language)) {
                        VStack(alignment: .leading, spacing: 6) {
                            TextEditor(text: $draft.systemPrompt)
                                .frame(minHeight: 110)
                                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.secondary.opacity(0.25)))
                            HStack {
                                Text(L10n.promptHint(language))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button(L10n.restoreDefaultPrompt(language)) {
                                    draft.systemPrompt = LLMTranslationPrompt.defaultSystemPrompt
                                }
                                .controlSize(.small)
                            }
                        }
                    }
                    HStack {
                        Toggle(L10n.modelEnabled(language), isOn: $draft.enabled).toggleStyle(.checkbox)
                        Spacer()
                        Button(L10n.removeModel(language), role: .destructive, action: remove)
                    }
                }
                .padding(.top, 2)
            }
        }
        .onChange(of: draft) { _, updated in save(updated) }
    }

    private func thinkingName(_ mode: LLMThinkingMode) -> String {
        switch mode {
        case .automatic: return L10n.thinkingAutomatic(language)
        case .nonThinking: return L10n.thinkingOff(language)
        case .thinking: return L10n.thinkingOn(language)
        }
    }
}

/// Label-over-field stack used inside expanded model editors.
struct LabeledField<Field: View>: View {
    let label: String
    @ViewBuilder var field: () -> Field

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            field()
        }
    }
}

struct LanguageResourceRow: View {
    let language: UILanguage
    let sourceLanguage: Language
    let targetLanguage: Language

    private enum PackState {
        case checking, installed, unsupported, available, downloading, failed
    }

    @State private var packState: PackState = .checking
    @State private var progressText = ""
    @State private var configuration: TranslationSession.Configuration
    @State private var requested = false

    init(language: UILanguage, sourceLanguage: Language, targetLanguage: Language) {
        self.language = language
        self.sourceLanguage = sourceLanguage
        self.targetLanguage = targetLanguage
        _configuration = State(
            initialValue: TranslationSession.Configuration(source: sourceLanguage.locale, target: targetLanguage.locale))
    }

    var body: some View {
        Group {
            switch packState {
            case .checking:
                Text(L10n.languagesChecking(language))
                    .foregroundStyle(.secondary)
            case .installed:
                Text(L10n.languagesReady(sourceLanguage, targetLanguage, language))
                    .foregroundStyle(.secondary)
            case .unsupported:
                Text(L10n.languagesUnsupported(sourceLanguage, targetLanguage, language))
                    .foregroundStyle(.secondary)
            case .available:
                Button(L10n.downloadLanguage(language)) {
                    startDownload()
                }
            case .downloading:
                Text(progressText)
                    .foregroundStyle(.secondary)
            case .failed:
                VStack(alignment: .leading, spacing: 6) {
                    Text(progressText)
                        .foregroundStyle(.secondary)
                    Button(L10n.downloadLanguage(language)) { startDownload() }
                }
            }
        }
        .task(id: "\(sourceLanguage.rawValue)-\(targetLanguage.rawValue)") {
            requested = false
            configuration = TranslationSession.Configuration(source: sourceLanguage.locale, target: targetLanguage.locale)
            await refreshAvailability()
        }
        .translationTask(configuration) { session in
            guard requested else { return }
            do {
                try await session.prepareTranslation()
                progressText = L10n.languagesDownloading(language)
                let availability = LanguageAvailability()
                for _ in 0..<120 {
                    let state = await availability.status(from: sourceLanguage.locale, to: targetLanguage.locale)
                    if state == .installed {
                        packState = .installed
                        return
                    }
                    if state == .unsupported {
                        packState = .unsupported
                        return
                    }
                    try await Task.sleep(for: .seconds(1))
                }
                progressText = L10n.languagesStillDownloading(sourceLanguage, targetLanguage, language)
                packState = .failed
            } catch {
                progressText = L10n.languagesDownloadFailed(language)
                packState = .failed
            }
        }
    }

    private func startDownload() {
        requested = true
        packState = .downloading
        progressText = L10n.languagesPreparing(language)
        configuration.invalidate()
    }

    private func refreshAvailability() async {
        let state = await LanguageAvailability().status(from: sourceLanguage.locale, to: targetLanguage.locale)
        switch state {
        case .installed: packState = .installed
        case .unsupported: packState = .unsupported
        default: packState = .available
        }
    }
}

struct OverlayPositionPicker: View {
    @Binding var selection: OverlayPosition
    let language: UILanguage

    var body: some View {
        HStack(spacing: 12) {
            ForEach(OverlayPosition.allCases, id: \.self) { position in
                Button {
                    selection = position
                } label: {
                    VStack(spacing: 6) {
                        OverlayPositionThumbnail(position: position, isSelected: selection == position)
                        Text(position.displayName(for: language))
                            .font(.caption)
                            .foregroundStyle(selection == position ? .primary : .secondary)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct OverlayPositionThumbnail: View {
    @Environment(\.picoAccent) private var accent
    let position: OverlayPosition
    let isSelected: Bool

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(Color.secondary.opacity(0.08))
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .stroke(isSelected ? accent : Color.secondary.opacity(0.45), lineWidth: isSelected ? 2 : 1)
            GeometryReader { geo in
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(isSelected ? accent : Color.primary.opacity(0.55))
                    .frame(width: geo.size.width * 0.36, height: 5)
                    .position(indicatorCenter(in: geo.size))
            }
            .padding(1)
        }
        .frame(width: 64, height: 40)
    }

    private func indicatorCenter(in size: CGSize) -> CGPoint {
        let inset: CGFloat = 8
        switch position {
        case .topRight:
            return CGPoint(x: size.width - inset - size.width * 0.18, y: inset + 2.5)
        case .bottomCenter:
            return CGPoint(x: size.width / 2, y: size.height - inset - 2.5)
        case .bottomRight:
            return CGPoint(x: size.width - inset - size.width * 0.18, y: size.height - inset - 2.5)
        }
    }
}

// MARK: - Keep

/// Compare the two heights at the actual column width. A short quotation
/// stays complete, even when its language uses many characters per line.
struct KeptText: View {
    /// Keep the original unchanged for expansion and copying. Blank lines
    /// between paragraphs would otherwise consume most of a small preview.
    static func preview(_ text: String) -> String {
        text.replacingOccurrences(of: #"\n(?:[ \t\r]*\n)+"#, with: "\n", options: .regularExpression)
    }

    let text: String
    let lines: Int
    let expanded: Bool
    @Binding var overflows: Bool

    var body: some View {
        LimitedText(
            content: Text(verbatim: expanded ? text : Self.preview(text)),
            original: Text(verbatim: text), lines: lines, expanded: expanded, overflows: $overflows)
    }
}

/// Use identical fonts and line breaks for display and overflow measurement.
private struct LimitedText: View {
    let content: Text
    var original: Text? = nil
    let lines: Int
    var expanded = false
    var isPartial = false
    @Binding var overflows: Bool
    @State private var naturalHeight: CGFloat = 0
    @State private var visibleHeight: CGFloat = 0

    var body: some View {
        content
            .lineLimit(expanded ? nil : lines)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { visibleHeight = $0 }
            .background(alignment: .topLeading) {
                if !expanded {
                    // One extra line detects overflow without laying out a long document.
                    (original ?? content)
                        .lineLimit(lines + 1)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .hidden()
                        .accessibilityHidden(true)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { naturalHeight = $0 }
                }
            }
            .onChange(of: visibleHeight) { _, _ in updateOverflow() }
            .onChange(of: naturalHeight) { _, _ in updateOverflow() }
            .onChange(of: expanded) { _, _ in updateOverflow() }
    }

    private func updateOverflow() {
        guard !expanded, visibleHeight > 0 else { return }
        overflows = isPartial || naturalHeight > visibleHeight + 1
    }
}

private struct ExpandTextButton: View {
    let language: UILanguage
    @Binding var expanded: Bool

    var body: some View {
        Button { expanded.toggle() } label: {
            HStack(spacing: 4) {
                Text(expanded ? L10n.collapseText(language) : L10n.expandText(language))
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
            }
        }
        .buttonStyle(.plain)
        .font(.callout.weight(.medium))
    }
}

struct KeptSentenceCard: View {
    let entry: KeptSentence
    let language: UILanguage
    let theme: OverlayTheme
    let copy: (String) -> Void
    let remove: () -> Void

    @State private var translationOverflows = false
    @State private var originalOverflows = false
    @State private var expanded = false
    @State private var copied = false

    private var accent: Color { theme.accentColor }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            KeptText(text: entry.translatedText, lines: 4, expanded: expanded, overflows: $translationOverflows)
                .font(.system(size: 15))
                .lineSpacing(3)
            KeptText(text: entry.sourceText, lines: 2, expanded: expanded, overflows: $originalOverflows)
                .font(.body)
                .lineSpacing(2)
                .foregroundStyle(.secondary)
            if expanded || translationOverflows || originalOverflows {
                ExpandTextButton(language: language, expanded: $expanded)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 14)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { SettingsSurface(accent: accent) }
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(1.3))
            if !Task.isCancelled { copied = false }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "bookmark.fill")
                .foregroundStyle(accent)
                .font(.system(size: 13, weight: .medium))
                .accessibilityHidden(true)
            Text(L10n.languagePair(entry.sourceLanguage, entry.targetLanguage, language))
                .font(.callout.weight(.medium))
            Text("·")
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            Text(entry.createdAt.formatted(.dateTime.year().month().day()
                .locale(Locale(identifier: language == .chinese ? "zh_CN" : "en_US"))))
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Button {
                copy(entry.translatedText)
                copied = true
            } label: {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .frame(width: MenuMetrics.height, height: MenuMetrics.height)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(copied ? accent : .secondary)
            .help(copied ? L10n.copied(language) : L10n.copyTranslation(language))
            .accessibilityLabel(copied ? L10n.copied(language) : L10n.copyTranslation(language))
            Menu {
                Button(L10n.copyOriginal(language)) { copy(entry.sourceText) }
                Divider()
                Button(L10n.keptRemove(language), role: .destructive, action: remove)
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: MenuMetrics.height, height: MenuMetrics.height)
                    .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .controlSize(.regular)
            .fixedSize()
            .help(L10n.keptOptions(language))
            .accessibilityLabel(L10n.keptOptions(language))
        }
    }
}

// MARK: - Settings view

/// Use the desktop behind the window as the source of the sidebar material.
/// The content pane keeps its own opaque background for reading.
struct SettingsSidebarMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    // AppKit handles desktop blur, inactive appearance and Reduce Transparency.
    // Lowering the view's alpha would also expose the unblurred window behind it.
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

struct SettingsView: View {
    enum Page: String, CaseIterable, Identifiable {
        case translation, overlay, kept, history, general, about

        static let main: [Page] = [.translation, .overlay, .kept, .history, .general]

        var id: String { rawValue }

        var systemImage: String {
            switch self {
            case .general: return "gearshape"
            case .translation: return "character.bubble"
            case .overlay: return "photo.on.rectangle"
            case .kept: return "bookmark.fill"
            case .history: return "clock"
            case .about: return "info.circle"
            }
        }

        // Chip gradient in the style of macOS System Settings icons.
        func chipColors(theme: OverlayTheme) -> [Color] {
            switch self {
            case .general: return [Color(red: 0.64, green: 0.66, blue: 0.69), Color(red: 0.42, green: 0.45, blue: 0.49)]
            case .translation: return [Color(red: 0.36, green: 0.66, blue: 0.96), Color(red: 0.12, green: 0.44, blue: 0.89)]
            case .overlay: return [Color(red: 0.67, green: 0.56, blue: 0.95), Color(red: 0.45, green: 0.31, blue: 0.81)]
            case .kept: return [theme.accentColor.opacity(0.78), theme.accentColor]
            case .history: return [Color(red: 0.97, green: 0.70, blue: 0.30), Color(red: 0.89, green: 0.52, blue: 0.11)]
            case .about: return [Color(red: 0.39, green: 0.78, blue: 0.47), Color(red: 0.18, green: 0.62, blue: 0.32)]
            }
        }

        func title(_ lang: UILanguage) -> String {
            switch self {
            case .general: return L10n.tabGeneral(lang)
            case .translation: return L10n.tabTranslation(lang)
            case .overlay: return L10n.tabOverlay(lang)
            case .kept: return L10n.tabKept(lang)
            case .history: return L10n.tabHistory(lang)
            case .about: return L10n.tabAbout(lang)
            }
        }
    }

    @ObservedObject var state: AppState
    @ObservedObject private var settings: SettingsStore
    @ObservedObject private var history: TranslationHistoryController
    @ObservedObject private var kept: KeptSentenceController
    @Environment(\.appearsActive) private var appearsActive
    @State private var showTerms = false
    @State private var showModels = false
    @State private var showExcludedApps = false
    @State private var draggedModelID: UUID?
    @State private var discoveredModels: [DiscoveredLocalModel] = []
    @State private var localModelProbe: LocalModelProbeState = .idle
    @State private var localModelProbeNonce = 0
    @State private var historyExportMessage: String?
    @State private var finding = false
    @State private var query = ""
    @FocusState private var searchFocused: Bool
    @State private var matches: [TranslationHistoryEntry] = []
    @State private var matchedQuery = ""
    @State private var searchError: String?
    @State private var batch: HistorySelection?
    @State private var confirmingBatch = false
    @State private var deleting: TranslationHistoryEntry?
    @State private var showingClearHistoryConfirmation = false
    @State private var protectedTermsImportError: String?

    init(state: AppState) {
        self.state = state
        self._settings = ObservedObject(wrappedValue: state.settings)
        self._history = ObservedObject(wrappedValue: state.history)
        self._kept = ObservedObject(wrappedValue: state.kept)
    }

    private var lang: UILanguage { settings.uiLanguage }
    private var selectedPage: Page { state.settingsPage }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
                .background(Color(nsColor: .controlBackgroundColor))
                .ignoresSafeArea()
            contentArea
        }
        .frame(minWidth: 820, idealWidth: 900, minHeight: 560, idealHeight: 680)
        .environment(\.picoAccent, settings.overlayTheme.accentColor)
        .onAppear { state.updateSettingsWindowTitle() }
        .onChange(of: settings.uiLanguage) { _, _ in state.updateSettingsWindowTitle() }
        .task(id: localModelProbeToken) { await probeLocalModels() }
    }

    private var localModelProbeToken: String {
        "\(selectedPage.rawValue)#\(settings.translationBackend.rawValue)#\(showModels)#\(localModelProbeNonce)"
    }

    private func probeLocalModels() async {
        guard selectedPage == .translation, showModels, settings.translationBackend != .local else {
            discoveredModels = []
            localModelProbe = .idle
            return
        }
        localModelProbe = .running
        let found = await LocalModelDiscovery.live().discover()
        guard !Task.isCancelled else { return }
        discoveredModels = found
        localModelProbe = .finished
    }

    // MARK: Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Page.main) { page in
                if page == .kept || page == .general {
                    Divider().padding(.vertical, 7).padding(.horizontal, 8)
                }
                sidebarButton(page)
            }
            Spacer()
            sidebarButton(.about)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 12)
        .frame(width: 200)
        .background {
            SettingsSidebarMaterial()
                .allowsHitTesting(false)
                .ignoresSafeArea()
        }
    }

    private func sidebarButton(_ page: Page) -> some View {
        let selected = selectedPage == page
        let emphasized = selected && appearsActive
        let fill = appearsActive ? NSColor.selectedContentBackgroundColor : .unemphasizedSelectedContentBackgroundColor
        let icon = LinearGradient(
            colors: page.chipColors(theme: settings.overlayTheme),
            startPoint: .topLeading, endPoint: .bottomTrailing)
        return Button {
            state.settingsPage = page
        } label: {
            HStack(spacing: 10) {
                Image(systemName: page.systemImage)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(icon, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .saturation(appearsActive ? 1 : 0.72)
                    .opacity(appearsActive ? 1 : 0.8)
                    .accessibilityHidden(true)
                Text(page.title(lang))
                    .font(.body.weight(selected ? .medium : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.92)
                Spacer(minLength: 0)
                if page == .about {
                    Text("v\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                        .font(.caption)
                        .foregroundStyle(emphasized ? Color.white.opacity(0.9) : Color.secondary)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 36)
            .foregroundStyle(emphasized ? Color.white : Color.primary)
            .background(selected ? Color(nsColor: fill) : .clear,
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Content

    private var contentArea: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(selectedPage.title(lang))
                    .font(.title2.bold())
                    .fixedSize()
                    .accessibilityAddTraits(.isHeader)
                if selectedPage == .kept, !kept.entries.isEmpty {
                    Text(L10n.keptCount(kept.entries.count, lang))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                if (selectedPage == .history || selectedPage == .kept) && batch == nil {
                    Button {
                        finding = true
                        searchFocused = true
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.secondary)
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut("f", modifiers: .command)
                    .help(L10n.findText(lang) + "  ⌘F")
                    .accessibilityLabel(L10n.findText(lang))
                }
                Spacer()
                if selectedPage == .history {
                    if let batch {
                        batchControls(batch)
                    } else {
                        historyControls
                    }
                } else if selectedPage == .overlay {
                    Button(L10n.previewOverlay(lang)) { state.showOverlayTest() }
                        .buttonStyle(.bordered)
                } else if selectedPage == .translation {
                    Toggle(L10n.translationSwitch(lang), isOn: Binding(
                        get: { state.enabled }, set: { _ in state.toggle() }))
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
            }
            .padding(.horizontal, 24)
            .frame(height: 28)
            .padding(.top, 18)
            .padding(.bottom, selectedPage == .history ? 6 : 12)

            if finding && batch == nil && (selectedPage == .history || selectedPage == .kept) {
                HStack {
                    TextField(L10n.findText(lang), text: $query)
                        .textFieldStyle(.roundedBorder)
                        .focused($searchFocused)
                        .onAppear { searchFocused = true }
                        .onExitCommand { closeSearch() }
                    Button(L10n.cancelAction(lang)) { closeSearch() }.buttonStyle(.plain)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 6)
            }
            ScrollView {
                pageContent
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24)
                    .padding(.top, 4)
                    .padding(.bottom, 24)
            }
            .id(selectedPage)
            .onChange(of: selectedPage) { batch = nil; closeSearch() }
            .onChange(of: state.findRequest) {
                guard batch == nil else { return }
                finding = true
                searchFocused = true
            }
        }
        .background(Color(nsColor: .controlBackgroundColor))
    }

    @ViewBuilder
    private var pageContent: some View {
        switch selectedPage {
        case .general: generalPage
        case .translation: translationPage
        case .overlay: overlayPage
        case .kept: keptPage
        case .history: historyPage
        case .about:
            AboutView(settings: settings, autoUpdater: state.autoUpdater, generateReport: state.generateDiagnosticsReport)
        }
    }

    private func smallToggle(_ binding: Binding<Bool>) -> some View {
        Toggle("", isOn: binding)
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
    }

    // MARK: General

    private var generalPage: some View {
        VStack(alignment: .leading, spacing: 16) {
            SettingsGroup(title: L10n.groupLaunchTitle(lang)) {
                SettingsRow(label: L10n.launchAtLogin(lang)) {
                    smallToggle($settings.launchAtLogin)
                }
                SettingsRow(label: L10n.interfaceLanguage(lang)) {
                    TrailingPicker(
                        name: L10n.interfaceLanguage(lang), value: settings.uiLanguage.pickerLabel,
                        selection: $settings.uiLanguage) {
                        ForEach(UILanguage.allCases) { language in
                            Text(language.pickerLabel).tag(language)
                        }
                    }
                }
                SettingsRow(label: L10n.pauseShortcut(lang), divider: false) {
                    ShortcutRecorderButton(
                        language: lang,
                        shortcut: settings.pauseShortcut,
                        isAssigned: settings.shortcutIsAssigned,
                        onCommit: { state.setPauseShortcut($0) })
                }
            }
            SettingsGroup(title: L10n.groupLanguageTitle(lang)) {
                SettingsRow(label: L10n.accessibility(lang)) {
                    if state.permissionGranted {
                        Text(L10n.permissionGranted(lang))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        Button(L10n.openSystemSettings(lang)) { state.requestPermission() }
                    }
                }
                SettingsDisclosure(
                    title: L10n.groupExcludedAppsTitle(lang),
                    detail: String(settings.excludedBundleIDs.count),
                    isExpanded: $showExcludedApps
                ) {
                    Text(L10n.privacyExplanation(lang))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 6)
                    ForEach(Array(state.settings.excludedBundleIDs).sorted(), id: \.self) { bundleID in
                        ExcludedAppRow(bundleID: bundleID, language: lang) {
                            state.settings.excludedBundleIDs.remove(bundleID)
                            state.input.excludedBundleIDs = state.settings.excludedBundleIDs
                            state.monitor.excludedBundleIDs = state.settings.excludedBundleIDs
                        }
                    }
                    SettingsRow(label: "", divider: false) {
                        Button(L10n.addApplication(lang)) { AddExcludedAppView.openPanel(state: state) }
                            .controlSize(.small)
                    }
                }
            }
        }
    }

    // MARK: Translation

    private var translationPage: some View {
        VStack(alignment: .leading, spacing: 16) {
            clipboardSettings
            inputSettings
            languageSettings
            translationActions
        }
    }

    private var clipboardSettings: some View {
        SettingsGroup(title: L10n.clipboardGroup(lang)) {
            SettingsRow(
                label: L10n.clipboardTranslate(lang),
                subtitle: settings.clipboardTranslationEnabled ? L10n.clipboardHint(settings.clipboardTriggerMode, lang) : nil,
                divider: settings.clipboardTranslationEnabled
            ) {
                smallToggle($settings.clipboardTranslationEnabled)
                    .accessibilityLabel(L10n.clipboardTranslate(lang))
            }
            if settings.clipboardTranslationEnabled {
                // 触发方式选择器必须常显：默认是快捷键模式，
                // 若只在自动监听模式下渲染，新用户没有入口切过去。
                SettingsRow(label: L10n.clipboardTrigger(lang), divider: settings.clipboardTriggerMode == .hotkey) {
                    TrailingPicker(
                        name: L10n.clipboardTrigger(lang), value: settings.clipboardTriggerMode.displayName(for: lang),
                        selection: $settings.clipboardTriggerMode) {
                        ForEach(ClipboardTriggerMode.allCases, id: \.self) { mode in
                            Text(mode.displayName(for: lang)).tag(mode)
                        }
                    }
                }
                if settings.clipboardTriggerMode == .hotkey {
                    SettingsRow(label: L10n.clipboardShortcut(lang), divider: false) {
                        ShortcutRecorderButton(
                            language: lang,
                            shortcut: settings.clipboardShortcut,
                            isAssigned: settings.shortcutIsAssigned,
                            onCommit: { settings.clipboardShortcut = $0 })
                    }
                }
            }
        }
    }

    private var inputSettings: some View {
        SettingsGroup(title: L10n.groupLiveInputTitle(lang)) {
            SettingsRow(label: L10n.translationTiming(lang), divider: settings.translationTiming != .completeSentence) {
                TrailingPicker(
                    name: L10n.translationTiming(lang), value: settings.translationTiming.displayName(for: lang),
                    selection: Binding(
                        get: { settings.translationTiming },
                        set: { state.setTranslationTiming($0) })) {
                    ForEach(TranslationTiming.allCases, id: \.self) { mode in
                        Text(mode.displayName(for: lang)).tag(mode)
                    }
                }
            }
            switch settings.translationTiming {
            case .pause:
                SettingsRow(label: L10n.translationSpeed(lang), divider: false) {
                    TrailingPicker(
                        name: L10n.translationSpeed(lang), value: L10n.speedName(settings.translationSpeed, lang),
                        selection: Binding(
                            get: { state.settings.translationSpeed },
                            set: {
                                state.settings.translationSpeed = $0
                                state.input.delayMilliseconds = $0
                            })) {
                        ForEach(TranslationSpeed.allCases, id: \.rawValue) { speed in
                            Text(L10n.speedName(speed.rawValue, lang)).tag(speed.rawValue)
                        }
                    }
                }
            case .shortcut:
                SettingsRow(label: L10n.translateShortcut(lang), divider: false) {
                    ShortcutRecorderButton(
                        language: lang,
                        shortcut: settings.translateShortcut,
                        isAssigned: settings.shortcutIsAssigned,
                        onCommit: { state.setTranslateShortcut($0) })
                }
            case .completeSentence:
                EmptyView()
            }
        }
    }

    private var languageSettings: some View {
        SettingsGroup(title: L10n.groupEngineTitle(lang)) {
            SettingsRow(label: L10n.groupLanguagesTitle(lang)) {
                HStack(spacing: 8) {
                    TrailingPicker(
                        name: L10n.sourceLanguage(lang), value: languageName(settings.sourceLanguage),
                        matchingTitle: languageName(settings.targetLanguage),
                        selection: Binding(
                            get: { settings.sourceLanguage },
                            set: { source in
                                let previous = settings.sourceLanguage
                                settings.sourceLanguage = source
                                if settings.targetLanguage == source { settings.targetLanguage = previous }
                            })) {
                        ForEach(Language.allCases) { language in
                            Text(languageName(language)).tag(language)
                        }
                    }
                    Image(systemName: "arrow.right").foregroundStyle(.secondary).accessibilityHidden(true)
                    TrailingPicker(
                        name: L10n.targetLanguage(lang), value: languageName(settings.targetLanguage),
                        matchingTitle: languageName(settings.sourceLanguage),
                        selection: $settings.targetLanguage) {
                        ForEach(Language.allCases.filter { $0 != settings.sourceLanguage }) { language in
                            Text(languageName(language)).tag(language)
                        }
                    }
                }
            }
            SettingsRow(
                label: L10n.translationBackend(lang),
                subtitle: settings.translationBackend == .local ? nil : L10n.llmTranslationPrivacy(lang)
            ) {
                TrailingPicker(
                    name: L10n.translationBackend(lang), value: settings.translationBackend.displayName(for: lang),
                    selection: $settings.translationBackend) {
                    ForEach(TranslationBackend.allCases) { backend in
                        Text(backend.displayName(for: lang)).tag(backend)
                    }
                }
            }
            if settings.translationBackend == .local {
                SettingsRow(label: L10n.languageResources(lang)) {
                    LanguageResourceRow(
                        language: lang,
                        sourceLanguage: settings.sourceLanguage,
                        targetLanguage: settings.targetLanguage)
                }
            } else {
                SettingsDisclosure(
                    title: L10n.modelSettings(lang),
                    detail: settings.llmModels.isEmpty ? L10n.addModel(lang) : String(settings.llmModels.count),
                    isExpanded: $showModels
                ) {
                    VStack(alignment: .leading, spacing: 10) { modelSettingsSection }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 12)
                }
                Divider().padding(.leading, 16)
            }
            SettingsDisclosure(
                title: L10n.protectedTerms(lang),
                detail: L10n.termCount(ProtectedTermList.parse(settings.protectedTermsText).count, lang),
                isExpanded: $showTerms
            ) {
                termEditor
            }
        }
        .onChange(of: settings.translationBackend, initial: true) { _, backend in
            if backend != .local && settings.llmModels.isEmpty { showModels = true }
        }
    }

    private var termEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextEditor(text: $settings.protectedTermsText)
                .font(.body.monospaced())
                .frame(height: 132)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.25)))
            HStack {
                Text(L10n.protectedTermsHint(lang))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(L10n.importProtectedTerms(lang)) { importProtectedTerms() }
                    .controlSize(.small)
            }
            if let protectedTermsImportError {
                Text(protectedTermsImportError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }

    private var translationActions: some View {
        SettingsGroup(title: L10n.groupActions(lang)) {
            SettingsRow(label: L10n.copyTranslation(lang)) {
                if settings.copyTranslation {
                    ShortcutRecorderButton(
                        language: lang,
                        shortcut: settings.copyShortcut,
                        isAssigned: settings.shortcutIsAssigned,
                        onCommit: { state.setCopyShortcut($0) })
                        .accessibilityLabel(L10n.copyShortcut(lang))
                }
                smallToggle(Binding(
                    get: { settings.copyTranslation },
                    set: { state.setCopyTranslation($0) }))
                    .accessibilityLabel(L10n.copyTranslation(lang))
            }
            SettingsRow(label: L10n.replaceOriginal(lang)) {
                if settings.replaceOriginal {
                    ShortcutRecorderButton(
                        language: lang,
                        shortcut: settings.replaceShortcut,
                        isAssigned: settings.shortcutIsAssigned,
                        onCommit: { state.setReplaceShortcut($0) })
                        .accessibilityLabel(L10n.replaceShortcut(lang))
                }
                smallToggle(Binding(
                    get: { settings.replaceOriginal },
                    set: { state.setReplaceOriginal($0) }))
                    .accessibilityLabel(L10n.replaceOriginal(lang))
            }
            SettingsRow(
                label: L10n.readTranslationsAloud(lang),
                subtitle: settings.speechTriggers.isEmpty ? nil : L10n.speechVoiceHint(settings.targetLanguage, lang),
                divider: false
            ) {
                SettingsMenu(title: L10n.speechTimingSummary(settings.speechTriggers, lang)) {
                    Toggle(L10n.speechTimingAll(lang), isOn: allSpeechTriggersBinding)
                    Divider()
                    ForEach(SpeechTrigger.allCases) { trigger in
                        Toggle(speechTriggerName(trigger), isOn: speechTriggerBinding(trigger))
                    }
                }
                .accessibilityLabel(L10n.readTranslationsAloud(lang))
                .accessibilityValue(L10n.speechTimingSummary(settings.speechTriggers, lang))
            }
        }
    }

    private var allSpeechTriggersBinding: Binding<Bool> {
        Binding(
            get: { settings.speechTriggers == .all },
            set: { setSpeechTriggers($0 ? .all : []) })
    }

    private func speechTriggerBinding(_ trigger: SpeechTrigger) -> Binding<Bool> {
        let selection = SpeechTriggerSelection(rawValue: trigger.rawValue)
        return Binding(
            get: { settings.speechTriggers.contains(selection) },
            set: { enabled in
                var updated = settings.speechTriggers
                if enabled {
                    updated.insert(selection)
                } else {
                    updated.remove(selection)
                }
                setSpeechTriggers(updated)
            })
    }

    private func setSpeechTriggers(_ triggers: SpeechTriggerSelection) {
        settings.speechTriggers = triggers
        if triggers.isEmpty { state.speech.stop() }
    }

    private func speechTriggerName(_ trigger: SpeechTrigger) -> String {
        switch trigger {
        case .pause: return L10n.speechTimingPause(lang)
        case .completeSentence: return L10n.speechTimingCompleteSentence(lang)
        case .shortcut: return L10n.speechTimingShortcut(lang)
        }
    }

    private var languageName: (Language) -> String {
        { lang == .chinese ? $0.chineseName : $0.englishName }
    }

    @ViewBuilder
    private var modelSettingsSection: some View {
        SettingsRow(label: L10n.failoverTimeout(lang), divider: false) {
            HStack(spacing: 8) {
                Slider(value: $settings.llmFallbackTimeout, in: 1...120, step: 1)
                    .frame(width: 130)
                Text(L10n.timeoutSeconds(lang, Int(settings.llmFallbackTimeout)))
                    .monospacedDigit()
                    .frame(width: 96, alignment: .trailing)
            }
        }
        Text(L10n.apiKeyKeychainHint(lang))
            .font(.caption)
            .foregroundStyle(.secondary)
        if !settings.llmModels.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(settings.llmModels) { model in
                    LLMModelEditor(
                        model: model,
                        language: lang,
                        save: { settings.updateLLMModel($0) },
                        remove: { settings.removeLLMModel(id: model.id) })
                        .padding(12)
                        .background { SettingsSurface() }
                        .onDrag {
                            draggedModelID = model.id
                            return NSItemProvider(object: model.id.uuidString as NSString)
                        }
                        .onDrop(
                            of: [.text],
                            delegate: ModelOrderDropDelegate(
                                targetID: model.id,
                                models: $settings.llmModels,
                                draggedID: $draggedModelID))
                }
            }
        }
        modelAddControls
    }

    @ViewBuilder
    private var modelAddControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            if localModelProbe == .running {
                Text(L10n.localModelsLooking(lang))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if localModelProbe == .finished, discoveredModels.isEmpty {
                Text(L10n.localModelsNone(lang))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                if discoveredModels.count == 1, let model = discoveredModels.first {
                    Button(L10n.addDiscoveredModel(lang, model.modelID)) {
                        settings.addLLMModel(model.configuration())
                    }
                    .buttonStyle(.borderedProminent)
                } else if discoveredModels.count > 1 {
                    SettingsMenu(title: L10n.addLocalModel(lang), symbol: "plus") {
                        ForEach(discoveredModels) { model in
                            Button(L10n.discoveredModelItem(model.modelID, model.endpointLabel)) {
                                settings.addLLMModel(model.configuration())
                            }
                        }
                    }
                }
                Button(discoveredModels.isEmpty ? L10n.addModel(lang) : L10n.addBlankModel(lang)) {
                    settings.addLLMModel(blankModel())
                }
                .buttonStyle(.bordered)
                Button(L10n.rescanLocalModels(lang)) {
                    localModelProbeNonce += 1
                }
                .buttonStyle(.borderless)
            }
        }
    }

    private func blankModel() -> LLMModelConfiguration {
        LLMModelConfiguration(
            name: "",
            provider: .custom,
            baseURL: "",
            model: "",
            timeoutSeconds: 0)
    }

    // MARK: Overlay

    private var overlayPage: some View {
        VStack(alignment: .leading, spacing: 16) {
            SettingsGroup(title: L10n.groupPosition(lang)) {
                SettingsRow(label: L10n.displayPosition(lang), divider: false) {
                    OverlayPositionPicker(
                        selection: Binding(
                            get: { settings.overlayPosition },
                            set: {
                                settings.overlayPosition = $0
                                state.overlay.position = $0
                            }),
                        language: lang)
                }
            }
            SettingsGroup(title: L10n.groupAppearance(lang)) {
                SettingsRow(label: L10n.textSize(lang)) {
                    TrailingPicker(
                        name: L10n.textSize(lang), value: settings.textSize.displayName(for: lang),
                        selection: Binding(
                            get: { settings.textSize },
                            set: {
                                settings.textSize = $0
                                state.overlay.textSize = $0
                            })) {
                        ForEach(OverlayTextSize.allCases, id: \.self) { Text($0.displayName(for: lang)).tag($0) }
                    }
                }
                SettingsRow(label: L10n.edgeDistance(lang)) {
                    HStack(spacing: 8) {
                        Slider(
                            value: Binding(
                                get: { settings.overlayEdgeDistance },
                                set: {
                                    settings.overlayEdgeDistance = $0
                                    state.overlay.edgeDistance = $0
                                }), in: 0...300, step: 4)
                            .frame(width: 130)
                        Text("\(Int(settings.overlayEdgeDistance))")
                            .monospacedDigit()
                            .frame(width: 56, alignment: .trailing)
                    }
                }
                SettingsRow(label: L10n.overlayOpacity(lang)) {
                    HStack(spacing: 8) {
                        Slider(
                            value: Binding(
                                // 内部存的是不透明度（1=实心）；滑块按「透明度」
                                // 呈现：越高越透。上限 0.7 对应系统钳制的最低
                                // 不透明度 0.3，浮窗不能调成隐形
                                get: { 1 - settings.overlayOpacity },
                                set: {
                                    settings.overlayOpacity = 1 - $0
                                    state.overlay.cardOpacity = 1 - $0
                                }), in: 0...0.7, step: 0.05)
                            .frame(width: 130)
                        Text("\((100 - Int((settings.overlayOpacity * 100).rounded())))%")
                            .monospacedDigit()
                            .frame(width: 56, alignment: .trailing)
                    }
                }
                SettingsRow(label: L10n.overlayTheme(lang)) {
                    TrailingPicker(
                        name: L10n.overlayTheme(lang), value: settings.overlayTheme.displayName(for: lang),
                        swatch: settings.overlayTheme.accentColor,
                        selection: Binding(
                            get: { settings.overlayTheme },
                            set: {
                                settings.overlayTheme = $0
                                state.overlay.theme = $0
                            })) {
                        ForEach(OverlayTheme.allCases, id: \.self) { theme in
                            Text(theme.displayName(for: lang)).tag(theme)
                        }
                    }
                }
                SettingsRow(label: L10n.overlaySurface(lang), divider: false) {
                    TrailingPicker(
                        name: L10n.overlaySurface(lang), value: settings.overlaySurface.displayName(for: lang),
                        selection: Binding(
                            get: { settings.overlaySurface },
                            set: {
                                settings.overlaySurface = $0
                                state.overlay.surface = $0
                            })) {
                        ForEach(OverlaySurfaceEffect.allCases, id: \.self) { effect in
                            Text(effect.displayName(for: lang)).tag(effect)
                        }
                    }
                }
            }
            SettingsGroup(title: L10n.groupBehavior(lang)) {
                SettingsRow(label: L10n.newTranslationBehavior(lang)) {
                    TrailingPicker(
                        name: L10n.newTranslationBehavior(lang), value: settings.overlayBehavior.displayName(for: lang),
                        selection: Binding(
                            get: { settings.overlayBehavior },
                            set: {
                                settings.overlayBehavior = $0
                                state.overlay.behavior = $0
                            })) {
                        ForEach(OverlayBehavior.allCases, id: \.self) { Text($0.displayName(for: lang)).tag($0) }
                    }
                }
                SettingsRow(label: L10n.hideAfter(lang)) {
                    HStack(spacing: 8) {
                        Slider(
                            value: Binding(
                                get: { settings.hideAfter },
                                set: {
                                    settings.hideAfter = $0
                                    state.overlay.hideAfter = $0
                                }), in: 5...60, step: 1)
                            .frame(width: 130)
                            .disabled(settings.neverHide)
                        Text(L10n.seconds(lang, Int(settings.hideAfter)))
                            .monospacedDigit()
                            .frame(width: 56, alignment: .trailing)
                    }
                }
                SettingsRow(label: L10n.neverHide(lang), divider: false) {
                    smallToggle(Binding(
                        get: { settings.neverHide },
                        set: {
                            settings.neverHide = $0
                            state.overlay.neverHide = $0
                        }))
                }
            }
            SettingsGroup(title: L10n.groupTips(lang)) {
                TipRow(title: L10n.tipMoveTitle(lang), detail: L10n.tipMoveBody(lang))
                TipRow(title: L10n.tipResizeTitle(lang), detail: L10n.tipResizeBody(lang))
                TipRow(title: L10n.tipScrollTitle(lang), detail: L10n.tipScrollBody(lang), divider: false)
            }
        }
    }

    // MARK: History

    private func closeSearch() {
        finding = false
        query = ""
        matchedQuery = ""
        matches = []
        searchError = nil
    }

    private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var historyPage: some View {
        let rowsToShow = batch?.entries ?? (term.isEmpty ? history.entries : matches)
        return LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
            if let historyExportMessage {
                Text(historyExportMessage)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.top, 8)
            }
            if let errorMessage = history.errorMessage ?? searchError {
                Text(errorMessage)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .padding(.top, 8)
            } else if !term.isEmpty && matchedQuery != term {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding()
            } else if !term.isEmpty && rowsToShow.isEmpty {
                Text(L10n.noMatches(lang)).foregroundStyle(.secondary).padding(.top, 16)
            } else if history.entries.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 28))
                        .foregroundStyle(settings.overlayTheme.accentColor)
                    Text(L10n.historyEmpty(lang)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 72)
            } else {
                if history.isTruncated && term.isEmpty {
                    Text(L10n.historyTruncated(TranslationHistoryStore.displayLimit, lang))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                ForEach(HistoryDayGroup.grouped(rowsToShow)) { group in
                    let rows = batch == nil ? group.displayRows : group.entries.map { HistoryDayGroup.Row(entry: $0) }
                    Section {
                        ForEach(rows) { row in
                            if batch != nil {
                                Toggle(isOn: Binding(
                                    get: { batch?.ids.contains(row.id) == true },
                                    set: { batch?.set(row.id, selected: $0) }
                                )) {
                                    HistorySelectionLabel(entry: row.entry, lines: settings.historyPreviewLines)
                                }
                                .toggleStyle(.checkbox)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .overlay(alignment: .bottom) { if row.id != rows.last?.id { Divider() } }
                            } else {
                                HistoryRow(
                                    row: row, language: lang, lines: settings.historyPreviewLines,
                                    last: row.id == rows.last?.id, kept: kept, copy: copyText, delete: { deleting = $0 })
                            }
                        }
                    } header: {
                        VStack(alignment: .leading, spacing: 0) {
                            SectionTitle(
                                title: group.day.formatted(.dateTime.year().month().day()
                                    .locale(Locale(identifier: lang == .chinese ? "zh_CN" : "en_US"))))
                                .padding(.top, 16)
                                .padding(.bottom, 4)
                            HistoryColumns(time: L10n.historyTime(lang), timeHint: L10n.historyCopyHint(lang)) {
                                Text(L10n.historyOriginal(lang))
                            } translation: {
                                Text(L10n.historyTranslation(lang))
                            }
                            .padding(.leading, batch == nil ? 0 : 20)
                            .font(.callout.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 7)
                            Divider()
                        }
                        .background(Color(nsColor: .controlBackgroundColor))
                    }
                }
            }
        }
        .task { history.reload(retention: settings.historyRetention) }
        .task(id: "\(history.entries.first?.id ?? 0)/\(history.deletionCount)/\(settings.historyRetention.rawValue)/\(term)") {
            searchError = nil
            guard !term.isEmpty else {
                matches = []
                matchedQuery = ""
                return
            }
            let text = term
            do {
                try await Task.sleep(for: .milliseconds(170))
                let found = try await history.search(text, retention: settings.historyRetention)
                try Task.checkCancellation()
                matches = found
                matchedQuery = text
            } catch {
                if !Task.isCancelled { searchError = error.localizedDescription }
            }
        }
        .alert(L10n.deleteOne(lang), isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), presenting: deleting) { item in
            Button(L10n.deleteOne(lang), role: .destructive) {
                history.delete([item], retention: settings.historyRetention)
            }
            Button(L10n.cancelAction(lang), role: .cancel) {}
        } message: { item in
            Text(item.createdAt.formatted(date: .numeric, time: .standard) + "\n" + L10n.confirmDeleteOne(lang))
        }
    }

    private func batchControls(_ selection: HistorySelection) -> some View {
        HStack(spacing: 16) {
            Button(selection.allSelected ? L10n.deselectHistory(lang) : L10n.selectHistoryScope(search: !term.isEmpty, lang)) {
                batch?.toggleAll()
            }
            Button(L10n.deleteSelected(selection.ids.count, lang)) {
                confirmingBatch = true
            }
            .buttonStyle(.plain)
            .foregroundStyle(selection.ids.isEmpty ? Color.secondary : Color.red)
            .disabled(selection.ids.isEmpty)
            .alert(L10n.deleteSelected(selection.ids.count, lang), isPresented: $confirmingBatch) {
                Button(L10n.deleteSelected(selection.ids.count, lang), role: .destructive) {
                    let selected = selection.selectedEntries
                    matches.removeAll { selection.ids.contains($0.id) }
                    history.delete(selected, retention: settings.historyRetention)
                    historyExportMessage = nil
                    batch = nil
                }
                Button(L10n.cancelAction(lang), role: .cancel) {}
            } message: {
                Text(L10n.confirmDeleteSelected(selection.ids.count, lang))
            }
            Button(L10n.cancelAction(lang)) { batch = nil }
                .keyboardShortcut(.cancelAction)
        }
        .buttonStyle(.link)
        .fixedSize()
    }

    private var historyControls: some View {
        HStack(spacing: 10) {
            Button {
                searchFocused = false
                batch = HistorySelection(entries: term.isEmpty ? history.entries : matches)
            } label: {
                Image(systemName: "checklist")
                    .font(.system(size: 15))
                    .frame(width: MenuMetrics.height, height: MenuMetrics.height)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L10n.selectHistory(lang))
            .accessibilityLabel(L10n.selectHistory(lang))
            .disabled(history.errorMessage != nil || searchError != nil ||
                (term.isEmpty ? history.entries.isEmpty : matchedQuery != term || matches.isEmpty))
            Menu {
                Menu(L10n.historyExport(lang)) {
                    Button(L10n.historyExportMarkdown(lang)) { exportHistory(.markdown) }
                    Button(L10n.historyExportExcel(lang)) { exportHistory(.excel) }
                }
                .disabled(history.entries.isEmpty)
                Divider()
                Picker(L10n.historyPreview(lang), selection: $settings.historyPreviewLines) {
                    ForEach(HistoryPreviewLines.allCases, id: \.self) { lines in
                        Text(L10n.historyLineCount(lines, lang)).tag(lines)
                    }
                }
                .pickerStyle(.menu)
                Picker(L10n.historyRetention(lang), selection: $settings.historyRetention) {
                    ForEach(HistoryRetention.allCases) { retention in
                        Text(L10n.historyRetentionName(retention, lang)).tag(retention)
                    }
                }
                .pickerStyle(.menu)
                Toggle(L10n.recordHistory(lang), isOn: $settings.recordHistory)
                Divider()
                Button(L10n.historyClear(lang) + "…", role: .destructive) {
                    showingClearHistoryConfirmation = true
                }
                .disabled(history.entries.isEmpty || !term.isEmpty)
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 16))
                    .frame(width: MenuMetrics.height, height: MenuMetrics.height)
                    .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .help(L10n.historyMore(lang))
            .accessibilityLabel(L10n.historyMore(lang))
            .confirmationDialog(
                L10n.historyClearConfirm(lang),
                isPresented: $showingClearHistoryConfirmation,
                titleVisibility: .visible
            ) {
                Button(L10n.historyClearAction(lang), role: .destructive) {
                    history.clearAll()
                    historyExportMessage = nil
                }
                Button(L10n.cancelAction(lang), role: .cancel) {}
            }
        }
        .fixedSize()
    }

    private func copyText(_ text: String) {
        if TranslationClipboard.copy(text) { state.pasteboardWatcher.resyncBaseline() }
    }

    private var keptPage: some View {
        let visible = term.isEmpty ? kept.entries : kept.entries.filter {
            $0.sourceText.localizedStandardContains(term) || $0.translatedText.localizedStandardContains(term)
        }
        return LazyVStack(alignment: .leading, spacing: 14) {
            if let errorMessage = kept.migrationError ?? kept.errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            } else if !term.isEmpty && visible.isEmpty {
                Text(L10n.noMatches(lang)).foregroundStyle(.secondary).padding(.top, 16)
            } else if kept.entries.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "bookmark")
                        .font(.system(size: 28))
                        .foregroundStyle(settings.overlayTheme.accentColor)
                    Text(L10n.keptEmpty(lang)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 72)
            }
            ForEach(visible) { entry in
                KeptSentenceCard(
                    entry: entry, language: lang, theme: settings.overlayTheme,
                    copy: copyText,
                    remove: { kept.remove(id: entry.id) })
            }
        }
        .task { await kept.reload() }
    }

    private func importProtectedTerms() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let text = try String(contentsOf: url, encoding: .utf8)
            settings.protectedTermsText = ProtectedTermList.merge(
                existing: settings.protectedTermsText, imported: text)
            protectedTermsImportError = nil
        } catch {
            protectedTermsImportError = L10n.protectedTermsImportFailed(lang)
        }
    }

    private func exportHistory(_ format: HistoryExportFormat) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Pico-history.\(format.fileExtension)"
        panel.allowedContentTypes = [UTType(filenameExtension: format.fileExtension) ?? .data]
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            // 面板只持有最近 500 条，导出要的是全部：从库里重新取一遍
            Task { @MainActor in
                do {
                    let all = try await history.allEntries(retention: settings.historyRetention)
                    try TranslationHistoryExporter.export(all, format: format, language: lang, to: url)
                    historyExportMessage = url.lastPathComponent
                } catch {
                    historyExportMessage = error.localizedDescription
                }
            }
        }
    }
}

// MARK: - History

/// Freeze the displayed scope so new translations cannot join an in-progress deletion.
struct HistorySelection {
    let entries: [TranslationHistoryEntry]
    private(set) var ids: Set<Int64> = []
    var allSelected: Bool { !entries.isEmpty && ids.count == entries.count }
    var selectedEntries: [TranslationHistoryEntry] { entries.filter { ids.contains($0.id) } }

    init(entries: [TranslationHistoryEntry]) { self.entries = entries }

    mutating func set(_ id: Int64, selected: Bool) {
        if selected { ids.insert(id) } else { ids.remove(id) }
    }

    mutating func toggleAll() {
        ids = allSelected ? [] : Set(entries.map(\.id))
    }
}

private struct HistorySelectionLabel: View {
    let entry: TranslationHistoryEntry
    let lines: HistoryPreviewLines

    var body: some View {
        let time = entry.createdAt.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)
            .locale(Locale(identifier: "en_GB")))
        HistoryColumns(time: time, timeHint: entry.createdAt.formatted(date: .numeric, time: .standard)) {
            Text(verbatim: String(entry.sourceText.prefix(1024))).foregroundStyle(.secondary)
        } translation: {
            Text(verbatim: String(entry.translatedText.prefix(1024)))
        }
        .lineLimit(lines.rawValue)
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }
}

struct HistoryDayGroup: Identifiable {
    let day: Date
    var entries: [TranslationHistoryEntry]
    var id: Date { day }

    struct Row: Identifiable {
        let entry: TranslationHistoryEntry
        var earlier: [TranslationHistoryEntry] = []
        var times: [Date] { [entry.createdAt] + earlier.map(\.createdAt) }
        var count: Int { earlier.count + 1 }
        var hasEdits: Bool { earlier.contains { $0.sourceText != entry.sourceText || $0.translatedText != entry.translatedText } }
        var id: Int64 { entry.id }

        func includes(_ item: TranslationHistoryEntry) -> Bool {
            let previous = earlier.last ?? entry
            guard previous.sourceLanguage == item.sourceLanguage, previous.targetLanguage == item.targetLanguage else { return false }
            return (previous.sourceText == item.sourceText && previous.translatedText == item.translatedText)
                || (item.revisionID != nil && previous.revisionID == item.revisionID)
                || (item.sourceLanguage == .chinese && item.revisionID != nil && previous.revisionID != nil &&
                    HistoryRevisionTracker.isCompositionEdit(
                        from: item.sourceText, to: previous.sourceText,
                        elapsed: previous.createdAt.timeIntervalSince(item.createdAt)))
        }
    }

    /// Coalesce adjacent duplicates and revisions for display. Export uses the original records.
    var displayRows: [Row] {
        var rows: [Row] = []
        for entry in entries {
            if let index = rows.indices.last, rows[index].includes(entry) {
                rows[index].earlier.append(entry)
            } else {
                rows.append(Row(entry: entry))
            }
        }
        return rows
    }

    /// Store results are newest first. Keep that order even for identical timestamps.
    static func grouped(_ entries: [TranslationHistoryEntry], calendar: Calendar = .current) -> [Self] {
        var groups: [Self] = []
        for entry in entries {
            let day = calendar.startOfDay(for: entry.createdAt)
            if let last = groups.indices.last, groups[last].day == day {
                groups[last].entries.append(entry)
            } else {
                groups.append(Self(day: day, entries: [entry]))
            }
        }
        return groups
    }
}

/// The header and rows share column widths, including space for a disclosure or repeat count.
private struct HistoryColumns<Source: View, Translation: View>: View {
    let time: String
    let timeHint: String
    @ViewBuilder var source: () -> Source
    @ViewBuilder var translation: () -> Translation

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(verbatim: time)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 42, alignment: .leading)
                .help(timeHint)
            source().frame(maxWidth: .infinity, alignment: .leading)
            translation().frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.trailing, MenuMetrics.height)
    }
}

private struct HistoryRow: View {
    let row: HistoryDayGroup.Row
    let language: UILanguage
    let lines: HistoryPreviewLines
    let last: Bool
    let kept: KeptSentenceController
    let copy: (String) -> Void
    let delete: (TranslationHistoryEntry) -> Void
    private var entry: TranslationHistoryEntry { row.entry }
    @State private var showingFullText = false
    @State private var originalOverflows = false
    @State private var translationOverflows = false

    var body: some View {
        let time = entry.createdAt.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)
            .locale(Locale(identifier: "en_GB")))
        HistoryColumns(time: time, timeHint: L10n.historyCopyHint(language)) {
            preview(entry.sourceText, overflows: $originalOverflows)
                .foregroundStyle(Color.primary.opacity(0.80))
        } translation: {
            preview(entry.translatedText, overflows: $translationOverflows)
        }
        .font(.body)
        .lineSpacing(2)
        .padding(.vertical, 9)
        .overlay(alignment: .bottom) {
            if !last { Divider() }
        }
        .overlay(alignment: .trailing) {
            if row.count > 1 || originalOverflows || translationOverflows {
                let hint = row.hasEdits ? L10n.revisions(row.count, language) : row.count > 1 ? L10n.historyOccurrences(row.count, language)
                    : L10n.historyShowFull(language)
                Button { showingFullText = true } label: {
                    Group {
                        if row.hasEdits {
                            Image(systemName: "square.stack")
                        } else if row.count > 1 {
                            Text(verbatim: "×\(row.count)").monospacedDigit().minimumScaleFactor(0.8)
                        } else {
                            Image(systemName: "chevron.right")
                        }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: MenuMetrics.height, height: MenuMetrics.height)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(hint)
                .accessibilityLabel(hint)
            }
        }
        .contentShape(Rectangle())
        .contextMenu {
            Button(L10n.historyShowFull(language)) { showingFullText = true }
            HistoryKeepButton(entry: entry, language: language, kept: kept)
            Divider()
            Button(L10n.copyTranslation(language)) { copy(entry.translatedText) }
            Button(L10n.copyOriginal(language)) { copy(entry.sourceText) }
            Divider()
            Button(L10n.deleteOne(language), role: .destructive) { delete(entry) }
        }
        .popover(isPresented: $showingFullText) {
            HistoryDetail(row: row, language: language, kept: kept, copy: copy, delete: { item in
                showingFullText = false
                delete(item)
            })
        }
    }

    private func preview(_ text: String, overflows: Binding<Bool>) -> some View {
        // Only format a small prefix while scrolling, even for book-length clips.
        let prefix = text.prefix(1024)
        var content = MarkdownCard.historyText(KeptText.preview(String(prefix)))
        let isPartial = prefix.endIndex < text.endIndex
        if isPartial { content.append(AttributedString("…")) }
        return LimitedText(content: Text(content), lines: lines.rawValue, isPartial: isPartial, overflows: overflows)
    }
}

private struct HistoryKeepButton: View {
    let entry: TranslationHistoryEntry
    let language: UILanguage
    @ObservedObject var kept: KeptSentenceController

    var body: some View {
        let saved = kept.entries.contains {
            $0.sourceText == entry.sourceText && $0.translatedText == entry.translatedText
        }
        Button {
            kept.keep(
                sourceText: entry.sourceText, translatedText: entry.translatedText,
                sourceLanguage: entry.sourceLanguage, targetLanguage: entry.targetLanguage)
        } label: {
            Label(L10n.historyKeep(saved, language), systemImage: saved ? "checkmark" : "bookmark")
        }
        .disabled(saved)
    }
}

private struct HistoryDetail: View {
    let row: HistoryDayGroup.Row
    let language: UILanguage
    let kept: KeptSentenceController
    let copy: (String) -> Void
    let delete: (TranslationHistoryEntry) -> Void
    @State private var version = 0
    private var entry: TranslationHistoryEntry {
        row.earlier.indices.contains(version - 1) ? row.earlier[version - 1] : row.entry
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if row.count > 1 {
                    Picker(L10n.revisions(row.count, language), selection: $version) {
                        ForEach(Array(row.times.enumerated()), id: \.offset) { index, date in
                            Text("\(index + 1) / \(row.count)    \(date.formatted(date: .omitted, time: .standard))").tag(index)
                        }
                    }
                    .fixedSize()
                }
                section(L10n.historyOriginal(language), text: entry.sourceText, action: L10n.copyOriginal(language))
                Divider()
                section(L10n.historyTranslation(language), text: entry.translatedText, action: L10n.copyTranslation(language))
                Divider()
                HStack(alignment: .top, spacing: 16) {
                    Button { delete(entry) } label: {
                        Image(systemName: "trash").frame(width: 24, height: 22)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help(L10n.deleteOne(language))
                    .accessibilityLabel(L10n.deleteOne(language))
                    Spacer(minLength: 0)
                    HistoryKeepButton(entry: entry, language: language, kept: kept).fixedSize()
                }
            }
            .padding(18)
        }
        .frame(width: 450)
        .frame(maxHeight: 380)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func section(_ title: String, text: String, action: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Button { copy(text) } label: {
                    Image(systemName: "doc.on.doc")
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityLabel(action)
                .help(action)
            }
            Text(MarkdownCard.historyText(text))
                .lineSpacing(3)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
