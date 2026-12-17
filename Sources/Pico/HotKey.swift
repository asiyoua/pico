import Carbon
import Foundation

enum TranslationHotKeyAction: UInt32, CaseIterable {
    case replace = 1
    case copy = 2
    case translate = 3
    case clipboard = 4
    case pause = 5
}

@MainActor
final class GlobalHotKey {
    static let shared = GlobalHotKey()
    private static let signature: OSType = 0x5049434F  // 'PICO'
    var onAction: ((TranslationHotKeyAction) -> Void)?
    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var handler: EventHandlerRef?

    /// Test a new combination before replacing the user's working shortcut.
    func canRegister(_ shortcut: ReplaceShortcut) -> Bool {
        guard let ref = register(shortcut, id: 0) else { return false }
        UnregisterEventHotKey(ref)
        return true
    }

    func set(_ action: TranslationHotKeyAction, shortcut: ReplaceShortcut?) {
        unregister(action)
        guard let shortcut else { return }
        installHandlerIfNeeded()
        refs[action.rawValue] = register(shortcut, id: action.rawValue)
    }

    private func register(_ shortcut: ReplaceShortcut, id: UInt32) -> EventHotKeyRef? {
        var hotKeyRef: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
        let status = RegisterEventHotKey(
            shortcut.keyCode,
            shortcut.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef)
        return status == noErr ? hotKeyRef : nil
    }

    func unregister(_ action: TranslationHotKeyAction) {
        if let ref = refs.removeValue(forKey: action.rawValue) {
            UnregisterEventHotKey(ref)
        }
    }

    func unregisterAll() {
        for action in TranslationHotKeyAction.allCases { unregister(action) }
    }

    private func installHandlerIfNeeded() {
        guard handler == nil else { return }
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let userData = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { (_, event, userData) -> OSStatus in
                guard let userData, let event else { return noErr }
                var hotKeyID = EventHotKeyID()
                GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID)
                let owner = Unmanaged<GlobalHotKey>.fromOpaque(userData).takeUnretainedValue()
                if let action = TranslationHotKeyAction(rawValue: hotKeyID.id) {
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated {
                            owner.onAction?(action)
                        }
                    }
                }
                return noErr
            },
            1,
            &eventType,
            userData,
            &handler)
    }
}
