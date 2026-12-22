import Foundation

/// Asks yt-dlp what a link holds, and keeps the answer so the download can start straight away.
struct Reader: Sendable {
    let tools: ToolPaths
    let settings: EngineSettings

    func read(_ link: Link, wholePlaylist: Bool = false) async throws -> ProbeResult {
        let isList: Bool
        switch link {
        case .playlist, .channel: isList = true
        default: isList = wholePlaylist
        }
        var address = link.url
        if wholePlaylist, case .video(_, let list?, _) = link { address = Link.playlist(id: list).url }
        let arguments = EngineArguments.probe(address, tools: tools, settings: settings, wholePlaylist: isList)
        let result = try await HelperProcess.capture(tools.ytdlp, arguments, environment: tools.environment)
        guard let json = try? JSON(text: result.output), json["id"].exists || json["entries"].exists else {
            throw Problem.classify(result.errors)
        }
        let probe = try ProbeResult(json: json, asked: address)
        if case .media(let info) = probe {
            if info.isLive { throw Problem(.live) }
            if info.isUpcoming { throw Problem(.upcoming) }
            guard !info.streams.isEmpty else { throw result.errors.isEmpty ? Problem(.siteChanged) : Problem.classify(result.errors) }
            if json["epoch"].exists { PageStore.save(result.output, for: info.page) }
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

/// Saved answers from yt-dlp. The addresses inside stop working after some hours, so old ones are ignored.
enum PageStore {
    private static let lifetime = 3.0 * 3600

    private static func file(for page: URL) -> URL {
        let name = Data(page.absoluteString.utf8).base64EncodedString()
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "+", with: "-")
        return Places.pages.appending(path: String(name.suffix(120)) + ".json")
    }

    static func save(_ text: String, for page: URL) {
        try? FileManager.default.createDirectory(at: Places.pages, withIntermediateDirectories: true)
        try? text.write(to: file(for: page), atomically: true, encoding: .utf8)
        tidy()
    }

    static func fresh(for page: URL) -> URL? {
        let url = file(for: page)
        guard let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
              Date().timeIntervalSince(date) < lifetime else { return nil }
        return url
    }

    static func tidy() {
        let files = (try? FileManager.default.contentsOfDirectory(at: Places.pages, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for file in files {
            let date = (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if Date().timeIntervalSince(date) > lifetime { try? FileManager.default.removeItem(at: file) }
        }
    }
}
