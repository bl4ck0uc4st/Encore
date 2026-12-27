import Foundation

/// Asks yt-dlp what a link holds, and keeps the answer so the download can start straight away.
struct Reader: Sendable {
    let tools: ToolPaths
    let settings: EngineSettings
    let instagramSession = PageStore.instagram.session

    func read(_ link: Link, wholePlaylist: Bool = false, refresh: Bool = false) async throws -> ProbeResult {
        switch link {
        case .channel(let page):
            return try await channel(page)
        case .playlist:
            return try await ask(link.url, isList: true)
        case .video(_, let list?, _) where wholePlaylist:
            return try await ask(Link.playlist(id: list).url, isList: true)
        case .instagram(let post):
            return try await InstagramReader(tools: tools, settings: settings).read(post, refresh: refresh, session: instagramSession)
        case .instagramShare(let address):
            let post = try await InstagramReader.follow(address)
            return try await InstagramReader(tools: tools, settings: settings).read(post, refresh: refresh, session: instagramSession)
        case .other(let page) where Site(of: page) == .instagram:
            throw Problem(.notAPost, details: page.absoluteString, site: .instagram)
        default:
            return try await ask(link.url, isList: wholePlaylist)
        }
    }

    /// Channels that only post Shorts or streams have no Videos tab, so the other tabs come next.
    private func channel(_ page: URL) async throws -> ProbeResult {
        let first = page.lastPathComponent, home = page.deletingLastPathComponent()
        var last = Problem(.removed)
        for tab in [first] + ["videos", "shorts", "streams"].filter({ $0 != first }) {
            do {
                return try await ask(home.appending(path: tab), isList: true)
            } catch let problem as Problem where problem.details.contains("does not have a") {
                last = problem
            }
        }
        throw last
    }

    private func ask(_ address: URL, isList: Bool) async throws -> ProbeResult {
        do {
            return try await ask(address, isList: isList, fast: true)
        } catch let problem as Problem where !isList && [.siteChanged, .unknown].contains(problem.kind) {
            // The quick form leaves out versions whose size YouTube doesn't tell. Sometimes that's all of them.
            return try await ask(address, isList: isList, fast: false)
        }
    }

    private func ask(_ address: URL, isList: Bool, fast: Bool) async throws -> ProbeResult {
        let arguments = EngineArguments.probe(address, tools: tools, settings: settings, wholePlaylist: isList, fast: fast)
        let result = try await HelperProcess.capture(tools.ytdlp, arguments, environment: tools.environment)
        let site = Site(of: address)
        guard let json = try? JSON(text: result.output), json["id"].exists || json["entries"].exists else {
            throw Problem.classify(result.errors).on(site)
        }
        let probe = try ProbeResult(json: json, asked: address)
        if case .media(let info) = probe {
            if info.isLive { throw Problem(.live) }
            if info.isUpcoming { throw Problem(.upcoming) }
            guard !info.streams.isEmpty else { throw (result.errors.isEmpty ? Problem(.siteChanged) : Problem.classify(result.errors)).on(site) }
            PageStore.save(result.output, for: info.page)
        }
        return probe
    }

    /// Title and channel in a fraction of a second, shown while the full answer loads.
    static func quickLook(_ link: Link) async -> (title: String, channel: String)? {
        guard case .video(let id, _, _) = link,
              let url = URL(string: "https://www.youtube.com/oembed?format=json&url=https://www.youtube.com/watch?v=\(id)"),
              let data = try? await Web.get(url), let json = try? JSON(data: data), let title = json["title"].string else { return nil }
        return (title, json["author_name"].string ?? "")
    }
}

extension Reader {
    /// Without a picker, a link to one item must never become an instruction to save a whole post.
    func readForDownload(_ link: Link) async throws -> ProbeResult {
        let target: Link
        if case .instagramShare(let url) = link {
            target = .instagram(try await InstagramReader.follow(url))
        } else {
            target = link
        }
        let result = try await read(target)
        if case .instagram(let post) = target, post.item != nil {
            guard case .media(let video) = result, InstagramPost(video.page) == post else {
                throw Problem(.notVideoItem, site: .instagram)
            }
        }
        return result
    }
}

/// Saved answers from yt-dlp. The media addresses inside stop working after some hours. What a saved
/// answer says about sizes and codecs stays true for longer.
enum PageStore {
    static let lifetime = 3.0 * 3600
    private static let keeping = 24.0 * 3600
    static let instagram = InstagramCache()

    static func invalidateInstagram() { instagram.invalidate() }

    private static func file(for page: URL) -> URL {
        let name = Data(page.absoluteString.utf8).base64EncodedString()
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "+", with: "-")
        return Places.pages.appending(path: String(name.suffix(120)) + ".json")
    }

    static func save(_ text: String, for page: URL) {
        guard Site(of: page) != .instagram else { return }
        try? FileManager.default.createDirectory(at: Places.pages, withIntermediateDirectories: true)
        try? text.write(to: file(for: page), atomically: true, encoding: .utf8)
        tidy()
    }

    /// Copies the saved answer for a page into a download's own folder, so tidying up can't take it away.
    static func copy(for page: URL, to place: URL) {
        // Older versions saved Instagram pages without recording which browser was used.
        guard Site(of: page) != .instagram else { return }
        let source = file(for: page)
        guard let date = saved(source), (try? FileManager.default.copyItem(at: source, to: place)) != nil else { return }
        try? FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: place.path)
    }

    /// Whether the media addresses in a saved answer still work.
    static func isFresh(_ file: URL) -> Bool {
        saved(file).map { Date().timeIntervalSince($0) < lifetime } ?? false
    }

    /// Keeps what it says, but marks its media addresses as used up.
    static func expire(_ file: URL) {
        try? FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 0)], ofItemAtPath: file.path)
    }

    static func tidy() {
        let files = (try? FileManager.default.contentsOfDirectory(at: Places.pages, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for file in files where Date().timeIntervalSince(saved(file) ?? .distantPast) > keeping { try? FileManager.default.removeItem(at: file) }
    }

    private static func saved(_ file: URL) -> Date? {
        // Asked fresh each time, because a URL remembers earlier answers about its file.
        (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
    }
}
