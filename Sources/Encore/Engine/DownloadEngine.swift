import Foundation

/// Carries out one download from start to finished file. Knows nothing about windows or queues.
struct DownloadEngine: Sendable {
    typealias Report = @Sendable (EngineReport) -> Void

    let tools: ToolPaths
    let settings: EngineSettings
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
        try Task.checkCancellation()
        try? FileManager.default.removeItem(at: staging)
        return result
    }

    // MARK: Video

    private func video(_ request: DownloadRequest, _ options: VideoOptions, _ staging: URL, _ report: @escaping Report) async throws -> EngineResult {
        if options.clip != nil { report(.stage("Cutting your clip", fraction: nil)) }
        var file = try await fetch(request.page, selection: EngineArguments.video(options, isYouTube: request.isYouTube), staging: staging, report: report)

        if options.gif {
            report(.stage("Making the GIF", fraction: 0))
            let output = staging.appending(path: "finished.gif")
            try await kit.gif(file, to: output, length: options.clip?.length ?? request.duration) { report(.stage("Making the GIF", fraction: $0)) }
            file = output
        } else if options.convertForApple, options.container == .mp4 {
            let facts = try await kit.facts(file)
            if !["h264", "hevc"].contains(facts.pictureCodec ?? "h264") {
                let step = "Converting for QuickTime"
                report(.stage(step, fraction: 0))
                let output = staging.appending(path: "finished.mp4")
                try await kit.convertForApple(file, to: output, facts: facts) { report(.stage(step, fraction: $0)) }
                file = output
            }
        }
        var name = FileNaming.clean(request.title)
        if let clip = options.clip { name += " (\(Wording.clock(clip.start).replacingOccurrences(of: ":", with: ".")) to \(Wording.clock(clip.end).replacingOccurrences(of: ":", with: ".")))" }
        if request.numbersFile, let position = request.position { name = String(format: "%02d ", position) + name }
        return EngineResult(files: [try deliver(file, named: name, to: request.folder)])
    }

    // MARK: Sound

    private func audio(_ request: DownloadRequest, _ options: AudioOptions, _ staging: URL, _ report: @escaping Report) async throws -> EngineResult {
        let wantsCover = options.extras || options.splitChapters
        async let loadingCover = wantsCover ? self.cover(request.artwork, page: request.page, staging: staging) : nil
        let file = try await fetch(request.page, selection: EngineArguments.audio(options.format, skipSponsors: options.skipSponsors, isYouTube: request.isYouTube),
                                   staging: staging, report: report)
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
                            cover: picture, range: options.clip, length: facts.duration) { report(.stage(step, fraction: $0)) }
        var name = FileNaming.clean(request.title)
        if request.numbersFile, let position = request.position { name = String(format: "%02d ", position) + name }
        return EngineResult(files: [try deliver(output, named: name, to: request.folder)], cover: picture.flatMap { try? Data(contentsOf: $0) })
    }

    /// Turns a long mix or full album into one tagged song per chapter.
    private func split(_ request: DownloadRequest, _ options: AudioOptions, _ file: URL, _ facts: MediaKit.Facts, _ cover: URL?,
                       _ staging: URL, _ report: @escaping Report) async throws -> [URL] {
        let folder = FileNaming.freeFolder(FileNaming.clean(request.title), in: request.folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var files: [URL] = []
        let total = request.chapters.count
        for (index, chapter) in request.chapters.enumerated() {
            try Task.checkCancellation()
            report(.stage("Saving song \(index + 1) of \(total)", fraction: Double(index) / Double(total)))
            let output = staging.appending(path: "chapter-\(index + 1).\(options.format.fileExtension)")
            let tags = SoundTags(title: chapter.title, artist: request.subtitle, albumArtist: request.subtitle, album: request.title,
                                 number: index + 1, total: total, source: request.page.absoluteString)
            let end = min(chapter.end, facts.duration ?? chapter.end)
            guard end > chapter.start else { continue }
            try await kit.sound(file, codec: facts.soundCodec, to: output, format: options.format, bitrate: options.bitrate, tags: tags,
                                cover: cover, range: ClipRange(start: chapter.start, end: end), length: nil)
            files.append(try deliver(output, named: FileNaming.song(title: chapter.title, artists: [], number: index + 1), to: folder))
        }
        return files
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
        let picture = await cover(full.artwork ?? match.candidate.artwork, page: nil, staging: staging)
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

    /// Runs yt-dlp. The first try reuses the saved page and fetches several parts at once.
    /// If the site doesn't accept that, a second try does everything the plain way.
    private func fetch(_ page: URL, selection: [String], staging: URL, report: @escaping Report) async throws -> URL {
        let saved = staging.appending(path: "page.json")
        if !FileManager.default.fileExists(atPath: saved.path), let fresh = PageStore.fresh(for: page) {
            try? FileManager.default.copyItem(at: fresh, to: saved)
        }
        let hasPage = FileManager.default.fileExists(atPath: saved.path)
        do {
            return try await fetchOnce(page, info: hasPage ? saved : nil, selection: selection, staging: staging, fast: true, report: report)
        } catch let problem as Problem where problem.mayWorkPlainly {
            for item in (try? FileManager.default.contentsOfDirectory(at: staging, includingPropertiesForKeys: nil)) ?? []
            where item.lastPathComponent.hasPrefix(EngineArguments.fileStem) || item == saved {
                try? FileManager.default.removeItem(at: item)
            }
            return try await fetchOnce(page, info: nil, selection: selection, staging: staging, fast: false, report: report)
        }
    }

    private final class Progress: @unchecked Sendable {
        private let lock = NSLock()
        private var meter = ProgressMeter()
        private(set) var file: String?

        func handle(_ line: EngineLine) -> EngineReport? {
            lock.lock()
            defer { lock.unlock() }
            switch line {
            case .plan(let streams): meter.plan(streams)
            case .progress(let sample): return .progress(meter.add(sample))
            case .stage(let step, true): return EngineLine.stageName(step).map { .stage($0, fraction: nil) }
            case .stage: break
            case .file(let path): file = path
            }
            return nil
        }
    }

    private func fetchOnce(_ page: URL, info: URL?, selection: [String], staging: URL, fast: Bool, report: @escaping Report) async throws -> URL {
        let progress = Progress()
        let complaints = LineLog(limit: 200)
        let arguments = EngineArguments.download(page, info: info, selection: selection, staging: staging, tools: tools, settings: settings, fast: fast)
        let exit = try await HelperProcess().run(tools.ytdlp, arguments, environment: tools.environment, output: { text in
            if let line = EngineLine.parse(text) {
                if let update = progress.handle(line) { report(update) }
            } else if text.hasPrefix("ERROR:") {
                complaints.add(text)
            }
        }, errors: { complaints.add($0) })
        try Task.checkCancellation()
        if exit.isSuccess, let path = progress.file, FileManager.default.fileExists(atPath: path) { return URL(filePath: path) }
        throw Problem.classify(complaints.lines)
    }

    // MARK: Small pieces

    private func cover(_ address: URL?, page: URL?, staging: URL) async -> URL? {
        var options = [address].compactMap { $0 }
        if let page, case .video(let id, _, _)? = LinkParser.first(in: page.absoluteString) { options.insert(YouTubeArtwork.large(id), at: 0) }
        let output = staging.appending(path: "cover.jpg")
        for option in options {
            let data = option.isFileURL ? try? Data(contentsOf: option) : try? await Web.get(option)
            if let data, (try? MediaKit.cover(from: data, square: true, to: output)) != nil { return output }
        }
        return nil
    }

    private func deliver(_ file: URL, named name: String, to folder: URL) throws -> URL {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let target = FileNaming.free(name, ext: file.pathExtension, in: folder)
            try FileManager.default.moveItem(at: file, to: target)
            return target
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
