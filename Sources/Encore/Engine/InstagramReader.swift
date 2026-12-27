import Foundation

/// Reads a post on Instagram. One question to yt-dlp brings everything in it, and a look into the files the rest.
/// The answer is kept for some hours, because Instagram soon stops answering whoever asks a lot.
struct InstagramReader: Sendable {
    let tools: ToolPaths
    let settings: EngineSettings

    func read(_ post: InstagramPost, refresh: Bool = false, session: UUID = PageStore.instagram.session) async throws -> ProbeResult {
        let cache = PageStore.instagram, browser = settings.instagramCookies
        if !refresh, let json = cache.answer(for: post, browser: browser), let known = Self.result(json, post), Self.complete(known) {
            guard cache.session == session else { throw Problem(.signInChanged, site: .instagram) }
            return known
        }
        let request = try cache.begin(post, browser: browser, session: session)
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
        try Task.checkCancellation()
        guard let result = Self.result(JSON(whole), post) else { throw Problem(.siteChanged, site: .instagram) }
        try cache.finish(request, with: whole)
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

    /// A failed ffprobe still leaves a downloadable film. Give its timeline another chance on reopening.
    private static func complete(_ result: ProbeResult) -> Bool {
        switch result {
        case .media(let video): return (video.duration ?? 0) > 0
        case .playlist(let list): return list.entries.allSatisfy { ($0.duration ?? 0) > 0 }
        }
    }

    /// The video a link asks for, or everything the post has.
    static func result(_ json: JSON, _ post: InstagramPost) -> ProbeResult? {
        if !json["entries"].exists {
            guard let video = MediaInfo(json: json, asked: post.whole.page) else { return nil }
            // A post can have just one video among several pictures. A link to a picture opens the picker.
            if post.item == nil || post.item == InstagramPost(video.page)?.item { return .media(video) }
        }
        let list = PlaylistInfo(videosOf: json, page: post.whole.page)
        if let item = post.item, let one = list.entries.first(where: { InstagramPost($0.page)?.item == item })?.media { return .media(one) }
        return list.entries.isEmpty ? nil : .playlist(list)
    }
}

extension PlaylistInfo {
    /// Every entry holds a whole video, so opening one takes no further question.
    fileprivate init(videosOf json: JSON, page: URL) {
        let entries = json["entries"].exists ? json["entries"].array : [json]
        let videos = entries.compactMap { MediaInfo(json: $0, asked: page) }
        self.init(instagramVideos: videos, page: page, metadata: json)
    }

    init(instagramVideos videos: [MediaInfo], page: URL, metadata: JSON? = nil) {
        self.init(id: metadata?["id"].string ?? page.absoluteString, page: page, title: metadata?["title"].string ?? videos.first?.title ?? "Videos",
                  channel: metadata?["channel"].string ?? videos.first?.channel ?? "",
                  entries: videos.map { PlaylistEntry(id: $0.id, page: $0.page, title: $0.title, channel: $0.channel, duration: $0.duration, artwork: $0.artwork, media: $0) })
    }
}

/// One answer per post, so refreshing a carousel also replaces every previously seen item.
/// Instagram may have supplied signed links and private captions. Keep them in memory only.
final class InstagramCache: @unchecked Sendable {
    struct Request: Sendable {
        let post: InstagramPost
        let browser: BrowserCookies
        let session: UUID
        let id = UUID()
        let date = Date()
    }

    private let lock = NSLock()
    private var generation = UUID()
    private var posts: [InstagramPost: (request: Request, data: Data?)] = [:]
    var session: UUID { lock.withLock { generation } }

    func invalidate() {
        lock.withLock {
            generation = UUID()
            posts.removeAll()
        }
    }

    /// Discard the old result even if this refresh fails. A late request mustn't put it back.
    func begin(_ post: InstagramPost, browser: BrowserCookies, session: UUID) throws -> Request {
        try lock.withLock {
            guard generation == session else { throw Problem(.signInChanged, site: .instagram) }
            let request = Request(post: post.whole, browser: browser, session: session)
            posts[request.post] = (request, nil)
            if posts.count > 64, let oldest = posts.min(by: { $0.value.request.date < $1.value.request.date }) {
                posts[oldest.key] = nil
            }
            return request
        }
    }

    func finish(_ request: Request, with answer: [String: Any]) throws {
        let data = try? JSONSerialization.data(withJSONObject: answer)
        try lock.withLock {
            guard generation == request.session else { throw Problem(.signInChanged, site: .instagram) }
            guard posts[request.post]?.request.id == request.id else { return }
            posts[request.post] = (request, data)
        }
    }

    func answer(for post: InstagramPost, browser: BrowserCookies) -> JSON? {
        guard let entry = lock.withLock({ posts[post.whole] }), entry.request.browser == browser,
              Date().timeIntervalSince(entry.request.date) < PageStore.lifetime, let data = entry.data else { return nil }
        return try? JSON(data: data)
    }

    /// A download must never fall back to a sibling or the entire carousel.
    func video(at page: URL, browser: BrowserCookies) -> JSON? {
        guard let post = InstagramPost(page), let json = answer(for: post, browser: browser) else { return nil }
        let entries = json["entries"].exists ? json["entries"].array : [json]
        return entries.first { $0["webpage_url"].string == post.page.absoluteString }
    }
}
