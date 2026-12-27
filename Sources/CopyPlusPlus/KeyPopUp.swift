import AppKit
import SwiftUI

// macOS leaves menus out of the Tab order until "Keyboard navigation" is switched on in System
// Settings. An app can't turn that setting on for itself, so this menu doesn't depend on it.

/// A pop-up menu that Tab always reaches. Space opens it.
struct KeyPopUp<Value: Hashable>: NSViewRepresentable {
    struct Group {
        var title: String? = nil
        var items: [(value: Value, name: String)]
    }

    let label: String
    @Binding var selection: Value
    let groups: [Group]
    /// Puts the keyboard here as soon as it appears.
    var takesFocus = false

    init(_ label: String, selection: Binding<Value>, groups: [Group], takesFocus: Bool = false) {
        self.label = label
        _selection = selection
        self.groups = groups
        self.takesFocus = takesFocus
    }

    init(_ label: String, selection: Binding<Value>, items: [(value: Value, name: String)], takesFocus: Bool = false) {
        self.init(label, selection: selection, groups: [Group(items: items)], takesFocus: takesFocus)
    }

    private var items: [(value: Value, name: String)] { groups.flatMap(\.items) }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> KeyPopUpButton {
        let button = KeyPopUpButton(frame: .zero, pullsDown: false)
        button.takesFocus = takesFocus
        button.target = context.coordinator
        button.action = #selector(Coordinator.picked(_:))
        return button
    }

    func updateNSView(_ button: KeyPopUpButton, context: Context) {
        context.coordinator.parent = self
        let titles = groups.flatMap { [$0.title ?? ""] + $0.items.map(\.name) }
        if context.coordinator.titles != titles {
            context.coordinator.titles = titles
            button.removeAllItems()
            var tag = 0
            for group in groups {
                if let title = group.title { button.menu?.addItem(.sectionHeader(title: title)) }
                for item in group.items {
                    // Added directly, because NSPopUpButton merges items with the same name.
                    let choice = NSMenuItem(title: item.name, action: nil, keyEquivalent: "")
                    choice.tag = tag
                    button.menu?.addItem(choice)
                    tag += 1
                }
            }
        }
        let chosen = items.firstIndex { $0.value == selection }
        button.select(chosen.flatMap { index in button.itemArray.first { $0.tag == index && !$0.isSectionHeader } })
        button.isEnabled = context.environment.isEnabled
        button.setAccessibilityLabel(label)
    }

    final class Coordinator: NSObject {
        var parent: KeyPopUp
        var titles: [String] = []
        init(_ parent: KeyPopUp) { self.parent = parent }

        @objc func picked(_ sender: NSPopUpButton) {
            let items = parent.items
            guard let tag = sender.selectedItem?.tag, items.indices.contains(tag) else { return }
            parent.selection = items[tag].value
        }
    }
}

final class KeyPopUpButton: NSPopUpButton {
    var takesFocus = false

    override var acceptsFirstResponder: Bool { isEnabled }
    override var canBecomeKeyView: Bool { isEnabled && !isHiddenOrHasHiddenAncestor }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard takesFocus, window != nil else { return }
        DispatchQueue.main.async { [weak self] in _ = self?.window?.makeFirstResponder(self) }
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 49 { performClick(nil); return } // Space opens the menu
        if !moveFocus(for: event) { super.keyDown(with: event) }
    }
}

extension NSView {
    /// Moves the keyboard for Tab and Shift+Tab. Returns false for any other key.
    func moveFocus(for event: NSEvent) -> Bool {
        guard event.keyCode == 48 else { return false }
        if event.modifierFlags.contains(.shift) { window?.selectPreviousKeyView(self) } else { window?.selectNextKeyView(self) }
        return true
    }
}
