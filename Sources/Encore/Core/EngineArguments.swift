import Foundation

/// Where the helper programs live once they're installed.
struct ToolPaths: Sendable, Hashable {
    var ytdlp: URL
    var ffmpeg: URL
    var ffprobe: URL
    var deno: URL
    var cache: URL

    var environment: [String: String] {
        let home = NSHomeDirectory()
        // /usr/bin holds the keychain tool yt-dlp needs to read Chrome's sign-in.
        return ["PATH": "\(ffmpeg.deletingLastPathComponent().path):/usr/bin:/bin",
                "HOME": home,
                "TMPDIR": NSTemporaryDirectory(),
                "LANG": "en_US.UTF-8",
                "DENO_DIR": cache.appendingPathComponent("deno").path,
                "DENO_NO_UPDATE_CHECK": "1"]
    }
}

struct EngineSettings: Sendable, Hashable {
    var cookies = BrowserCookies.off
    /// Kept apart, so whoever signs in for Instagram doesn't put an account on YouTube at risk.
    var instagramCookies = BrowserCookies.off
    /// Megabytes per second. Zero means as fast as the connection goes.
    var speedLimit = 0.0
    /// Parts of one file fetched at the same time.
    var connections = 8

    func cookies(for page: URL) -> BrowserCookies { Site(of: page) == .instagram ? instagramCookies : cookies }
}

/// Builds yt-dlp's command lines. Every value is passed as its own argument, never through a shell.
enum EngineArguments {
    enum Mark {
        static let plan = "@@META@@"
        static let progress = "@@DL@@"
        static let stage = "@@PP@@"
        static let file = "@@FILE@@"
    }

    static let fileStem = "media"

    static func common(_ tools: ToolPaths, _ cookies: BrowserCookies, fast: Bool) -> [String] {
        var list = ["--ignore-config", "--no-plugin-dirs", "--no-colors", "--encoding", "utf-8",
                    "--cache-dir", tools.cache.appendingPathComponent("yt-dlp").path,
                    "--no-js-runtimes", "--js-runtimes", "deno:\(tools.deno.path)",
                    "--ffmpeg-location", tools.ffmpeg.deletingLastPathComponent().path,
                    "--socket-timeout", "20"]
        // Asks for each file in 10 MB parts, which lets several parts download at once.
        if fast { list += ["--extractor-args", "youtube:formats=dashy"] }
        if cookies != .off { list += ["--cookies-from-browser", cookies.rawValue] }
        return list
    }

    static func probe(_ url: URL, tools: ToolPaths, settings: EngineSettings, wholePlaylist: Bool, fast: Bool = true) -> [String] {
        common(tools, settings.cookies(for: url), fast: fast)
            + ["-J", "--flat-playlist", wholePlaylist ? "--yes-playlist" : "--no-playlist",
               "--ignore-no-formats-error", "--retries", "3", "--extractor-retries", "2", "--", url.absoluteString]
    }

    static func search(_ query: String, count: Int, tools: ToolPaths, settings: EngineSettings) -> [String] {
        common(tools, settings.cookies, fast: false)
            + ["-J", "--flat-playlist", "--no-warnings", "--", "ytsearch\(count):\(query)"]
    }

    /// `info` is the answer from an earlier probe. Reusing it skips reading the page again.
    static func download(_ url: URL, info: URL?, selection: [String], staging: URL,
                         tools: ToolPaths, settings: EngineSettings, fast: Bool) -> [String] {
        // yt-dlp applies a speed limit to every part by itself, so a limited download fetches one at a time.
        let parts = fast && settings.speedLimit <= 0 ? max(1, settings.connections) : 1
        var list = common(tools, settings.cookies(for: url), fast: fast)
        list += ["--no-playlist", "-P", staging.path, "-o", "\(fileStem).%(ext)s",
                 "--continue", "--no-overwrites", "--no-mtime",
                 "--retries", "10", "--file-access-retries", "3", "--retry-sleep", "exp=1:20",
                 "--fragment-retries", fast ? "2" : "3", "--retry-sleep", fast ? "fragment:0.3" : "fragment:linear=1:3",
                 "--concurrent-fragments", String(parts)]
        // Otherwise yt-dlp leaves out a part it can't get and calls the broken video finished. A refused part
        // isn't asked for many times either, because reading the page again helps more than waiting.
        if fast { list += ["--abort-on-unavailable-fragments"] }
        if settings.speedLimit > 0 { list += ["--limit-rate", "\(Int(settings.speedLimit * 1_000_000))"] }
        // Read again, a post hands out all of its videos. Only one of them is wanted.
        if let item = InstagramPost(url)?.item { list += ["--playlist-items", String(item)] }
        list += selection
        list += report
        if let info { list += ["--load-info-json", info.path] } else { list += ["--", url.absoluteString] }
        return list
    }

    /// One JSON object per line, so progress never has to be scraped from text meant for people.
    static let report = [
        "--newline", "--no-quiet", "--progress", "--progress-delta", "0.2", "--no-simulate",
        "--progress-template",
        "download:\(Mark.progress){\"p\":%(progress.{status,downloaded_bytes,total_bytes,total_bytes_estimate,speed,eta,fragment_index,fragment_count})j,\"i\":%(info.{id,format_id,vcodec,acodec})j}",
        "--progress-template",
        "postprocess:\(Mark.stage){\"p\":%(progress.{status,postprocessor})j}",
        "--print",
        "before_dl:\(Mark.plan){\"i\":%(.{id,title,format_id,duration,filesize,filesize_approx,height,width,vcodec,acodec,ext})j,\"f\":%(requested_formats.:.{format_id,height,width,vcodec,acodec,filesize,filesize_approx})j}",
        "--print", "after_move:\(Mark.file)%(filepath)j",
    ]

    // MARK: Choosing versions

    private static let macPicture = "[vcodec~='^(avc|h264|hvc|hev)']"
    private static let macSound = "[acodec~='^(mp4a|aac)']"
    private static let webPicture = "[vcodec~='^(vp0?9|vp8|av0?1)']"
    private static let webSound = "[acodec~='^(opus|vorbis)']"

    /// `exact` is the version behind the chosen quality, when the page has already been read.
    static func video(_ options: VideoOptions, isYouTube: Bool, exact: MediaStream? = nil) -> [String] {
        let container = options.gif ? .mp4 : options.container
        let limit = options.shortSide.map { "res:\($0)," } ?? "res,"
        let macFormats = "bv*\(macPicture)+ba\(macSound)/b\(macPicture)/bv*+ba/b"
        var choices: [String]
        var order = "\(limit)fps"
        let isMadeAnew = options.clip != nil && !options.copiesPart

        if isMadeAnew {
            // Clips are encoded again, so any codec will do. HDR colours wouldn't survive that.
            choices = pairs("bv*", container == .webm ? "ba\(webSound)" : "ba\(macSound)") + ["b"]
            if container == .webm { choices.insert("bv*\(webPicture)+ba\(webSound)", at: 0) }
            order = "\(limit)hdr:sdr,fps,vcodec:h264"
        } else if let id = options.streamID {
            let sound = container == .webm ? "ba\(webSound)" : (container == .mp4 ? "ba\(macSound)" : "ba")
            let same = "bv*\(options.streamCodec?.filter ?? "")"
            choices = pairs(name(id), sound) + [name(id)] + pairs(same, sound) + ["bv*+ba", "b"]
        } else {
            switch container {
            case .mp4:
                if let side = options.shortSide, side <= 1080 {
                    choices = [macFormats]
                    order += ",vcodec:h264,acodec:aac"
                } else {
                    // Above 1080p YouTube has no H.264, so take AV1. Smaller videos still get the Mac-friendly version.
                    choices = large(upTo: options.shortSide).flatMap { pairs($0, "ba\(macSound)") } + [macFormats]
                    order += ",vcodec:av01,acodec:aac"
                }
                if let exact { choices = pairs(name(exact.id), "ba\(macSound)") + [name(exact.id)] + choices }
            case .mkv:
                choices = ["bv*+ba", "b"]
            case .webm:
                choices = ["bv*\(webPicture)+ba\(webSound)", "b[ext=webm]", "bv*+ba", "b"]
            }
        }
        // Some films elsewhere have no sound at all.
        if !isYouTube { choices.append("bv*") }
        var list = ["-f", choices.joined(separator: "/"), "-S", order]

        switch container {
        case .mp4: list += ["--merge-output-format", "mp4", "--remux-video", "mp4"]
        case .mkv: list += ["--merge-output-format", "mkv", "--remux-video", "mkv"]
        case .webm: list += ["--merge-output-format", options.clip == nil ? "webm/mkv" : "webm"]
        }

        if let clip = options.clip {
            list += section(clip, isYouTube: isYouTube)
            if isMadeAnew {
                let frame = options.ratio.flatMap { (options.shape ?? .original).filter(for: $0, at: options.framing ?? 0.5) }
                list += ["--force-keyframes-at-cuts",
                         "--downloader-args", "ffmpeg_o:" + (frame.map { "-vf \($0) " } ?? "") + (container == .webm ? webClip : macClip)]
            }
        }
        if options.skipSponsors, isYouTube, options.clip == nil { list += ["--sponsorblock-remove", "default"] }
        if options.gif { return list }
        if options.extras {
            // The chapter times belong to the whole video, not to a part of it.
            list += ["--embed-metadata", options.clip == nil ? "--embed-chapters" : "--no-embed-chapters"]
            if container != .webm { list += ["--embed-thumbnail", "--convert-thumbnails", "jpg"] }
        }
        if options.subtitles, options.clip == nil {
            let language = options.subtitleLanguage
            list += options.automaticSubtitles
                ? ["--embed-subs", "--write-auto-subs", "--sub-langs", language]
                : ["--embed-subs", "--write-subs", "--sub-langs", "\(language),\(language)-.*"]
        }
        return list
    }

    /// Only this stretch. FFmpeg finds the place in the file by itself and fetches little else.
    private static func section(_ clip: ClipRange, isYouTube: Bool) -> [String] {
        // Rounding 1/30 s to 0.033 s can retain an extra frame in FFmpeg.
        let list = ["--download-sections", String(format: "*%.6f-%.6f", clip.start, clip.end)]
        // YouTube slows down whoever asks for a file in one go. In pieces it comes at full speed.
        return isYouTube ? list + ["--downloader-args", "ffmpeg_i:-request_size 10485760 -initial_request_size 262144"] : list
    }

    /// Quick settings that look the same as the original at normal viewing size.
    private static let macClip = "-preset veryfast -crf 18 -pix_fmt yuv420p -c:a aac -b:a 192k"
    /// This way takes a quarter of the time for a slightly bigger file.
    private static let webClip = "-row-mt 1 -deadline realtime -cpu-used 5 -crf 30 -b:v 0 -pix_fmt yuv420p"

    /// The same choice without subtitles, for when the site refuses to send them.
    static func withoutSubtitles(_ selection: [String]) -> [String] {
        dropping(["--embed-subs", "--write-auto-subs", "--write-subs"], withValue: "--sub-langs", from: selection)
    }

    /// The same choice without a cover, for when the site names a picture that can't be used.
    static func withoutCover(_ selection: [String]) -> [String] {
        dropping(["--embed-thumbnail"], withValue: "--convert-thumbnails", from: selection)
    }

    private static func dropping(_ flags: Set<String>, withValue option: String, from selection: [String]) -> [String] {
        var list: [String] = [], skipNext = false
        for item in selection {
            if skipNext { skipNext = false; continue }
            if item == option { skipNext = true; continue }
            if !flags.contains(item) { list.append(item) }
        }
        return list
    }

    /// The picture with the sound that suits it best, or else with any sound.
    private static func pairs(_ picture: String, _ sound: String) -> [String] {
        sound == "ba" ? ["\(picture)+ba"] : ["\(picture)+\(sound)", "\(picture)+ba"]
    }

    /// Versions above 1080p in any shape. A widescreen film has fewer than 1080 lines even at 1440p.
    private static func large(upTo side: Int?) -> [String] {
        let lines = side.map { "[height<=\($0)]" } ?? "", columns = side.map { "[width<=\($0)]" } ?? ""
        let both = "bv*[height>1080][width>1080]"
        return ["bv*[width>1920]\(lines)", "bv*[height>1920]\(columns)", both + lines] + (side == nil ? [] : [both + columns])
    }

    /// Most ids are plain words. Any other sign could mean something in a selection, so those are quoted.
    private static func name(_ id: String) -> String {
        if id.range(of: #"^[A-Za-z0-9_][A-Za-z0-9_.-]*$"#, options: .regularExpression) != nil { return id }
        let quoted = id.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'")
        return "b*[format_id='\(quoted)']"
    }

    /// Fetches the sound as the site stores it. Converting and tagging happen afterwards in `MediaKit`.
    /// With `clip`, only that part of the sound is fetched.
    static func audio(_ format: AudioFormat, skipSponsors: Bool, isYouTube: Bool, clip: ClipRange? = nil) -> [String] {
        let choice: String
        switch format {
        case .m4a, .ringtone: choice = "ba[ext=m4a]/ba\(macSound)/ba/b"
        case .opus: choice = "ba[acodec=opus]/ba/b"
        default: choice = "ba/b"
        }
        // Only this kind of file can be cut at any place without making the sound anew.
        if let clip { return ["-f", "ba[ext=m4a]/ba\(macSound)"] + section(clip, isYouTube: isYouTube) }
        var list = ["-f", choice]
        if skipSponsors, isYouTube { list += ["--sponsorblock-remove", "default"] }
        return list
    }
}
