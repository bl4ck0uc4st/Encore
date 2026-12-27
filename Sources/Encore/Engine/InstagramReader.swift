import Foundation

/// Reads a post on Instagram. One question to yt-dlp brings everything in it, and a look into the files the rest.
/// The answer is kept for some hours, because Instagram soon stops answering whoever asks a lot.
struct InstagramReader: Sendable {
    let tools: ToolPaths
    let settings: EngineSettings

    func read(_ post: InstagramPost) async throws -> ProbeResult {
        if let known = Self.known(post) { return known }
        let page = post.whole.page
        let arguments = EngineArguments.probe(page, tools: tools, settings: settings, wholePlaylist: false, fast: false)
        let result = try await HelperProcess.capture(tools.ytdlp, arguments, environment: tools.environment)
        guard let json = try? JSON(text: result.output), json["id"].exists || json["entries"].exists else {
            var problem = Problem.classify(result.errors).on(.instagram)
            // Signed in already, so signing in won't help.
            if problem.kind == .age, settings.cookies(for: page) != .off { problem.kind = .privateVideo }
            throw problem
        }
        let answer = InstagramAnswer(json, post: post)
        guard !answer.pieces.isEmpty else { throw Problem(.noVideo, details: result.errors.joined(separator: "\n"), site: .instagram) }
        let whole = answer.completed(with: await look(at: answer.files))
        // Each video has a page of its own, so its download finds the answer there and starts at once.
        for video in (whole["entries"] as? [[String: Any]] ?? []) + [whole] { Self.keep(video) }
        guard let result = Self.result(JSON(whole), post) else { throw Problem(.siteChanged, site: .instagram) }
        return result
    }

    /// Follows one of the links that Instagram's Share button makes.
    static func follow(_ share: URL) async throws -> InstagramPost {
        let (place, page) = try await Web.resolve(share)
        guard let post = InstagramPost(arrivedAt: place, page: page) else { throw Problem(.notAPost, details: "The link leads to \(place.absoluteString)", site: .instagram) }
        return post
    }

    private func look(at files: [InstagramAnswer.File]) async -> [URL: MediaKit.Facts] {
        let kit = MediaKit(tools: tools)
        return await withTaskGroup(of: (URL, MediaKit.Facts?).self) { group in
            var waiting = files.makeIterator(), found: [URL: MediaKit.Facts] = [:]
            func next() {
                guard let file = waiting.next() else { return }
                group.addTask { (file.address, try? await kit.facts(file.address, agent: file.agent)) }
            }
            for _ in 0..<5 { next() }
            for await (address, facts) in group {
                found[address] = facts
                next()
            }
            return found
        }
    }

    // MARK: Earlier answers

    private static func keep(_ answer: [String: Any]) {
        guard let page = JSON(answer)["webpage_url"].string.flatMap(URL.init(string:)), let data = try? JSONSerialization.data(withJSONObject: answer) else { return }
        PageStore.save(String(decoding: data, as: UTF8.self), for: page)
    }

    private static func known(_ post: InstagramPost) -> ProbeResult? {
        for page in post.item == nil ? [post.page] : [post.page, post.whole.page] {
            if let text = PageStore.fresh(page), let json = try? JSON(text: text), let result = result(json, post) { return result }
        }
        return nil
    }

    /// The video a link asks for, or everything the post has.
    static func result(_ json: JSON, _ post: InstagramPost) -> ProbeResult? {
        guard json["entries"].exists else { return MediaInfo(json: json, asked: post.whole.page).map { .media($0) } }
        let list = PlaylistInfo(videosOf: json, page: post.whole.page)
        if let item = post.item, let one = list.entries.first(where: { InstagramPost($0.page)?.item == item })?.media { return .media(one) }
        return list.entries.isEmpty ? nil : .playlist(list)
    }
}

private extension PlaylistInfo {
    /// Every entry holds a whole video, so opening one takes no further question.
    init(videosOf json: JSON, page: URL) {
        let videos = json["entries"].array.compactMap { MediaInfo(json: $0, asked: page) }
        self.init(id: json["id"].string ?? page.absoluteString, page: page, title: json["title"].string ?? "Videos", channel: json["channel"].string ?? "",
                  entries: videos.map { PlaylistEntry(id: $0.id, page: $0.page, title: $0.title, channel: $0.channel, duration: $0.duration, artwork: $0.artwork, media: $0) })
    }
}
