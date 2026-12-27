import SwiftUI
import AppKit

@MainActor
struct HistoryView: View {
    @ObservedObject var store = HistoryStore.shared
    @ObservedObject var settings = AppSettings.shared

    @State private var query = ""
    @State private var selection: ClipItem.ID?
    @State private var confirmClear = false
    @State private var countAnnouncement: Task<Void, Never>?
    @FocusState private var focus: Field?

    enum Field { case search, list }

    private var filtered: [ClipItem] { store.items.matching(query) }

    var body: some View {
        VStack(spacing: 0) {
            searchBar
            Divider()
            content
            Divider()
            bottomBar
        }
        .frame(minWidth: 420, minHeight: 360)
        .onExitCommand { WindowManager.shared.closeHistory() }
        .onAppear(perform: resetForOpen)
        .onReceive(NotificationCenter.default.publisher(for: .historyWindowOpened)) { _ in
            resetForOpen()
        }
        .confirmationDialog("Clear all copied items?", isPresented: $confirmClear) {
            Button("Clear All", role: .destructive) {
                store.clear()
                selection = nil
                focus = .search
                Announcer.say("History cleared")
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This can't be undone.")
        }
    }

    // MARK: Pieces

    private var searchBar: some View {
        HStack(spacing: 8) {
            TextField("Search history", text: $query)
                .textFieldStyle(.roundedBorder)
                .focused($focus, equals: .search)
                .accessibilityLabel("Search history")
                .accessibilityHint("Type to filter. Press Down Arrow or Return to move to the list.")
                .onSubmit(moveToList)
                .onKeyPress(.downArrow) { moveToList(); return .handled }
                .onChange(of: query) {
                    // An item hidden by the search must not stay selected: Return or Delete would act on it.
                    selection = filtered.selection(keeping: selection)
                    announceCountSoon()
                }

            Text("\(filtered.count) \(filtered.count == 1 ? "item" : "items")")
                .font(.callout)
                .foregroundStyle(.secondary)
                .monospacedDigit()

            // Command F jumps to the search field.
            Button("Find") { focus = .search }
                .keyboardShortcut("f", modifiers: .command)
                .focusable(false)
                .frame(width: 0, height: 0)
                .opacity(0)
                .accessibilityHidden(true)
        }
        .padding(10)
    }

    @ViewBuilder
    private var content: some View {
        if filtered.isEmpty {
            ContentUnavailableView(
                store.items.isEmpty ? "Nothing copied yet" : "No matches",
                systemImage: "doc.on.clipboard",
                description: Text(store.items.isEmpty
                                  ? "Copy some text or an image and it will appear here."
                                  : "Try a different search.")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List(filtered, selection: $selection) { item in
                ClipRow(item: item)
                    .tag(item.id)
                    .accessibilityAction { ClipActions.copy(item, fromWindow: true) }
                    .accessibilityAction(named: "Copy") { ClipActions.copy(item, fromWindow: true) }
                    .accessibilityAction(named: "Delete") { delete(item) }
            }
            .listStyle(.inset)
            .focused($focus, equals: .list)
            .accessibilityLabel("Copied items")
            .accessibilityHint("Return or Space copies the selected item. Delete removes it. Escape closes the window.")
            .onKeyPress(.return) { copySelected(); return .handled }
            .onKeyPress(.space) { copySelected(); return .handled }
            // The Delete key types U+007F, which `.delete` alone does not match.
            .onKeyPress(keys: [.delete, .deleteForward, KeyEquivalent("\u{7F}")]) { _ in deleteSelected(); return .handled }
            .contextMenu(forSelectionType: ClipItem.ID.self) { ids in
                if let item = lookup(ids.first) {
                    Button("Copy") { ClipActions.copy(item, fromWindow: true) }
                    Button("Delete", role: .destructive) { delete(item) }
                }
            } primaryAction: { ids in
                // Double-click.
                if let item = lookup(ids.first) { ClipActions.copy(item, fromWindow: true) }
            }
        }
    }

    private var bottomBar: some View {
        HStack {
            Toggle("Dark mode", isOn: $settings.darkMode)
                .toggleStyle(.switch)
                .keyReachable { settings.darkMode.toggle() }
            Spacer()
            Button("Clear All…") { confirmClear = true }
                .keyReachable { confirmClear = true }
                .disabled(store.items.isEmpty)
            Button("Settings…") { WindowManager.shared.showSettings() }
                .keyboardShortcut(",", modifiers: .command)
                .keyReachable { WindowManager.shared.showSettings() }
        }
        .padding(10)
    }

    // MARK: Actions

    private func lookup(_ id: ClipItem.ID?) -> ClipItem? {
        guard let id else { return nil }
        return filtered.first { $0.id == id }
    }

    private func resetForOpen() {
        query = ""
        selection = store.items.first?.id
        debugLog("history reset: selected first of \(store.items.count)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            MainActor.assumeIsolated {
                focus = store.items.isEmpty ? .search : .list
            }
        }
    }

    private func moveToList() {
        guard !filtered.isEmpty else { return }
        selection = filtered.selection(keeping: selection)
        focus = .list
    }

    private func copySelected() {
        if let item = lookup(selection) { ClipActions.copy(item, fromWindow: true) }
    }

    private func deleteSelected() {
        if let item = lookup(selection) { delete(item) }
    }

    private func delete(_ item: ClipItem) {
        let list = filtered
        if let index = list.firstIndex(of: item) {
            let next = index + 1 < list.count ? list[index + 1] : (index > 0 ? list[index - 1] : nil)
            selection = next?.id
        }
        store.delete(item)
        Announcer.say("Deleted")
    }

    private func announceCountSoon() {
        countAnnouncement?.cancel()
        let count = filtered.count
        countAnnouncement = Task {
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled else { return }
            Announcer.say(count == 0 ? "No matches" : "\(count) \(count == 1 ? "item" : "items")")
        }
    }
}

extension [ClipItem] {
    func matching(_ query: String) -> [ClipItem] {
        guard !query.isEmpty else { return self }
        return filter { item in
            (item.text ?? "").localizedCaseInsensitiveContains(query)
                || (item.sourceApp ?? "").localizedCaseInsensitiveContains(query)
                || (item.kind == .image && "image".localizedCaseInsensitiveContains(query))
        }
    }

    /// The selection if it is still in the list, or the first item.
    func selection(keeping id: ClipItem.ID?) -> ClipItem.ID? {
        contains { $0.id == id } ? id : first?.id
    }
}

/// macOS leaves these controls out of the Tab order until "Keyboard navigation" is switched on
/// in System Settings. This puts them in it either way; Space and Return use them.
private struct KeyReachable: ViewModifier {
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        if NSApp.isFullKeyboardAccessEnabled {
            content
        } else {
            content.focusable(isEnabled).onKeyPress(keys: [.space, .return], phases: .down) { _ in
                action()
                return .handled
            }
        }
    }
}

extension View {
    func keyReachable(_ action: @escaping () -> Void) -> some View { modifier(KeyReachable(action: action)) }
}

@MainActor
struct ClipRow: View {
    let item: ClipItem

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if item.kind == .image, let image = HistoryStore.shared.thumbnail(for: item) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 64, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            } else {
                Image(systemName: item.kind == .image ? "photo" : "text.alignleft")
                    .frame(width: 24)
                    .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.kind == .image ? item.menuTitle : item.previewText)
                    .lineLimit(3)
                Text(item.metaLine)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.spokenLabel)
    }
}
