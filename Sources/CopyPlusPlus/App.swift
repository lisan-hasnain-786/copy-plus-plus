import SwiftUI
import AppKit
import Carbon.HIToolbox

@main
struct CopyPlusPlusApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    init() { KeyboardNavigation.turnOn() }

    var body: some Scene {
        // "copy++" is the title VoiceOver reads for the menu bar item.
        MenuBarExtra("copy++", systemImage: "doc.on.clipboard") {
            MenuContent()
        }
        .menuBarExtraStyle(.menu)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Menu bar only, no Dock icon (also when run straight from Xcode).
        NSApp.setActivationPolicy(.accessory)
        AppSettings.shared.applyAppearance()
        ClipboardMonitor.shared.start()
        HotKeyManager.shared.onPress = { WindowManager.shared.toggleHistory() }
        HotKeyManager.shared.apply(AppSettings.shared.shortcut)
        #if DEBUG
        SelfTest.runIfRequested()
        #endif
    }
}

/// The menu shown when you click copy++ in the menu bar.
@MainActor
struct MenuContent: View {
    @ObservedObject var store = HistoryStore.shared
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject var hotKeys = HotKeyManager.shared

    var body: some View {
        if let problem = hotKeys.problemMessage { Text(problem) }
        Button("Show History…  \(settings.shortcut.symbolString)") {
            WindowManager.shared.showHistory()
        }

        Divider()

        if store.items.isEmpty {
            Text("Nothing copied yet")
        } else {
            Section("Recent") {
                ForEach(Array(store.items.prefix(9).enumerated()), id: \.element.id) { index, item in
                    Button {
                        ClipActions.copy(item, fromWindow: false)
                    } label: {
                        if item.kind == .image {
                            Label(item.menuTitle, systemImage: "photo")
                        } else {
                            Text(item.menuTitle)
                        }
                    }
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
                }
            }
        }

        Divider()

        Toggle("Dark Mode", isOn: $settings.darkMode)
        Button("Settings…") { WindowManager.shared.showSettings() }
            .keyboardShortcut(",", modifiers: .command)

        Divider()

        Button("Quit copy++") { NSApp.terminate(nil) }
            .keyboardShortcut("q", modifiers: .command)
    }
}

#if DEBUG
/// Runs when launched with --self-test (set in the Xcode scheme). Prints
/// PASS/FAIL lines to the Xcode console. Not compiled into release builds.
@MainActor
enum SelfTest {
    static func runIfRequested() {
        guard CommandLine.arguments.contains("--self-test") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 25) {
            MainActor.assumeIsolated { run() }
        }
    }

    private static func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        print("[copy++ TEST] \(ok ? "PASS" : "FAIL") \(name)\(detail.isEmpty ? "" : " — \(detail)")")
    }

    private static func run() {
        let store = HistoryStore.shared
        let settings = AppSettings.shared
        print("[copy++ TEST] starting with \(store.items.count) items")

        // 1. Copy an item back and make sure it isn't recorded twice.
        if let item = store.items.first(where: { $0.kind == .text }) {
            let before = store.items.count
            ClipActions.copy(item, fromWindow: false)
            let now = NSPasteboard.general.string(forType: .string)
            check("copy text item back to clipboard", now == item.text)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                check("re-copy is not recorded as a new item", store.items.count == before,
                      "count \(before) -> \(store.items.count)")
            }
        } else {
            check("copy text item back to clipboard", false, "no text items captured yet")
        }
        if let image = store.items.first(where: { $0.kind == .image }) {
            ClipActions.copy(image, fromWindow: false)
            check("copy image item back to clipboard",
                  NSPasteboard.general.data(forType: .png) != nil)
        } else {
            print("[copy++ TEST] SKIP image copy-back (no image captured)")
        }

        // 2. Dark mode toggle.
        let original = settings.darkMode
        settings.darkMode = true
        check("dark mode on", NSApp.appearance?.name == .darkAqua)
        settings.darkMode = false
        check("dark mode off", NSApp.appearance?.name == .aqua)
        settings.darkMode = original

        // 3. Custom shortcut: register another combination, then restore.
        let saved = settings.shortcut
        let custom = Shortcut(keyCode: UInt16(kVK_F12),
                              modifiers: NSEvent.ModifierFlags([.command, .option, .shift]).rawValue,
                              keyName: "F12")
        settings.shortcut = custom
        check("custom shortcut saved", settings.shortcut == custom, custom.spokenString)
        let reloaded = (UserDefaults.standard.data(forKey: "shortcut"))
            .flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) }
        check("custom shortcut persisted", reloaded == custom)
        settings.shortcut = saved
        check("shortcut restored", settings.shortcut == saved, saved.spokenString)

        // 4. History window and its accessibility tree.
        WindowManager.shared.showHistory()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            MainActor.assumeIsolated {
                let window = NSApp.windows.first { $0.title == "copy++ History" }
                check("history window visible", window?.isVisible == true)
                if let window {
                    print("[copy++ TEST] accessibility tree of history window:")
                    dump(window, depth: 0)
                }
                WindowManager.shared.showSettings()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    MainActor.assumeIsolated {
                        if let s = NSApp.windows.first(where: { $0.title == "copy++ Settings" }) {
                            check("settings window visible", s.isVisible)
                            print("[copy++ TEST] accessibility tree of settings window:")
                            dump(s, depth: 0)
                            s.close()
                        }
                        WindowManager.shared.closeHistory()
                        print("[copy++ TEST] done")
                    }
                }
            }
        }
    }

    private static func attr(_ el: NSObject, _ name: NSAccessibility.Attribute) -> Any? {
        el.accessibilityAttributeValue(name)
    }

    private static func dump(_ element: Any, depth: Int) {
        guard depth < 14, let el = element as? NSObject else { return }
        let role = attr(el, .role) as? String ?? "?"
        let label = attr(el, .description) as? String ?? ""
        let title = attr(el, .title) as? String ?? ""
        let value = attr(el, .value).map { "\($0)" } ?? ""
        let interesting = !(label.isEmpty && title.isEmpty && value.isEmpty)
            || ["AXButton", "AXCheckBox", "AXTextField", "AXTable", "AXOutline", "AXList", "AXRow", "AXPopUpButton", "AXSwitch"].contains(role)
        if interesting {
            let text = [label, title, value].filter { !$0.isEmpty }.joined(separator: " | ")
            print("[copy++ AX] " + String(repeating: "  ", count: depth) + "\(role): \(text.prefix(120))")
        }
        for child in attr(el, .children) as? [Any] ?? [] {
            dump(child, depth: interesting ? depth + 1 : depth)
        }
    }
}
#endif

/// macOS leaves buttons, menus, switches, sliders and date fields out of the Tab order until
/// "Keyboard navigation" is switched on in System Settings. This turns it on inside this app
/// only, for as long as it runs. Nothing is saved.
enum KeyboardNavigation {
    static func turnOn(_ defaults: UserDefaults = .standard) {
        var arguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        arguments["AppleKeyboardUIMode"] = 2
        defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
    }
}
