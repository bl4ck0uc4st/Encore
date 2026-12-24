import AVFoundation
import Darwin
import Foundation
import ImageIO
import Testing
@testable import Encore

/// What the live tests share: the real programs, a small website on this Mac, and ways to look at a finished file.
enum Live {
    /// They take minutes and need the internet, so they only run when asked.
    static let isOn = ProcessInfo.processInfo.environment["ENCORE_LIVE"] == "1"

    /// Goes straight to the log, so a test that hangs has still said how far it got.
    static func say(_ line: String) { FileHandle.standardOutput.write(Data("LIVE  \(line)\n".utf8)) }

    static func timed<Value>(_ work: () async throws -> Value) async rethrows -> (value: Value, seconds: Double) {
        let start = ProcessInfo.processInfo.systemUptime
        let value = try await work()
        return (value, ProcessInfo.processInfo.systemUptime - start)
    }

    static func seconds(_ value: Double) -> String { String(format: "%.2f s", value) }

    // MARK: Programs

    @MainActor static let tools: HelperTools = {
        _ = Sandbox.folder
        return HelperTools()
    }()

    /// The programs, installed the way the app does it the first time anything needs them.
    @MainActor static func paths() async throws -> ToolPaths {
        if !tools.isReady, tools.phase != .installing { tools.install() }
        return try await tools.ready()
    }

    /// Runs a program that comes with macOS and returns what it prints, complaints included.
    static func ask(_ program: String, _ arguments: [String]) async -> String {
        let answer = try? await HelperProcess.capture(URL(filePath: program), arguments, environment: ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"])
        return (answer.map { [$0.output] + $0.errors } ?? []).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Every helper program that's running right now.
    static func running() async -> [String] {
        let found = await ask("/usr/bin/pgrep", ["-lf", Sandbox.folder.lastPathComponent + "/Tools/"])
        return found.split(separator: "\n").map { String($0.prefix(160)) }
    }

    /// Waits for every helper program to end and returns how long that took, or nil when some are still there.
    static func quiet(within limit: Double = 10) async -> Double? {
        let start = ProcessInfo.processInfo.systemUptime
        while ProcessInfo.processInfo.systemUptime - start < limit {
            if await running().isEmpty { return ProcessInfo.processInfo.systemUptime - start }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return nil
    }

    // MARK: The website

    struct Site: Sendable {
        let root: URL
        let log: URL
        let port: Int

        func page(_ path: String) -> URL { URL(string: "http://127.0.0.1:\(port)/\(path)")! }

        /// What was asked for so far.
        var requests: [JSON] {
            let text = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
            return text.split(separator: "\n").compactMap { try? JSON(text: String($0)) }
        }
    }

    private static let opening = Task { try await open() }
    /// The website stops by itself when this pipe closes.
    nonisolated(unsafe) private static var serving: (Process, Pipe, Pipe)?

    static func site() async throws -> Site { try await opening.value }

    private static func open() async throws -> Site {
        let tools = try await paths()
        let root = Sandbox.fresh("site"), log = Sandbox.folder.appending(path: "requests.log")
        let (_, seconds) = try await timed { try await Films.make(in: root, with: MediaKit(tools: tools)) }
        let server = Process(), input = Pipe(), output = Pipe()
        server.executableURL = URL(filePath: "/usr/bin/env")
        server.arguments = ["python3", try Fixture.url("site", "py").path(percentEncoded: false), root.path(percentEncoded: false), log.path(percentEncoded: false)]
        server.standardInput = input
        server.standardOutput = output
        server.standardError = FileHandle.nullDevice
        try server.run()
        serving = (server, input, output)
        let line = String(decoding: output.fileHandleForReading.availableData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        let site = Site(root: root, log: log, port: try #require(Int(line), "The website didn't start."))
        try Films.pages(on: site)
        say("website  on port \(site.port), films made in \(self.seconds(seconds))")
        return site
    }

    // MARK: Finished files

    /// What Apple's own frameworks find in a file.
    struct Seen: Sendable {
        var isPlayable = false
        var length = 0.0
        var title: String?
        var artist: String?
        var album: String?
        var cover: String?

        var line: String {
            let parts = [title.map { "title \"\($0)\"" }, artist.map { "artist \"\($0)\"" }, album.map { "album \"\($0)\"" }, cover.map { "cover \($0)" }]
            return (isPlayable ? "plays" : "doesn't play") + " in AVFoundation, " + parts.compactMap { $0 }.joined(separator: ", ")
        }
    }

    static func look(at file: URL) async -> Seen {
        var seen = Seen()
        let asset = AVURLAsset(url: file)
        guard let (items, length, playable) = try? await asset.load(.commonMetadata, .duration, .isPlayable) else { return seen }
        func first(_ id: AVMetadataIdentifier) -> AVMetadataItem? { AVMetadataItem.metadataItems(from: items, filteredByIdentifier: id).first }
        seen.isPlayable = playable
        seen.length = length.seconds
        seen.title = try? await first(.commonIdentifierTitle)?.load(.stringValue)
        seen.artist = try? await first(.commonIdentifierArtist)?.load(.stringValue)
        seen.album = try? await first(.commonIdentifierAlbumName)?.load(.stringValue)
        if let data = try? await first(.commonIdentifierArtwork)?.load(.dataValue), let source = CGImageSourceCreateWithData(data as CFData, nil),
           let image = CGImageSourceCreateImageAtIndex(source, 0, nil) {
            seen.cover = "\(image.width)x\(image.height)"
        }
        return seen
    }

    /// One decoded picture, to be sure the file isn't only well labelled.
    static func still(in file: URL, at time: Double = 1) async throws -> CGImage {
        let maker = AVAssetImageGenerator(asset: AVURLAsset(url: file))
        return try await maker.image(at: CMTime(seconds: time, preferredTimescale: 600)).image
    }

    /// The tone in part of a file, from how often its wave crosses the middle. The test film changes
    /// its tone at every chapter, so this shows whether a piece was cut in the right place.
    static func tone(in file: URL, from start: Double, to end: Double) async throws -> Double {
        let plain = Sandbox.folder.appending(path: "tone-\(UUID().uuidString).raw"), rate = 48_000
        defer { try? FileManager.default.removeItem(at: plain) }
        try await MediaKit(tools: try await paths()).run(["-i", file.path(percentEncoded: false), "-vn", "-ac", "1", "-ar", "\(rate)", "-f", "s16le", plain.path(percentEncoded: false)])
        let all = try Data(contentsOf: plain).withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
        let piece = Array(all.dropFirst(Int(start * Double(rate))).prefix(Int((end - start) * Double(rate))))
        guard piece.count > 1 else { return 0 }
        var crossings = 0
        for index in 1..<piece.count where (piece[index - 1] < 0) != (piece[index] < 0) { crossings += 1 }
        return Double(crossings) / 2 / (Double(piece.count) / Double(rate))
    }

    /// The labels FFmpeg reads, for the formats Apple's frameworks don't open.
    static func labels(of file: URL) async throws -> [String: String] {
        let tools = try await paths()
        let answer = try await HelperProcess.capture(tools.ffprobe, ["-v", "error", "-show_entries", "format_tags:stream_tags", "-of", "json", file.path(percentEncoded: false)],
                                                     environment: tools.environment)
        let json = try JSON(text: answer.output)
        var labels: [String: String] = [:]
        for tags in json["streams"].array.map({ $0["tags"] }) + [json["format"]["tags"]] {
            for key in tags.keys { labels[key.lowercased()] = tags[key].string }
        }
        return labels
    }

    struct Loop {
        var frames = 0, width = 0, height = 0, length = 0.0, isEndless = false
    }

    static func loop(_ file: URL) throws -> Loop {
        let source = try #require(CGImageSourceCreateWithURL(file as CFURL, nil))
        func notes(_ all: CFDictionary?) -> [CFString: Any] { (all as? [CFString: Any])?[kCGImagePropertyGIFDictionary] as? [CFString: Any] ?? [:] }
        var loop = Loop()
        loop.frames = CGImageSourceGetCount(source)
        loop.isEndless = (notes(CGImageSourceCopyProperties(source, nil))[kCGImagePropertyGIFLoopCount] as? Int) == 0
        for index in 0..<loop.frames {
            loop.length += notes(CGImageSourceCopyPropertiesAtIndex(source, index, nil))[kCGImagePropertyGIFUnclampedDelayTime] as? Double ?? 0
        }
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        (loop.width, loop.height) = (image.width, image.height)
        return loop
    }
}

/// A 20 second film with three chapters, in the shapes websites offer.
enum Films {
    static let length = 20.0
    static let chapters = [Chapter(title: "Opening", start: 0, end: 8), Chapter(title: "Middle / part", start: 8, end: 14), Chapter(title: "Encore", start: 14, end: 20)]
    /// The tone of each chapter.
    static let tones = [440.0, 660, 880]
    static let oddTitle = "AC/DC: \"Live\" at 9:30? 夜に駆ける 🎵 <50%> é"
    static let oddName = "AC-DC - Live at 9-30 夜に駆ける 🎵 50% é"
    static let part = 10 << 20

    static func make(in root: URL, with kit: MediaKit) async throws {
        for name in ["dash", "hls"] { try FileManager.default.createDirectory(at: root.appending(path: name), withIntermediateDirectories: true) }
        func path(_ name: String) -> String { root.appending(path: name).path(percentEncoded: false) }
        let marks = chapters.map { "[CHAPTER]\nTIMEBASE=1/1000\nSTART=\(Int($0.start * 1000))\nEND=\(Int($0.end * 1000))\ntitle=\($0.title)\n" }.joined()
        try (";FFMETADATA1\n" + marks).write(toFile: path("chapters.txt"), atomically: true, encoding: .utf8)
        let wave = "sin(2*PI*t*(440+220*gte(t\\,8)+220*gte(t\\,14)))"
        try await kit.run(["-f", "lavfi", "-i", "testsrc2=size=1920x1080:rate=30:duration=20", "-f", "lavfi", "-i", "aevalsrc=0.4*\(wave)|0.3*\(wave):s=48000:d=20",
                           "-f", "ffmetadata", "-i", path("chapters.txt"), "-map", "0:v", "-map", "1:a", "-map_metadata", "2", "-map_chapters", "2",
                           "-c:v", "libx264", "-preset", "ultrafast", "-pix_fmt", "yuv420p", "-g", "60", "-c:a", "aac", "-b:a", "160k", "-movflags", "+faststart", path("film.mp4")])
        try await kit.run(["-f", "lavfi", "-i", "testsrc2=size=1280x720:rate=1", "-frames:v", "1", path("cover.jpg")])
        let vp9 = ["-deadline", "realtime", "-cpu-used", "8", "-row-mt", "1"]
        try await kit.run(["-i", path("film.mp4"), "-t", "10", "-map", "0:v", "-map", "0:a", "-vf", "scale=1280:720", "-c:v", "libvpx-vp9"] + vp9
            + ["-b:v", "2M", "-c:a", "libopus", "-b:a", "128k", "-map_chapters", "-1", path("web.webm")])
        try await kit.run(["-i", path("film.mp4"), "-vn", "-c:a", "copy", "-map_chapters", "-1", path("sound.m4a")])
        try await kit.run(["-i", path("film.mp4"), "-vn", "-c:a", "libopus", "-b:a", "128k", "-map_chapters", "-1", path("sound.webm")])
        let small = ["-c:v:1", "libx264", "-preset:v:1", "ultrafast", "-pix_fmt:v:1", "yuv420p", "-s:v:1", "640x360", "-g:v:1", "60"]
        try await kit.run(["-i", path("film.mp4"), "-t", "12", "-map", "0:v", "-map", "0:v", "-map", "0:v", "-map", "0:a", "-map", "0:a", "-c:v:0", "copy"] + small
            + ["-c:v:2", "libvpx-vp9", "-deadline:v:2", "realtime", "-cpu-used:v:2", "8", "-s:v:2", "1280x720", "-b:v:2", "2M", "-g:v:2", "60",
               "-c:a:0", "copy", "-c:a:1", "libopus", "-b:a:1", "128k", "-map_chapters", "-1", "-f", "dash", "-seg_duration", "2", "-use_template", "1", "-use_timeline", "1",
               "-dash_segment_type", "auto", "-adaptation_sets", "id=0,streams=0,1 id=1,streams=2 id=2,streams=3 id=3,streams=4", path("dash/manifest.mpd")])
        try await kit.run(["-i", path("film.mp4"), "-t", "12", "-map", "0:v", "-map", "0:v", "-map", "0:a", "-c:v:0", "copy"] + small
            + ["-c:a", "copy", "-map_chapters", "-1", "-f", "hls", "-hls_time", "2", "-hls_playlist_type", "vod", "-hls_segment_filename", path("hls/%v-%03d.ts"),
               "-master_pl_name", "master.m3u8", "-var_stream_map", "v:0,agroup:sound v:1,agroup:sound a:0,agroup:sound,default:yes", path("hls/%v.m3u8")])
        // Picture and sound apart, each with an index at the start, and all pictures on one sheet. That's how YouTube does it.
        try await kit.run(["-i", path("film.mp4"), "-map", "0:v", "-c", "copy", "-map_chapters", "-1", "-movflags", "+dash+frag_keyframe+empty_moov+default_base_moof+global_sidx", "-f", "mp4", path("picture.mp4")])
        try await kit.run(["-i", path("film.mp4"), "-map", "0:a", "-c", "copy", "-map_chapters", "-1", "-frag_duration", "4000000", "-movflags", "+dash+empty_moov+default_base_moof+global_sidx", "-f", "mp4", path("voice.m4a")])
        try await kit.run(["-i", path("film.mp4"), "-vf", "fps=1.25,scale=160:90,tile=5x5", "-frames:v", "1", path("sheet.jpg")])
        try "WEBVTT\n\n00:00.000 --> 00:04.000\nGood evening\n\n00:09.000 --> 00:12.000\nOne more song\n".write(toFile: path("words.vtt"), atomically: true, encoding: .utf8)
        try "This is not a picture".write(toFile: path("broken.jpg"), atomically: true, encoding: .utf8)
    }

    /// Pages like the ones on ordinary websites: a title, a picture and the film.
    static func pages(on site: Live.Site) throws {
        func page(_ name: String, film: String, picture: String, title: String = oddTitle) throws {
            let safe = title.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;").replacingOccurrences(of: "<", with: "&lt;")
            try """
                <!DOCTYPE html><html><head><meta charset="utf-8"><title>\(safe)</title><meta property="og:title" content="\(safe)">
                <meta property="og:image" content="\(picture)"></head><body><video src="\(film)"></video></body></html>
                """.write(to: site.root.appending(path: name), atomically: true, encoding: .utf8)
        }
        let cover = site.page("cover.jpg").absoluteString
        try page("film.html", film: "film.mp4", picture: cover)
        try page("web.html", film: "web.webm", picture: cover)
        try page("slow.html", film: "film.mp4?rate=4000000", picture: cover, title: "Slow film")
        try page("relative.html", film: "film.mp4", picture: "/cover.jpg", title: "Picture without a full address")
        // A stream with a part missing in the middle.
        let list = try String(contentsOf: site.root.appending(path: "hls/2.m3u8"), encoding: .utf8)
        try list.replacingOccurrences(of: "2-003.ts", with: "2-gone.ts").write(to: site.root.appending(path: "hls/hole.m3u8"), atomically: true, encoding: .utf8)
        try page("broken.html", film: "film.mp4", picture: site.page("broken.jpg").absoluteString, title: "Picture that isn't one")
    }

    /// Saves an answer in the shape YouTube videos have, with addresses on the local website. The engine then
    /// treats the page like a video that was just read, without asking YouTube anything.
    @discardableResult
    static func pretend(_ page: URL, on site: Live.Site, rate: Int = 0, refuse: Int? = nil, words: Int? = nil, parts: Bool = true, isApart: Bool = false, lasting: Double = length) throws -> MediaInfo {
        func size(_ file: String) -> Int { Int(Places.size(of: site.root.appending(path: file))) }
        func stream(_ id: String, _ file: String, _ ext: String, _ facts: [String: Any]) -> [String: Any] {
            var address = site.page(file).absoluteString + "?id=\(id)"
            if rate > 0 { address += "&rate=\(rate)" }
            if let refuse { address += "&refuse=\(refuse)" }
            var item: [String: Any] = ["format_id": id, "url": address, "ext": ext, "filesize": size(file), "protocol": parts ? "http_dash_segments" : "http"]
            if parts {
                item["fragments"] = stride(from: 0, to: size(file), by: part).map { ["url": "\(address)&range=\($0)-\(min($0 + part - 1, size(file)))"] }
            }
            return item.merging(facts) { $1 }
        }
        var answer: [String: Any] = [
            "id": "aaaaaaaaaaa", "title": oddTitle, "channel": "Mara Quill", "uploader": "Mara Quill", "duration": lasting, "extractor": "youtube", "extractor_key": "Youtube",
            "webpage_url": page.absoluteString, "thumbnail": site.page("cover.jpg").absoluteString, "_type": "video",
            "chapters": chapters.map { ["title": $0.title, "start_time": $0.start, "end_time": $0.end] as [String: Any] },
            "formats": [
                stream("140", isApart ? "voice.m4a" : "sound.m4a", "m4a", ["vcodec": "none", "acodec": "mp4a.40.2", "abr": 160, "tbr": 160]),
                stream("251", "sound.webm", "webm", ["vcodec": "none", "acodec": "opus", "abr": 128, "tbr": 128]),
                stream("137", isApart ? "picture.mp4" : "film.mp4", "mp4", ["vcodec": "avc1.640028", "acodec": "none", "width": 1920, "height": 1080, "fps": 30, "tbr": 16000, "format_note": "1080p"]),
                ["format_id": "sb0", "format_note": "storyboard", "ext": "mhtml", "protocol": "mhtml", "vcodec": "none", "acodec": "none", "url": site.page("sheet.jpg").absoluteString,
                 "width": 160, "height": 90, "rows": 5, "columns": 5, "fps": 1.25, "fragments": [["url": site.page("sheet.jpg").absoluteString, "duration": length] as [String: Any]]],
            ],
        ]
        if let words { answer["automatic_captions"] = ["en": [["ext": "vtt", "url": site.page("words.vtt").absoluteString + (words == 200 ? "" : "?refuse=\(words)")]]] }
        let data = try JSONSerialization.data(withJSONObject: answer)
        PageStore.save(String(decoding: data, as: UTF8.self), for: page)
        return try #require(MediaInfo(json: JSON(data: data), asked: page))
    }
}
