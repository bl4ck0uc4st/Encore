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
    /// Megabytes per second. Zero means as fast as the connection goes.
    var speedLimit = 0.0
    /// Parts of one file fetched at the same time.
    var connections = 8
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

    static func common(_ tools: ToolPaths, _ settings: EngineSettings, fast: Bool) -> [String] {
        var list = ["--ignore-config", "--no-plugin-dirs", "--no-colors", "--encoding", "utf-8",
                    "--cache-dir", tools.cache.appendingPathComponent("yt-dlp").path,
                    "--no-js-runtimes", "--js-runtimes", "deno:\(tools.deno.path)",
                    "--ffmpeg-location", tools.ffmpeg.deletingLastPathComponent().path,
                    "--socket-timeout", "20"]
        // Asks for each file in 10 MB parts, which lets several parts download at once.
        if fast { list += ["--extractor-args", "youtube:formats=dashy"] }
        if settings.cookies != .off { list += ["--cookies-from-browser", settings.cookies.rawValue] }
        return list
    }

    static func probe(_ url: URL, tools: ToolPaths, settings: EngineSettings, wholePlaylist: Bool) -> [String] {
        common(tools, settings, fast: true)
            + ["-J", "--flat-playlist", wholePlaylist ? "--yes-playlist" : "--no-playlist",
               "--ignore-no-formats-error", "--retries", "3", "--extractor-retries", "2", "--", url.absoluteString]
    }

    static func search(_ query: String, count: Int, tools: ToolPaths, settings: EngineSettings) -> [String] {
        common(tools, settings, fast: false)
            + ["-J", "--flat-playlist", "--no-warnings", "--", "ytsearch\(count):\(query)"]
    }

    /// `info` is the answer from an earlier probe. Reusing it skips reading the page again.
    static func download(_ url: URL, info: URL?, selection: [String], staging: URL,
                         tools: ToolPaths, settings: EngineSettings, fast: Bool) -> [String] {
        var list = common(tools, settings, fast: fast)
        list += ["--no-playlist", "-P", staging.path, "-o", "\(fileStem).%(ext)s",
                 "--continue", "--no-overwrites", "--no-mtime",
                 "--retries", "10", "--fragment-retries", "10", "--file-access-retries", "3", "--retry-sleep", "exp=1:20",
                 "--concurrent-fragments", String(max(1, fast ? settings.connections : 1))]
        if settings.speedLimit > 0 { list += ["--limit-rate", "\(Int(settings.speedLimit * 1_000_000))"] }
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

    static func video(_ options: VideoOptions, isYouTube: Bool) -> [String] {
        var list: [String] = []
        let macFormats = "bv*\(macPicture)+ba\(macSound)/b\(macPicture)/bv*+ba/b"
        let limit = options.shortSide.map { "res:\($0)," } ?? "res,"

        if let id = options.streamID {
            let same = "bv*\(options.shortSide.map { "[height=\($0)]" } ?? "")\(options.streamCodec?.filter ?? "")"
            let sound = options.container == .webm ? "ba[acodec~='^(opus|vorbis)']" : (options.container == .mp4 ? "ba\(macSound)" : "ba")
            list += ["-f", "\(id)+\(sound)/\(id)+ba/\(id)/\(same)+\(sound)/\(same)+ba/bv*+ba/b", "-S", "\(limit)fps"]
        } else {
            switch options.container {
            case .mp4:
                if let side = options.shortSide, side <= 1080 {
                    list += ["-f", macFormats, "-S", "\(limit)fps,vcodec:h264,acodec:aac"]
                } else {
                    // Above 1080p there's no H.264, so take AV1. Smaller videos still get the Mac-friendly version.
                    let large = "bv*[height>1080][width>1080]"
                    list += ["-f", "\(large)+ba\(macSound)/\(large)+ba/\(macFormats)", "-S", "\(limit)fps,vcodec:av01,acodec:aac"]
                }
            case .mkv:
                list += ["-f", "bv*+ba/b", "-S", "\(limit)fps"]
            case .webm:
                list += ["-f", "bv*[vcodec~='^(vp0?9|vp8|av0?1)']+ba[acodec~='^(opus|vorbis)']/b[ext=webm]/bv*+ba/b", "-S", "\(limit)fps"]
            }
        }

        switch options.container {
        case .mp4: list += ["--merge-output-format", "mp4", "--remux-video", "mp4"]
        case .mkv: list += ["--merge-output-format", "mkv", "--remux-video", "mkv"]
        case .webm: list += ["--merge-output-format", "webm/mkv"]
        }

        if let clip = options.clip {
            list += ["--download-sections", String(format: "*%.3f-%.3f", clip.start, clip.end), "--force-keyframes-at-cuts"]
        }
        if options.skipSponsors, isYouTube, options.clip == nil { list += ["--sponsorblock-remove", "default"] }
        if options.gif { return list }
        if options.extras {
            list += ["--embed-metadata"]
            if options.clip == nil { list += ["--embed-chapters"] }
            if options.container != .webm { list += ["--embed-thumbnail", "--convert-thumbnails", "jpg"] }
        }
        if options.subtitles, options.clip == nil {
            let language = options.subtitleLanguage
            list += ["--embed-subs"]
            if options.automaticSubtitles {
                list += ["--write-auto-subs", "--sub-langs", "\(language),\(language)-orig"]
            } else {
                list += ["--write-subs", "--sub-langs", "\(language),\(language)-.*"]
            }
        }
        return list
    }

    /// Fetches the sound as the site stores it. Converting and tagging happen afterwards in `MediaKit`.
    static func audio(_ format: AudioFormat, skipSponsors: Bool, isYouTube: Bool) -> [String] {
        let choice: String
        switch format {
        case .m4a, .ringtone: choice = "ba[ext=m4a]/ba\(macSound)/ba/b"
        case .opus: choice = "ba[acodec=opus]/ba/b"
        default: choice = "ba/b"
        }
        var list = ["-f", choice]
        if skipSponsors, isYouTube { list += ["--sponsorblock-remove", "default"] }
        return list
    }
}
