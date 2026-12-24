import Foundation
import SwiftUI

/// The video, playlist or search that's open now, shared by the Video and Audio screens.
@MainActor
final class MediaDesk: ObservableObject {
    struct Preview: Equatable {
        var link: Link
        var title: String?
        var channel: String?
        var artwork: URL?
        var isSlow = false
    }

    enum State: Equatable {
        case empty
        case reading(Preview)
        case ready(MediaInfo)
        case list(PlaylistInfo)
        case search(SearchPage)
        case failed(Problem)
    }

    @Published var text = ""
    @Published private(set) var state = State.empty
    @Published private(set) var link: Link?
    /// Items ticked in a playlist.
    @Published var chosen: Set<String> = []
    /// The latest search results, kept while something opened from them is showing.
    @Published private(set) var page: SearchPage?
    /// The result the arrow keys are on.
    @Published var picked: SearchResult.ID?

    /// The moment the link was copied at, for the timeline.
    private var moment: (start: Double, end: Double?)?
    /// Told when a video has been read.
    var onReady: ((MediaInfo) -> Void)?

    // Choices for what's open. They start from the saved defaults each time.
    @Published var quality: Int?
    @Published var version: MediaStream?
    /// The part that becomes a ringtone.
    @Published var clip = ClipRange(start: 0, end: 30)
    @Published var splitChapters = false

    private let tools: HelperTools
    private var task: Task<Void, Never>?
    /// Tests put their own answers here.
    var find: @MainActor (_ words: String, _ kind: SearchKind) async throws -> [SearchResult]

    init(tools: HelperTools) {
        self.tools = tools
        find = { try await Searcher(tools: tools.paths, settings: Pref.engineSettings()).search($0, $1) }
    }

    var media: MediaInfo? { if case .ready(let info) = state { return info } else { return nil } }
    var list: PlaylistInfo? { if case .list(let info) = state { return info } else { return nil } }
    var isReading: Bool { if case .reading = state { return true } else { return false } }

    /// The playlist a video was opened from, offered as a second step.
    var surroundingList: Link? {
        guard case .video(_, let list?, _) = link, media != nil else { return nil }
        return .playlist(id: list)
    }

    func open(_ link: Link, at moment: (start: Double, end: Double?)? = nil) {
        page = nil
        start(link)
        self.moment = moment
    }

    /// Counts once. After that the person decides where the part begins.
    func takeMoment() -> (start: Double, end: Double?)? {
        defer { moment = nil }
        return moment
    }

    private func start(_ link: Link, from result: SearchResult? = nil) {
        task?.cancel()
        self.link = link
        moment = nil
        text = link.url.absoluteString
        var preview = Preview(link: link, title: result?.title, channel: result?.channel, artwork: result?.artwork)
        if preview.artwork == nil, case .video(let id, _, _) = link { preview.artwork = YouTubeArtwork.standard(id) }
        state = .reading(preview)
        task = Task { [weak self] in
            await self?.read(link)
        }
    }

    func reset() {
        task?.cancel()
        text = ""
        link = nil
        page = nil
        state = .empty
    }

    func retry() {
        if let link {
            start(link, from: page?.results.first { $0.link == link })
        } else if case .search(let now) = state {
            search(now.words, now.kind)
        }
    }

    func show(_ state: State, text: String, quality: Int? = nil) {
        self.state = state
        self.text = text
        self.quality = quality
        if case .list(let list) = state { chosen = Set(list.entries.filter(\.isAvailable).map(\.id)) }
        if case .search(let page) = state { settle(page) }
    }

    // MARK: Searching

    func search(_ words: String, _ kind: SearchKind) {
        task?.cancel()
        link = nil
        text = words
        var next = SearchPage(words: words, kind: kind)
        // Earlier results stay in view, dimmed, until there are new ones.
        if case .search(let now) = state, now.kind == kind { next.results = now.results }
        withAnimation(.snappy(duration: 0.45)) { state = .search(next) }
        task = Task { [weak self] in await self?.look(for: next) }
    }

    private func look(for asked: SearchPage) async {
        async let slow: Void = noteWhenSlow(after: 5)
        var answer = asked
        do {
            answer.results = try await find(asked.words, asked.kind)
            answer.phase = answer.results.isEmpty ? .failed(Problem(.nothingFound)) : .found
        } catch {
            var problem = Problem.wrap(error)
            guard problem.kind != .cancelled else { return }
            // The other problems speak of a video or a download.
            if ![.offline, .noAnswer, .slowDown, .signIn, .cookies, .search].contains(problem.kind) { problem.kind = .search }
            answer.results = []
            answer.phase = .failed(problem)
        }
        guard !Task.isCancelled else { return }
        withAnimation(.snappy(duration: 0.45)) { settle(answer) }
        _ = await slow
    }

    private func settle(_ page: SearchPage) {
        state = .search(page)
        guard page.phase == .found else { return }
        self.page = page
        picked = page.results.first?.id
    }

    func open(_ result: SearchResult) {
        picked = result.id
        // The way back from a video that was picked from a playlist.
        if case .list(let list) = state { page = SearchPage(picking: list) }
        start(result.link, from: result)
    }

    /// Video and Audio look for the same words, each in its own place.
    func turn(to kind: SearchKind) {
        if case .search(let now) = state, now.kind != kind { search(now.words, kind) }
    }

    /// One step back: from a video to the results it was picked from, and from those to the start.
    func back() {
        task?.cancel()
        withAnimation(.snappy(duration: 0.45)) {
            if let page, state != .search(page) {
                text = page.words
                state = .search(page)
            } else {
                // Words stay in the field, so leaving the results by accident costs nothing.
                if link != nil { text = "" }
                page = nil
                state = .empty
            }
        }
        link = nil
    }

    // MARK: Reading

    private func read(_ link: Link) async {
        async let quick: Void = lookQuickly(link)
        async let slow: Void = noteWhenSlow(after: 8)
        do {
            let reader = Reader(tools: try await tools.ready(), settings: Pref.engineSettings())
            let result = try await withThrowingTaskGroup(of: ProbeResult.self) { group in
                group.addTask { try await reader.read(link) }
                group.addTask {
                    try await Task.sleep(for: .seconds(90))
                    throw Problem(.noAnswer, details: "No answer after 90 seconds.")
                }
                defer { group.cancelAll() }
                guard let first = try await group.next() else { throw CancellationError() }
                return first
            }
            guard !Task.isCancelled else { return }
            settle(result)
        } catch {
            let problem = Problem.wrap(error)
            guard !Task.isCancelled, problem.kind != .cancelled else { return }
            state = .failed(problem)
        }
        _ = await (quick, slow)
    }

    private func settle(_ result: ProbeResult) {
        version = nil
        switch result {
        case .media(let info):
            onReady?(info)
            quality = info.quality(upTo: UserDefaults.standard.integer(forKey: Pref.quality))?.shortSide
            clip = ClipRange(start: 0, end: min(info.duration ?? 30, 30))
            splitChapters = false
            withAnimation(.snappy(duration: 0.45)) { state = .ready(info) }
        case .playlist(let info):
            chosen = Set(info.entries.filter(\.isAvailable).map(\.id))
            withAnimation(.snappy(duration: 0.45)) { state = info.entries.isEmpty ? .failed(Problem(.removed)) : .list(info) }
        }
    }

    private func lookQuickly(_ link: Link) async {
        // Search results come with their title.
        if case .reading(let preview) = state, preview.title != nil { return }
        guard let found = await Reader.quickLook(link), case .reading(var preview) = state, preview.link == link else { return }
        preview.title = found.title
        preview.channel = found.channel
        withAnimation(.easeOut(duration: 0.25)) { state = .reading(preview) }
    }

    private func noteWhenSlow(after seconds: Double) async {
        try? await Task.sleep(for: .seconds(seconds))
        guard !Task.isCancelled else { return }
        if case .reading(var preview) = state {
            preview.isSlow = true
            state = .reading(preview)
        } else if case .search(var page) = state, page.isLooking {
            page.phase = .looking(isSlow: true)
            state = .search(page)
        }
    }
}
