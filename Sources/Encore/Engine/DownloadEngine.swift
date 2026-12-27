import Foundation

/// Carries out one download from start to finished file. Knows nothing about windows or queues.
struct DownloadEngine: Sendable {
    typealias Report = @Sendable (EngineReport) -> Void

    let tools: ToolPaths
    let settings: EngineSettings
    private let instagramSession = PageStore.instagram.session
    private var kit: MediaKit { MediaKit(tools: tools) }

    init(tools: ToolPaths, settings: EngineSettings) {
        self.tools = tools
        self.settings = settings
    }

    func perform(_ request: DownloadRequest, staging: URL, report: @escaping Report) async throws -> EngineResult {
        do {
            try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: request.folder, withIntermediateDirectories: true)
        } catch {
            throw Problem(.folder, details: error.localizedDescription)
        }
        let result: EngineResult
        switch request.work {
        case .video(let options): result = try await video(request, options, staging, report)
        case .audio(let options): result = try await audio(request, options, staging, report)
        case .song(let track, let match, let format, let bitrate):
            result = try await song(request, track, match, format, bitrate, staging, report)
        }
        // The file is in its place now, so a pause that comes this late changes nothing.
        Places.clear(staging: staging)
        return result
    }

    // MARK: Video

    private func video(_ request: DownloadRequest, _ options: VideoOptions, _ staging: URL, _ report: @escaping Report) async throws -> EngineResult {
        var file: URL
        if let parts = options.parts, !parts.isEmpty {
            file = try await film(of: parts, request, options, staging, report)
        } else {
            if options.clip != nil { report(.stage(Self.cutting, fraction: nil)) }
            let exact = details(for: request.page, in: staging)?.stream(for: options)
            let selection = EngineArguments.video(options, isYouTube: request.isYouTube, exact: exact)
            file = try await fetchVideo(request.page, selection: selection, clip: options.clip, staging: staging, report: report)
        }
        // Several parts of one video would all look the same in the list, so each brings its own picture.
        var picture: Data?
        if options.isPart {
            let still = staging.appending(path: "still.jpg")
            try? await kit.still(file, at: min(1, (request.duration ?? 2) / 3), to: still)
            picture = try? Data(contentsOf: still)
        }

        if options.gif {
            let step = "Making the GIF"
            report(.stage(step, fraction: 0))
            let output = staging.appending(path: "finished.gif")
            try await kit.gif(file, to: output, length: options.clip?.length ?? request.duration) { report(.stage(step, fraction: $0)) }
            file = output
        } else if options.convertForApple, options.container == .mp4 {
            let facts = try await kit.facts(file)
            if !["h264", "hevc"].contains(facts.pictureCodec ?? "h264") {
                let step = request.site == .instagram ? "Converting for every app" : "Converting for QuickTime"
                report(.stage(step, fraction: 0))
                let output = staging.appending(path: "finished.mp4")
                try await kit.convertForApple(file, to: output, facts: facts, forSharing: request.site == .instagram) { report(.stage(step, fraction: $0)) }
                file = output
            }
        }
        return EngineResult(files: [try deliver(file, named: Self.name(request, options.clip, options.parts), to: request.folder)], cover: picture)
    }

    /// "A walk (0.42 to 1.10)" for one part and "A walk (3 parts)" for several in one file.
    private static func name(_ request: DownloadRequest, _ clip: ClipRange?, _ parts: [ClipRange]?) -> String {
        var name = FileNaming.clean(request.title)
        // Chapters go by their own names.
        if request.group != nil {
        } else if let parts {
            name += " (\(Wording.count(parts.count, "part")))"
        } else if let clip {
            func time(_ seconds: Double) -> String { Wording.clock(seconds).replacingOccurrences(of: ":", with: ".") }
            name += " (\(time(clip.start)) to \(time(clip.end)))"
        }
        if request.numbersFile, let position = request.position { name = String(format: "%02d ", position) + name }
        return name
    }

    /// Cuts every part by itself, all in the same way, and joins them. Parts that are finished stay, so a paused
    /// download carries on with the next one.
    private func film(of parts: [ClipRange], _ request: DownloadRequest, _ options: VideoOptions, _ staging: URL, _ report: @escaping Report) async throws -> URL {
        let manager = FileManager.default, whole = max(0.1, parts.reduce(0) { $0 + $1.length })
        var pieces: [URL] = [], done = 0.0
        for (index, part) in parts.enumerated() {
            try Task.checkCancellation()
            let step = "Cutting part \(index + 1) of \(parts.count)", before = done
            report(.stage(step, fraction: before / whole))
            let piece = staging.appending(path: "part-\(index + 1).mp4")
            if !manager.fileExists(atPath: piece.path) {
                let work = staging.appending(path: "work-\(index + 1)", directoryHint: .isDirectory)
                try manager.createDirectory(at: work, withIntermediateDirectories: true)
                var single = options
                single.parts = nil
                single.clip = part
                single.isQuick = nil
                single.gif = false
                single.extras = false
                single.container = .mp4
                let file = try await fetchVideo(request.page, selection: EngineArguments.video(single, isYouTube: request.isYouTube), clip: part, staging: work) { update in
                    if case .stage(_, let share) = update { report(.stage(step, fraction: (before + (share ?? 0) * part.length) / whole)) }
                }
                try manager.moveItem(at: file, to: piece)
                try? manager.removeItem(at: work)
            }
            pieces.append(piece)
            done += part.length
        }
        report(.stage("Joining the parts", fraction: nil))
        let film = staging.appending(path: "joined.mp4")
        try await kit.join(pieces, to: film, title: options.extras ? request.title : nil, source: request.page.absoluteString)
        return film
    }

    /// Leaves out an extra the site can't deliver. The video is still worth having without it, and
    /// what has arrived by then is used again.
    private func fetchVideo(_ page: URL, selection: [String], clip: ClipRange?, staging: URL, report: @escaping Report) async throws -> URL {
        let simpler: [String]
        do {
            return try await fetch(page, selection: selection, clip: clip, staging: staging, report: report)
        } catch let problem as Problem where selection.contains("--embed-subs") && problem.details.contains("video subtitles") {
            // YouTube limits subtitles more strictly than video.
            report(.stage("No subtitles from YouTube right now. Saving without them", fraction: nil))
            simpler = EngineArguments.withoutSubtitles(selection)
        } catch let problem as Problem where selection.contains("--embed-thumbnail") && problem.mayComeFromCover {
            simpler = EngineArguments.withoutCover(selection)
        }
        return try await fetchVideo(page, selection: simpler, clip: clip, staging: staging, report: report)
    }

    private static let cutting = "Cutting your clip"

    /// Instagram sign-ins can change while a download is paused. Only trust the current session.
    private func details(for page: URL, in staging: URL) -> MediaInfo? {
        if Site(of: page) == .instagram {
            return PageStore.instagram.video(at: page, browser: settings.instagramCookies).flatMap { MediaInfo(json: $0, asked: page) }
        }
        guard let file = savedPage(for: page, in: staging), let data = try? Data(contentsOf: file), let json = try? JSON(data: data) else { return nil }
        return MediaInfo(json: json, asked: page)
    }

    // MARK: Sound

    private func audio(_ request: DownloadRequest, _ options: AudioOptions, _ staging: URL, _ report: @escaping Report) async throws -> EngineResult {
        let wantsCover = options.extras || options.splitChapters
        async let loadingCover = wantsCover ? self.cover([request.artwork], page: request.page, staging: staging) : nil
        let (fetched, range) = try await soundFile(request, options, staging, report)
        var file = fetched
        if let parts = options.parts, !parts.isEmpty {
            report(.stage("Joining the parts", fraction: nil))
            let joined = staging.appending(path: "joined.flac")
            try await kit.join(parts, of: file, to: joined)
            file = joined
        }
        let facts = try await kit.facts(file)
        let picture = await loadingCover
        let step = Self.stepName(options.format, codec: facts.soundCodec)
        report(.stage(step, fraction: nil))

        var tags = SoundTags()
        if options.extras {
            tags = SoundTags(title: request.title, artist: request.subtitle, album: request.album, source: request.page.absoluteString)
        } else {
            tags.title = request.title
        }

        // Cutting out sponsors moves every chapter, so the listed times no longer fit.
        if options.splitChapters, request.chapters.count > 1, !options.skipSponsors {
            return EngineResult(files: try await split(request, options, file, facts, picture, staging, report), cover: picture.flatMap { try? Data(contentsOf: $0) })
        }
        let output = staging.appending(path: "finished.\(options.format.fileExtension)")
        try await kit.sound(file, codec: facts.soundCodec, to: output, format: options.format, bitrate: options.bitrate, tags: tags,
                            cover: picture, range: range, length: facts.duration) { report(.stage(step, fraction: $0)) }
        // A ringtone goes by the song's name alone.
        let name = Self.name(request, options.format == .ringtone ? nil : options.clip, options.parts)
        return EngineResult(files: [try deliver(output, named: name, to: request.folder)], cover: picture.flatMap { try? Data(contentsOf: $0) })
    }

    /// The sound, and which part of that file is still to be cut out. The sound of an hour is big, so then only
    /// the part is fetched. A shorter one is here in a moment, and cutting it here is exact.
    private func soundFile(_ request: DownloadRequest, _ options: AudioOptions, _ staging: URL, _ report: @escaping Report) async throws -> (URL, ClipRange?) {
        func selection(_ clip: ClipRange?) -> [String] {
            EngineArguments.audio(options.format, skipSponsors: options.skipSponsors, isYouTube: request.isYouTube, clip: clip)
        }
        if let clip = options.clip, ![.opus, .ogg].contains(options.format), let whole = details(for: request.page, in: staging)?.duration, whole > 1200, clip.length < whole / 2 {
            let work = staging.appending(path: "work", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
            do {
                return (try await fetch(request.page, selection: selection(clip), clip: clip, staging: work, report: report), options.format == .ringtone ? ClipRange(start: 0, end: clip.length) : nil)
            } catch let problem as Problem where problem.mayWorkPlainly || problem.kind == .converting {
                // Some sites only give out the whole.
            }
        }
        return (try await fetch(request.page, selection: selection(nil), staging: staging, report: report), options.clip)
    }

    /// Turns a long mix or full album into one tagged song per chapter. The folder appears in one go
    /// when every song is ready, so stopping halfway leaves nothing behind.
    private func split(_ request: DownloadRequest, _ options: AudioOptions, _ file: URL, _ facts: MediaKit.Facts, _ cover: URL?,
                       _ staging: URL, _ report: @escaping Report) async throws -> [URL] {
        let work = staging.appending(path: "songs", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: work)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        var names: [String] = []
        let total = request.chapters.count
        for (index, chapter) in request.chapters.enumerated() {
            try Task.checkCancellation()
            report(.stage("Saving song \(index + 1) of \(total)", fraction: Double(index) / Double(total)))
            let end = min(chapter.end, facts.duration ?? chapter.end)
            guard end > chapter.start else { continue }
            let output = FileNaming.free(FileNaming.song(title: chapter.title, artists: [], number: index + 1), ext: options.format.fileExtension, in: work)
            let tags = SoundTags(title: chapter.title, artist: request.subtitle, albumArtist: request.subtitle, album: request.title,
                                 number: index + 1, total: total, source: request.page.absoluteString)
            try await kit.sound(file, codec: facts.soundCodec, to: output, format: options.format, bitrate: options.bitrate, tags: tags,
                                cover: cover, range: ClipRange(start: chapter.start, end: end), length: nil)
            names.append(output.lastPathComponent)
        }
        guard !names.isEmpty else { throw Problem(.converting, details: "The chapters don't match this file.") }
        let folder = try move(work, into: request.folder) { FileNaming.freeFolder(FileNaming.clean(request.title), in: request.folder) }
        return names.map { folder.appending(path: $0) }
    }

    // MARK: Spotify songs

    private func song(_ request: DownloadRequest, _ track: SpotifyTrack, _ known: SongMatch?, _ format: AudioFormat, _ bitrate: Int,
                      _ staging: URL, _ report: @escaping Report) async throws -> EngineResult {
        async let details = SpotifyClient().details(track)
        let match: SongMatch
        if let known {
            match = known
        } else {
            report(.finding)
            guard let found = try await SongFinder(tools: tools, settings: settings).find(track) else { throw Problem(.noMatch) }
            match = found
        }
        report(.matched(match))

        let file = try await fetch(match.candidate.page, selection: EngineArguments.audio(format, skipSponsors: false, isYouTube: true),
                                   staging: staging, report: report)
        let facts = try await kit.facts(file)
        let full = await details
        report(.stage("Adding song details", fraction: nil))
        if let address = full.artwork { report(.artwork(address)) }
        let picture = await cover([full.artwork, match.candidate.artwork], page: nil, staging: staging)
        let tags = SoundTags(title: full.title, artist: full.artistLine, albumArtist: full.albumArtist ?? full.artists.first,
                             album: full.album ?? match.candidate.album, number: full.number, total: full.total, date: full.date)
        let output = staging.appending(path: "finished.\(format.fileExtension)")
        try await kit.sound(file, codec: facts.soundCodec, to: output, format: format, bitrate: bitrate, tags: tags, cover: picture, length: facts.duration)
        let name = request.numbersFile
            ? FileNaming.song(title: full.title, artists: [], number: full.number ?? request.position)
            : FileNaming.song(title: full.title, artists: full.artists)
        return EngineResult(files: [try deliver(output, named: name, to: request.folder)], cover: picture.flatMap { try? Data(contentsOf: $0) })
    }

    // MARK: Fetching

    private static let pageFile = "page.json"
    /// Present once the quick way didn't work, so resuming doesn't mix two kinds of partial file.
    private static let plainFile = "plain"

    /// Runs yt-dlp. The quick way reuses the page that was read earlier and fetches several parts at
    /// once. If its addresses no longer work, the page is read again and the download carries on. If
    /// the site doesn't accept that either, a last try does everything the plain way.
    private func fetch(_ page: URL, selection: [String], clip: ClipRange? = nil, staging: URL, report: @escaping Report) async throws -> URL {
        func once(info: URL?, fast: Bool) async throws -> URL {
            try await fetchOnce(page, info: info, selection: selection, clip: clip, staging: staging, fast: fast, report: report)
        }
        let manager = FileManager.default
        let plain = staging.appending(path: Self.plainFile)
        if !manager.fileExists(atPath: plain.path) {
            if let saved = savedPage(for: page, in: staging), PageStore.isFresh(saved) {
                defer { if Site(of: page) == .instagram { try? manager.removeItem(at: saved) } }
                do { return try await once(info: saved, fast: true) } catch let problem as Problem where problem.mayWorkPlainly {}
                PageStore.expire(saved)
            }
            do { return try await once(info: nil, fast: true) } catch let problem as Problem where problem.mayWorkPlainly {}
            Self.removePartialFiles(in: staging)
            manager.createFile(atPath: plain.path, contents: nil)
        }
        do {
            return try await once(info: nil, fast: false)
        } catch let problem as Problem where problem.mayWorkPlainly {
            // Trying again later should start with the quick way.
            Self.removePartialFiles(in: staging)
            try? manager.removeItem(at: plain)
            throw problem
        }
    }

    /// yt-dlp needs a file. For Instagram, write a temporary copy from the current post only.
    func savedPage(for page: URL, in staging: URL) -> URL? {
        let saved = staging.appending(path: Self.pageFile)
        if Site(of: page) == .instagram {
            // Do not open page.json left by a pause, crash or older Encore version.
            try? FileManager.default.removeItem(at: saved)
            guard let video = PageStore.instagram.video(at: page, browser: settings.instagramCookies),
                  let object = video.raw, let data = try? JSONSerialization.data(withJSONObject: object),
                  (try? data.write(to: saved, options: .atomic)) != nil else { return nil }
            return saved
        }
        if !FileManager.default.fileExists(atPath: saved.path) { PageStore.copy(for: page, to: saved) }
        return saved
    }

    private static func files(in staging: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: staging, includingPropertiesForKeys: nil)) ?? []
    }

    private static func removePartialFiles(in staging: URL) {
        for item in files(in: staging) where item.lastPathComponent.hasPrefix(EngineArguments.fileStem + ".") { try? FileManager.default.removeItem(at: item) }
    }

    /// yt-dlp notes how many parts it has put into the file. That note can be wrong after a forced stop,
    /// or when another part arrived at that very moment. Carrying on from there would break the video, so
    /// a file that doesn't add up starts again. Its loose parts are whole files and get used again.
    static func mend(_ staging: URL, isYouTube: Bool) {
        /// YouTube's files come in parts of 10 MB. Other sites use any size.
        let part: Int64 = 10 << 20
        let items = files(in: staging)
        for note in items where note.pathExtension == "ytdl" {
            let file = note.deletingPathExtension().appendingPathExtension("part")
            if let count = (try? JSON(data: Data(contentsOf: note)))?["downloader"]["current_fragment"]["index"].int {
                if isYouTube {
                    if Places.size(of: file) == Int64(count) * part { continue }
                } else {
                    // A part disappears from the folder once it's in the file, and only the next one can be half in.
                    let names = items.map(\.lastPathComponent).filter { $0.hasPrefix(file.lastPathComponent + "-Frag") }
                    let loose = names.map { $0.dropFirst(file.lastPathComponent.count + 5) }
                    if !loose.contains(where: { $0 == "\(count + 1)" || (Int($0.prefix { $0.isNumber }) ?? 0) <= count }) { continue }
                }
            }
            startAgain(note)
        }
    }

    /// Forgets the file a note belongs to, but keeps its loose parts.
    private static func startAgain(_ note: URL) {
        try? FileManager.default.removeItem(at: note)
        try? FileManager.default.removeItem(at: note.deletingPathExtension().appendingPathExtension("part"))
    }

    private final class Progress: @unchecked Sendable {
        private let lock = NSLock()
        private var meter = ProgressMeter()
        private var path: String?

        var file: String? {
            lock.lock()
            defer { lock.unlock() }
            return path
        }

        func handle(_ line: EngineLine) -> EngineReport? {
            lock.lock()
            defer { lock.unlock() }
            switch line {
            case .plan(let streams): meter.plan(streams)
            case .progress(let sample): return .progress(meter.add(sample))
            case .stage(let step, true): return EngineLine.stageName(step).map { .stage($0, fraction: nil) }
            case .stage: break
            case .file(let place): path = place
            }
            return nil
        }
    }

    private func fetchOnce(_ page: URL, info: URL?, selection: [String], clip: ClipRange?, staging: URL, fast: Bool,
                           report: @escaping Report) async throws -> URL {
        if Site(of: page) == .instagram, instagramSession != PageStore.instagram.session {
            throw Problem(.signInChanged, site: .instagram)
        }
        let progress = Progress()
        let complaints = LineLog(limit: 200)
        let arguments = EngineArguments.download(page, info: info, selection: selection, staging: staging, tools: tools, settings: settings, fast: fast)
        let isYouTube = LinkParser.first(in: page.absoluteString)?.isYouTube == true
        Self.mend(staging, isYouTube: isYouTube)
        let helper = HelperProcess()
        let exit = try await helper.run(tools.ytdlp, arguments, environment: tools.environment, output: { text in
            if let line = EngineLine.parse(text) {
                if let update = progress.handle(line) { report(update) }
            } else if text.hasPrefix("ERROR:") {
                complaints.add(text)
            }
        }, errors: { text in
            if let done = EngineLine.clock(inStatus: text) {
                if let clip, clip.length > 0 { report(.stage(Self.cutting, fraction: min(1, done / clip.length))) }
                return
            }
            complaints.add(text)
            // Without that part the file is lost, but yt-dlp would still fetch the ones under way and then the sound.
            if Self.meansPartIsLost(text) { helper.stop() }
        })
        try Task.checkCancellation()
        if exit.isSuccess, let path = progress.file, FileManager.default.fileExists(atPath: path) {
            let file = URL(filePath: path)
            if let clip { try await check(file, holds: clip) }
            return file
        }
        // yt-dlp closes the file when a part is refused, but can still count the next one as added. On YouTube
        // the size gives that away. Elsewhere only the loose parts can be trusted.
        if !isYouTube, complaints.lines.contains(where: { Self.meansPartIsLost($0) && $0.contains("HTTP Error") }) {
            for note in Self.files(in: staging) where note.pathExtension == "ytdl" { Self.startAgain(note) }
        }
        let problem = Problem.classify(complaints.lines)
        // yt-dlp only passes on that FFmpeg gave up, not that it ran out of space.
        if problem.kind == .converting, Places.room(near: staging) < 50_000_000 { throw Problem(.diskFull, details: problem.details) }
        throw problem
    }

    /// When a connection breaks off, FFmpeg can call half a part finished.
    private func check(_ file: URL, holds clip: ClipRange) async throws {
        guard let length = try await kit.facts(file).duration else { return }
        // Sites round the length of a video, so the last part may end a second early.
        guard length < clip.length - max(1.5, clip.length * 0.03) else { return }
        try? FileManager.default.removeItem(at: file)
        throw Problem(.refused, details: String(format: "Only %.1f of %.1f seconds arrived.", length, clip.length))
    }

    /// yt-dlp's last word about a part, after a few tries. Warnings about anything else start differently.
    static func meansPartIsLost(_ line: String) -> Bool { line.hasPrefix("[download] Got error") && line.contains("Giving up after") }

    // MARK: Small pieces

    /// The first of these pictures that loads, square and ready to embed.
    private func cover(_ addresses: [URL?], page: URL?, staging: URL) async -> URL? {
        var options = addresses.compactMap { $0 }
        if let page, case .video(let id, _, _)? = LinkParser.first(in: page.absoluteString) { options.insert(YouTubeArtwork.large(id), at: 0) }
        let output = staging.appending(path: "cover.jpg")
        for option in options {
            let data = option.isFileURL ? try? Data(contentsOf: option) : try? await Web.get(option)
            if let data, (try? MediaKit.cover(from: data, square: true, to: output)) != nil { return output }
        }
        return nil
    }

    private func deliver(_ file: URL, named name: String, to folder: URL) throws -> URL {
        try move(file, into: folder) { FileNaming.free(name, ext: file.pathExtension, in: folder) }
    }

    /// Moves something finished into the person's folder, under a name that's still free.
    private func move(_ item: URL, into folder: URL, as freeName: () -> URL) throws -> URL {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for _ in 0..<20 {
                let target = freeName()
                do {
                    try FileManager.default.moveItem(at: item, to: target)
                    return target
                } catch let error as CocoaError where error.code == .fileWriteFileExists {
                    // Another download took the same name in the meantime.
                }
            }
            throw Problem(.folder, details: "Too many files share this name.")
        } catch {
            let problem = Problem.wrap(error)
            throw problem.kind == .unknown ? Problem(.folder, details: error.localizedDescription) : problem
        }
    }

    private static func stepName(_ format: AudioFormat, codec: String?) -> String {
        switch format {
        case .m4a where codec == "aac", .opus where codec == "opus": return "Adding details"
        case .ringtone: return "Making the ringtone"
        default: return "Converting to \(format.label)"
        }
    }
}

extension FileNaming {
    static func freeFolder(_ name: String, in parent: URL) -> URL {
        var candidate = parent.appending(path: name, directoryHint: .isDirectory)
        var number = 2
        while FileManager.default.fileExists(atPath: candidate.path), number < 10_000 {
            candidate = parent.appending(path: "\(name) \(number)", directoryHint: .isDirectory)
            number += 1
        }
        return candidate
    }
}
