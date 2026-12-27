import Foundation

enum SpotifyKind: String, Codable, Hashable {
    case track, album, playlist, artist
}

/// A reel, or a post that may hold several pictures and videos, on Instagram.
struct InstagramPost: Hashable, Sendable {
    enum Kind: String, Hashable, Sendable {
        case reel
        case post = "p"
    }

    var kind: Kind
    var id: String
    /// Which picture or video of the post. It counts from 1, the way Instagram does.
    var item: Int?

    /// The clean page address, without the part that says who shared it.
    var page: URL { URL(string: "https://www.instagram.com/\(kind.rawValue)/\(id)/" + (item.map { "?img_index=\($0)" } ?? ""))! }
    var whole: InstagramPost { InstagramPost(kind: kind, id: id) }
}

/// What a pasted address points to.
enum Link: Hashable {
    case video(id: String, list: String?, music: Bool)
    case playlist(id: String)
    case channel(URL)
    case spotify(SpotifyKind, String)
    case spotifyShort(URL)
    case instagram(InstagramPost)
    /// One from Instagram's Share button, which leads to a reel or post.
    case instagramShare(URL)
    case other(URL)

    var isSpotify: Bool {
        switch self {
        case .spotify, .spotifyShort: return true
        default: return false
        }
    }

    var isYouTube: Bool {
        switch self {
        case .video, .playlist, .channel: return true
        default: return false
        }
    }

    /// Everything on Instagram, also what Encore can't use from there.
    var isInstagram: Bool { site == .instagram }

    var site: Site {
        switch self {
        case .video, .playlist, .channel: return .youTube
        case .instagram, .instagramShare: return .instagram
        case .spotify, .spotifyShort: return .other
        case .other(let url): return Site(of: url)
        }
    }

    /// The clean page address, without tracking parameters.
    var url: URL {
        switch self {
        case .video(let id, _, let music):
            return URL(string: "https://\(music ? "music" : "www").youtube.com/watch?v=\(id)")!
        case .playlist(let id):
            return URL(string: "https://www.youtube.com/playlist?list=\(id)")!
        case .spotify(let kind, let id):
            return URL(string: "https://open.spotify.com/\(kind.rawValue)/\(id)")!
        case .instagram(let post):
            return post.page
        case .channel(let url), .spotifyShort(let url), .instagramShare(let url), .other(let url):
            return url
        }
    }

    var shortName: String {
        switch self {
        case .video(_, _, let music): return music ? "YouTube Music link" : "YouTube link"
        case .playlist: return "YouTube playlist"
        case .channel: return "YouTube channel"
        case .spotify(let kind, _): return "Spotify \(kind.rawValue)"
        case .spotifyShort: return "Spotify link"
        case .instagram(let post): return post.kind == .reel ? "Instagram reel" : "Instagram post"
        case .instagramShare: return "Instagram link"
        case .other(let url): return "Link from \(url.host()?.replacingOccurrences(of: "www.", with: "") ?? "the web")"
        }
    }
}

extension Link {
    /// Reads an address that Encore made itself. The first video of a post means only that one here, while in a
    /// pasted address it's just where every post begins.
    init(page: URL) {
        if let post = InstagramPost(page) { self = .instagram(post) } else { self = LinkParser.first(in: page.absoluteString) ?? .other(page) }
    }
}

enum LinkParser {
    static func first(in text: String) -> Link? { all(in: text).first }

    /// Finds every supported address in pasted or dropped text. Spotify copies a selection of
    /// songs as one address per line, so a long list is normal.
    static func all(in text: String, forDownload: Bool = false) -> [Link] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.utf8.count < 400_000 else { return [] }
        let separators = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "<>\"|"))
        let tokens = trimmed.components(separatedBy: separators).filter { !$0.isEmpty }
        var seen = Set<Link>()
        var links: [Link] = []
        for token in tokens {
            guard let link = parse(token, alone: tokens.count == 1, forDownload: forDownload), seen.insert(link).inserted else { continue }
            links.append(link)
        }
        return links
    }

    private static func parse(_ token: String, alone: Bool, forDownload: Bool) -> Link? {
        var text = token.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!'()[]{}\u{2018}\u{2019}\u{201C}\u{201D}"))
        if text.lowercased().hasPrefix("spotify:") { return spotifyURI(text) }
        let lower = text.lowercased()
        if !lower.hasPrefix("http://") && !lower.hasPrefix("https://") {
            guard !text.contains("://"), !text.contains("@") || lower.contains("youtube.com/") else { return nil }
            let known = ["youtube.com/", "www.youtube.com/", "m.youtube.com/", "music.youtube.com/", "youtu.be/",
                         "open.spotify.com/", "spotify.link/", "instagram.com/", "www.instagram.com/", "instagr.am/"]
            let looksLikeAddress = text.range(of: #"^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+/\S+$"#, options: .regularExpression) != nil
            guard known.contains(where: lower.hasPrefix) || (alone && looksLikeAddress) else { return nil }
            text = "https://" + text
        }
        guard let parts = URLComponents(string: text) ?? URLComponents(string: text.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? ""),
              let host = parts.host?.lowercased(), host.contains("."), let url = parts.url else { return nil }
        if isYouTube(host) { return youTube(parts, host: host) }
        if host == "open.spotify.com" || host == "play.spotify.com" { return spotify(path: parts.path) }
        if ["spotify.link", "www.spotify.link", "spoti.fi", "spotify.app.link"].contains(host) { return .spotifyShort(url) }
        if isInstagram(host) { return instagram(url, forDownload: forDownload) }
        return .other(url)
    }

    // MARK: YouTube

    static func isYouTube(_ host: String) -> Bool {
        host == "youtu.be" || ["youtube.com", "youtube-nocookie.com"].contains { host == $0 || host.hasSuffix("." + $0) }
    }

    private static func youTube(_ parts: URLComponents, host: String) -> Link? {
        let query = Dictionary((parts.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
        let path = parts.path.split(separator: "/").map(String.init)
        let music = host.hasPrefix("music.")
        let list = query["list"].flatMap { isListID($0) ? $0 : nil }
        // Lists that start with RD are endless mixes made for one listener, so keep just the video.
        let playableList = list.flatMap { $0.hasPrefix("RD") ? nil : $0 }

        if host == "youtu.be", let id = path.first, isVideoID(id) { return .video(id: id, list: playableList, music: false) }
        if let id = query["v"], isVideoID(id) { return .video(id: id, list: playableList, music: music) }
        switch path.first?.lowercased() {
        case "shorts", "live", "embed", "v":
            if path.count > 1, isVideoID(path[1]) { return .video(id: path[1], list: playableList, music: music) }
        case "playlist", "watch":
            if let list { return .playlist(id: list) }
        case "browse":
            if path.count > 1, path[1].hasPrefix("VL") { return .playlist(id: String(path[1].dropFirst(2))) }
            // An album on YouTube Music. yt-dlp finds the playlist behind it.
            if path.count > 1, path[1].hasPrefix("MPRE"), let url = parts.url { return .other(url) }
        case "channel", "c", "user":
            if path.count > 1 { return channel("\(path[0])/\(path[1])", tab: path.dropFirst(2).first) }
        case let handle? where handle.hasPrefix("@"):
            return channel(path[0], tab: path.dropFirst().first)
        default:
            break
        }
        return nil
    }

    /// The moment a link was copied at: "?t=1m5s", "&t=65" or "#t=65", and an end if there is one.
    static func moment(in text: String) -> (start: Double, end: Double?)? {
        guard let match = text.range(of: #"https?://\S+"#, options: .regularExpression) ?? text.range(of: #"\S+/\S+"#, options: .regularExpression),
              let parts = URLComponents(string: String(text[match])) else { return nil }
        var items = parts.queryItems ?? []
        items += URLComponents(string: "?" + (parts.fragment ?? ""))?.queryItems ?? []
        func seconds(_ names: [String]) -> Double? {
            items.first { names.contains($0.name) }?.value.flatMap(Self.seconds)
        }
        let start = seconds(["t", "start", "time_continue"]), end = seconds(["end"])
        guard let start = start ?? (end == nil ? nil : 0), start > 0 || end != nil else { return nil }
        return (start, end.flatMap { $0 > start ? $0 : nil })
    }

    /// Reads 65, 65s, 1m5s, 1h2m3s and 1:05.
    private static func seconds(_ text: String) -> Double? {
        if let plain = Wording.seconds(from: text) { return plain }
        var total = 0.0, number = ""
        for letter in text.lowercased() {
            if letter.isASCII, letter.isNumber || letter == "." {
                number.append(letter)
                continue
            }
            guard let value = Double(number), let unit = ["h": 3600.0, "m": 60, "s": 1][letter] else { return nil }
            total += value * unit
            number = ""
        }
        return number.isEmpty ? total : Double(number).map { total + $0 }
    }

    private static func channel(_ name: String, tab: String?) -> Link? {
        let tab = tab.flatMap { ["shorts", "streams"].contains($0) ? $0 : nil } ?? "videos"
        return URL(string: "https://www.youtube.com/\(name)/\(tab)").map { .channel($0) }
    }

    static func isVideoID(_ text: String) -> Bool {
        text.range(of: #"^[A-Za-z0-9_-]{11}$"#, options: .regularExpression) != nil
    }

    private static func isListID(_ text: String) -> Bool {
        text.range(of: #"^[A-Za-z0-9_-]{2,64}$"#, options: .regularExpression) != nil
    }

    // MARK: Instagram

    static func isInstagram(_ host: String) -> Bool { ["instagram.com", "instagr.am"].contains { host == $0 || host.hasSuffix("." + $0) } }

    private static func instagram(_ url: URL, forDownload: Bool) -> Link {
        if var post = InstagramPost(url) {
            // The normal picker starts at the whole post. A shortcut must respect even index 1.
            if post.item == 1, !forDownload { post.item = nil }
            return .instagram(post)
        }
        let path = url.path().split(separator: "/")
        return path.count > 1 && path[0] == "share" ? .instagramShare(url) : .other(url)
    }

    // MARK: Spotify

    private static func spotify(path: String) -> Link? {
        var parts = path.split(separator: "/").map(String.init)
        if let first = parts.first, first.lowercased().hasPrefix("intl-") { parts.removeFirst() }
        if parts.first == "embed" { parts.removeFirst() }
        if parts.count >= 4, parts[0] == "user", parts[2] == "playlist" { parts.removeFirst(2) }
        guard parts.count >= 2, let kind = SpotifyKind(rawValue: parts[0].lowercased()), isSpotifyID(parts[1]) else { return nil }
        return .spotify(kind, parts[1])
    }

    private static func spotifyURI(_ text: String) -> Link? {
        var parts = text.split(separator: ":").map(String.init)
        guard parts.count >= 3 else { return nil }
        parts.removeFirst()
        if parts.count >= 4, parts[0] == "user" { parts.removeFirst(2) }
        guard parts.count >= 2, let kind = SpotifyKind(rawValue: parts[0].lowercased()), isSpotifyID(parts[1]) else { return nil }
        return .spotify(kind, parts[1])
    }

    static func isSpotifyID(_ text: String) -> Bool {
        text.range(of: #"^[0-9A-Za-z]{22}$"#, options: .regularExpression) != nil
    }
}

extension InstagramPost {
    /// Reads instagram.com/reel/…, /reels/…, /p/… and /tv/…, also with someone's name in front.
    init?(_ address: URL) {
        guard let parts = URLComponents(url: address, resolvingAgainstBaseURL: true), LinkParser.isInstagram(parts.host?.lowercased() ?? "") else { return nil }
        let kinds: [String: Kind] = ["reel": .reel, "reels": .reel, "p": .post, "tv": .post]
        var path = parts.path.split(separator: "/").map(String.init)
        if path.count > 2, path[0] != "share", kinds[path[0].lowercased()] == nil { path.removeFirst() }
        // /reels/audio/… is the page of a song, not a reel.
        guard path.count > 1, let kind = kinds[path[0].lowercased()], path[1] != "audio",
              path[1].range(of: #"^[A-Za-z0-9_-]{5,64}$"#, options: .regularExpression) != nil else { return nil }
        var item: Int?
        if kind == .post, let index = parts.queryItems?.first(where: { $0.name == "img_index" }) {
            guard let value = index.value.flatMap(Int.init), (1...99).contains(value) else { return nil }
            item = value
        }
        self.init(kind: kind, id: path[1], item: item)
    }

    /// Finds the post a share link leads to, from where the browser ended up and what it was shown there.
    init?(arrivedAt place: URL, page: String) {
        // Someone who isn't signed in can end up at the door, which still says where the way was going.
        let next = URLComponents(url: place, resolvingAgainstBaseURL: true)?.queryItems?.first { $0.name == "next" }?.value
        var addresses: [URL?] = [place, next.flatMap { URL(string: $0, relativeTo: URL(string: "https://www.instagram.com"))?.absoluteURL }]
        for pattern in [#"property="og:url"\s+content="([^"]+)""#, #"rel="canonical"\s+href="([^"]+)""#] {
            guard let found = page.range(of: pattern, options: .regularExpression) else { continue }
            addresses.append(page[found].components(separatedBy: "\"").dropLast().last.flatMap(URL.init(string:)))
        }
        guard let post = addresses.compactMap({ $0 }).compactMap({ InstagramPost($0) }).first else { return nil }
        self = post
    }
}
