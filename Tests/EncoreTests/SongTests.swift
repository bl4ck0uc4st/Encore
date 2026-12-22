import Foundation
import Testing
@testable import Encore

struct MatchCase: Decodable, Sendable, CustomTestStringConvertible {
    struct Query: Decodable, Sendable {
        var title: String
        var artists: [String]
        var duration_ms: Double
    }
    struct Candidate: Decodable, Sendable {
        var id: String
        var title: String
        var channel: String
        var duration: Double?
        var view_count: Double?
        var verified: Bool?
        var ytm_song: Bool?
    }
    struct Expected: Decodable, Sendable {
        var verdict: String
        var id: String?
    }

    var name: String
    var query: Query
    var candidates: [Candidate]
    var expected: Expected
    var testDescription: String { name }

    var track: SpotifyTrack { SpotifyTrack(id: "x", title: query.title, artists: query.artists, duration: query.duration_ms / 1000) }
    var songs: [SongCandidate] {
        candidates.map {
            SongCandidate(id: $0.id, title: $0.title, channel: $0.channel, duration: $0.duration, views: $0.view_count,
                          isVerified: $0.verified ?? false, isSong: $0.ytm_song ?? false)
        }
    }

    static let all: [MatchCase] = {
        guard let file = Bundle.module.url(forResource: "match_cases", withExtension: "json", subdirectory: "Fixtures"),
              let data = try? Data(contentsOf: file) else { return [] }
        return (try? JSONDecoder().decode([MatchCase].self, from: data)) ?? []
    }()
}

struct SongTests {
    @Test func hasEveryCase() { #expect(MatchCase.all.count == 12) }

    @Test(arguments: MatchCase.all)
    func picksTheRightRecording(_ sample: MatchCase) {
        let best = SongMatcher.best(for: sample.track, in: sample.songs)
        #expect((best?.verdict.rawValue ?? "reject") == sample.expected.verdict)
        #expect(best?.candidate.id == sample.expected.id)
    }

    @Test(arguments: [
        ("Déjame Entrar", "dejame entrar"),
        ("Beyoncé & JAY-Z", "beyonce and jay z"),
        ("Don\u{2019}t Stop 'Til You Get Enough", "dont stop til you get enough"),
        ("ＡＢＣ　１２３", "abc 123"),
        ("Mötley Crüe", "motley crue"),
        ("ガラスのハート", "ガラスのハート"),
        ("Ελλάδα", "ελλαδα"),
        ("  Too   many\tspaces ", "too many spaces"),
        ("🔥🔥", ""),
    ])
    func normalises(_ text: String, _ plain: String) {
        #expect(SongMatcher.normalise(text) == plain.precomposedStringWithCanonicalMapping)
    }

    @Test(arguments: [
        ("Come Together - Remastered 2009", "come together"),
        ("Stay (with Justin Bieber)", "stay"),
        ("Sunflower - Spider-Man: Into the Spider-Verse", "sunflower spider man into the spider verse"),
        ("Bad Guy feat. Justin Bieber", "bad guy"),
        ("Clocks [Official Video]", "clocks"),
        ("Hurt (Album Version) - Mono", "hurt"),
        ("Cola - Elderbrook Remix", "cola elderbrook remix"),
    ])
    func dropsNoiseFromTitles(_ title: String, _ core: String) {
        #expect(SongMatcher.normalise(SongMatcher.core(title)) == core)
    }

    @Test func comparesNames() {
        #expect(SongMatcher.similarity("abc", "abc") == 1)
        #expect(SongMatcher.similarity("abc", "xyz") == 0)
        #expect(SongMatcher.similarity("a b c", "abc") == 1)
        #expect(SongMatcher.similarity("", "abc") == 0)
        #expect(abs(SongMatcher.similarity("hello", "hallo") - 0.8) < 0.001)
        #expect(SongMatcher.artistScore(["the weeknd"], channel: "The Weeknd - Topic", title: "Blinding Lights") == 1)
        #expect(SongMatcher.artistScore(["tyler the creator"], channel: "Tyler, The Creator", title: "EARFQUAKE") == 1)
        #expect(SongMatcher.artistScore(["justin bieber"], channel: "JustinBieberVEVO", title: "Sorry") == 1)
        #expect(SongMatcher.artistScore(["adele"], channel: "Lionel Richie", title: "Hello") == 0)
        #expect(SongMatcher.artistScore([], channel: "Anyone", title: "Song") == 0)
    }

    @Test func neverPicksALoopOrANightcoreVersion() {
        let track = SpotifyTrack(id: "x", title: "Sneaky Snitch", artists: ["Kevin MacLeod"], duration: 136)
        for title in ["Kevin MacLeod - Sneaky Snitch (1 Hour)", "Sneaky Snitch (Nightcore)", "Sneaky Snitch - Kevin MacLeod [Slowed]", "Sneaky Snitch 8D"] {
            let candidate = SongCandidate(id: "a", title: title, channel: "Kevin MacLeod", duration: 136, isSong: true)
            #expect(SongMatcher.best(for: track, in: [candidate]) == nil, "\(title)")
        }
        #expect(SongMatcher.best(for: track, in: []) == nil)
    }

    @Test func survivesOddInput() {
        let empty = SpotifyTrack(id: "x", title: "", artists: [], duration: 0)
        let candidate = SongCandidate(id: "a", title: "", channel: "", duration: nil)
        #expect(SongMatcher.best(for: empty, in: [candidate]) == nil)
        #expect(SongMatcher.ranked(for: empty, in: [candidate, candidate]).count == 2)
    }
}
