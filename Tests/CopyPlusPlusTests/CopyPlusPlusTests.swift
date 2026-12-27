import AppKit
import Carbon.HIToolbox
import SwiftUI
import XCTest
@testable import CopyPlusPlus

final class CopyPlusPlusTests: XCTestCase {
    private var folder: URL!
    private var defaults: UserDefaults!
    private let suite = "copyplusplus-tests"

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
        defaults.removePersistentDomain(forName: suite)
    }

    func testSearchNeverLeavesAHiddenItemSelected() {
        let store = HistoryStore(folder: folder)
        for text in ["apple", "banana", "cherry"] { store.addText(text, source: nil) }
        let cherry = store.items[0]
        XCTAssertEqual(cherry.text, "cherry")

        let found = store.items.matching("ban")
        XCTAssertEqual(found.map(\.text), ["banana"])
        XCTAssertEqual(found.selection(keeping: cherry.id), found[0].id)
        XCTAssertEqual(store.items.selection(keeping: cherry.id), cherry.id)
        XCTAssertNil(store.items.matching("nothing").selection(keeping: cherry.id))
    }

    func testUnreadableHistoryIsKept() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("damaged but precious".utf8).write(to: folder.appendingPathComponent("history.json"))
        HistoryStore(folder: folder).addText("new", source: nil)

        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        let kept = try XCTUnwrap(files.first { $0.lastPathComponent.hasPrefix("history-unreadable") })
        XCTAssertEqual(try String(contentsOf: kept, encoding: .utf8), "damaged but precious")
        XCTAssertEqual(HistoryStore(folder: folder).items.map(\.text), ["new"])
    }

    private func press(_ key: String, code: Int, _ flags: NSEvent.ModifierFlags) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                                       context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: UInt16(code)))
    }

    func testCopyAndPasteCannotBecomeTheShortcut() throws {
        let settings = AppSettings(defaults: defaults)
        let before = settings.shortcut
        let recorder = ShortcutRecorder(hotKeys: HotKeyManager { _ in noErr }, settings: { settings }, keyWindow: { nil })
        recorder.start()
        recorder.handle(try press("c", code: kVK_ANSI_C, .command))
        recorder.handle(try press("v", code: kVK_ANSI_V, .command))
        XCTAssertTrue(recorder.isRecording)
        XCTAssertEqual(settings.shortcut, before)
        XCTAssertTrue(try XCTUnwrap(recorder.message).contains("pasting"))
        recorder.stop(cancelled: true)
    }

    func testLeavingTheWindowStopsRecordingAndRestoresTheShortcut() {
        let settings = AppSettings(defaults: defaults)
        var registered: [Shortcut] = []
        let window = NSObject()
        let recorder = ShortcutRecorder(hotKeys: HotKeyManager { registered.append($0); return noErr },
                                        settings: { settings }, keyWindow: { window })
        recorder.start()
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
        XCTAssertFalse(recorder.isRecording)
        XCTAssertEqual(registered, [settings.shortcut])
    }

    func testARefusedShortcutIsReported() {
        let hotKeys = HotKeyManager { _ in OSStatus(eventHotKeyExistsErr) }
        XCTAssertFalse(hotKeys.apply(.defaultShortcut, announce: false))
        XCTAssertTrue(hotKeys.problemMessage?.contains("Control Shift V") == true)
    }

    /// The menu must be reachable whatever macOS's Keyboard navigation setting says.
    @MainActor
    func testAMenuTakesTheKeyboardAndReportsTheChoice() throws {
        var chosen = 1
        let view = NSHostingView(rootView: KeyPopUp("Size", selection: .init(get: { chosen }, set: { chosen = $0 }),
                                                    items: [(1, "One"), (2, "Two")]))
        view.frame = NSRect(x: 0, y: 0, width: 200, height: 40)
        let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        func find(_ view: NSView) -> KeyPopUpButton? { view as? KeyPopUpButton ?? view.subviews.lazy.compactMap(find).first }
        let button = try XCTUnwrap(find(view))
        XCTAssertTrue(button.canBecomeKeyView)
        XCTAssertEqual(button.accessibilityLabel(), "Size")
        XCTAssertEqual(button.titleOfSelectedItem, "One")
        button.selectItem(withTitle: "Two")
        button.sendAction(button.action, to: button.target)
        XCTAssertEqual(chosen, 2)
    }
}
