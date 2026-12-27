import AppKit
import CryptoKit

struct ClipItem: Codable, Identifiable, Equatable {
    enum Kind: String, Codable { case text, image }

    let id: UUID
    var kind: Kind
    var text: String?
    var imageFile: String?
    var imageWidth: Int?
    var imageHeight: Int?
    var sourceApp: String?
    var date: Date
    var hash: String
}

extension ClipItem {
    static let relativeFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .full
        return f
    }()

    var trimmedText: String {
        (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// One line, short, for the menu bar menu.
    var menuTitle: String {
        switch kind {
        case .text:
            let line = trimmedText.components(separatedBy: .newlines).first ?? ""
            return line.count > 60 ? String(line.prefix(60)) + "…" : line
        case .image:
            return "Image \(imageWidth ?? 0) × \(imageHeight ?? 0)"
        }
    }

    /// Up to 300 characters of the text, for the history list.
    var previewText: String {
        let t = trimmedText
        return t.count > 300 ? String(t.prefix(300)) + "…" : t
    }

    var relativeDate: String {
        Self.relativeFormatter.localizedString(for: date, relativeTo: Date())
    }

    var metaParts: [String] {
        [sourceApp.map { "From \($0)" }, relativeDate].compactMap { $0 }
    }

    var metaLine: String { metaParts.joined(separator: " · ") }

    /// What VoiceOver reads for a row: content first, then where and when.
    var spokenLabel: String {
        var content: String
        switch kind {
        case .text:
            content = previewText
            let total = trimmedText.count
            if total > 300 { content += " (\(total) characters in total)" }
        case .image:
            content = "Image, \(imageWidth ?? 0) by \(imageHeight ?? 0) pixels"
        }
        return ([content] + metaParts).joined(separator: ". ")
    }
}

/// Keeps the history on disk in ~/Library/Application Support/copy++.
final class HistoryStore: ObservableObject {
    static let shared = HistoryStore()

    @Published private(set) var items: [ClipItem] = []

    private let folder: URL
    private let imagesFolder: URL
    private let indexURL: URL
    private let thumbnails = NSCache<NSString, NSImage>()

    /// Tests pass their own folder.
    init(folder: URL? = nil) {
        self.folder = folder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("copy++", isDirectory: true)
        let folder = self.folder
        imagesFolder = folder.appendingPathComponent("images", isDirectory: true)
        indexURL = folder.appendingPathComponent("history.json")
        try? FileManager.default.createDirectory(at: imagesFolder, withIntermediateDirectories: true)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        load()
    }

    // MARK: Adding

    func addText(_ text: String, source: String?) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let key = "t:" + Self.digest(Data(text.utf8))
        if moveToTop(key) { return }
        insert(ClipItem(id: UUID(), kind: .text, text: text, imageFile: nil,
                        imageWidth: nil, imageHeight: nil, sourceApp: source,
                        date: Date(), hash: key))
    }

    func addImage(png: Data, width: Int, height: Int, source: String?) {
        let key = "i:" + Self.digest(png)
        if moveToTop(key) { return }
        let id = UUID()
        let name = id.uuidString + ".png"
        do {
            try png.write(to: imagesFolder.appendingPathComponent(name), options: .atomic)
        } catch {
            return
        }
        insert(ClipItem(id: id, kind: .image, text: nil, imageFile: name,
                        imageWidth: width, imageHeight: height, sourceApp: source,
                        date: Date(), hash: key))
    }

    private func moveToTop(_ key: String) -> Bool {
        guard let i = items.firstIndex(where: { $0.hash == key }) else { return false }
        var item = items.remove(at: i)
        item.date = Date()
        items.insert(item, at: 0)
        save()
        return true
    }

    private func insert(_ item: ClipItem) {
        items.insert(item, at: 0)
        trim()
    }

    // MARK: Removing

    func trim() {
        let limit = AppSettings.shared.historyLimit
        while items.count > limit {
            removeFiles(for: items.removeLast())
        }
        save()
    }

    func delete(_ item: ClipItem) {
        removeFiles(for: item)
        items.removeAll { $0.id == item.id }
        save()
    }

    func clear() {
        items.forEach(removeFiles(for:))
        items = []
        save()
    }

    private func removeFiles(for item: ClipItem) {
        guard let file = item.imageFile else { return }
        thumbnails.removeObject(forKey: file as NSString)
        try? FileManager.default.removeItem(at: imagesFolder.appendingPathComponent(file))
    }

    // MARK: Images

    func imageData(for item: ClipItem) -> Data? {
        guard let file = item.imageFile else { return nil }
        return try? Data(contentsOf: imagesFolder.appendingPathComponent(file))
    }

    func thumbnail(for item: ClipItem) -> NSImage? {
        guard let file = item.imageFile else { return nil }
        if let cached = thumbnails.object(forKey: file as NSString) { return cached }
        guard let image = NSImage(contentsOf: imagesFolder.appendingPathComponent(file)) else { return nil }
        thumbnails.setObject(image, forKey: file as NSString)
        return image
    }

    // MARK: Disk

    private func load() {
        guard let data = try? Data(contentsOf: indexURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            items = try decoder.decode([ClipItem].self, from: data)
        } catch {
            // The next copy writes this file again, so keep what is in it.
            let name = "history-unreadable-\(Int(Date().timeIntervalSince1970)).json"
            try? FileManager.default.moveItem(at: indexURL, to: folder.appendingPathComponent(name))
        }
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(items) else { return }
        try? data.write(to: indexURL, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: indexURL.path)
    }

    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
