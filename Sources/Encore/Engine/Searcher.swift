import Foundation

/// Finds videos on YouTube and songs on YouTube Music from a few words.
struct Searcher: Sendable {
    private static let pace = Pace(perSecond: 4)
    /// Without the tools there's no second way to search, but the first one doesn't need them.
    var tools: ToolPaths?
    var settings = EngineSettings()

    func search(_ words: String, _ kind: SearchKind) async throws -> [SearchResult] {
        var found: [SearchResult] = []
        var failure: Error?
        do {
            found = try await Self.within(12) { try await kind == .songs ? songs(words) : videos(words) }
        } catch {
            try Task.checkCancellation()
            if (error as? URLError)?.code == .notConnectedToInternet { throw error }
            failure = error
        }
        // The slower route through yt-dlp still works if YouTube changes its answers.
        if found.isEmpty, let tools {
            found = try await Self.within(45) { try await askTool(words, tools) }
        } else if found.isEmpty, let failure {
            throw failure
        }
        return found
    }

    private func songs(_ words: String) async throws -> [SearchResult] {
        var seen = Set<String>()
        return try await SongFinder().songs(for: words).filter { seen.insert($0.id).inserted }.map { SearchResult($0) }
    }

    private func videos(_ words: String) async throws -> [SearchResult] {
        try await Self.pace.wait()
        var request = URLRequest(url: URL(string: "https://www.youtube.com/youtubei/v1/search?prettyPrint=false")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("https://www.youtube.com", forHTTPHeaderField: "Origin")
        request.setValue("https://www.youtube.com/", forHTTPHeaderField: "Referer")
        let body: [String: Any] = [
            "context": ["client": ["clientName": "WEB", "clientVersion": "2.\(SongFinder.day.string(from: Date())).00.00", "hl": "en"]],
            "query": words,
            // Videos only, without channels and playlists.
            "params": "EgIQAQ==",
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await Web.data(request)
        guard response.statusCode == 200 else { throw Problem(.search, details: "YouTube answered \(response.statusCode).") }
        return VideoResults.videos(in: try JSON(data: data))
    }

    private func askTool(_ words: String, _ tools: ToolPaths) async throws -> [SearchResult] {
        let result = try await HelperProcess.capture(tools.ytdlp, EngineArguments.search(words, count: 20, tools: tools, settings: settings),
                                                     environment: tools.environment)
        guard result.exit.isSuccess, let json = try? JSON(text: result.output) else { throw Problem.classify(result.errors) }
        return VideoResults.videos(fromTool: json)
    }

    /// Someone is waiting for this, so it gives up sooner than a download would.
    private static func within(_ seconds: Double, _ work: @escaping @Sendable () async throws -> [SearchResult]) async throws -> [SearchResult] {
        try await withThrowingTaskGroup(of: [SearchResult].self) { group in
            group.addTask { try await work() }
            group.addTask {
                try await Task.sleep(for: .seconds(seconds))
                throw Problem(.search, details: "No answer after \(Int(seconds)) seconds.")
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else { throw CancellationError() }
            return first
        }
    }
}
