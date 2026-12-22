import Foundation

/// Reads the public pages Spotify serves for its embedded player. They hold names, lengths and
/// covers only. No sound comes from Spotify.
enum SpotifyPage {
    static func embedAddress(_ kind: SpotifyKind, _ id: String) -> URL {
        URL(string: "https://open.spotify.com/embed/\(kind.rawValue)/\(id)")!
    }

    /// The page's data block, as JSON.
    static func entity(in html: String) throws -> JSON {
        guard let marker = html.range(of: "id=\"__NEXT_DATA__\""),
              let open = html.range(of: ">", range: marker.upperBound..<html.endIndex),
              let close = html.range(of: "</script>", range: open.upperBound..<html.endIndex) else {
            throw Problem(.spotify, details: "The page had no song data.")
        }
        let props = try JSON(text: String(html[open.upperBound..<close.lowerBound]))["props"]["pageProps"]
        let entity = props["state"]["data"]["entity"]
        guard entity["name"].exists || entity["title"].exists else {
            throw Problem(.spotify, details: "Spotify answered with status \(props["status"].int.map(String.init) ?? "unknown").")
        }
        return entity
    }

    static func collection(from entity: JSON, kind: SpotifyKind, id: String) -> SpotifyCollection {
        let name = entity["name"].string ?? entity["title"].string ?? "Spotify"
        let artwork = largestArtwork(entity)
        let date = entity["releaseDate"]["isoString"].string.map { String($0.prefix(10)) }

        if kind == .track {
            var track = SpotifyTrack(id: id, title: name, artists: trackArtists(entity),
                                     duration: (entity["duration"].number ?? 0) / 1000)
            track.isExplicit = entity["isExplicit"].bool ?? false
            track.artwork = artwork
            track.date = date
            return SpotifyCollection(kind: kind, id: id, name: name, owner: track.artistLine, artwork: artwork, tracks: [track])
        }

        let owner = entity["subtitle"].string.map(readable) ?? ""
        let items = entity["trackList"].array
        var tracks: [SpotifyTrack] = []
        for (index, item) in items.enumerated() {
            guard let uri = item["uri"].string, let link = LinkParser.first(in: uri), case .spotify(.track, let trackID) = link else { continue }
            var track = SpotifyTrack(id: trackID, title: item["title"].string ?? "Untitled",
                                     artists: splitArtists(item["subtitle"].string ?? ""),
                                     duration: (item["duration"].number ?? 0) / 1000)
            track.isExplicit = item["isExplicit"].bool ?? false
            if kind == .album {
                track.album = name
                track.albumArtist = splitArtists(entity["subtitle"].string ?? "").first
                track.number = index + 1
                track.total = items.count
                track.artwork = artwork
                track.date = date
            }
            tracks.append(track)
        }
        return SpotifyCollection(kind: kind, id: id, name: name, owner: owner, artwork: artwork, tracks: tracks,
                                 mayBeCut: kind == .playlist && items.count >= 100)
    }

    /// Spotify joins names with a comma and a no-break space, so "Tyler, The Creator" stays whole.
    static func splitArtists(_ text: String) -> [String] {
        text.components(separatedBy: ",\u{00A0}").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private static func readable(_ text: String) -> String { text.replacingOccurrences(of: "\u{00A0}", with: " ") }

    private static func trackArtists(_ entity: JSON) -> [String] {
        let names = entity["artists"].array.compactMap { $0["name"].string }
        return names.isEmpty ? splitArtists(entity["subtitle"].string ?? "") : names
    }

    static func largestArtwork(_ entity: JSON) -> URL? {
        let images = entity["visualIdentity"]["image"].array.map { ($0["url"].string, $0["maxWidth"].number ?? 0) }
            + entity["coverArt"]["sources"].array.map { ($0["url"].string, $0["width"].number ?? 1) }
        return images.max { $0.1 < $1.1 }?.0.flatMap(URL.init(string:))
    }
}

/// Reads YouTube Music's search results.
enum MusicResults {
    static func songs(in json: JSON) -> [SongCandidate] {
        json.all("musicResponsiveListItemRenderer").compactMap(row)
    }

    private static func row(_ item: JSON) -> SongCandidate? {
        let columns = item["flexColumns"].array.map { $0["musicResponsiveListItemFlexColumnRenderer"]["text"]["runs"].array }
        guard let title = columns.first?.first?["text"].string else { return nil }
        let id = item["playlistItemData"]["videoId"].string ?? columns.first?.first?["navigationEndpoint"]["watchEndpoint"]["videoId"].string
        guard let id, LinkParser.isVideoID(id) else { return nil }

        var artists: [String] = [], loose: [String] = []
        var album: String?, duration: Double?, views: Double?
        var section = 0
        for run in columns.dropFirst().joined() {
            let text = run["text"].string ?? ""
            if text.trimmingCharacters(in: .whitespaces) == "•" {
                // Some lists start with "Video" or "Song". The channel comes after that.
                if !(artists.isEmpty && loose.isEmpty) { section += 1 }
                continue
            }
            let target = run["navigationEndpoint"]["browseEndpoint"]["browseId"].string ?? ""
            if target.hasPrefix("MPRE") {
                album = text
            } else if target.hasPrefix("UC") || target.hasPrefix("MPLA") {
                artists.append(text)
            } else if text.range(of: #"^\d{1,2}(:\d{2}){1,2}$"#, options: .regularExpression) != nil {
                duration = Wording.seconds(from: text)
            } else if let count = viewCount(text) {
                views = max(views ?? 0, count)
            } else if section == 0, !["&", ",", "Song", "Video"].contains(text.trimmingCharacters(in: .whitespaces)) {
                loose.append(text)
            }
        }
        let names = artists.isEmpty ? loose : artists
        var candidate = SongCandidate(id: id, title: title, channel: names.joined(separator: ", "), album: album, duration: duration, views: views)
        // Songs always belong to an album. Videos in the same list don't.
        candidate.isSong = album != nil
        candidate.artwork = largeArtwork(item["thumbnail"]["musicThumbnailRenderer"]["thumbnail"]["thumbnails"].array.last?["url"].string)
        return candidate
    }

    /// "1.2B plays", "34M views"
    static func viewCount(_ text: String) -> Double? {
        let parts = text.split(separator: " ")
        guard parts.count == 2, ["views", "plays", "view", "play"].contains(parts[1].lowercased()), let first = parts.first else { return nil }
        let units: [Character: Double] = ["K": 1e3, "M": 1e6, "B": 1e9]
        if let last = first.last, let unit = units[Character(last.uppercased())] { return Double(first.dropLast()).map { $0 * unit } }
        return Double(first.replacingOccurrences(of: ",", with: ""))
    }

    /// Covers come as small squares whose size is part of the address.
    static func largeArtwork(_ address: String?) -> URL? {
        guard let address else { return nil }
        let large = address.replacingOccurrences(of: #"=w\d+-h\d+"#, with: "=w800-h800", options: .regularExpression)
        return URL(string: large)
    }
}
