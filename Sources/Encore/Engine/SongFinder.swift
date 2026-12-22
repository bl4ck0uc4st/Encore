import Foundation

/// Keeps requests to a site at a polite pace, even when many songs load at once.
actor Pace {
    private let gap: Double
    private var next = 0.0

    init(perSecond: Double) { gap = 1 / perSecond }

    func wait() async throws {
        let now = ProcessInfo.processInfo.systemUptime
        let turn = max(now, next)
        next = turn + gap
        if turn > now { try await Task.sleep(for: .seconds(turn - now)) }
    }
}

/// Reads public song details from Spotify's embed pages.
struct SpotifyClient: Sendable {
    private static let pace = Pace(perSecond: 4)

    func collection(_ link: Link) async throws -> SpotifyCollection {
        switch link {
        case .spotify(let kind, let id):
            return try await collection(kind, id)
        case .spotifyShort(let url):
            let (final, page) = try await Web.resolve(url)
            if case .spotify(let kind, let id)? = LinkParser.first(in: final.absoluteString) { return try await collection(kind, id) }
            // Some short links open a page that forwards with a script.
            if let hit = page.range(of: #"https://open\.spotify\.com/(?:intl-[a-z-]+/)?(?:track|album|playlist|artist)/[0-9A-Za-z]{22}"#, options: .regularExpression),
               case .spotify(let kind, let id)? = LinkParser.first(in: String(page[hit])) {
                return try await collection(kind, id)
            }
            throw Problem(.spotify)
        default:
            throw Problem(.unsupported)
        }
    }

    private func collection(_ kind: SpotifyKind, _ id: String) async throws -> SpotifyCollection {
        try await Self.pace.wait()
        let html = String(decoding: try await page(SpotifyPage.embedAddress(kind, id)), as: UTF8.self)
        let result = SpotifyPage.collection(from: try SpotifyPage.entity(in: html), kind: kind, id: id)
        guard !result.tracks.isEmpty else { throw Problem(.spotify, details: "No songs were listed.") }
        return result
    }

    /// Cover and release date for one song. Playlists list neither, so each song asks for its own.
    func details(_ track: SpotifyTrack) async -> SpotifyTrack {
        guard track.artwork == nil || track.date == nil, let own = try? await collection(.track, track.id).tracks.first else { return track }
        var merged = track
        merged.artwork = track.artwork ?? own.artwork
        merged.date = track.date ?? own.date
        if own.artists.count > track.artists.count { merged.artists = own.artists }
        return merged
    }

    private func page(_ url: URL) async throws -> Data {
        for attempt in 0..<3 {
            let (data, response) = try await Web.data(URLRequest(url: url))
            switch response.statusCode {
            case 200..<300: return data
            case 429, 500...599:
                let wait = response.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? Double(attempt + 1) * 3
                try await Task.sleep(for: .seconds(min(wait, 30)))
            default: throw Problem(.spotify, details: "Spotify answered \(response.statusCode).")
            }
        }
        throw Problem(.spotify, details: "Spotify is limiting requests right now.")
    }
}

/// Finds a Spotify track on YouTube Music.
struct SongFinder: Sendable {
    private static let pace = Pace(perSecond: 8)
    var tools: ToolPaths?
    var settings = EngineSettings()

    private enum Shelf: String {
        case songs = "EgWKAQIIAWoKEAoQAxAEEAkQBQ=="
        case videos = "EgWKAQIQAWoKEAoQAxAEEAkQBQ=="
    }

    /// The best match, or nil when nothing comes close.
    func find(_ track: SpotifyTrack) async throws -> SongMatch? {
        let results = try await candidates(track)
        return SongMatcher.best(for: track, in: results)
    }

    func candidates(_ track: SpotifyTrack) async throws -> [SongCandidate] {
        let title = SongMatcher.core(track.title)
        let query = ([track.artists.first ?? ""] + [title]).filter { !$0.isEmpty }.joined(separator: " ")
        var found: [SongCandidate] = []
        var failure: Error?
        do {
            found = try await search(query, .songs)
            if SongMatcher.best(for: track, in: found)?.verdict != .accept {
                found += try await search(query, .videos)
            }
        } catch {
            try Task.checkCancellation()
            failure = error
        }
        // The slower route through yt-dlp still works if YouTube Music changes its answers.
        if found.isEmpty, let tools {
            found = try await searchWithTool(query, tools)
        } else if found.isEmpty, let failure {
            throw Problem.wrap(failure)
        }
        var seen = Set<String>()
        return found.filter { seen.insert($0.id).inserted }
    }

    /// What YouTube Music lists for words someone typed.
    func songs(for words: String) async throws -> [SongCandidate] { try await search(words, .songs, limit: 25) }

    private func search(_ query: String, _ shelf: Shelf, limit: Int = 12) async throws -> [SongCandidate] {
        try await Self.pace.wait()
        var request = URLRequest(url: URL(string: "https://music.youtube.com/youtubei/v1/search?prettyPrint=false")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("https://music.youtube.com", forHTTPHeaderField: "Origin")
        request.setValue("https://music.youtube.com/", forHTTPHeaderField: "Referer")
        let day = Self.day.string(from: Date())
        let body: [String: Any] = [
            "context": ["client": ["clientName": "WEB_REMIX", "clientVersion": "1.\(day).01.00", "hl": "en", "gl": "US"]],
            "query": query,
            "params": shelf.rawValue,
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await Web.data(request)
        guard response.statusCode == 200 else { throw Problem(.slowDown, details: "YouTube Music answered \(response.statusCode).") }
        return Array(MusicResults.songs(in: try JSON(data: data)).prefix(limit))
    }

    /// YouTube names its own versions after the day.
    static let day: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyyMMdd"
        return formatter
    }()

    private func searchWithTool(_ query: String, _ tools: ToolPaths) async throws -> [SongCandidate] {
        let result = try await HelperProcess.capture(tools.ytdlp, EngineArguments.search(query, count: 8, tools: tools, settings: settings),
                                                     environment: tools.environment)
        guard result.exit.isSuccess, let json = try? JSON(text: result.output) else { throw Problem.classify(result.errors) }
        return json["entries"].array.compactMap { item in
            guard let id = item["id"].string, LinkParser.isVideoID(id) else { return nil }
            var candidate = SongCandidate(id: id, title: item["title"].string ?? "", channel: item["channel"].string ?? item["uploader"].string ?? "",
                                          duration: item["duration"].number, views: item["view_count"].number)
            candidate.isVerified = item["channel_is_verified"].bool ?? false
            candidate.artwork = YouTubeArtwork.standard(id)
            return candidate
        }
    }
}
