import Foundation

/// What someone typed into the field at the top.
enum Typed: Equatable {
    case nothing
    case link
    case words(String)

    /// Longer than any search that finds something.
    static let limit = 200

    init(_ text: String) {
        let parts = text.split(whereSeparator: \.isWhitespace)
        if parts.isEmpty {
            self = .nothing
        } else if LinkParser.first(in: text) != nil || parts.contains(where: { Self.address.isFound(in: $0.lowercased()) }) {
            self = .link
        } else {
            self = .words(String(parts.joined(separator: " ").prefix(Self.limit)).trimmingCharacters(in: .whitespaces))
        }
    }

    /// Part of an address, or one Encore can't use. Searching for it would only find nonsense.
    private static let address = Pattern(#"^[a-z][a-z0-9+.-]*://|^www\..|^spotify:.|^([a-z0-9-]+\.)*(youtube\.com|youtu\.be|spotify\.com|spotify\.link|instagram\.com|instagr\.am)(/|$)"#)
}

/// Video looks on YouTube, Audio on YouTube Music.
enum SearchKind: String, Hashable, Sendable {
    case videos, songs

    var site: String { self == .songs ? "YouTube Music" : "YouTube" }
}

/// A video or song that came up in a search.
struct SearchResult: Identifiable, Hashable, Sendable {
    let id: String
    var title: String
    /// The channel, or the artists of a song.
    var channel: String
    var duration: Double?
    var views: Double?
    /// "3 years ago", the way YouTube words it.
    var age: String?
    var album: String?
    /// Listed by YouTube Music as a song.
    var isSong = false
    var artwork: URL?
    /// Only set for videos on other sites, which have no number that YouTube knows.
    var address: URL?

    var link: Link { address.map(Link.init(page:)) ?? .video(id: id, list: nil, music: isSong) }

    /// Covers come in any size, and a list of large ones would be slow.
    var thumbnail: URL? {
        artwork.flatMap { URL(string: $0.absoluteString.replacingOccurrences(of: #"=w\d+-h\d+"#, with: "=w400-h400", options: .regularExpression)) }
    }

    /// The quiet line: a song's album, or how often a video was watched and how old it is.
    var note: String {
        if let album { return album }
        var parts: [String] = []
        if let views { parts.append(Wording.views(views)) }
        if let age { parts.append(parts.isEmpty ? age : age.prefix(1).lowercased() + age.dropFirst()) }
        return parts.joined(separator: ", ")
    }

    /// Everything on its row, in words that sound right when read aloud.
    var spoken: String {
        [title, channel, duration.map(Wording.spoken) ?? "", note].filter { !$0.isEmpty }.joined(separator: ". ")
    }
}

extension SearchResult {
    init(_ song: SongCandidate) {
        self.init(id: song.id, title: song.title, channel: song.channel, duration: song.duration, views: song.views, album: song.album,
                  isSong: song.isSong, artwork: song.artwork)
    }
}

/// The words someone searched for, and what came up. It lives in memory only.
struct SearchPage: Equatable {
    enum Phase: Equatable {
        case looking(isSlow: Bool)
        case found
        case failed(Problem)
    }

    var words: String
    var kind: SearchKind
    var results: [SearchResult] = []
    var phase = Phase.looking(isSlow: false)
    /// Said about the results in place of where they were found.
    var note: String?

    var isLooking: Bool { if case .looking = phase { return true } else { return false } }
}

extension SearchPage {
    /// The videos of a playlist, to open one of them.
    init(picking list: PlaylistInfo) {
        self.init(words: list.title, kind: .videos)
        results = list.entries.filter(\.isAvailable).enumerated().map { index, entry in
            let isYouTube = LinkParser.first(in: entry.page.absoluteString)?.isYouTube == true
            // The videos of one post all have the same title and the same maker.
            let maker = entry.media == nil ? entry.channel : "Video \(index + 1) of \(list.entries.count)"
            return SearchResult(id: entry.id, title: entry.title, channel: maker, duration: entry.duration, artwork: entry.artwork, address: isYouTube ? nil : entry.page)
        }
        phase = .found
        note = "Pick the video you want to trim"
    }
}

/// Reads YouTube's search results. YouTube is moving from one kind of item to another, so an answer
/// can hold either, or both.
enum VideoResults {
    static func videos(in json: JSON) -> [SearchResult] {
        unique(json.all("videoRenderer", "lockupViewModel").compactMap { older($0) ?? newer($0) })
    }

    /// The same from yt-dlp's answer.
    static func videos(fromTool json: JSON) -> [SearchResult] {
        unique(json["entries"].array.compactMap { item in
            guard let id = item["id"].string, LinkParser.isVideoID(id), let title = item["title"].string,
                  !["is_live", "is_upcoming"].contains(item["live_status"].string ?? "") else { return nil }
            return SearchResult(id: id, title: title, channel: item["channel"].string ?? item["uploader"].string ?? "",
                                duration: item["duration"].number, views: item["view_count"].number, artwork: YouTubeArtwork.standard(id))
        })
    }

    private static func unique(_ results: [SearchResult]) -> [SearchResult] {
        var seen = Set<String>()
        return results.filter { seen.insert($0.id).inserted }
    }

    private static func older(_ item: JSON) -> SearchResult? {
        guard let id = item["videoId"].string, LinkParser.isVideoID(id), let title = text(item["title"]) else { return nil }
        let corners = item["thumbnailOverlays"].array.map { $0["thumbnailOverlayTimeStatusRenderer"] }
        let badges = item["badges"].array.map { $0["metadataBadgeRenderer"] }
        let watched = text(item["viewCountText"]) ?? text(item["shortViewCountText"]) ?? ""
        let isOnAir = (corners + badges).contains { isLive($0["style"].string) }
        guard !isOnAir, !item["upcomingEventData"].exists, !audience.isFound(in: watched) else { return nil }

        var result = SearchResult(id: id, title: title, channel: "", artwork: YouTubeArtwork.standard(id))
        result.channel = text(item["ownerText"]) ?? text(item["longBylineText"]) ?? text(item["shortBylineText"]) ?? ""
        result.duration = length(text(item["lengthText"])) ?? corners.compactMap { length(text($0["text"])) }.first
        result.views = views(watched)
        result.age = text(item["publishedTimeText"])
        return result
    }

    /// The newer items don't say what each piece of text is, so its wording has to tell.
    private static func newer(_ item: JSON) -> SearchResult? {
        let details = item["metadata"]["lockupMetadataViewModel"]
        guard let id = item["contentId"].string, LinkParser.isVideoID(id), let title = text(details["title"]) else { return nil }
        if let kind = item["contentType"].string, !kind.hasSuffix("_VIDEO") { return nil }
        let corners = item["contentImage"].all("thumbnailBadgeViewModel")
        let isOnAir = corners.contains { isLive($0["badgeStyle"].string) || isLive($0["text"].string) }
        guard !isOnAir else { return nil }

        var result = SearchResult(id: id, title: title, channel: "", artwork: YouTubeArtwork.standard(id))
        result.duration = corners.compactMap { length($0["text"].string) }.first
        var others: [String] = []
        let rows = details["metadata"]["contentMetadataViewModel"]["metadataRows"].array
        for part in rows.flatMap({ $0["metadataParts"].array }) {
            guard let words = text(part["text"]) else { continue }
            if audience.isFound(in: words) { return nil }
            if let count = views(words) {
                result.views = result.views ?? count
            } else if ago.isFound(in: words) {
                result.age = result.age ?? words
            } else if result.channel.isEmpty, leadsToChannel(part) {
                result.channel = words
            } else {
                others.append(words)
            }
        }
        if result.channel.isEmpty { result.channel = others.first ?? "" }
        return result
    }

    private static func leadsToChannel(_ part: JSON) -> Bool {
        part["text"]["commandRuns"].all("browseId").contains { ($0.string ?? "").hasPrefix("UC") }
    }

    /// Text comes as one string, as "content", or in pieces that each have their own link.
    private static func text(_ json: JSON) -> String? {
        let pieces = json["runs"].array.compactMap { $0["text"].string }
        let whole = json["simpleText"].string ?? json["content"].string ?? pieces.joined()
        let plain = whole.replacingOccurrences(of: "\u{00A0}", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return plain.isEmpty ? nil : plain
    }

    /// Something on air can't be saved yet, and neither can something that hasn't started.
    private static func isLive(_ sign: String?) -> Bool { sign.map { onAir.isFound(in: $0) } ?? false }

    private static let onAir = Pattern(#"^live$|^upcoming$|^premiere$|_live(_now)?$|_upcoming$"#, ignoringCase: true)
    private static let audience = Pattern(#"^[\d.,]+[KMB]?\s+(people\s+)?(watching|waiting)(\s+now)?$"#, ignoringCase: true)
    private static let ago = Pattern(#"\b(second|minute|hour|day|week|month|year)s? ago$"#, ignoringCase: true)
    private static let clock = Pattern(#"^\d{1,3}(:\d{2}){1,2}$"#)
    private static let count = Pattern(#"^[\d.,]+[KMB]?\s+views?$"#, ignoringCase: true)

    /// 12:48 or 1:02:03. Anything else in that corner, such as "SHORTS", isn't a length.
    private static func length(_ text: String?) -> Double? {
        guard let text, clock.isFound(in: text) else { return nil }
        return Wording.seconds(from: text)
    }

    private static func views(_ text: String) -> Double? {
        if text.lowercased() == "no views" { return 0 }
        return count.isFound(in: text) ? MusicResults.viewCount(text) : nil
    }
}

extension Wording {
    /// 950 views, 34K views or 1.2M views. Rounded down, so 999,999 doesn't become 1000K.
    static func views(_ count: Double) -> String {
        let count = min(max(0, count), 999e9)
        if count < 1 { return "No views yet" }
        for (size, letter) in [(1e9, "B"), (1e6, "M"), (1e3, "K")] where count >= size {
            let part = count / size + 1e-9
            let tenths = part < 10 ? Int(part * 10) % 10 : 0
            return "\(Int(part))\(tenths > 0 ? ".\(tenths)" : "")\(letter) views"
        }
        return Self.count(Int(count), "view")
    }

    /// 12 minutes, 48 seconds. Read aloud, 12:48 sounds like a time of day.
    static func spoken(_ seconds: Double) -> String {
        let total = Int(max(0, seconds).rounded())
        let parts = [(total / 3600, "hour"), (total / 60 % 60, "minute"), (total % 60, "second")]
        return parts.filter { $0.0 > 0 }.map { count($0.0, $0.1) }.joined(separator: ", ")
    }
}
