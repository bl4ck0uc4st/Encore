import Foundation

enum VideoCodec: String, Codable, Hashable, CaseIterable {
    case h264, hevc, av1, vp9, other

    init?(ytdlp name: String?) {
        guard let name = name?.lowercased(), name != "none" else { return nil }
        if name.hasPrefix("avc") || name.hasPrefix("h264") {
            self = .h264
        } else if name.hasPrefix("hev") || name.hasPrefix("hvc") || name.hasPrefix("h265") {
            self = .hevc
        } else if name.hasPrefix("av01") || name.hasPrefix("av1") {
            self = .av1
        } else if name.hasPrefix("vp9") || name.hasPrefix("vp09") || name.hasPrefix("vp0") || name.hasPrefix("vp8") {
            self = .vp9
        } else {
            self = .other
        }
    }

    var label: String {
        switch self {
        case .h264: return "H.264"
        case .hevc: return "HEVC"
        case .av1: return "AV1"
        case .vp9: return "VP9"
        case .other: return "Other"
        }
    }

    /// Codecs QuickTime Player and Apple's other apps open on every Mac that runs Encore.
    var playsEverywhereOnMac: Bool { self == .h264 || self == .hevc }

    /// A filter that finds the same codec again if the exact version is gone.
    var filter: String {
        switch self {
        case .h264: return "[vcodec~='^(avc|h264)']"
        case .hevc: return "[vcodec~='^(hev|hvc|h265)']"
        case .av1: return "[vcodec~='^av0?1']"
        case .vp9: return "[vcodec~='^vp0?9']"
        case .other: return ""
        }
    }
}

/// One downloadable version of a video or its sound, as the site lists it.
struct MediaStream: Identifiable, Hashable {
    let id: String
    var ext = ""
    var width: Int?
    var height: Int?
    var fps: Double?
    var video: VideoCodec?
    var audio: String?
    var isHDR = false
    var kbps: Double?
    var bytes: Int64?
    var note = ""

    /// Portrait videos are named by their short side, like everywhere else.
    var shortSide: Int? {
        guard let height else { return nil }
        return min(height, width ?? height)
    }

    /// The name people know: "1080p" even when a widescreen film has fewer lines.
    var nominal: Int? {
        if let match = note.range(of: #"^\d{3,4}(?=p)"#, options: .regularExpression), let lines = Int(note[match]) { return lines }
        return shortSide
    }

    var hasPicture: Bool { video != nil }
    var isSoundOnly: Bool { video == nil && audio != nil }
}

/// One row in the quality list.
struct VideoQuality: Identifiable, Hashable {
    let shortSide: Int
    let nominal: Int
    var fps: Int?
    var isHDR: Bool
    var codecs: [VideoCodec]
    var bytes: Int64?

    var id: Int { shortSide }
    var name: String { Self.name(for: nominal) }
    var hasMacCodec: Bool { codecs.contains { $0.playsEverywhereOnMac } }

    static func name(for lines: Int) -> String {
        switch lines {
        case 4320...: return "8K"
        case 2160..<4320: return "4K"
        default: return "\(lines)p"
        }
    }
}

struct Chapter: Codable, Hashable {
    var title: String
    var start: Double
    var end: Double
}

struct MediaInfo: Identifiable, Hashable {
    let id: String
    var page: URL
    var title: String
    var channel: String
    var duration: Double?
    var artwork: URL?
    var isYouTube: Bool
    var isLive = false
    var isUpcoming = false
    var streams: [MediaStream] = []
    var chapters: [Chapter] = []
    var subtitleLanguages: [String] = []
    /// Set when YouTube knows the video is a song.
    var song: String?
    var artist: String?
    var album: String?
    /// What the timeline and the preview are made of.
    var storyboards: [Storyboard] = []
    var heat: [HeatSpot] = []
    var words: WordsSource?
    var previews: [PreviewSource] = []
    /// The words under a post on Instagram.
    var caption: String?
    /// The site says there's no sound in it.
    var isSilent = false
    /// How many videos the post has that this one belongs to.
    var siblings = 1

    var site: Site { isYouTube ? .youTube : Site(of: page) }

    /// Width over height, the way the video is meant to be seen.
    var ratio: Double? {
        guard let best = streams.filter({ $0.hasPicture && ($0.width ?? 0) > 0 && ($0.height ?? 0) > 0 }).max(by: { ($0.height ?? 0) < ($1.height ?? 0) }) else { return nil }
        return Double(best.width!) / Double(best.height!)
    }
    var hasPicture: Bool { streams.contains(where: \.hasPicture) }
}

struct PlaylistEntry: Identifiable, Hashable {
    let id: String
    var page: URL
    var title: String
    var channel: String
    var duration: Double?
    var artwork: URL?
    var isAvailable = true
    /// Set when the whole list came with everything there is to know about each video.
    var media: MediaInfo?
}

struct PlaylistInfo: Hashable {
    let id: String
    var page: URL
    var title: String
    var channel: String
    var entries: [PlaylistEntry]
}

enum ProbeResult {
    case media(MediaInfo)
    case playlist(PlaylistInfo)
}

// MARK: - Reading yt-dlp's answer

extension ProbeResult {
    init(json: JSON, asked: URL) throws {
        if json["_type"].string == "playlist" || json["entries"].exists {
            self = .playlist(PlaylistInfo(json: json, asked: asked))
        } else {
            guard let info = MediaInfo(json: json, asked: asked) else { throw Problem(.unsupported) }
            self = .media(info)
        }
    }
}

extension MediaInfo {
    init?(json: JSON, asked: URL) {
        guard let id = json["id"].string else { return nil }
        let duration = json["duration"].number
        self.init(id: id,
                  page: json["webpage_url"].string.flatMap(URL.init(string:)) ?? asked,
                  title: json["title"].string ?? "Untitled",
                  channel: json["channel"].string ?? json["uploader"].string ?? asked.host() ?? "",
                  duration: duration,
                  artwork: Self.artwork(json),
                  isYouTube: (json["extractor_key"].string ?? "").lowercased().hasPrefix("youtube"))
        // yt-dlp numbers the films on an ordinary web page even when there's only one.
        if json["extractor_key"].string == "HTML5MediaEmbed", title.hasSuffix(" (1)") { title.removeLast(4) }
        let live = json["live_status"].string
        isLive = live == "is_live"
        isUpcoming = live == "is_upcoming"
        streams = json["formats"].array.compactMap { MediaStream(json: $0, duration: duration) }
        chapters = json["chapters"].array.compactMap {
            guard let start = $0["start_time"].number, let end = $0["end_time"].number, end > start else { return nil }
            return Chapter(title: $0["title"].string ?? "Part", start: start, end: end)
        }
        subtitleLanguages = json["subtitles"].keys.filter { $0 != "live_chat" }.sorted()
        song = json["track"].string
        let artists = json["artists"].array.compactMap(\.string)
        artist = artists.isEmpty ? json["artist"].string : artists.joined(separator: ", ")
        album = json["album"].string
        storyboards = json["formats"].array.compactMap { Storyboard(json: $0) }
        heat = json["heatmap"].array.compactMap {
            guard let start = $0["start_time"].number, let end = $0["end_time"].number, let value = $0["value"].number, end > start else { return nil }
            return HeatSpot(start: start, end: end, value: min(1, max(0, value)))
        }
        words = WordsSource(json: json)
        previews = PreviewSource.all(in: json)
        let formats = json["formats"].array.filter { $0["protocol"].string != "mhtml" }
        isSilent = !formats.isEmpty && formats.allSatisfy { $0["acodec"].string == "none" }
        if site == .instagram {
            caption = json["description"].string
            siblings = max(1, json["n_entries"].int ?? 1)
        }
    }

    /// The largest still that both the window and an embedded cover can use.
    static func artwork(_ json: JSON) -> URL? {
        if let id = json["id"].string, (json["extractor_key"].string ?? json["ie_key"].string ?? "").lowercased().hasPrefix("youtube"),
           LinkParser.isVideoID(id), json["thumbnail"].string == nil {
            return YouTubeArtwork.standard(id)
        }
        // Some sites leave out the first part of the address.
        let page = json["webpage_url"].string.flatMap(URL.init(string:))
        if let address = json["thumbnail"].string, let url = URL(string: address, relativeTo: page)?.absoluteURL, url.scheme != nil { return url }
        let best = json["thumbnails"].array
            .compactMap { item -> (URL, Double)? in
                guard let url = item["url"].string.flatMap(URL.init(string:)) else { return nil }
                return (url, item["width"].number ?? item["preference"].number ?? 0)
            }
            .max { $0.1 < $1.1 }
        return best?.0
    }

    /// The row for a saved preference: that size, or the closest smaller one this video has.
    /// It goes by the name people know, since a widescreen film at 1080p has only about 800 lines.
    func quality(upTo lines: Int) -> VideoQuality? {
        let all = qualities
        return lines <= 0 ? all.first : (all.first { $0.nominal <= lines } ?? all.last)
    }

    /// Whether this size only comes in a format that Apple's apps don't open.
    func needsConversion(_ side: Int?) -> Bool {
        guard let row = qualities.first(where: { $0.shortSide == side }) ?? qualities.first else { return false }
        return !row.hasMacCodec
    }

    /// Whether the picture can be saved without touching it. What Instagram keeps in a format few apps open is always converted.
    func canStayAsItIs(_ side: Int?) -> Bool { site != .instagram || !needsConversion(side) }

    /// How big the finished file gets. One that's converted grows, because the older format needs more room.
    func savedBytes(of row: VideoQuality) -> Int64? {
        site == .instagram && !row.hasMacCodec ? row.bytes.map { Int64(Double($0) * 1.9) } : row.bytes
    }

    /// What this site makes of the usual choices. Instagram keeps its largest pictures in a format that few apps
    /// open, so those are converted, and it has nothing that would fill an MKV or a WebM.
    func suited(_ options: VideoOptions) -> VideoOptions {
        guard site == .instagram else { return options }
        var options = options
        options.container = .mp4
        options.convertForApple = true
        options.subtitles = false
        options.skipSponsors = false
        if !canStayAsItIs(options.shortSide) { options.isQuick = nil }
        return options
    }

    /// Resolutions from best to smallest, one row each.
    var qualities: [VideoQuality] {
        let pictures = streams.filter { $0.hasPicture && $0.shortSide != nil }
        let sound = bestSound(for: .mp4)?.bytes ?? 0
        return Dictionary(grouping: pictures) { $0.shortSide! }.map { side, group in
            let codecs = VideoCodec.allCases.filter { codec in group.contains { $0.video == codec } }
            let fps = group.compactMap(\.fps).max().map { Int($0.rounded()) }
            let pick = recommended(in: group)
            let bytes = pick?.bytes.map { $0 + ((pick?.audio == nil) ? sound : 0) }
            return VideoQuality(shortSide: side,
                                nominal: group.compactMap(\.nominal).max() ?? side,
                                fps: fps,
                                isHDR: group.contains(where: \.isHDR),
                                codecs: codecs,
                                bytes: bytes)
        }
        .sorted { $0.shortSide > $1.shortSide }
    }

    /// The version behind a row of the quality list, so the file matches the size shown there.
    /// Nil when the choice names a version itself or doesn't come from this list.
    func stream(for options: VideoOptions) -> MediaStream? {
        guard options.container == .mp4, options.streamID == nil, options.clip == nil || options.copiesPart, let side = options.shortSide else { return nil }
        return recommended(in: streams.filter { $0.hasPicture && $0.shortSide == side })
    }

    /// The version for an MP4: one every Mac app opens where it exists, or else AV1, which newer Macs play.
    private func recommended(in group: [MediaStream]) -> MediaStream? {
        for codec in [VideoCodec.h264, .hevc, .av1, .vp9, .other] {
            let matches = group.filter { $0.video == codec }
            if let best = matches.max(by: { ($0.fps ?? 0, $0.kbps ?? 0) < ($1.fps ?? 0, $1.kbps ?? 0) }) { return best }
        }
        return nil
    }

    /// Every distinct version of the picture, for people who want to choose the codec too.
    var versions: [MediaStream] {
        struct Key: Hashable { let side: Int; let fps: Int; let codec: VideoCodec; let hdr: Bool }
        var best: [Key: MediaStream] = [:]
        for stream in streams {
            guard let codec = stream.video, let side = stream.shortSide else { continue }
            let key = Key(side: side, fps: Int((stream.fps ?? 0).rounded()), codec: codec, hdr: stream.isHDR)
            if let current = best[key], (current.bytes ?? 0, current.kbps ?? 0) >= (stream.bytes ?? 0, stream.kbps ?? 0) { continue }
            best[key] = stream
        }
        let order = VideoCodec.allCases
        return best.values.sorted { a, b in
            if a.shortSide != b.shortSide { return (a.shortSide ?? 0) > (b.shortSide ?? 0) }
            if Int((a.fps ?? 0).rounded()) != Int((b.fps ?? 0).rounded()) { return (a.fps ?? 0) > (b.fps ?? 0) }
            if a.isHDR != b.isHDR { return a.isHDR }
            return order.firstIndex(of: a.video ?? .other)! < order.firstIndex(of: b.video ?? .other)!
        }
    }

    func bestSound(for container: VideoContainer) -> MediaStream? {
        let sounds = streams.filter(\.isSoundOnly)
        let preferred = container == .mp4 ? sounds.filter { ($0.audio ?? "").hasPrefix("mp4a") } : sounds
        return (preferred.isEmpty ? sounds : preferred).max { ($0.kbps ?? 0) < ($1.kbps ?? 0) }
    }

    func soundBytes(codecPrefix: String) -> Int64? {
        streams.filter { $0.isSoundOnly && ($0.audio ?? "").hasPrefix(codecPrefix) }.max { ($0.kbps ?? 0) < ($1.kbps ?? 0) }?.bytes
    }
}

extension MediaStream {
    init?(json: JSON, duration: Double?) {
        guard let id = json["format_id"].string else { return nil }
        self.init(id: id)
        ext = json["ext"].string ?? ""
        width = json["width"].int
        height = json["height"].int
        fps = json["fps"].number
        // A plain file on a website comes without codecs. Then the kind of file says what's in it.
        func holds(_ key: String) -> Bool { (json[key].string ?? "none") != "none" }
        video = VideoCodec(ytdlp: json["vcodec"].string)
        if !json["vcodec"].exists, height != nil || holds("video_ext") { video = .other }
        let sound = json["acodec"].string
        audio = sound == "none" ? nil : sound
        if sound == nil, video == nil, json["abr"].exists || holds("audio_ext") { audio = "unknown" }
        guard video != nil || audio != nil else { return nil }
        let range = json["dynamic_range"].string
        isHDR = range != nil && range != "SDR" && video != nil
        kbps = json["tbr"].number ?? json["vbr"].number ?? json["abr"].number
        note = json["format_note"].string ?? ""
        if let size = json["filesize"].number ?? json["filesize_approx"].number, size > 0 {
            bytes = Int64(size)
        } else if let kbps, let duration, duration > 0 {
            bytes = Int64(kbps * 125 * duration)
        }
    }
}

extension PlaylistInfo {
    init(json: JSON, asked: URL) {
        let title = json["title"].string ?? "Playlist"
        let channel = json["channel"].string ?? json["uploader"].string ?? ""
        self.init(id: json["id"].string ?? asked.absoluteString, page: asked, title: title, channel: channel, entries: [])
        let source = json["extractor_key"].string ?? ""
        entries = json["entries"].array.compactMap { item in
            guard let id = item["id"].string else { return nil }
            let isYouTube = (item["ie_key"].string ?? item["extractor_key"].string ?? source).lowercased().hasPrefix("youtube") && LinkParser.isVideoID(id)
            // Entries that were read in full carry a media address that expires, so the page comes first.
            let page = isYouTube ? Link.video(id: id, list: nil, music: false).url
                : (item["webpage_url"].string ?? item["url"].string).flatMap(URL.init(string:))
            guard let page else { return nil }
            let name = item["title"].string ?? "Untitled"
            let hidden = ["[Private video]", "[Deleted video]"].contains(name)
                || ["private", "needs_auth", "subscriber_only", "premium_only"].contains(item["availability"].string ?? "")
            return PlaylistEntry(id: id, page: page, title: name,
                                 channel: item["channel"].string ?? item["uploader"].string ?? channel,
                                 duration: item["duration"].number,
                                 artwork: isYouTube ? YouTubeArtwork.standard(id) : MediaInfo.artwork(item),
                                 isAvailable: !hidden)
        }
    }
}

enum YouTubeArtwork {
    /// Exists for every video and has no black bars.
    static func standard(_ id: String) -> URL { URL(string: "https://i.ytimg.com/vi/\(id)/mqdefault.jpg")! }
    /// Sharper, but missing for some older videos.
    static func large(_ id: String) -> URL { URL(string: "https://i.ytimg.com/vi/\(id)/maxresdefault.jpg")! }
}
