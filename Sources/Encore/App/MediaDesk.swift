import Foundation
import SwiftUI

/// The video or playlist currently on the stage, shared by the Video and Audio screens.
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
        case failed(Problem)
    }

    @Published var text = ""
    @Published private(set) var state = State.empty
    @Published private(set) var link: Link?
    /// Items ticked in a playlist.
    @Published var chosen: Set<String> = []

    // Choices for what's on the stage. They start from the saved defaults each time.
    @Published var quality: Int?
    @Published var version: MediaStream?
    @Published var clipOn = false
    @Published var clip = ClipRange(start: 0, end: 30)
    @Published var gif = false
    @Published var splitChapters = false

    private let tools: HelperTools
    private var task: Task<Void, Never>?

    init(tools: HelperTools) { self.tools = tools }

    var media: MediaInfo? { if case .ready(let info) = state { return info } else { return nil } }
    var list: PlaylistInfo? { if case .list(let info) = state { return info } else { return nil } }
    var isReading: Bool { if case .reading = state { return true } else { return false } }

    /// The playlist a video was opened from, offered as a second step.
    var surroundingList: Link? {
        guard case .video(_, let list?, _) = link, media != nil else { return nil }
        return .playlist(id: list)
    }

    func open(_ link: Link) {
        task?.cancel()
        self.link = link
        text = link.url.absoluteString
        var preview = Preview(link: link)
        if case .video(let id, _, _) = link { preview.artwork = YouTubeArtwork.standard(id) }
        state = .reading(preview)
        task = Task { [weak self] in
            await self?.read(link)
        }
    }

    func reset() {
        task?.cancel()
        text = ""
        link = nil
        state = .empty
    }

    func retry() {
        if let link { open(link) }
    }

    func show(_ state: State, text: String, quality: Int? = nil) {
        self.state = state
        self.text = text
        self.quality = quality
        if case .list(let list) = state { chosen = Set(list.entries.filter(\.isAvailable).map(\.id)) }
    }

    private func read(_ link: Link) async {
        async let quick: Void = lookQuickly(link)
        async let slow: Void = noteWhenSlow()
        do {
            let reader = Reader(tools: try await tools.ready(), settings: Pref.engineSettings())
            let result = try await withThrowingTaskGroup(of: ProbeResult.self) { group in
                group.addTask { try await reader.read(link) }
                group.addTask {
                    try await Task.sleep(for: .seconds(90))
                    throw Problem(.offline, details: "No answer after 90 seconds.")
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
        gif = false
        clipOn = false
        version = nil
        switch result {
        case .media(let info):
            let saved = UserDefaults.standard.integer(forKey: Pref.quality)
            let sizes = info.qualities.map(\.shortSide)
            // The saved choice, or the closest smaller one this video has.
            quality = saved == 0 ? sizes.first : (sizes.first { $0 <= saved } ?? sizes.last)
            clip = ClipRange(start: 0, end: min(info.duration ?? 30, 30))
            splitChapters = false
            withAnimation(.snappy(duration: 0.45)) { state = .ready(info) }
        case .playlist(let info):
            chosen = Set(info.entries.filter(\.isAvailable).map(\.id))
            withAnimation(.snappy(duration: 0.45)) { state = info.entries.isEmpty ? .failed(Problem(.removed)) : .list(info) }
        }
    }

    private func lookQuickly(_ link: Link) async {
        guard let found = await Reader.quickLook(link), case .reading(var preview) = state, preview.link == link else { return }
        preview.title = found.title
        preview.channel = found.channel
        withAnimation(.easeOut(duration: 0.25)) { state = .reading(preview) }
    }

    private func noteWhenSlow() async {
        try? await Task.sleep(for: .seconds(8))
        guard !Task.isCancelled, case .reading(var preview) = state else { return }
        preview.isSlow = true
        state = .reading(preview)
    }
}
