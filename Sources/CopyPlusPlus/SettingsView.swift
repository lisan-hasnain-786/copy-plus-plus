import SwiftUI
import ServiceManagement

@MainActor
struct SettingsView: View {
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject var store = HistoryStore.shared
    @ObservedObject var hotKeys = HotKeyManager.shared
    @StateObject private var recorder = ShortcutRecorder()
    @State private var confirmClear = false
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section("Appearance") {
                Toggle("Dark mode", isOn: $settings.darkMode)
                    .keyReachable { settings.darkMode.toggle() }
            }

            Section("Keyboard shortcut") {
                LabeledContent("Open history window") {
                    Button(recorder.isRecording
                           ? "Press new shortcut…"
                           : settings.shortcut.symbolString) {
                        recorder.toggle()
                    }
                    .keyReachable { recorder.toggle() }
                    .accessibilityLabel(recorder.isRecording
                        ? "Recording. Press the new shortcut, or Escape to cancel"
                        : "Open history shortcut, \(settings.shortcut.spokenString)")
                    .accessibilityHint(recorder.isRecording ? "" : "Press to record a new shortcut")
                }
                if let message = recorder.message ?? hotKeys.problemMessage {
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Button("Reset to \(Shortcut.defaultShortcut.symbolString)", action: resetShortcut)
                .keyReachable(resetShortcut)
                .accessibilityLabel("Reset shortcut to \(Shortcut.defaultShortcut.spokenString)")
                .disabled(settings.shortcut == .defaultShortcut)
            }

            Section("History") {
                LabeledContent("Keep up to") {
                    KeyPopUp("Keep up to", selection: $settings.historyLimit,
                             items: [50, 100, 200, 500, 1000].map { ($0, "\($0) items") })
                        .fixedSize()
                }
                Toggle("Close the history window after copying", isOn: $settings.closeAfterCopy)
                    .keyReachable { settings.closeAfterCopy.toggle() }
                Toggle("Skip passwords and other concealed items", isOn: $settings.ignoreConcealed)
                    .keyReachable { settings.ignoreConcealed.toggle() }
                Button("Clear History…", role: .destructive) { confirmClear = true }
                    .keyReachable { confirmClear = true }
                    .disabled(store.items.isEmpty)
            }

            Section("General") {
                Toggle("Open copy++ at login", isOn: $openAtLogin)
                    .keyReachable { openAtLogin.toggle() }
                    .onChange(of: openAtLogin) { _, on in
                        guard on != (SMAppService.mainApp.status == .enabled) else { return }
                        do {
                            if on { try SMAppService.mainApp.register() }
                            else { try SMAppService.mainApp.unregister() }
                        } catch {
                            Announcer.say("Couldn't change the login setting. \(error.localizedDescription)")
                        }
                        // Show what macOS has, which is not the new setting if that failed.
                        openAtLogin = SMAppService.mainApp.status == .enabled
                    }
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 440, minHeight: 460)
        .onExitCommand { if !recorder.isRecording { NSApp.keyWindow?.performClose(nil) } }
        .onDisappear { recorder.stop(cancelled: false) }
        .confirmationDialog("Clear all copied items?", isPresented: $confirmClear) {
            Button("Clear All", role: .destructive) {
                store.clear()
                Announcer.say("History cleared")
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This can't be undone.")
        }
    }

    private func resetShortcut() {
        recorder.stop(cancelled: false)
        settings.shortcut = .defaultShortcut
        guard hotKeys.failedShortcut == nil else { return }
        Announcer.say("Shortcut reset to \(Shortcut.defaultShortcut.spokenString)")
    }
}
