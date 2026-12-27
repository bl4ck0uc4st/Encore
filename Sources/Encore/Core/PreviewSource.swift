import Foundation

/// Something that can be watched before any of it is saved.
enum PreviewSource: Hashable {
    /// One of the two files YouTube keeps for nearly every quality.
    struct Track: Hashable {
        var address: URL
        var codec: String
        var bytes: Int64
        var width = 0
        var height = 0
        var fps: Double?
    }

    /// One address with everything in it: a film, or a playlist made for Apple's players.
    case film(URL, agent: String?)
    /// Picture and sound in two files.
    case pair(picture: Track, sound: Track?, agent: String?)

    /// Every way to watch this video, the most promising first.
    static func all(in json: JSON) -> [PreviewSource] {
        let formats = json["formats"].array.filter { $0["has_drm"].bool != true }
        func address(_ format: JSON, _ key: String = "url") -> URL? { format[key].string.flatMap(URL.init(string:)) }
        func agent(_ format: JSON) -> String? { format["http_headers"]["User-Agent"].string }
        func holds(_ format: JSON, _ key: String) -> Bool { (format[key].string ?? "none") != "none" }
        func isPlain(_ format: JSON) -> Bool { ["http", "https"].contains(format["protocol"].string ?? "") }
        func lines(_ format: JSON) -> Int { format["height"].int ?? 0 }
        /// Enough for a preview, and quick to fetch.
        func smaller(_ list: [JSON]) -> JSON? { list.filter { lines($0) <= 720 }.max { lines($0) < lines($1) } ?? list.min { lines($0) < lines($1) } }
        var found: [PreviewSource] = []

        // A playlist lets the player pick a size that fits the connection.
        let lists = formats.filter { ($0["protocol"].string ?? "").hasPrefix("m3u8") }
        if let list = lists.first(where: { address($0, "manifest_url") != nil }), let place = address(list, "manifest_url") {
            found.append(.film(place, agent: agent(list)))
        } else if let list = smaller(lists.filter { holds($0, "vcodec") && holds($0, "acodec") }), let place = address(list) {
            found.append(.film(place, agent: agent(list)))
        }

        // A silent post can still have a complete MP4. If there is a separate audio track,
        // leave the picture-only streams for pairing below.
        let silent = formats.allSatisfy { $0["acodec"].string == "none" }
        let whole = formats.filter { format in
            guard isPlain(format), ["mp4", "m4v", "mov"].contains(format["ext"].string ?? ""), format["vcodec"].string != "none" else { return false }
            if format["acodec"].string != "none" { return true }
            return silent && !(format["format_id"].string ?? "").hasPrefix("dash") && VideoCodec(ytdlp: format["vcodec"].string)?.playsEverywhereOnMac == true
        }
        if let film = smaller(whole), let place = address(film) { found.append(.film(place, agent: agent(film))) }

        func track(_ format: JSON, _ codec: String) -> Track? {
            guard let place = address(format), let bytes = format["filesize"].number, bytes > 1000 else { return nil }
            return Track(address: place, codec: codec, bytes: Int64(bytes), width: format["width"].int ?? 0, height: lines(format), fps: format["fps"].number)
        }
        func isWholeFile(_ format: JSON) -> Bool { isPlain(format) || (format["fragments"].array.first?["url"].string ?? "").contains("range=") }
        let pictures = formats.filter { isWholeFile($0) && $0["ext"].string == "mp4" && ($0["vcodec"].string ?? "").hasPrefix("avc1") && !holds($0, "acodec") }
        let sounds = formats.filter { isWholeFile($0) && $0["ext"].string == "m4a" && ($0["acodec"].string ?? "").hasPrefix("mp4a") && !holds($0, "vcodec") }
        // Dubbed videos come with many sounds. The original has the highest number.
        func liking(_ format: JSON) -> Double { (format["language_preference"].number ?? -1) * 1000 - abs((format["abr"].number ?? format["tbr"].number ?? 0) - 128) }
        let sound = sounds.max { liking($0) < liking($1) }.flatMap { format in track(format, format["acodec"].string ?? "") }
        if let picture = smaller(pictures), let track = track(picture, picture["vcodec"].string ?? "") {
            found.append(.pair(picture: track, sound: sound, agent: agent(picture)))
        }

        // A song has no picture at all.
        if found.isEmpty, let song = formats.first(where: { isPlain($0) && !holds($0, "vcodec") && ["m4a", "mp3", "aac"].contains($0["ext"].string ?? "") }), let place = address(song) {
            found.append(.film(place, agent: agent(song)))
        }
        return found
    }
}
