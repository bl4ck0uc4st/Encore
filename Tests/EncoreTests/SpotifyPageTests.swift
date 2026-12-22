import Foundation
import Testing
@testable import Encore

/// Small invented pages in the shape Spotify's embed pages have.
struct SpotifyPageTests {
    private static let id = "4uLU6hMCjMI75M1A2tKUQC"

    private static func page(_ pageProps: String) -> String {
        """
        <!DOCTYPE html><html><head><title>Embed</title><script>var a = {"b": "</div>"};</script></head><body><div id="__next"></div>
        <script id="__NEXT_DATA__" type="application/json">{"props":{"pageProps":\(pageProps)},"page":"/[...path]"}</script>
        <script src="x.js"></script></body></html>
        """
    }

    private static func page(entity: String) -> String {
        page(#"{"state":{"data":{"entity":\#(entity)},"settings":{"session":{"accessToken":"not used"}}}}"#)
    }

    private static let images = """
        "visualIdentity":{"image":[{"url":"https://i.scdn.co/image/300","maxWidth":300,"maxHeight":300},
        {"url":"https://i.scdn.co/image/64","maxWidth":64,"maxHeight":64},{"url":"https://i.scdn.co/image/640","maxWidth":640,"maxHeight":640}]}
        """

    private func read(_ html: String, _ kind: SpotifyKind) throws -> SpotifyCollection {
        SpotifyPage.collection(from: try SpotifyPage.entity(in: html), kind: kind, id: Self.id)
    }

    @Test func readsATrack() throws {
        let html = Self.page(entity: """
            {"type":"track","name":"Paper Lanterns","title":"Paper Lanterns","uri":"spotify:track:\(Self.id)","id":"\(Self.id)",
            "artists":[{"name":"Mara Quill","uri":"spotify:artist:1"},{"name":"Østen","uri":"spotify:artist:2"}],
            "duration":213573,"isPlayable":true,"isExplicit":true,"releaseDate":{"isoString":"2024-05-02T00:00:00Z"},\(Self.images)}
            """)
        let collection = try read(html, .track)
        let track = try #require(collection.tracks.first)
        #expect(collection.tracks.count == 1)
        #expect(track.id == Self.id)
        #expect(track.title == "Paper Lanterns")
        #expect(track.artists == ["Mara Quill", "Østen"])
        #expect(track.duration == 213.573)
        #expect(track.isExplicit)
        #expect(track.date == "2024-05-02")
        #expect(track.artwork?.absoluteString == "https://i.scdn.co/image/640")
        #expect(collection.owner == "Mara Quill, Østen")
    }

    @Test func readsAnAlbum() throws {
        let html = Self.page(entity: """
            {"type":"album","name":"Garden Tapes","subtitle":"Mara Quill","releaseDate":null,\(Self.images),"trackList":[
            {"uri":"spotify:track:1111111111111111111111","uid":"a","title":"First","subtitle":"Mara Quill","duration":61000,"isPlayable":true,"isExplicit":false,"entityType":"track"},
            {"uri":"spotify:track:2222222222222222222222","uid":"b","title":"Second","subtitle":"Mara Quill,\u{00A0}Tyler, The Creator","duration":62000,"isExplicit":true},
            {"uri":"spotify:episode:3333333333333333333333","title":"Not a song","duration":1},
            {"title":"Broken"}]}
            """)
        let album = try read(html, .album)
        #expect(album.name == "Garden Tapes")
        #expect(album.owner == "Mara Quill")
        #expect(album.tracks.map(\.title) == ["First", "Second"])
        #expect(album.tracks[1].artists == ["Mara Quill", "Tyler, The Creator"])
        #expect(album.tracks[1].number == 2)
        #expect(album.tracks[0].album == "Garden Tapes")
        #expect(album.tracks[0].albumArtist == "Mara Quill")
        #expect(album.tracks[0].artwork?.lastPathComponent == "640")
        #expect(!album.mayBeCut)
        #expect(album.length == 123)
    }

    @Test func readsAPlaylistAndNoticesTheLimit() throws {
        let rows = (0..<100).map { number in
            #"{"uri":"spotify:track:\#(String(repeating: "x", count: 20))\#(String(format: "%02d", number))","title":"Song \#(number)","subtitle":"A","duration":1000}"#
        }
        let html = Self.page(entity: """
            {"type":"playlist","name":"Mix","title":"Mix","subtitle":"someone","trackList":[\(rows.joined(separator: ","))],
            "coverArt":{"sources":[{"url":"https://image-cdn-ak.spotifycdn.com/image/abc","width":null,"height":null}]}}
            """)
        let playlist = try read(html, .playlist)
        #expect(playlist.tracks.count == 100)
        #expect(playlist.mayBeCut)
        #expect(playlist.artwork?.lastPathComponent == "abc")
        #expect(playlist.tracks[0].album == nil)
        #expect(playlist.tracks[0].number == nil)
    }

    @Test func explainsMissingPages() {
        #expect(throws: Problem.self) { try SpotifyPage.entity(in: Self.page(#"{"status":404,"title":"Page not found"}"#)) }
        #expect(throws: Problem.self) { try SpotifyPage.entity(in: "<html>Something else</html>") }
        #expect(throws: (any Error).self) { try SpotifyPage.entity(in: #"<script id="__NEXT_DATA__" type="application/json">{oops</script>"#) }
        do {
            _ = try SpotifyPage.entity(in: Self.page(#"{"status":404}"#))
        } catch {
            #expect(Problem.wrap(error).kind == .spotify)
            #expect(Problem.wrap(error).details.contains("404"))
        }
    }
}

struct MusicResultTests {
    private static let answer = #"""
        {"contents":{"tabbedSearchResultsRenderer":{"tabs":[{"tabRenderer":{"content":{"sectionListRenderer":{"contents":[
        {"musicShelfRenderer":{"title":{"runs":[{"text":"Songs"}]},"contents":[
        {"musicResponsiveListItemRenderer":{
          "thumbnail":{"musicThumbnailRenderer":{"thumbnail":{"thumbnails":[
            {"url":"https://lh3.googleusercontent.com/abc=w60-h60-l90-rj","width":60,"height":60},
            {"url":"https://lh3.googleusercontent.com/abc=w120-h120-l90-rj","width":120,"height":120}]}}},
          "flexColumns":[
            {"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"Paper Lanterns","navigationEndpoint":{"watchEndpoint":{"videoId":"AAAAAAAAAAA"}}}]}}},
            {"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[
              {"text":"Mara Quill","navigationEndpoint":{"browseEndpoint":{"browseId":"UC1"}}},{"text":" & "},
              {"text":"Østen","navigationEndpoint":{"browseEndpoint":{"browseId":"UC2"}}},{"text":" • "},
              {"text":"Garden Tapes","navigationEndpoint":{"browseEndpoint":{"browseId":"MPREb_1"}}},{"text":" • "},{"text":"3:34"}]}}},
            {"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"1.2M plays"}]}}}],
          "badges":[{"musicInlineBadgeRenderer":{"accessibilityData":{"accessibilityData":{"label":"Explicit"}}}}],
          "playlistItemData":{"videoId":"AAAAAAAAAAA"}}},
        {"musicResponsiveListItemRenderer":{
          "flexColumns":[
            {"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"Paper Lanterns (Live)"}]}}},
            {"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[
              {"text":"Video"},{"text":" • "},{"text":"Some Channel"},{"text":" • "},{"text":"34K views"},{"text":" • "},{"text":"1:02:03"}]}}}],
          "playlistItemData":{"videoId":"BBBBBBBBBBB"}}},
        {"musicResponsiveListItemRenderer":{"flexColumns":[{"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"No video here"}]}}}]}}
        ]}}]}}}}]}}}
        """#

    @Test func readsSongs() throws {
        let songs = MusicResults.songs(in: try JSON(text: Self.answer))
        #expect(songs.count == 2)
        let first = try #require(songs.first)
        #expect(first.id == "AAAAAAAAAAA")
        #expect(first.title == "Paper Lanterns")
        #expect(first.channel == "Mara Quill, Østen")
        #expect(first.album == "Garden Tapes")
        #expect(first.duration == 214)
        #expect(first.views == 1_200_000)
        #expect(first.isSong)
        #expect(first.artwork?.absoluteString == "https://lh3.googleusercontent.com/abc=w800-h800-l90-rj")
        #expect(songs[1].channel == "Some Channel")
        #expect(songs[1].duration == 3723)
        #expect(songs[1].views == 34_000)
        #expect(!songs[1].isSong)
    }

    @Test func matchesWhatItRead() throws {
        let songs = MusicResults.songs(in: try JSON(text: Self.answer))
        let track = SpotifyTrack(id: "x", title: "Paper Lanterns", artists: ["Mara Quill", "Østen"], duration: 213.6)
        let best = SongMatcher.best(for: track, in: songs)
        #expect(best?.candidate.id == "AAAAAAAAAAA")
        #expect(best?.verdict == .accept)
    }

    @Test func readsCounts() {
        #expect(MusicResults.viewCount("1.2B plays") == 1_200_000_000)
        #expect(MusicResults.viewCount("950 views") == 950)
        #expect(MusicResults.viewCount("1,234 views") == 1234)
        #expect(MusicResults.viewCount("Garden Tapes") == nil)
        #expect(MusicResults.viewCount("") == nil)
        #expect(MusicResults.songs(in: JSON(nil)).isEmpty)
    }
}
