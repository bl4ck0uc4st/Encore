import AVFoundation
import Darwin
import Foundation
import Testing
@testable import Encore

/// The engine with the real programs, against a small website on this Mac and a few public pages:
///   ENCORE_LIVE=1 swift test --disable-xctest --filter LiveTests
/// Lines that start with LIVE say what happened. Sites that refuse are only noted, never a failure.
@Suite(.serialized, .enabled(if: Live.isOn, "Only when asked, with ENCORE_LIVE=1"), .timeLimit(.minutes(12)))
struct LiveTests {
    // MARK: Programs

    @Test @MainActor func installsThePrograms() async throws {
        let tools = Live.tools
        tools.check()
        #expect(tools.phase == .missing)
        var arrived: [HelperKind: Double] = [:], ready: [HelperKind: Double] = [:]
        let start = ProcessInfo.processInfo.systemUptime
        tools.install()
        while tools.phase == .installing {
            let now = ProcessInfo.processInfo.systemUptime - start
            for (kind, row) in tools.rows {
                if arrived[kind] == nil, row.isDone || row.status == "Checking" { arrived[kind] = now }
                if ready[kind] == nil, row.isDone { ready[kind] = now }
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        let total = ProcessInfo.processInfo.systemUptime - start
        if case .failed(let problem) = tools.phase { Live.say("install  failed: \(problem.details)") }
        try #require(tools.phase == .ready)
        for kind in HelperKind.allCases {
            let folder = Places.tools.appending(path: HelperTools.record()[kind.rawValue] ?? "missing")
            let fetched = Wording.bytes(tools.rows[kind]?.total ?? 0), stored = Wording.bytes(Places.size(of: folder))
            Live.say("install  \(kind.name) \(tools.versions[kind] ?? "?"): \(fetched) fetched after \(Live.seconds(arrived[kind] ?? total)), ready after \(Live.seconds(ready[kind] ?? total)), \(stored) on disk")
        }
        Live.say("install  all ready after \(Live.seconds(total)), \(Wording.bytes(Places.size(of: Places.tools))) on disk")

        let paths = try #require(tools.paths)
        for program in [paths.ytdlp, paths.ffmpeg, paths.ffprobe, paths.deno] {
            let isHeld = getxattr(program.path, "com.apple.quarantine", nil, 0, 0, 0) >= 0
            let signature = await Live.ask("/usr/bin/codesign", ["-dv", program.path]).split(separator: "\n").filter { $0.hasPrefix("Signature") || $0.hasPrefix("TeamIdentifier") || $0.contains("not signed") }
            Live.say("macOS  \(program.lastPathComponent): \(isHeld ? "quarantined" : "not quarantined"), \(signature.joined(separator: ", "))")
            #expect(!isHeld)
        }
        let gatekeeper = await Live.ask("/usr/sbin/spctl", ["--status"]), protection = await Live.ask("/usr/bin/csrutil", ["status"])
        Live.say("macOS  Gatekeeper: \(gatekeeper). \(protection)")
        let left = try FileManager.default.contentsOfDirectory(atPath: Places.tools.path(percentEncoded: false)).sorted()
        #expect(left.count == 4, "\(left)")
    }

    @Test func startsQuickly() async throws {
        let paths = try await Live.paths(), site = try await Live.site()
        for (name, program, flag) in [("yt-dlp", paths.ytdlp, "--version"), ("FFmpeg", paths.ffmpeg, "-version"), ("ffprobe", paths.ffprobe, "-version"), ("Deno", paths.deno, "--version")] {
            var times: [Double] = []
            for _ in 0..<6 {
                let run = try await Live.timed { try await HelperProcess.capture(program, [flag], environment: paths.environment) }
                #expect(run.value.exit.isSuccess)
                times.append(run.seconds)
            }
            Live.say("start-up  \(name): first \(Live.seconds(times[0])), then \(Live.seconds(times.dropFirst().sorted()[2]))")
        }
        // YouTube's checks are small scripts, so Deno has to be allowed to run code it makes itself.
        let script = try await Live.timed { try await HelperProcess.capture(paths.deno, ["eval", "let n = 0; for (let i = 0; i < 3e7; i++) n = (n * 31 + i) % 1000003; console.log(n)"], environment: paths.environment) }
        Live.say("start-up  Deno ran a script in \(Live.seconds(script.seconds)): \(script.value.output) \(script.value.errors)")
        #expect(script.value.exit.isSuccess && Int(script.value.output) != nil)
        let arguments = EngineArguments.common(paths, .off, fast: true) + ["-v", "--", site.page("nothing.mp4").absoluteString]
        let about = try await HelperProcess.capture(paths.ytdlp, arguments, environment: paths.environment)
        for line in about.errors where line.hasPrefix("[debug] ") && !line.contains("Command-line") { Live.say("yt-dlp  \(line.dropFirst(8).prefix(260))") }
        #expect(about.errors.contains { $0.contains("JS runtimes") && $0.contains("deno") })
        #expect(about.errors.contains { $0.contains("exe versions") && $0.contains("ffmpeg") })
    }

    // MARK: One download at a time

    private struct Saved {
        var result: EngineResult
        var seconds: Double
        /// Until the first bytes of the film arrived, and how long they kept coming.
        var untilFirst: Double
        var moving: Double
        var steps: [String]
        var file: URL { result.files[0] }
        var pace: String { moving > 0 ? Wording.speed(Double(Places.size(of: file)) / moving) : "?" }
    }

    /// Carries out one download the way the queue does, and checks that the working folder is gone afterwards.
    private func save(_ work: DownloadRequest.Work, from page: URL, title: String = "Film", to folder: URL, settings: EngineSettings = EngineSettings(),
                      picture: URL? = nil, plainly: Bool = false, adjust: (inout DownloadRequest) -> Void = { _ in }) async throws -> Saved {
        let tools = try await Live.paths()
        let cover: URL
        if let picture { cover = picture } else { cover = try await Live.site().page("cover.jpg") }
        var draft = DownloadRequest(page: page, title: title, subtitle: "Mara Quill", artwork: cover, duration: Films.length, isYouTube: false, work: work, folder: folder)
        draft.album = "Garden Tapes"
        adjust(&draft)
        let request = draft, manager = FileManager.default
        let staging = Places.staging(for: request.id, savingTo: request.folder)
        if plainly {
            try manager.createDirectory(at: staging, withIntermediateDirectories: true)
            manager.createFile(atPath: staging.appending(path: "plain").path, contents: nil)
        }
        let steps = Collector<String>(), shares = Collector<(at: Double, share: Double, received: Int64)>()
        let start = ProcessInfo.processInfo.systemUptime
        let result = try await DownloadEngine(tools: tools, settings: settings).perform(request, staging: staging) { report in
            switch report {
            case .stage(let name, _): if steps.values.last != name { steps.add(name) }
            case .progress(let reading): shares.add((ProcessInfo.processInfo.systemUptime - start, reading.fraction, reading.received))
            default: break
            }
        }
        let seconds = ProcessInfo.processInfo.systemUptime - start
        #expect(!manager.fileExists(atPath: staging.path))
        #expect(result.files.allSatisfy { manager.fileExists(atPath: $0.path) })
        let moves = shares.values, first = moves.first { $0.received > 0 }?.at ?? 0
        #expect(zip(moves, moves.dropFirst()).allSatisfy { $0.share <= $1.share })
        return Saved(result: result, seconds: seconds, untilFirst: first, moving: max(0, (moves.last?.at ?? 0) - first), steps: steps.values)
    }

    /// Prints one line about a finished file and returns what FFmpeg and Apple's frameworks see in it.
    @discardableResult
    private func describe(_ name: String, _ saved: Saved) async throws -> (facts: MediaKit.Facts, seen: Live.Seen) {
        let facts = try await MediaKit(tools: try await Live.paths()).facts(saved.file)
        let seen = await Live.look(at: saved.file)
        let picture = facts.pictureCodec.map { "\($0) \(facts.width ?? 0)x\(facts.height ?? 0) " } ?? ""
        Live.say("\(name) in \(Live.seconds(saved.seconds)): \(picture)\(facts.soundCodec ?? "silent"), \(Wording.bytes(Places.size(of: saved.file))), \(String(format: "%.2f", facts.duration ?? 0)) s long, \(seen.line)")
        return (facts, seen)
    }

    private func isNear(_ value: Double?, _ wanted: Double, by limit: Double = 0.25) -> Bool { value.map { abs($0 - wanted) <= limit } ?? false }

    @Test func readsPages() async throws {
        let site = try await Live.site()
        let reader = Reader(tools: try await Live.paths(), settings: EngineSettings())
        for (path, rows) in [("film.html", 0), ("film.mp4", 0), ("dash/manifest.mpd", 3), ("hls/master.m3u8", 2)] {
            let link = try #require(LinkParser.first(in: site.page(path).absoluteString))
            let answer = try await Live.timed { try await reader.read(link) }
            guard case .media(let info) = answer.value else { Issue.record("\(path) isn't one film"); continue }
            Live.say("read  \(path) in \(Live.seconds(answer.seconds)): \"\(info.title)\", \(info.qualities.map(\.name)), \(info.streams.count) versions, picture \(info.artwork?.absoluteString ?? "none")")
            #expect(info.qualities.count == rows)
        }
    }

    @Test func savesVideosInEveryContainer() async throws {
        let site = try await Live.site(), folder = Sandbox.fresh("videos")
        let manifest = site.page("dash/manifest.mpd"), video = Link.video(id: "aaaaaaaaaaa", list: nil, music: false).url
        try Films.pretend(video, on: site)
        struct Case {
            var name: String, page: URL, container: VideoContainer, side: Int?, picture: String, sounds: [String], lines: Int, length: Double, hasCover = false
        }
        for item in [
            Case(name: "MP4 from a web page", page: site.page("film.html"), container: .mp4, side: 1080, picture: "h264", sounds: ["aac"], lines: 1080, length: 20, hasCover: true),
            Case(name: "MP4 from a video page", page: video, container: .mp4, side: 1080, picture: "h264", sounds: ["aac"], lines: 1080, length: 20, hasCover: true),
            Case(name: "MP4 from DASH", page: manifest, container: .mp4, side: 1080, picture: "h264", sounds: ["aac"], lines: 1080, length: 12),
            Case(name: "MP4 at 360p from DASH", page: manifest, container: .mp4, side: 360, picture: "h264", sounds: ["aac"], lines: 360, length: 12),
            Case(name: "MP4 from HLS", page: site.page("hls/master.m3u8"), container: .mp4, side: 1080, picture: "h264", sounds: ["aac"], lines: 1080, length: 12),
            Case(name: "MKV from a video page", page: video, container: .mkv, side: nil, picture: "h264", sounds: ["opus", "aac"], lines: 1080, length: 20, hasCover: true),
            Case(name: "MKV from DASH", page: manifest, container: .mkv, side: nil, picture: "h264", sounds: ["opus", "aac"], lines: 1080, length: 12),
            Case(name: "WebM from DASH", page: manifest, container: .webm, side: nil, picture: "vp9", sounds: ["opus"], lines: 720, length: 12),
            Case(name: "WebM from a web page", page: site.page("web.html"), container: .webm, side: nil, picture: "vp9", sounds: ["opus"], lines: 720, length: 10),
        ] {
            var options = VideoOptions()
            options.container = item.container
            options.shortSide = item.side
            let saved = try await save(.video(options), from: item.page, title: item.name, to: folder)
            let (facts, seen) = try await describe("video  \(item.name)", saved)
            #expect(saved.file.lastPathComponent == "\(item.name).\(item.container.rawValue)")
            #expect(facts.pictureCodec == item.picture)
            #expect(item.sounds.contains(facts.soundCodec ?? ""))
            #expect(facts.height == item.lines)
            #expect(isNear(facts.duration, item.length))
            #expect((facts.coverIndex != nil) == item.hasCover)
            guard item.container == .mp4 else { continue }
            #expect(seen.isPlayable)
            #expect(seen.title != nil)
            #expect((seen.cover != nil) == item.hasCover)
            let still = try await Live.still(in: saved.file)
            #expect(still.height == item.lines)
        }
    }

    @Test func keepsChaptersSubtitlesAndTheMakersName() async throws {
        let site = try await Live.site(), folder = Sandbox.fresh("extras")
        let video = Link.video(id: "bbbbbbbbbbb", list: nil, music: false).url
        try Films.pretend(video, on: site, words: 200)
        var options = VideoOptions()
        options.shortSide = 1080
        options.subtitles = true
        let saved = try await save(.video(options), from: video, to: folder) { $0.isYouTube = true }
        let (_, seen) = try await describe("extras  subtitles and chapters", saved)
        #expect(seen.title == Films.oddTitle)
        #expect(seen.artist == "Mara Quill")
        let asset = AVURLAsset(url: saved.file)
        let words = try await asset.loadMediaSelectionGroup(for: .legible)
        let languages = try await asset.load(.availableChapterLocales)
        var titles: [String] = []
        if let language = languages.first {
            for chapter in try await asset.loadChapterMetadataGroups(withTitleLocale: language, containingItemsWithCommonKeys: []) {
                if let name = try await chapter.items.first?.load(.stringValue) { titles.append(name) }
            }
        }
        let tools = try await Live.paths()
        let listed = try await HelperProcess.capture(tools.ffprobe, ["-v", "error", "-show_entries", "chapter_tags=title:stream=codec_name,codec_type", "-of", "compact", saved.file.path], environment: tools.environment)
        Live.say("extras  subtitles \(words?.options.map(\.displayName) ?? []), chapters \(titles) in \(languages.map(\.identifier)), FFmpeg sees \(listed.output.split(separator: "\n"))")
        #expect(words?.options.isEmpty == false)
        #expect(titles == Films.chapters.map(\.title))

        options.subtitles = false
        options.skipSponsors = true
        let sponsors = try await save(.video(options), from: video, title: "Without sponsors", to: folder) { $0.isYouTube = true }
        try await describe("extras  asked for sponsors, steps \(sponsors.steps)", sponsors)
        options.skipSponsors = false
        options.subtitles = true

        // YouTube often refuses automatic subtitles for a while. The video is still worth having.
        let limited = site.page("film.html")
        try Films.pretend(limited, on: site, words: 429)
        let without = try await save(.video(options), from: limited, title: "Without subtitles", to: folder)
        try await describe("extras  subtitles refused, steps \(without.steps)", without)
    }

    @Test func namesFilesSafely() async throws {
        let site = try await Live.site(), folder = Sandbox.fresh("names")
        let video = Link.video(id: "ccccccccccc", list: nil, music: false).url
        try Films.pretend(video, on: site)
        var names: [String] = []
        for _ in 0..<3 { names.append(try await save(.audio(AudioOptions()), from: video, title: Films.oddTitle, to: folder).file.lastPathComponent) }
        Live.say("names  \(names)")
        #expect(names == ["\(Films.oddName).m4a", "\(Films.oddName) 2.m4a", "\(Films.oddName) 3.m4a"])
        let long = try await save(.audio(AudioOptions()), from: video, title: String(repeating: "夜に駆ける ", count: 60), to: folder)
        Live.say("names  a very long title became \(long.file.lastPathComponent.utf8.count) bytes")
        #expect(FileManager.default.fileExists(atPath: long.file.path))
    }

    @Test func cutsClipsAndMakesGIFs() async throws {
        let site = try await Live.site(), folder = Sandbox.fresh("clips")
        for (name, page, container) in [("MP4 clip", "film.html", VideoContainer.mp4), ("MP4 clip from DASH", "dash/manifest.mpd", .mp4), ("MKV clip", "film.html", .mkv), ("WebM clip", "web.html", .webm)] {
            var options = VideoOptions()
            options.container = container
            options.clip = ClipRange(start: 7, end: 10)
            let saved = try await save(.video(options), from: site.page(page), title: name, to: folder)
            let (facts, _) = try await describe("clip  \(name)", saved)
            // The tone changes one second in.
            let before = try await Live.tone(in: saved.file, from: 0.1, to: 0.8), after = try await Live.tone(in: saved.file, from: 1.3, to: 2.8)
            Live.say("clip  \(name): tone \(Int(before)) then \(Int(after)), steps \(saved.steps)")
            #expect(saved.file.lastPathComponent == "\(name) (0.07 to 0.10).\(container.rawValue)")
            #expect(isNear(facts.duration, 3, by: 0.15))
            #expect(isNear(before, 440, by: 15) && isNear(after, 660, by: 15))
        }
        var options = VideoOptions()
        options.gif = true
        options.clip = ClipRange(start: 2, end: 5)
        let saved = try await save(.video(options), from: site.page("film.html"), title: "Loop", to: folder)
        let loop = try Live.loop(saved.file)
        Live.say("clip  GIF in \(Live.seconds(saved.seconds)): \(loop.width)x\(loop.height), \(loop.frames) pictures, \(String(format: "%.2f", loop.length)) s, \(loop.isEndless ? "endless" : "plays once"), \(Wording.bytes(Places.size(of: saved.file)))")
        #expect(saved.file.pathExtension == "gif")
        #expect(loop.width == 540 && loop.isEndless)
        #expect(isNear(loop.length, 3, by: 0.3))
    }

    /// Everything the timeline can save, from files stored the way YouTube stores them.
    @Test func trimsParts() async throws {
        let site = try await Live.site(), folder = Sandbox.fresh("parts")
        let video = Link.video(id: "ggggggggggg", list: nil, music: false).url
        let info = try Films.pretend(video, on: site, isApart: true)
        func trim(_ name: String, isYouTube: Bool = true, _ adjust: (inout VideoOptions) -> Void) async throws -> (Saved, MediaKit.Facts) {
            var options = VideoOptions()
            options.shortSide = 1080
            options.ratio = info.ratio
            adjust(&options)
            let final = options
            let saved = try await save(.video(final), from: video, title: name, to: folder) {
                $0.isYouTube = isYouTube
                $0.duration = final.clip?.length ?? final.parts?.reduce(0) { $0 + $1.length }
            }
            #expect(saved.result.cover != nil, "\(name) has no picture of its own")
            return (saved, try await describe("trim  \(name)", saved).facts)
        }
        func tones(_ saved: Saved, _ places: [(Double, Double)]) async throws -> [Int] {
            var found: [Int] = []
            for place in places { found.append(Int(try await Live.tone(in: saved.file, from: place.0, to: place.1).rounded())) }
            return found
        }
        let (exact, exactFacts) = try await trim("Exact") { $0.clip = ClipRange(start: 7, end: 10) }
        #expect(isNear(exactFacts.duration, 3, by: 0.1))
        let exactTones = try await tones(exact, [(0.1, 0.8), (1.3, 2.8)])
        #expect(isNear(Double(exactTones[0]), 440, by: 15) && isNear(Double(exactTones[1]), 660, by: 15), "\(exactTones)")

        // Copied, it still begins at the right moment for everyone who reads the file properly.
        let (quick, quickFacts) = try await trim("Quick") { $0.clip = ClipRange(start: 7, end: 10); $0.isQuick = true }
        let seen = await Live.look(at: quick.file), quickTones = try await tones(quick, [(0.1, 0.8), (1.3, 2.8)])
        Live.say("trim  Quick took \(Live.seconds(quick.seconds)), Exact \(Live.seconds(exact.seconds)). AVFoundation says \(String(format: "%.2f", seen.length)) s, tones \(quickTones)")
        #expect(quickFacts.pictureCodec == "h264" && quickFacts.height == 1080)
        #expect(isNear(seen.length, 3, by: 0.15))
        #expect(isNear(Double(quickTones[0]), 440, by: 15) && isNear(Double(quickTones[1]), 660, by: 15))

        let (tall, tallFacts) = try await trim("Tall") { $0.clip = ClipRange(start: 1, end: 3); $0.shape = .tall; $0.framing = 1 }
        #expect(tallFacts.width == 1080 && tallFacts.height == 1920)
        #expect(tall.file.lastPathComponent == "Tall (0.01 to 0.03).mp4")

        // One second out of each chapter.
        let (joined, joinedFacts) = try await trim("Joined") { $0.parts = [ClipRange(start: 2, end: 3), ClipRange(start: 10, end: 11.5), ClipRange(start: 17, end: 18)] }
        let joinedTones = try await tones(joined, [(0.15, 0.85), (1.15, 2.35), (2.65, 3.35)])
        Live.say("trim  Joined: tones \(joinedTones), steps \(joined.steps)")
        #expect(joined.file.lastPathComponent == "Joined (3 parts).mp4")
        #expect(isNear(joinedFacts.duration, 3.5, by: 0.15))
        #expect(zip(joinedTones, Films.tones).allSatisfy { isNear(Double($0), $1, by: 15) })
        #expect(joined.steps.contains("Cutting part 3 of 3"))

        let (loop, _) = try await trim("Loop") { $0.clip = ClipRange(start: 4, end: 6); $0.gif = true; $0.shape = .square }
        let pictures = try Live.loop(loop.file)
        #expect(pictures.width == 540 && pictures.height == 540 && isNear(pictures.length, 2, by: 0.3))
    }

    /// Count the pictures rather than trusting a duration rounded to whole seconds.
    @Test @MainActor func removesSingleFrames() async throws {
        let site = try await Live.site(), folder = Sandbox.fresh("frames"), tools = try await Live.paths()
        let before = UserDefaults.standard.bool(forKey: Pref.quickCut)
        UserDefaults.standard.set(false, forKey: Pref.quickCut)
        defer { UserDefaults.standard.set(before, forKey: Pref.quickCut) }
        for fps in [24, 25, 30, 60] {
            let file = "frames-\(fps).mp4"
            try await MediaKit(tools: tools).run(["-f", "lavfi", "-i", "testsrc2=size=320x180:rate=\(fps):duration=2",
                                                 "-f", "lavfi", "-i", "anullsrc=r=48000:cl=stereo:d=2",
                                                 "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", site.root.appending(path: file).path])
            var media = MediaInfo(id: file, page: site.page(file), title: file, channel: "Test", duration: 2, isYouTube: false)
            var stream = MediaStream(id: "1")
            (stream.width, stream.height, stream.fps, stream.video) = (320, 180, Double(fps), .h264)
            media.streams = [stream]
            let desk = TrimDesk()
            desk.open(media)
            desk.stepFrame(forward: true)
            desk.startHere()
            desk.player.seek(to: 2)
            desk.stepFrame(forward: false)
            desk.endHere()
            let request = try #require(desk.requests().first)
            try #require(request.isPart)
            let saved = try await save(request.work, from: media.page, title: file, to: folder)
            let result = try await HelperProcess.capture(tools.ffprobe, ["-v", "error", "-count_frames", "-select_streams", "V:0",
                "-show_entries", "stream=nb_read_frames", "-of", "csv=p=0", saved.file.path], environment: tools.environment)
            let count = Int(result.output.trimmingCharacters(in: .whitespacesAndNewlines))
            Live.say("frames  \(fps) fps, \(count ?? -1) of \(fps * 2) frames after removing the first and last")
            #expect(count == fps * 2 - 2, "\(fps) fps")
        }
    }

    /// An uncut ringtone used to take the default 30 seconds even when the whole song fit.
    @Test @MainActor func exportsTheWholeRingtone() async throws {
        let site = try await Live.site(), folder = Sandbox.fresh("ringtone"), tools = try await Live.paths()
        let file = "ringtone.m4a"
        try await MediaKit(tools: tools).run(["-f", "lavfi", "-i", "anullsrc=r=48000:cl=stereo:d=37",
                                             "-c:a", "aac", site.root.appending(path: file).path])
        let defaults = UserDefaults.standard, before = defaults.object(forKey: Pref.audioFormat)
        defaults.set(AudioFormat.ringtone.rawValue, forKey: Pref.audioFormat)
        defer { defaults.set(before, forKey: Pref.audioFormat) }
        let desk = TrimDesk()
        desk.open(MediaInfo(id: file, page: site.page(file), title: file, channel: "Test", duration: 37, isYouTube: false))
        desk.saving = .sound
        let request = try #require(desk.requests().first)
        let saved = try await save(request.work, from: site.page(file), to: folder) { $0.duration = 37 }
        let (facts, _) = try await describe("ringtone  whole 37 seconds", saved)
        #expect(saved.file.pathExtension == "m4r")
        #expect(isNear(facts.duration, 37, by: 0.05))
    }

    @Test func trimsSound() async throws {
        let site = try await Live.site(), folder = Sandbox.fresh("sound parts")
        // A long one, so only the part is fetched.
        let long = Link.video(id: "hhhhhhhhhhh", list: nil, music: false).url
        try Films.pretend(long, on: site, isApart: true, lasting: 3000)
        var options = AudioOptions()
        options.format = .mp3
        options.clip = ClipRange(start: 7, end: 10)
        let before = site.requests.count
        let part = try await save(.audio(options), from: long, title: "Part", to: folder) { $0.isYouTube = true }
        let asked = site.requests[before...].compactMap { $0["path"].string }
        let (facts, _) = try await describe("trim  part of a long sound", part)
        let tones = (try await Live.tone(in: part.file, from: 0.1, to: 0.8), try await Live.tone(in: part.file, from: 1.3, to: 2.7))
        Live.say("trim  asked for \(asked), tones \(Int(tones.0)) then \(Int(tones.1))")
        #expect(isNear(facts.duration, 3, by: 0.15) && isNear(tones.0, 440, by: 15) && isNear(tones.1, 660, by: 15))
        #expect(part.file.lastPathComponent == "Part (0.07 to 0.10).mp3")

        options = AudioOptions()
        options.parts = [ClipRange(start: 2, end: 3), ClipRange(start: 10, end: 11.5)]
        let short = Link.video(id: "iiiiiiiiiii", list: nil, music: false).url
        try Films.pretend(short, on: site)
        let joined = try await save(.audio(options), from: short, title: "Joined", to: folder)
        let (joinedFacts, seen) = try await describe("trim  joined sound", joined)
        #expect(isNear(joinedFacts.duration, 2.5, by: 0.1) && seen.title == "Joined")
        #expect(isNear(try await Live.tone(in: joined.file, from: 1.2, to: 2.3), 660, by: 15))
        #expect(joined.file.lastPathComponent == "Joined (2 parts).m4a")
    }

    /// The preview has to play all three kinds of films that sites offer.
    @Test @MainActor func previewsBeforeSaving() async throws {
        let site = try await Live.site()
        let video = Link.video(id: "jjjjjjjjjjj", list: nil, music: false).url
        let info = try Films.pretend(video, on: site, isApart: true)
        try #require(info.previews.count == 1)
        let ways: [(name: String, source: PreviewSource)] = [("two files", info.previews[0]), ("a playlist", .film(site.page("hls/master.m3u8"), agent: "Tester")), ("one film", .film(site.page("film.mp4"), agent: nil))]
        for way in ways {
            let player = PreviewPlayer(), start = ProcessInfo.processInfo.systemUptime
            player.isMuted = true
            player.open([.film(site.page("gone.mp4"), agent: nil), way.source], duration: 12, at: 4)
            _ = await eventually(within: 40) { player.state != .opening }
            Live.say("preview  \(way.name): \(player.state) after \(Live.seconds(ProcessInfo.processInfo.systemUptime - start)), \(player.player.currentItem?.error?.localizedDescription ?? "no trouble")")
            #expect(player.state == .ready)
            guard player.state == .ready else { continue }
            let hasSound = (try? await player.player.currentItem?.asset.loadTracks(withMediaType: .audio))?.isEmpty == false
            player.play()
            let moves = await eventually(within: 20) { player.clock.now > 5.2 }
            Live.say("preview  \(way.name): at \(Live.seconds(player.clock.now)), sound track listed: \(hasSound), size \(player.player.currentItem?.presentationSize ?? .zero)")
            #expect(moves && player.clock.now < 9)
            #expect((player.player.currentItem?.presentationSize.width ?? 0) >= 640)
            // The part starts over at its end.
            player.loop = ClipRange(start: 8, end: 9)
            player.seek(to: 8.6)
            let starts = await eventually(within: 15) { player.clock.now > 7.9 && player.clock.now < 8.4 }
            #expect(starts, "\(way.name) is at \(player.clock.now)")
            player.halt()
            #expect(!player.isPlaying)
            player.close()
        }
        // One that ends halfway, as YouTube's do at times. The next one goes on from there.
        let list = try String(contentsOf: site.root.appending(path: "hls/0.m3u8"), encoding: .utf8)
        try list.replacingOccurrences(of: #"0-00[3-9]\.ts"#, with: "0-gone.ts", options: .regularExpression)
            .write(to: site.root.appending(path: "hls/ends.m3u8"), atomically: true, encoding: .utf8)
        let lucky = PreviewPlayer(), start = ProcessInfo.processInfo.systemUptime
        lucky.isMuted = true
        lucky.open([.film(site.page("hls/ends.m3u8"), agent: nil), .film(site.page("film.mp4"), agent: nil)], duration: 12, at: 3)
        _ = await eventually(within: 40) { lucky.state != .opening }
        lucky.play()
        let goesOn = await eventually(within: 60) { lucky.clock.now > 7.5 }
        Live.say("preview  one that ends: \(lucky.state), playing \(lucky.isPlaying), at \(Live.seconds(lucky.clock.now)) after \(Live.seconds(ProcessInfo.processInfo.systemUptime - start)), \(lucky.player.currentItem?.asset.description.prefix(200) ?? "")")
        #expect(goesOn && lucky.isPlaying)
        lucky.close()
        // None works. Another try is up to the person.
        lucky.open([.film(site.page("gone.mp4"), agent: nil)], duration: 12, at: 0)
        #expect(await eventually(within: 20) { lucky.canTryAgain })
        lucky.toggle()
        #expect(lucky.state == .opening)
        lucky.close()

        let pictures = TimelinePictures()
        pictures.open(info)
        #expect(await eventually(within: 10) { !pictures.isEmpty })
        let picture = try #require(pictures.picture(at: 12))
        Live.say("preview  a timeline picture has \(picture.width)x\(picture.height)")
        #expect(picture.width == 160 && picture.height == 90)
        // Another site has only the film, so its pictures come from there.
        var plain = info
        plain.storyboards = []
        plain.previews = [.film(site.page("film.mp4"), agent: nil)]
        pictures.open(plain)
        #expect(await eventually(within: 30) { pictures.picture(at: 12) != nil })
        pictures.close()
    }

    @Test func convertsForQuickTime() async throws {
        let site = try await Live.site(), folder = Sandbox.fresh("converted")
        var options = VideoOptions()
        options.convertForApple = true
        let saved = try await save(.video(options), from: site.page("web.html"), to: folder)
        let (facts, seen) = try await describe("convert  VP9 for QuickTime", saved)
        #expect(saved.steps.contains("Converting for QuickTime"))
        #expect(["h264", "hevc"].contains(facts.pictureCodec ?? ""))
        #expect(facts.soundCodec == "aac")
        #expect(seen.isPlayable && seen.cover != nil)
        let still = try await Live.still(in: saved.file)
        #expect(still.height == 720)

        // Which way it went depends on the Mac. A virtual one may have no video chip.
        let kit = MediaKit(tools: try await Live.paths()), source = site.root.appending(path: "web.webm")
        let sourceFacts = try await kit.facts(source)
        for onChip in [true, false] {
            let output = folder.appending(path: "\(onChip).mp4")
            do {
                let run = try await Live.timed { try await kit.run(MediaKit.appleArguments(source, output, sourceFacts, onChip: onChip)) }
                Live.say("convert  \(onChip ? "video chip" : "processor"): 10 s of 720p in \(Live.seconds(run.seconds)), \(Wording.bytes(Places.size(of: output)))")
            } catch {
                Live.say("convert  \(onChip ? "video chip" : "processor") didn't work: \(Problem.wrap(error).details.prefix(200))")
                #expect(onChip)
            }
        }
    }

    // MARK: Sound

    @Test func savesSoundInEveryFormat() async throws {
        let site = try await Live.site(), folder = Sandbox.fresh("sounds")
        let video = Link.video(id: "ddddddddddd", list: nil, music: false).url
        try Films.pretend(video, on: site)
        let codecs: [AudioFormat: String] = [.m4a: "aac", .mp3: "mp3", .opus: "opus", .flac: "flac", .alac: "alac", .wav: "pcm_s16le", .ogg: "vorbis", .ringtone: "aac"]
        for (format, bitrate) in AudioFormat.allCases.flatMap({ format in format == .mp3 ? AudioFormat.bitrates.map { (format, $0) } : [(format, 320)] }) {
            var options = AudioOptions()
            options.format = format
            options.bitrate = bitrate
            let name = format == .mp3 ? "MP3 at \(bitrate)" : format.label
            let saved = try await save(.audio(options), from: video, title: name, to: folder)
            let (facts, seen) = try await describe("sound  \(name)", saved)
            let labels = try await Live.labels(of: saved.file)
            #expect(saved.file.pathExtension == format.fileExtension)
            #expect(facts.soundCodec == codecs[format])
            #expect(isNear(facts.duration, 20))
            #expect(facts.pictureCodec == nil)
            #expect(labels["title"] == name)
            #expect(labels["artist"] == "Mara Quill")
            #expect(labels["album"] == "Garden Tapes")
            #expect((facts.coverIndex != nil) == format.holdsArtwork)
            let tone = try await Live.tone(in: saved.file, from: 9, to: 13)
            #expect(isNear(tone, 660, by: 10), "\(tone)")
            if format == .mp3 { #expect(isNear(Double(Places.size(of: saved.file)) * 8 / 20_000, Double(bitrate), by: Double(bitrate) * 0.2 + 25)) }
            if [.m4a, .mp3, .alac].contains(format) {
                #expect(seen.isPlayable && seen.title == name && seen.artist == "Mara Quill" && seen.album == "Garden Tapes")
                #expect(seen.cover == "720x720")
            }
            if [.flac, .wav, .ringtone].contains(format) { #expect(seen.isPlayable) }
        }
    }

    @Test func cutsSound() async throws {
        let site = try await Live.site(), folder = Sandbox.fresh("cuts")
        let video = Link.video(id: "eeeeeeeeeee", list: nil, music: false).url
        let info = try Films.pretend(video, on: site)
        for format in [AudioFormat.m4a, .mp3, .opus, .ringtone] {
            var options = AudioOptions()
            options.format = format
            options.clip = ClipRange(start: 7, end: 10)
            let saved = try await save(.audio(options), from: video, title: "Cut", to: folder)
            let (facts, _) = try await describe("cut  \(format.label)", saved)
            let before = try await Live.tone(in: saved.file, from: 0.1, to: 0.8), after = try await Live.tone(in: saved.file, from: 1.3, to: 2.7)
            #expect(isNear(facts.duration, 3, by: 0.15))
            #expect(isNear(before, 440, by: 15) && isNear(after, 660, by: 15), "\(before) then \(after)")
        }
        for format in [AudioFormat.m4a, .mp3] {
            var options = AudioOptions()
            options.format = format
            options.splitChapters = true
            let saved = try await save(.audio(options), from: video, title: "Garden \(format.label)", to: folder) { $0.chapters = info.chapters }
            Live.say("chapters  \(format.label) in \(Live.seconds(saved.seconds)): \(saved.result.files.map(\.lastPathComponent))")
            #expect(saved.result.files.map { $0.deletingPathExtension().lastPathComponent } == ["01 Opening", "02 Middle - part", "03 Encore"])
            for (index, file) in saved.result.files.enumerated() {
                let chapter = Films.chapters[index], length = chapter.end - chapter.start
                let facts = try await MediaKit(tools: try await Live.paths()).facts(file), seen = await Live.look(at: file)
                let tone = try await Live.tone(in: file, from: 0.2, to: length - 0.2)
                Live.say("chapters  \(file.lastPathComponent): \(String(format: "%.2f", facts.duration ?? 0)) s, tone \(Int(tone)), \(seen.line)")
                #expect(isNear(facts.duration, length, by: 0.15))
                #expect(isNear(tone, Films.tones[index], by: 15))
                #expect(seen.title == chapter.title && seen.album == "Garden \(format.label)" && seen.cover == "720x720")
            }
        }
    }

    @Test func savesSpotifySongs() async throws {
        let site = try await Live.site(), folder = Sandbox.fresh("songs")
        let candidate = SongCandidate(id: "fffffffffff", title: "Paper Lanterns", channel: "Mara Quill - Topic", duration: 20)
        try Films.pretend(candidate.page, on: site)
        var track = SpotifyTrack(id: "4uLU6hMCjMI75M1A2tKUQC", title: "Paper Lanterns / Østen", artists: ["Mara Quill", "Østen"], duration: 20)
        track.album = "Garden Tapes"
        track.albumArtist = "Mara Quill"
        track.number = 3
        track.total = 10
        track.date = "2024-05-02"
        track.artwork = site.page("cover.jpg")
        for format in AudioFormat.songFormats {
            let work = DownloadRequest.Work.song(track, SongMatch(candidate: candidate, verdict: .accept, score: 1), format, bitrate: 320)
            let saved = try await save(work, from: track.page, to: folder)
            let (facts, seen) = try await describe("song  \(format.label)", saved)
            let labels = try await Live.labels(of: saved.file)
            #expect(saved.file.lastPathComponent == "Mara Quill - Paper Lanterns - Østen.\(format.fileExtension)" || format == .alac)
            #expect(labels["title"] == track.title)
            #expect(labels["artist"] == "Mara Quill, Østen")
            #expect(labels["track"]?.hasPrefix("3") == true)
            #expect(labels["date"]?.hasPrefix("2024") == true)
            #expect((facts.coverIndex != nil) == format.holdsArtwork)
            if [.m4a, .mp3, .alac].contains(format) { #expect(seen.title == track.title && seen.artist == "Mara Quill, Østen" && seen.cover == "720x720") }
        }
    }

    // MARK: When things go wrong

    @Test func getsPastBrokenPicturesAndOldAddresses() async throws {
        let site = try await Live.site(), folder = Sandbox.fresh("trouble")
        var options = VideoOptions()
        options.shortSide = 1080
        for page in ["relative.html", "broken.html"] {
            let saved = try await save(.video(options), from: site.page(page), title: page, to: folder)
            let (facts, _) = try await describe("trouble  \(page), steps \(saved.steps)", saved)
            #expect(facts.pictureCodec == "h264")
        }
        // Addresses stop working after some hours. Then the page is read again.
        let page = site.page("film.html")
        try Films.pretend(page, on: site, refuse: 403)
        let saved = try await save(.video(options), from: page, title: "Old addresses", to: folder)
        try await describe("trouble  addresses that stopped working", saved)
        #expect(saved.seconds < 6)
        // One part of a stream is missing. The rest is still worth having.
        let hole = try await save(.audio(AudioOptions()), from: site.page("hls/hole.m3u8"), title: "Hole", to: folder)
        let (facts, _) = try await describe("trouble  a missing part", hole)
        #expect(isNear(facts.duration, 11, by: 1.5))
        #expect(await Live.running().isEmpty)
    }

    @Test func fetchesPartsTogetherAndKeepsToALimit() async throws {
        let site = try await Live.site(), folder = Sandbox.fresh("speed")
        let video = Link.video(id: "ggggggggggg", list: nil, music: false).url
        var options = VideoOptions()
        options.shortSide = 1080
        try Films.pretend(video, on: site, rate: 4_000_000)
        let quick = try await save(.video(options), from: video, title: "Quick", to: folder) { $0.isYouTube = true }
        let plain = try await save(.video(options), from: site.page("slow.html"), title: "Plain", to: folder, plainly: true)
        Live.say("speed  site with 4 MB/s per connection: quick \(quick.pace) (\(Live.seconds(quick.seconds)) in all), plain \(plain.pace) (\(Live.seconds(plain.seconds)) in all)")
        #expect(quick.moving < plain.moving / 2)
        try Films.pretend(video, on: site)
        let open = try await save(.video(options), from: video, title: "Open", to: folder)
        let limited = try await save(.video(options), from: video, title: "Limited", to: folder, settings: EngineSettings(speedLimit: 8))
        Live.say("speed  no limit \(open.pace), limited to 8 MB/s \(limited.pace)")
        #expect(limited.moving > 3.5)
    }

    // MARK: The queue

    @MainActor private func enqueue(_ queue: DownloadQueue, _ work: DownloadRequest.Work, from page: URL, title: String, to folder: URL, isYouTube: Bool = false) -> Download? {
        let request = DownloadRequest(page: page, title: title, subtitle: "Mara Quill", artwork: nil, duration: Films.length, isYouTube: isYouTube, work: work, folder: folder)
        queue.add([request])
        return queue.items.first { $0.id == request.id }
    }

    private func partial(_ id: UUID, savingTo folder: URL) -> [String] {
        let staging = Places.staging(for: id, savingTo: folder)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: staging.path(percentEncoded: false))) ?? []
        return names.sorted().map { "\($0) \(Places.size(of: staging.appending(path: $0)))" }
    }

    @Test @MainActor func pausesResumesAndCancels() async throws {
        let site = try await Live.site(), folder = Sandbox.fresh("queue")
        _ = try await Live.paths()
        let queue = DownloadQueue(tools: Live.tools, history: HistoryStore(items: []))
        let video = Link.video(id: "hhhhhhhhhhh", list: nil, music: false).url
        try Films.pretend(video, on: site, rate: 1_000_000)
        var options = VideoOptions()
        options.shortSide = 1080

        for (name, page, isYouTube) in [("one connection", site.page("slow.html"), false), ("parts together", video, true)] {
            let item = try #require(enqueue(queue, .video(options), from: page, title: name, to: folder, isYouTube: isYouTube))
            #expect(await eventually(within: 40) { item.fraction > 0.25 })
            queue.pause(item)
            #expect(item.phase == .paused)
            let stopped = await Live.quiet(), share = item.fraction
            Live.say("queue  \(name): paused at \(Int(share * 100))%, programs gone after \(stopped.map(Live.seconds) ?? "more than 10 s"), kept \(partial(item.id, savingTo: folder))")
            #expect(stopped != nil)
            #expect(!partial(item.id, savingTo: folder).isEmpty)
            let before = site.requests.count
            queue.resume(item)
            #expect(await eventually(within: 60) { queue.items.isEmpty })
            let later = site.requests.dropFirst(before).filter { $0["path"].string == "/film.mp4" && $0["method"].string == "GET" }
            Live.say("queue  \(name): resumed with \(later.map { ($0["query"]["range"].string ?? "whole") + " " + ($0["range"].string ?? "from the start") })")
            #expect(later.contains { $0["range"].string?.hasPrefix("bytes=0-") == false })
            let file = folder.appending(path: "\(name).mp4")
            let facts = try await MediaKit(tools: try await Live.paths()).facts(file)
            #expect(isNear(facts.duration, Films.length))
            _ = try await Live.still(in: file, at: 19)
        }

        // Cancelling: while it arrives, while FFmpeg cuts a clip, and while it converts.
        var clip = options
        clip.clip = ClipRange(start: 0, end: 20)
        var convert = options
        convert.gif = true
        for (name, work, page) in [("a download", DownloadRequest.Work.video(options), video), ("a clip", .video(clip), site.page("film.html")), ("a GIF", .video(convert), site.page("film.html"))] {
            let item = try #require(enqueue(queue, work, from: page, title: "Cancelled", to: folder, isYouTube: page == video))
            // GIF palette generation consumes the whole input before emitting the first
            // frame. On a fast Mac the first progress report can already be the last.
            try #require(await eventually(within: 60) {
                if name == "a GIF", case .finishing("Making the GIF", _) = item.phase { return true }
                if case .finishing(_, let share?) = item.phase { return share > 0.05 }
                return name == "a download" && item.fraction > 0.1
            }, "\(name) ended in \(item.status) before cancellation")
            var programs = await Live.running().count
            for _ in 0..<50 where programs == 0 && item.phase.isRunning {
                try await Task.sleep(for: .milliseconds(10))
                programs = await Live.running().count
            }
            try #require(programs > 0 && item.phase.isRunning)
            queue.cancel(item)
            #expect(queue.items.isEmpty)
            let stopped = await Live.quiet()
            #expect(await eventually(within: 5) { !FileManager.default.fileExists(atPath: Places.staging(for: item.id, savingTo: folder).path) })
            Live.say("queue  cancelled \(name): \(programs) programs gone after \(stopped.map(Live.seconds) ?? "more than 10 s"), left \(partial(item.id, savingTo: folder))")
            #expect(stopped != nil)
        }
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(!names.contains { $0.hasPrefix("Cancelled") }, "\(names)")
        let left = try FileManager.default.contentsOfDirectory(atPath: Places.partial.path(percentEncoded: false))
        #expect(left.isEmpty, "\(left)")
    }

    @Test @MainActor func carriesOnAfterQuitting() async throws {
        let site = try await Live.site(), folder = Sandbox.fresh("quit")
        _ = try await Live.paths()
        let video = Link.video(id: "iiiiiiiiiii", list: nil, music: false).url
        try Films.pretend(video, on: site, rate: 1_000_000)
        var options = VideoOptions()
        options.shortSide = 1080
        let queue = DownloadQueue(tools: Live.tools, history: HistoryStore(items: []))
        let items = [enqueue(queue, .video(options), from: video, title: "First", to: folder, isYouTube: true),
                     enqueue(queue, .video(options), from: site.page("slow.html"), title: "Second", to: folder)].compactMap { $0 }
        #expect(await eventually(within: 40) { items.allSatisfy { $0.fraction > 0.1 } })
        queue.stopForQuit()
        let stopped = await Live.quiet()
        Live.say("quit  programs gone after \(stopped.map(Live.seconds) ?? "more than 10 s"), kept \(items.map { partial($0.id, savingTo: folder) })")
        #expect(stopped != nil)

        let next = DownloadQueue(tools: Live.tools, history: HistoryStore(items: []))
        #expect(next.items.map(\.phase) == [.paused, .paused])
        next.resumeAll()
        #expect(await eventually(within: 90) { next.items.isEmpty })
        for name in ["First", "Second"] {
            let facts = try await MediaKit(tools: try await Live.paths()).facts(folder.appending(path: "\(name).mp4"))
            #expect(isNear(facts.duration, Films.length))
        }
        let left = try FileManager.default.contentsOfDirectory(atPath: Places.partial.path(percentEncoded: false))
        Live.say("quit  both finished after the next start, left \(left)")
        #expect(left.isEmpty)
    }

    /// Reading a link starts yt-dlp too. Opening another link must stop it.
    @Test func stopsReading() async throws {
        let site = try await Live.site(), reader = Reader(tools: try await Live.paths(), settings: EngineSettings())
        let link = try #require(LinkParser.first(in: site.page("film.html?wait=8").absoluteString))
        let task = Task { try await reader.read(link) }
        try await Task.sleep(for: .seconds(3))
        let programs = await Live.running().count
        task.cancel()
        let stopped = await Live.quiet()
        Live.say("read  stopped: \(programs) programs gone after \(stopped.map(Live.seconds) ?? "more than 10 s")")
        #expect(stopped != nil)
        await #expect(throws: (any Error).self) { try await task.value }
    }

    @Test @MainActor func savesToAnotherDisk() async throws {
        let site = try await Live.site()
        let video = Link.video(id: "jjjjjjjjjjj", list: nil, music: false).url
        try Films.pretend(video, on: site)
        var options = VideoOptions()
        options.shortSide = 1080
        for (size, kind, fits) in [("400m", "ExFAT", true), ("60m", "HFS+", false)] {
            let image = Sandbox.folder.appending(path: "disk-\(size).dmg").path, disk = Sandbox.fresh("disk")
            _ = await Live.ask("/usr/bin/hdiutil", ["create", "-size", size, "-fs", kind, "-volname", "Encore", image])
            let attached = await Live.ask("/usr/bin/hdiutil", ["attach", image, "-nobrowse", "-mountpoint", disk.path])
            try #require(attached.contains(disk.lastPathComponent), "\(attached)")
            #expect(Places.staging(for: UUID(), savingTo: disk).path.hasPrefix(disk.path))
            let queue = DownloadQueue(tools: Live.tools, history: HistoryStore(items: []))
            let item = try #require(enqueue(queue, .video(options), from: video, title: "Film", to: disk, isYouTube: true))
            #expect(await eventually(within: 60) { !queue.isBusy })
            func onDisk() -> [String] {
                let names = (try? FileManager.default.contentsOfDirectory(atPath: disk.path)) ?? []
                return names.filter { !$0.hasPrefix(".") || $0.hasPrefix(".encore") }.sorted()
            }
            Live.say("disk  \(kind) with \(size): \(item.status), on it: \(onDisk())")
            if fits {
                #expect(onDisk() == ["Film.mp4"])
            } else {
                if case .failed(let problem) = item.phase { #expect(problem.kind == .diskFull, "\(problem.details)") } else { Issue.record("It says it worked.") }
                queue.cancel(item)
                #expect(await eventually(within: 5) { onDisk().isEmpty })
            }
            _ = await Live.ask("/usr/bin/hdiutil", ["detach", disk.path, "-force"])
        }
    }

    // MARK: Public sites

    /// Blender's film is free to share (Creative Commons Attribution).
    @Test func downloadsFromYouTube() async throws {
        let tools = try await Live.paths(), folder = Sandbox.fresh("youtube")
        let link = try #require(LinkParser.first(in: "https://www.youtube.com/watch?v=aqz-KE-bpKQ"))
        let glance = await Live.timed { await Reader.quickLook(link) }
        Live.say("youtube  title in \(Live.seconds(glance.seconds)): \(glance.value.map { "\"\($0.title)\" by \($0.channel)" } ?? "no answer")")
        let info: MediaInfo
        do {
            let answer = try await Live.timed { try await Reader(tools: tools, settings: EngineSettings()).read(link) }
            guard case .media(let found) = answer.value else { return Live.say("youtube  not tested, the answer wasn't a video") }
            info = found
            Live.say("youtube  read \"\(info.title)\" in \(Live.seconds(answer.seconds)): \(info.qualities.map { "\($0.name) \($0.codecs.map(\.label)) \(Wording.bytes($0.bytes ?? 0))" })")
        } catch {
            let problem = Problem.wrap(error)
            let reason = problem.details.split(separator: "\n").last { $0.contains("Sign in") } ?? problem.details.prefix(400)
            return Live.say("youtube  not tested, it answered \(problem.kind.rawValue): \(reason.prefix(300))")
        }
        for side in [360, 1080] {
            for plainly in [false, true] {
                var options = VideoOptions()
                options.shortSide = side
                do {
                    let saved = try await save(.video(options), from: link.url, title: "Bunny \(side) \(plainly)", to: folder, plainly: plainly) { $0.isYouTube = true }
                    let (facts, seen) = try await describe("youtube  \(side)p \(plainly ? "plain" : "quick")", saved)
                    Live.say("youtube  \(side)p \(plainly ? "plain" : "quick"): first bytes after \(Live.seconds(saved.untilFirst)), \(saved.pace) while it came")
                    #expect(facts.height == side && seen.isPlayable)
                } catch {
                    let problem = Problem.wrap(error)
                    Live.say("youtube  \(side)p \(plainly ? "plain" : "quick") refused, \(problem.kind.rawValue): \(problem.details.prefix(400))")
                    if [.signIn, .slowDown].contains(problem.kind) { return }
                }
            }
        }
    }

    /// Posts by NASA and by Instagram itself. Instagram answers build machines, at least for now.
    @Test @MainActor func savesFromInstagram() async throws {
        let tools = try await Live.paths(), folder = Sandbox.fresh("instagram")
        func read(_ text: String) async throws -> ProbeResult? {
            let link = try #require(LinkParser.first(in: text))
            do {
                let answer = try await Live.timed { try await Reader(tools: tools, settings: EngineSettings()).read(link) }
                switch answer.value {
                case .media(let info):
                    Live.say("instagram  read \"\(info.title)\" by \(info.channel) in \(Live.seconds(answer.seconds)): \(Live.seconds(info.duration ?? 0)) long, silent \(info.isSilent), "
                        + "\(info.qualities.map { "\($0.name) \($0.codecs.map(\.label)) \(Wording.bytes($0.bytes ?? 0))" })")
                case .playlist(let post):
                    Live.say("instagram  read \"\(post.title)\" by \(post.channel) in \(Live.seconds(answer.seconds)): \(post.entries.map { "\($0.page.lastPathComponent) \($0.page.query() ?? "") \(Live.seconds($0.duration ?? 0))" })")
                }
                return answer.value
            } catch {
                let problem = Problem.wrap(error)
                Live.say("instagram  \(text) not tested, it answered \(problem.kind.rawValue): \(problem.details.prefix(300))")
                return nil
            }
        }
        func save(_ info: MediaInfo, _ name: String, _ work: DownloadRequest.Work) async throws -> (saved: Saved, facts: MediaKit.Facts, seen: Live.Seen) {
            let saved = try await self.save(work, from: info.page, title: info.title, to: folder, picture: info.artwork) {
                $0.duration = info.duration
                $0.subtitle = info.artist ?? info.channel
            }
            let (facts, seen) = try await describe("instagram  \(name)", saved)
            Live.say("instagram  \(name) steps: \(saved.steps), \(saved.file.lastPathComponent)")
            #expect(seen.isPlayable, "\(name) doesn't play")
            return (saved, facts, seen)
        }

        // The largest picture comes as VP9, the finished film as H.264 with 720 lines.
        if case .media(let info)? = try await read("https://www.instagram.com/reel/DhV5dIqT0eC/?igsh=abc") {
            #expect((info.duration ?? 0) > 5 && !info.isSilent && info.caption?.isEmpty == false)
            for row in info.qualities where [1080, 720].contains(row.shortSide) {
                var options = VideoOptions()
                options.shortSide = row.shortSide
                let (saved, facts, seen) = try await save(info, row.name, .video(info.suited(options)))
                Live.say("instagram  \(row.name) was \(Wording.bytes(row.bytes ?? 0)) there, \(Wording.bytes(info.savedBytes(of: row) ?? 0)) was announced, and it takes \(Wording.bytes(Places.size(of: saved.file)))")
                #expect(facts.pictureCodec == "h264" && facts.soundCodec == "aac")
                #expect(min(facts.width ?? 0, facts.height ?? 0) == row.shortSide)
                #expect(isNear(facts.duration, info.duration ?? 0, by: 0.5))
                #expect(seen.title == info.title && seen.cover != nil)
            }
            for format in [AudioFormat.m4a, .mp3, .ringtone] {
                let (saved, facts, seen) = try await save(info, format.label, .audio(AudioOptions(format: format)))
                #expect(facts.pictureCodec == nil && saved.file.pathExtension == format.fileExtension)
                if format != .ringtone { #expect(isNear(facts.duration, info.duration ?? 0, by: 0.6) && seen.title == info.title && seen.artist == info.artist) }
            }
            var part = VideoOptions()
            (part.shortSide, part.clip, part.isQuick) = (1080, ClipRange(start: 3, end: 6), true)
            let (_, facts, _) = try await save(info, "a part", .video(info.suited(part)))
            #expect(facts.pictureCodec == "h264" && isNear(facts.duration, 3, by: 0.15))

            // The timeline has a preview and pictures.
            let player = PreviewPlayer(), pictures = TimelinePictures()
            player.open(info.previews, duration: info.duration ?? 1, at: 0)
            pictures.open(info)
            let isReady = await eventually(within: 25) { player.state == .ready }, hasPictures = await eventually(within: 25) { !pictures.isEmpty }
            Live.say("instagram  preview \(player.state), pictures \(hasPictures)")
            #expect(isReady && hasPictures)
            player.close()
            pictures.close()

            // Asked again, the answer is here already.
            let again = try await Live.timed { try await read("https://www.instagram.com/reel/DhV5dIqT0eC/") }
            #expect(again.seconds < 0.5)
        }
        if case .media(let info)? = try await read("https://www.instagram.com/reels/Chunk8-jurw/") {
            #expect(info.isSilent)
            var options = VideoOptions()
            options.shortSide = 720
            let (_, facts, _) = try await save(info, "without sound", .video(info.suited(options)))
            #expect(facts.soundCodec == nil && facts.width == 720)
        }
        if case .playlist(let post)? = try await read("https://www.instagram.com/p/BQ0eAlwhDrw/?img_index=1") {
            #expect(post.entries.count == 3 && post.entries.allSatisfy { ($0.duration ?? 0) > 0 })
            let requests = UsualChoice.requests(for: post, asAudio: false)
            #expect(Set(requests.map(\.page)).count == 3)
            // Read again from its own address, each video is still the right one. That's what happens when an answer is too old.
            for (index, entry) in post.entries.enumerated() {
                guard let media = entry.media, index == 1 else { continue }
                var options = VideoOptions()
                options.shortSide = 640
                let quick = try await save(media, "video \(index + 1)", .video(media.suited(options)))
                #expect(isNear(quick.facts.duration, media.duration ?? 0, by: 0.3))
                let old = try await self.save(.video(media.suited(options)), from: media.page, title: "Read again", to: folder, picture: media.artwork, plainly: true)
                let facts = try await describe("instagram  video \(index + 1), read again", old).facts
                #expect(isNear(facts.duration, media.duration ?? 0, by: 0.3), "another video of the post arrived")
            }
        }
        _ = try await read("https://www.instagram.com/reel/AAAAAAAAAAA/")
    }

    @Test func findsWellKnownSongs() async throws {
        let finder = SongFinder(tools: try await Live.paths())
        for track in [
            SpotifyTrack(id: "0VjIjW4GlUZAMYd2vXMi3b", title: "Blinding Lights", artists: ["The Weeknd"], duration: 200),
            SpotifyTrack(id: "7tFiyTwD0nx5a1eklYtX2J", title: "Bohemian Rhapsody - Remastered 2011", artists: ["Queen"], duration: 354.3),
            SpotifyTrack(id: "4uLU6hMCjMI75M1A2tKUQC", title: "Never Gonna Give You Up", artists: ["Rick Astley"], duration: 213.6),
        ] {
            do {
                let answer = try await Live.timed { try await finder.find(track) }
                guard let match = answer.value else { Live.say("songs  nothing found for \(track.title)"); continue }
                let found = match.candidate
                Live.say("songs  \(track.title) in \(Live.seconds(answer.seconds)): \"\(found.title)\" by \(found.channel), \(found.album ?? "no album"), \(Wording.clock(found.duration ?? 0)), \(match.verdict.rawValue) with \(String(format: "%.3f", match.score)), \(found.page)")
                #expect(match.verdict == .accept)
            } catch {
                let problem = Problem.wrap(error)
                Live.say("songs  \(track.title) not tested, \(problem.kind.rawValue): \(problem.details.prefix(400))")
            }
        }
    }

    @Test func readsSpotify() async throws {
        for address in ["https://open.spotify.com/track/4uLU6hMCjMI75M1A2tKUQC", "https://open.spotify.com/album/4LH4d3cOWNNsVw41Gqt2kv", "https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M"] {
            let link = try #require(LinkParser.first(in: address))
            if case .spotify(let kind, let id) = link {
                for _ in 0..<2 {
                    let raw = await Live.timed { try? await Web.data(URLRequest(url: SpotifyPage.embedAddress(kind, id))) }
                    let headers = raw.value?.1.allHeaderFields ?? [:]
                    Live.say("spotify  \(kind.rawValue) page answered \(raw.value?.1.statusCode ?? 0) in \(Live.seconds(raw.seconds)), \(raw.value?.0.count ?? 0) bytes, retry after \(headers["Retry-After"] ?? "nothing"), age \(headers["Age"] ?? "none"), \(headers["x-cache"] ?? headers["X-Cache"] ?? "no cache note")")
                }
            }
            do {
                let answer = try await Live.timed { try await SpotifyClient().collection(link) }
                let list = answer.value
                let first = list.tracks.prefix(3).map { "\($0.title) by \($0.artistLine) (\(Wording.clock($0.duration)))" }
                Live.say("spotify  \(list.kind.rawValue) \"\(list.name)\" by \(list.owner) in \(Live.seconds(answer.seconds)): \(Wording.count(list.tracks.count, "song")), cover \(list.artwork == nil ? "missing" : "found"), \(first)")
                #expect(!list.tracks.isEmpty)
                if let track = list.tracks.first {
                    let details = await Live.timed { await SpotifyClient().details(track) }
                    Live.say("spotify  details for \(track.title) in \(Live.seconds(details.seconds)): cover \(details.value.artwork == nil ? "missing" : "found"), date \(details.value.date ?? "missing")")
                }
            } catch {
                let problem = Problem.wrap(error)
                Live.say("spotify  \(address) not tested, \(problem.kind.rawValue): \(problem.details.prefix(400))")
            }
        }
    }

    // MARK: At the end

    /// What happens when YouTube changes something: the newest release, then the nightly build.
    @Test @MainActor func updatesTheTools() async throws {
        _ = try await Live.paths()
        let tools = Live.tools, first = tools.versions[.ytdlp] ?? "?"
        let same = try await Live.timed { try await tools.update(nightly: false) }
        Live.say("update  \(first) checked in \(Live.seconds(same.seconds)): \(tools.updateNote ?? "no answer")")
        #expect(!same.value)
        let newer = try await Live.timed { try await tools.update(nightly: true) }
        Live.say("update  nightly build \(newer.value ? "installed" : "not newer") in \(Live.seconds(newer.seconds)): \(tools.updateNote ?? "no answer")")
        let folders = try FileManager.default.contentsOfDirectory(atPath: Places.tools.path(percentEncoded: false)).filter { $0.hasPrefix("ytdlp") }.sorted()
        #expect(folders.count == (newer.value ? 2 : 1), "\(folders)")
        let paths = try await Live.paths(), site = try await Live.site()
        #expect(paths.ytdlp.path.contains(tools.versions[.ytdlp] ?? "?"))
        let saved = try await save(.audio(AudioOptions()), from: site.page("film.html"), title: "After the update", to: Sandbox.fresh("update"))
        try await describe("update  a download afterwards", saved)
        #expect(await tools.refreshAfterSiteChange(since: .distantPast) == newer.value)
    }

    @Test func leavesNothingRunning() async throws {
        #expect(await Live.running().isEmpty)
        let left = (try? FileManager.default.contentsOfDirectory(atPath: Places.partial.path(percentEncoded: false))) ?? []
        Live.say("end  no programs running, partial folder \(left.isEmpty ? "empty" : "holds \(left)")")
        #expect(left.isEmpty)
    }
}
