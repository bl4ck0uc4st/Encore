import AVFoundation
import Foundation

/// One thing to play.
struct StagePiece: Identifiable, Hashable {
    enum Kind { case film, sound, picture }

    /// Its place in the running order, counting from zero.
    let id: Int
    let file: URL
    var title: String
    var artist = ""
    var duration: Double?
    /// Set once macOS has turned the file down.
    var isRefused = false

    var kind: Kind { Self.kind(of: file) }

    static func kind(of file: URL) -> Kind {
        switch file.pathExtension.lowercased() {
        case "gif": return .picture
        case "mp4", "m4v", "mov", "mkv", "webm", "avi": return .film
        default: return .sound
        }
    }
}

/// The running order. It knows nothing about sound, which keeps its rules easy to test.
struct SetList: Hashable {
    /// "Previous" starts the song over once this much of it has been heard, as every player does.
    static let restartsAfter = 3.0

    private(set) var pieces: [StagePiece]
    private(set) var index: Int
    /// The places in the order they're played.
    private(set) var order: [Int]
    private(set) var isShuffled = false
    /// Starts over at the end.
    var repeats = false

    init(_ pieces: [StagePiece], startingAt index: Int = 0) {
        self.pieces = pieces
        self.index = pieces.indices.contains(index) ? index : 0
        order = Array(pieces.indices)
    }

    var current: StagePiece? { pieces.indices.contains(index) ? pieces[index] : nil }
    var isPlaylist: Bool { pieces.count > 1 }
    /// Neighbours skip files macOS can't open.
    var following: Int? {
        let place = order.firstIndex(of: index) ?? 0
        return order.dropFirst(place + 1).first { !pieces[$0].isRefused } ?? (repeats ? order.first { !pieces[$0].isRefused } : nil)
    }
    var preceding: Int? { order.prefix(order.firstIndex(of: index) ?? 0).last { !pieces[$0].isRefused } }

    /// What's playing stays on, and everything else is mixed behind it. Off puts the order back.
    mutating func shuffle(_ on: Bool) {
        isShuffled = on
        order = on ? [index] + pieces.indices.filter { $0 != index }.shuffled() : Array(pieces.indices)
        if pieces.isEmpty { order = [] }
    }

    mutating func restart() { index = order.first ?? 0 }

    @discardableResult
    mutating func advance() -> Bool {
        guard let following else { return false }
        index = following
        return true
    }

    /// Returns false when the current piece should start over instead.
    mutating func goBack(from seconds: Double) -> Bool {
        guard seconds <= Self.restartsAfter, let preceding else { return false }
        index = preceding
        return true
    }

    @discardableResult
    mutating func pick(_ place: Int) -> Bool {
        guard pieces.indices.contains(place) else { return false }
        index = place
        return true
    }

    mutating func refuse(_ place: Int) {
        guard pieces.indices.contains(place) else { return }
        pieces[place].isRefused = true
    }

    mutating func describe(_ place: Int, with tags: SongTags) {
        guard pieces.indices.contains(place) else { return }
        if let title = tags.title, !title.isEmpty { pieces[place].title = title }
        if let artist = tags.artist, !artist.isEmpty { pieces[place].artist = artist }
        if let duration = tags.duration, duration > 0 { pieces[place].duration = duration }
    }
}

extension SetList {
    /// The playable files of a saved item, in order.
    init(_ item: HistoryItem, exists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }) {
        let files = item.fileURLs.filter { $0.pathExtension.lowercased() != "m3u8" && exists($0) }
        self.init(files.enumerated().map { place, file in
            guard files.count > 1 else {
                return StagePiece(id: place, file: file, title: item.title, artist: item.subtitle, duration: item.duration)
            }
            let name = SongName.read(file)
            return StagePiece(id: place, file: file, title: name.title, artist: name.artist)
        })
    }
}

/// Reads "Artist - Title" and "03 Title" file names, for files that carry no tags.
enum SongName {
    static func read(_ file: URL) -> (title: String, artist: String) {
        var name = file.deletingPathExtension().lastPathComponent
        if let number = name.range(of: #"^\d{2,3} (?=\S)"#, options: .regularExpression) { name.removeSubrange(number) }
        guard let dash = name.range(of: " - "), dash.lowerBound > name.startIndex, dash.upperBound < name.endIndex else { return (name, "") }
        return (String(name[dash.upperBound...]), String(name[..<dash.lowerBound]))
    }
}

/// What a sound file says about itself.
struct SongTags: Sendable, Hashable {
    var title: String?
    var artist: String?
    var duration: Double?

    static func read(_ file: URL) async -> SongTags {
        let asset = AVURLAsset(url: file)
        var tags = SongTags()
        if let length = try? await asset.load(.duration), length.isNumeric { tags.duration = length.seconds }
        for entry in (try? await asset.load(.commonMetadata)) ?? [] {
            if entry.commonKey == .commonKeyTitle {
                tags.title = try? await entry.load(.stringValue)
            } else if entry.commonKey == .commonKeyArtist {
                tags.artist = try? await entry.load(.stringValue)
            }
        }
        return tags
    }

    static func cover(_ file: URL) async -> Data? {
        for entry in (try? await AVURLAsset(url: file).load(.commonMetadata)) ?? [] where entry.commonKey == .commonKeyArtwork {
            if let picture = try? await entry.load(.dataValue) { return picture }
        }
        return nil
    }
}

/// Turns moments into sample numbers and back.
enum SongClock {
    /// The sample to start from. It always leaves something to play.
    static func frame(at seconds: Double, rate: Double, length: Int64) -> Int64 {
        guard length > 0, rate > 0, seconds.isFinite else { return 0 }
        return min(length - 1, max(0, Int64((seconds * rate).rounded())))
    }

    static func seconds(_ frames: Int64, rate: Double) -> Double { rate > 0 ? Double(frames) / rate : 0 }

    /// Where a place on the scrubber falls in the song.
    static func moment(at share: Double, of duration: Double) -> Double { min(1, max(0, share)) * max(0, duration) }
}
