import SwiftUI
import ServiceManagement

@MainActor
struct SettingsView: View {
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject var store = HistoryStore.shared
    @StateObject private var recorder = ShortcutRecorder()
    @State private var confirmClear = false
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section("Appearance") {
                Toggle("Dark mode", isOn: $settings.darkMode)
            }

            Section("Keyboard shortcut") {
                LabeledContent("Open history window") {
                    Button(recorder.isRecording
                           ? "Press new shortcut…"
                           : settings.shortcut.symbolString) {
                        recorder.toggle()
                    }
                    .accessibilityLabel(recorder.isRecording
                        ? "Recording. Press the new shortcut, or Escape to cancel"
                        : "Open history shortcut, \(settings.shortcut.spokenString)")
                    .accessibilityHint(recorder.isRecording ? "" : "Press to record a new shortcut")
                }
                if let message = recorder.message {
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Button("Reset to \(Shortcut.defaultShortcut.symbolString)") {
                    recorder.stop(cancelled: false)
                    settings.shortcut = .defaultShortcut
                    Announcer.say("Shortcut reset to \(Shortcut.defaultShortcut.spokenString)")
                }
                .accessibilityLabel("Reset shortcut to \(Shortcut.defaultShortcut.spokenString)")
                .disabled(settings.shortcut == .defaultShortcut)
            }

            Section("History") {
                Picker("Keep up to", selection: $settings.historyLimit) {
                    ForEach([50, 100, 200, 500, 1000], id: \.self) { n in
                        Text("\(n) items").tag(n)
                    }
                }
                Toggle("Close the history window after copying", isOn: $settings.closeAfterCopy)
                Toggle("Skip passwords and other concealed items", isOn: $settings.ignoreConcealed)
                Button("Clear History…", role: .destructive) { confirmClear = true }
                    .disabled(store.items.isEmpty)
            }

            Section("General") {
                Toggle("Open copy++ at login", isOn: $openAtLogin)
                    .onChange(of: openAtLogin) { _, on in
                        do {
                            if on { try SMAppService.mainApp.register() }
                            else { try SMAppService.mainApp.unregister() }
                        } catch {
                            Announcer.say("Couldn't change the login setting. \(error.localizedDescription)")
                        }
                    }
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 440, minHeight: 460)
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
}
