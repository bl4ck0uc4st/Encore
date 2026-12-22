import Foundation
import SwiftUI

/// The Spotify track, album or playlist on the stage, and which YouTube song each track matched.
@MainActor
final class SpotifyDesk: ObservableObject {
    enum State: Equatable {
        case empty, reading
        case ready(SpotifyCollection)
        case failed(Problem)
    }

    enum Match: Equatable {
        case searching
        case found(SongMatch)
        case unsure(SongMatch)
        case missing
        case failed

        var song: SongMatch? {
            switch self {
            case .found(let match), .unsure(let match): return match
            default: return nil
            }
        }
    }

    @Published var text = ""
    @Published private(set) var state = State.empty
    @Published private(set) var matches: [String: Match] = [:]
    @Published var chosen: Set<String> = []

    private let tools: HelperTools
    private var task: Task<Void, Never>?
    private var lastLinks: [Link] = []

    init(tools: HelperTools) { self.tools = tools }

    var collection: SpotifyCollection? { if case .ready(let value) = state { return value } else { return nil } }

    var chosenTracks: [SpotifyTrack] { collection?.tracks.filter { chosen.contains($0.id) } ?? [] }
    var unsureCount: Int { matches.values.filter { if case .unsure = $0 { return true } else { return false } }.count }

    func open(_ links: [Link]) {
        task?.cancel()
        lastLinks = links
        text = links.count == 1 ? links[0].url.absoluteString : "\(links.count) Spotify links"
        matches = [:]
        state = .reading
        task = Task { [weak self] in await self?.read(links) }
    }

    func retry() { if !lastLinks.isEmpty { open(lastLinks) } }

    func reset() {
        task?.cancel()
        text = ""
        matches = [:]
        state = .empty
    }

    func show(_ collection: SpotifyCollection, matches: [String: Match], chosen: Set<String>, text: String) {
        self.text = text
        self.matches = matches
        self.chosen = chosen
        state = .ready(collection)
    }

    private func read(_ links: [Link]) async {
        do {
            let client = SpotifyClient()
            let collection: SpotifyCollection
            if links.count == 1 {
                collection = try await client.collection(links[0])
            } else {
                collection = try await gather(links, client)
            }
            guard !Task.isCancelled else { return }
            chosen = Set(collection.tracks.map(\.id))
            withAnimation(.snappy(duration: 0.45)) { state = .ready(collection) }
            await match(collection.tracks)
        } catch {
            let problem = Problem.wrap(error)
            guard !Task.isCancelled, problem.kind != .cancelled else { return }
            state = .failed(problem.kind == .unknown ? Problem(.spotify, details: problem.details) : problem)
        }
    }

    /// Several pasted links become one list. Copying all songs in Spotify's app gets past the
    /// 100-song limit of its public playlist pages.
    private func gather(_ links: [Link], _ client: SpotifyClient) async throws -> SpotifyCollection {
        var parts: [Int: [SpotifyTrack]] = [:]
        try await withThrowingTaskGroup(of: (Int, [SpotifyTrack]).self) { group in
            var next = links.enumerated().makeIterator()
            func addOne() {
                guard let (index, link) = next.next() else { return }
                group.addTask { (index, (try? await client.collection(link).tracks) ?? []) }
            }
            for _ in 0..<4 { addOne() }
            while let (index, tracks) = try await group.next() {
                parts[index] = tracks
                addOne()
            }
        }
        var seen = Set<String>()
        let tracks = parts.keys.sorted().flatMap { parts[$0] ?? [] }.filter { seen.insert($0.id).inserted }
        guard !tracks.isEmpty else { throw Problem(.spotify) }
        return SpotifyCollection(kind: .playlist, id: UUID().uuidString, name: "Pasted songs", owner: Wording.count(tracks.count, "song"),
                                 artwork: tracks.first?.artwork, tracks: tracks)
    }

    // MARK: Matching

    private func match(_ tracks: [SpotifyTrack]) async {
        let finder = SongFinder(tools: tools.paths, settings: Pref.engineSettings())
        var next = tracks.makeIterator()
        await withTaskGroup(of: (String, Match).self) { group in
            for _ in 0..<6 {
                guard let track = next.next() else { break }
                matches[track.id] = .searching
                group.addTask { (track.id, await Self.look(for: track, finder)) }
            }
            while let (id, result) = await group.next() {
                if Task.isCancelled { return }
                // Keep a choice the person made while the search was running.
                if case .searching? = matches[id] { matches[id] = result }
                if let track = next.next() {
                    matches[track.id] = .searching
                    group.addTask { (track.id, await Self.look(for: track, finder)) }
                }
            }
        }
    }

    private nonisolated static func look(for track: SpotifyTrack, _ finder: SongFinder) async -> Match {
        do {
            guard let match = try await finder.find(track) else { return .missing }
            return match.verdict == .accept ? .found(match) : .unsure(match)
        } catch {
            return .failed
        }
    }

    func search(again track: SpotifyTrack) {
        matches[track.id] = .searching
        let finder = SongFinder(tools: tools.paths, settings: Pref.engineSettings())
        Task {
            let result = await Self.look(for: track, finder)
            matches[track.id] = result
        }
    }

    func options(for track: SpotifyTrack) async -> [SongMatch] {
        let finder = SongFinder(tools: tools.paths, settings: Pref.engineSettings())
        let found = (try? await finder.candidates(track)) ?? []
        return Array(SongMatcher.ranked(for: track, in: found).prefix(8))
    }

    func choose(_ candidate: SongCandidate, for track: SpotifyTrack) {
        matches[track.id] = .found(SongMatch(candidate: candidate, verdict: .accept, score: 1))
        chosen.insert(track.id)
    }

    /// Uses a YouTube address the person pasted for a song that wasn't found.
    func use(_ text: String, for track: SpotifyTrack) -> Bool {
        guard case .video(let id, _, _)? = LinkParser.first(in: text) else { return false }
        choose(SongCandidate(id: id, title: track.title, channel: "Your link", duration: track.duration), for: track)
        return true
    }
}
