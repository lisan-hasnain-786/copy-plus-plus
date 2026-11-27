import AppKit
import Carbon.HIToolbox

final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private let defaults = UserDefaults.standard

    @Published var darkMode: Bool {
        didSet { defaults.set(darkMode, forKey: "darkMode"); applyAppearance() }
    }
    @Published var historyLimit: Int {
        didSet { defaults.set(historyLimit, forKey: "historyLimit"); HistoryStore.shared.trim() }
    }
    @Published var closeAfterCopy: Bool {
        didSet { defaults.set(closeAfterCopy, forKey: "closeAfterCopy") }
    }
    @Published var ignoreConcealed: Bool {
        didSet { defaults.set(ignoreConcealed, forKey: "ignoreConcealed") }
    }
    @Published var shortcut: Shortcut {
        didSet {
            if let data = try? JSONEncoder().encode(shortcut) {
                defaults.set(data, forKey: "shortcut")
            }
            HotKeyManager.shared.register(shortcut)
        }
    }

    private init() {
        let d = UserDefaults.standard
        darkMode = d.object(forKey: "darkMode") as? Bool
            ?? (d.string(forKey: "AppleInterfaceStyle") == "Dark")
        historyLimit = d.object(forKey: "historyLimit") as? Int ?? 200
        closeAfterCopy = d.object(forKey: "closeAfterCopy") as? Bool ?? true
        ignoreConcealed = d.object(forKey: "ignoreConcealed") as? Bool ?? true
        if let data = d.data(forKey: "shortcut"),
           let saved = try? JSONDecoder().decode(Shortcut.self, from: data) {
            shortcut = saved
        } else {
            shortcut = .defaultShortcut
        }
    }

    func applyAppearance() {
        debugLog("appearance: \(darkMode ? "dark" : "light")")
        NSApp?.appearance = NSAppearance(named: darkMode ? .darkAqua : .aqua)
    }
}

struct Shortcut: Codable, Equatable {
    var keyCode: UInt16
    var modifiers: UInt
    var keyName: String

    /// Control Shift V. Avoids Control Option (VoiceOver's keys) and
    /// Command Shift V (paste without formatting in many apps).
    static let defaultShortcut = Shortcut(
        keyCode: UInt16(kVK_ANSI_V),
        modifiers: NSEvent.ModifierFlags([.control, .shift]).rawValue,
        keyName: "V"
    )

    var flags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: modifiers) }

    var carbonModifiers: UInt32 {
        var m: UInt32 = 0
        if flags.contains(.command) { m |= UInt32(cmdKey) }
        if flags.contains(.option) { m |= UInt32(optionKey) }
        if flags.contains(.control) { m |= UInt32(controlKey) }
        if flags.contains(.shift) { m |= UInt32(shiftKey) }
        return m
    }

    var symbolString: String {
        var s = ""
        if flags.contains(.control) { s += "⌃" }
        if flags.contains(.option) { s += "⌥" }
        if flags.contains(.shift) { s += "⇧" }
        if flags.contains(.command) { s += "⌘" }
        return s + keyName
    }

    /// Spelled out so VoiceOver reads it clearly.
    var spokenString: String {
        var parts: [String] = []
        if flags.contains(.control) { parts.append("Control") }
        if flags.contains(.option) { parts.append("Option") }
        if flags.contains(.shift) { parts.append("Shift") }
        if flags.contains(.command) { parts.append("Command") }
        parts.append(keyName)
        return parts.joined(separator: " ")
    }

    static func keyName(for event: NSEvent) -> String {
        let special: [Int: String] = [
            kVK_Space: "Space", kVK_Return: "Return", kVK_Tab: "Tab",
            kVK_Delete: "Delete", kVK_ForwardDelete: "Forward Delete",
            kVK_LeftArrow: "Left Arrow", kVK_RightArrow: "Right Arrow",
            kVK_UpArrow: "Up Arrow", kVK_DownArrow: "Down Arrow",
            kVK_Home: "Home", kVK_End: "End", kVK_PageUp: "Page Up", kVK_PageDown: "Page Down",
            kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
            kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        ]
        if let name = special[Int(event.keyCode)] { return name }
        let chars = event.characters(byApplyingModifiers: []) ?? event.charactersIgnoringModifiers ?? "?"
        return chars.uppercased()
    }
}

/// System-wide shortcut via Carbon's RegisterEventHotKey. Needs no
/// Accessibility or Input Monitoring permission.
final class HotKeyManager {
    static let shared = HotKeyManager()

    var onPress: (@MainActor () -> Void)?
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?

    private func installHandlerIfNeeded() {
        guard handlerRef == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetEventDispatcherTarget(), { _, _, _ in
            Task { @MainActor in
                debugLog("hotkey pressed")
                HotKeyManager.shared.onPress?()
            }
            return OSStatus(noErr)
        }, 1, &spec, nil, &handlerRef)
    }

    @discardableResult
    func register(_ shortcut: Shortcut) -> Bool {
        unregister()
        installHandlerIfNeeded()
        let id = EventHotKeyID(signature: OSType(0x4350_5050), id: 1) // "CPPP"
        let status = RegisterEventHotKey(UInt32(shortcut.keyCode), shortcut.carbonModifiers,
                                         id, GetEventDispatcherTarget(), 0, &hotKeyRef)
        debugLog("register hotkey \(shortcut.spokenString): status \(status)")
        return status == OSStatus(noErr)
    }

    func unregister() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
    }
}

/// Captures the next key press in the Settings window as the new shortcut.
final class ShortcutRecorder: ObservableObject {
    @Published var isRecording = false
    @Published var message: String?
    private var monitor: Any?

    func toggle() {
        isRecording ? stop(cancelled: true) : start()
    }

    func start() {
        isRecording = true
        message = nil
        HotKeyManager.shared.unregister()
        Announcer.say("Recording. Press the new shortcut, or Escape to cancel.")
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handle(event)
            return nil
        }
    }

    private func handle(_ event: NSEvent) {
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if event.keyCode == UInt16(kVK_Escape) && mods.isEmpty {
            stop(cancelled: true)
            return
        }
        if mods.intersection([.command, .option, .control]).isEmpty {
            fail("The shortcut needs Command, Control or Option. Try again, or press Escape to cancel.")
            return
        }
        if mods.contains(.control) && mods.contains(.option) {
            fail("Control Option is used by VoiceOver. Try a different combination.")
            return
        }
        let candidate = Shortcut(keyCode: event.keyCode, modifiers: mods.rawValue,
                                 keyName: Shortcut.keyName(for: event))
        guard HotKeyManager.shared.register(candidate) else {
            fail("\(candidate.spokenString) is already used by another app. Try a different combination.")
            return
        }
        removeMonitor()
        isRecording = false
        AppSettings.shared.shortcut = candidate
        message = "Shortcut set to \(candidate.spokenString)."
        Announcer.say(message!)
    }

    private func fail(_ text: String) {
        message = text
        Announcer.say(text)
    }

    func stop(cancelled: Bool) {
        removeMonitor()
        guard isRecording else { return }
        isRecording = false
        HotKeyManager.shared.register(AppSettings.shared.shortcut)
        if cancelled {
            message = nil
            Announcer.say("Cancelled. Shortcut is still \(AppSettings.shared.shortcut.spokenString).")
        }
    }

    private func removeMonitor() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
