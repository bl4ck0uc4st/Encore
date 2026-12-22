import Foundation

/// A finished download. A playlist counts as one entry with many files.
struct HistoryItem: Codable, Identifiable, Hashable {
    enum Kind: String, Codable { case video, audio, song, collection }

    var id: UUID
    var kind: Kind
    var title: String
    var subtitle: String
    var summary: String
    var files: [String]
    var folder: String
    var bytes: Int64
    var duration: Double?
    var date: Date
    var page: URL?
    /// File name inside the artwork folder.
    var artwork: String?

    var fileURLs: [URL] { files.map { URL(filePath: $0) } }
    var firstFile: URL? { files.first.map { URL(filePath: $0) } }
    var artworkURL: URL? { artwork.map { Places.artwork.appending(path: $0) } }
    var exists: Bool { files.contains { FileManager.default.fileExists(atPath: $0) } }
}

@MainActor
final class HistoryStore: ObservableObject {
    @Published private(set) var items: [HistoryItem] = []
    private let isTemporary: Bool
    private static let limit = 1000

    init(items: [HistoryItem]? = nil) {
        isTemporary = items != nil
        if let items {
            self.items = items
        } else if let data = try? Data(contentsOf: Places.history), let saved = try? JSONDecoder().decode([Lenient<HistoryItem>].self, from: data) {
            self.items = saved.compactMap(\.value)
        }
    }

    func add(_ item: HistoryItem) {
        items.removeAll { $0.id == item.id }
        items.insert(item, at: 0)
        if items.count > Self.limit {
            for old in items[Self.limit...] { removeArtwork(old) }
            items.removeLast(items.count - Self.limit)
        }
        save()
    }

    /// Updates an entry without moving it.
    func replace(_ item: HistoryItem) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[index] = item
        save()
    }

    /// Forgets the entry. The downloaded files stay where they are.
    func remove(_ item: HistoryItem) {
        items.removeAll { $0.id == item.id }
        removeArtwork(item)
        save()
    }

    func clear() {
        items.forEach(removeArtwork)
        items = []
        save()
    }

    /// An earlier download of the same page and kind that's still on disk.
    func earlier(page: URL, kind: HistoryItem.Kind, summary: String) -> HistoryItem? {
        items.first { $0.page == page && $0.kind == kind && $0.summary == summary && $0.exists }
    }

    private func removeArtwork(_ item: HistoryItem) {
        guard !isTemporary, let url = item.artworkURL else { return }
        try? FileManager.default.removeItem(at: url)
    }

    private func save() {
        guard !isTemporary else { return }
        let encoder = JSONEncoder()
        guard let data = try? encoder.encode(items) else { return }
        try? FileManager.default.createDirectory(at: Places.support, withIntermediateDirectories: true)
        try? data.write(to: Places.history, options: .atomic)
    }
}
