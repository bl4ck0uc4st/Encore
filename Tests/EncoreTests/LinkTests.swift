import Foundation
import Testing
@testable import Encore

struct LinkTests {
    private let id = "dQw4w9WgXcQ"
    private let song = "4uLU6hMCjMI75M1A2tKUQC"

    @Test(arguments: [
        "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
        "http://youtube.com/watch?feature=youtu.be&v=dQw4w9WgXcQ&t=43s",
        "https://m.youtube.com/watch?app=desktop&v=dQw4w9WgXcQ",
        "www.youtube.com/watch?v=dQw4w9WgXcQ#comments",
        "youtube.com/watch?v=dQw4w9WgXcQ",
        "HTTPS://WWW.YouTube.com/watch?v=dQw4w9WgXcQ",
        "https://youtu.be/dQw4w9WgXcQ?si=AbCdEfGhIjKl",
        "youtu.be/dQw4w9WgXcQ",
        "https://www.youtube.com/shorts/dQw4w9WgXcQ?feature=share",
        "https://www.youtube.com/live/dQw4w9WgXcQ?si=x",
        "https://www.youtube.com/embed/dQw4w9WgXcQ",
        "https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ?rel=0",
        "https://www.youtube.com/v/dQw4w9WgXcQ",
        "  https://www.youtube.com/watch?v=dQw4w9WgXcQ  \n",
        "Watch this: https://youtu.be/dQw4w9WgXcQ!",
        "(https://youtu.be/dQw4w9WgXcQ)",
        "<https://youtu.be/dQw4w9WgXcQ>",
        "\u{201C}https://youtu.be/dQw4w9WgXcQ\u{201D}",
        "https://www.youtube.com/watch?v=dQw4w9WgXcQ&list=RDdQw4w9WgXcQ&start_radio=1",
    ])
    func readsVideos(_ text: String) {
        #expect(LinkParser.first(in: text) == .video(id: id, list: nil, music: false))
    }

    @Test func readsPlaylistsAndMusic() {
        #expect(LinkParser.first(in: "https://www.youtube.com/watch?v=\(id)&list=PL1234567890&index=4") == .video(id: id, list: "PL1234567890", music: false))
        #expect(LinkParser.first(in: "https://youtu.be/\(id)?list=PL1234567890") == .video(id: id, list: "PL1234567890", music: false))
        #expect(LinkParser.first(in: "https://www.youtube.com/playlist?list=PL1234567890") == .playlist(id: "PL1234567890"))
        #expect(LinkParser.first(in: "https://www.youtube.com/watch?list=PL1234567890") == .playlist(id: "PL1234567890"))
        #expect(LinkParser.first(in: "https://music.youtube.com/watch?v=\(id)&list=RDAMVM1") == .video(id: id, list: nil, music: true))
        #expect(LinkParser.first(in: "https://music.youtube.com/playlist?list=OLAK5uy_abc") == .playlist(id: "OLAK5uy_abc"))
        #expect(LinkParser.first(in: "https://music.youtube.com/browse/VLPL1234567890") == .playlist(id: "PL1234567890"))
        #expect(LinkParser.first(in: "https://music.youtube.com/browse/MPREb_abc")?.url.lastPathComponent == "MPREb_abc")
    }

    @Test func readsChannels() {
        func address(_ text: String) -> String? {
            guard case .channel(let url)? = LinkParser.first(in: text) else { return nil }
            return url.absoluteString
        }
        #expect(address("https://www.youtube.com/@kurzgesagt") == "https://www.youtube.com/@kurzgesagt/videos")
        #expect(address("youtube.com/@kurzgesagt/featured") == "https://www.youtube.com/@kurzgesagt/videos")
        #expect(address("https://www.youtube.com/@kurzgesagt/shorts") == "https://www.youtube.com/@kurzgesagt/shorts")
        #expect(address("https://www.youtube.com/channel/UC123/streams") == "https://www.youtube.com/channel/UC123/streams")
        #expect(address("https://www.youtube.com/c/Name") == "https://www.youtube.com/c/Name/videos")
        #expect(address("https://www.youtube.com/user/Name") == "https://www.youtube.com/user/Name/videos")
    }

    @Test(arguments: [
        ("https://open.spotify.com/track/4uLU6hMCjMI75M1A2tKUQC?si=0123456789abcdef", SpotifyKind.track),
        ("https://open.spotify.com/intl-de/track/4uLU6hMCjMI75M1A2tKUQC", .track),
        ("https://open.spotify.com/intl-pt-BR/album/4uLU6hMCjMI75M1A2tKUQC?si=x", .album),
        ("open.spotify.com/playlist/4uLU6hMCjMI75M1A2tKUQC", .playlist),
        ("https://open.spotify.com/embed/playlist/4uLU6hMCjMI75M1A2tKUQC?utm_source=generator", .playlist),
        ("https://open.spotify.com/user/someone/playlist/4uLU6hMCjMI75M1A2tKUQC", .playlist),
        ("https://open.spotify.com/artist/4uLU6hMCjMI75M1A2tKUQC", .artist),
        ("spotify:track:4uLU6hMCjMI75M1A2tKUQC", .track),
        ("spotify:user:someone:playlist:4uLU6hMCjMI75M1A2tKUQC", .playlist),
    ])
    func readsSpotify(_ text: String, _ kind: SpotifyKind) {
        #expect(LinkParser.first(in: text) == .spotify(kind, song))
        #expect(LinkParser.first(in: text)?.url.absoluteString == "https://open.spotify.com/\(kind.rawValue)/\(song)")
    }

    @Test func readsShortSpotifyLinksAndOtherSites() {
        guard case .spotifyShort? = LinkParser.first(in: "https://spotify.link/AbCdEf12345") else { Issue.record("short link"); return }
        guard case .other(let site)? = LinkParser.first(in: "vimeo.com/76979871") else { Issue.record("other site"); return }
        #expect(site.absoluteString == "https://vimeo.com/76979871")
        #expect(LinkParser.first(in: "https://vimeo.com/76979871?share=copy")?.shortName == "Link from vimeo.com")
    }

    @Test(arguments: [
        "", "   \n ", "hello", "just some words. And more", "someone@example.com", "javascript:alert(1)", "file:///etc/passwd",
        "ftp://example.com/a.mp4", "https://", "http://localhost/x", "https://www.youtube.com/", "https://www.youtube.com/watch?v=short",
        "https://www.youtube.com/results?search_query=music", "https://open.spotify.com/", "https://open.spotify.com/track/tooshort",
        "https://open.spotify.com/episode/4uLU6hMCjMI75M1A2tKUQC", "spotify:track", "see vimeo.com/76979871 please",
    ])
    func ignoresEverythingElse(_ text: String) {
        #expect(LinkParser.all(in: text).isEmpty)
    }

    @Test func readsLongPastedLists() {
        let ids = (0..<2_000).map { number in
            let digits = String(number)
            return String(repeating: "a", count: 22 - digits.count) + digits
        }
        let pasted = ids.map { "https://open.spotify.com/track/\($0)?si=abcdef" }.joined(separator: "\n")
        let links = LinkParser.all(in: pasted + "\n" + pasted)
        #expect(links.count == 2_000)
        #expect(links.first == .spotify(.track, ids[0]))
        #expect(links.last == .spotify(.track, ids[1_999]))
    }

    @Test func findsLinksInsideText() {
        let text = "First https://youtu.be/dQw4w9WgXcQ, then \"https://open.spotify.com/album/4uLU6hMCjMI75M1A2tKUQC\"; done."
        #expect(LinkParser.all(in: text) == [.video(id: id, list: nil, music: false), .spotify(.album, song)])
    }
}
