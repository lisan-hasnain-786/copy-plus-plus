import AppKit
import SwiftUI

extension Notification.Name {
    static let historyWindowOpened = Notification.Name("CopyPlusPlusHistoryWindowOpened")
}

@MainActor
final class WindowManager {
    static let shared = WindowManager()

    private var historyWindow: NSWindow?
    private var settingsWindow: NSWindow?

    func toggleHistory() {
        if let w = historyWindow, w.isVisible, w.isKeyWindow {
            closeHistory()
        } else {
            showHistory()
        }
    }

    func showHistory() {
        if historyWindow == nil {
            historyWindow = makeWindow(title: "copy++ History",
                                       size: NSSize(width: 540, height: 580),
                                       resizable: true,
                                       autosave: "CopyPlusPlusHistory",
                                       content: HistoryView())
        }
        present(historyWindow)
        debugLog("history window shown, key=\(historyWindow?.isKeyWindow ?? false), items=\(HistoryStore.shared.items.count)")
        NotificationCenter.default.post(name: .historyWindowOpened, object: nil)
    }

    func closeHistory() {
        historyWindow?.orderOut(nil)
        debugLog("history window closed")
        returnFocusIfIdle()
    }

    func showSettings() {
        if settingsWindow == nil {
            settingsWindow = makeWindow(title: "copy++ Settings",
                                        size: NSSize(width: 480, height: 540),
                                        resizable: true,
                                        autosave: "CopyPlusPlusSettings",
                                        content: SettingsView())
        }
        present(settingsWindow)
    }

    private func present(_ window: NSWindow?) {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// When none of our windows are showing, hand focus back to the app
    /// you were using, so VoiceOver lands somewhere useful.
    private func returnFocusIfIdle() {
        let anyVisible = [historyWindow, settingsWindow].contains { $0?.isVisible == true }
        if !anyVisible { NSApp.hide(nil) }
    }

    private func makeWindow<V: View>(title: String, size: NSSize, resizable: Bool,
                                     autosave: String, content: V) -> NSWindow {
        var style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable]
        if resizable { style.insert(.resizable) }
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: style, backing: .buffered, defer: false)
        window.title = title
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: content)
        window.setContentSize(size)
        window.center()
        window.setFrameAutosaveName(autosave)
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification,
                                               object: window, queue: .main) { _ in
            // willClose fires while the window is still visible, so check next turn.
            DispatchQueue.main.async {
                MainActor.assumeIsolated { WindowManager.shared.returnFocusIfIdle() }
            }
        }
        return window
    }
}
