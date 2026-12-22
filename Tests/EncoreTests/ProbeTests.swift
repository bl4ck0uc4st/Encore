import Foundation
import Testing
@testable import Encore

struct ProbeTests {
    private let asked = URL(string: "https://www.youtube.com/watch?v=aaaaaaaaaaa")!

    private func media(_ json: JSON) throws -> MediaInfo {
        guard case .media(let info) = try ProbeResult(json: json, asked: asked) else { throw Problem(.unsupported) }
        return info
    }

    private func media(formats: String) throws -> MediaInfo {
        try media(JSON(text: #"{"id":"aaaaaaaaaaa","title":"T","duration":100,"extractor_key":"Youtube","formats":[\#(formats)]}"#))
    }

    @Test func readsAVideo() throws {
        let info = try media(Fixture.json("probe"))
        #expect(info.title == "A walk: part 1/2")
        #expect(info.channel == "Somebody")
        #expect(info.duration == 600)
        #expect(info.isYouTube)
        #expect(info.artwork?.lastPathComponent == "maxresdefault.jpg")
        #expect(info.streams.count == 11)
        #expect(info.chapters == [Chapter(title: "Opening", start: 0, end: 200), Chapter(title: "The walk", start: 200, end: 600)])
        #expect(info.subtitleLanguages == ["en-GB", "hi"])
        #expect(!info.isLive && !info.isUpcoming)
    }

    @Test func listsQualities() throws {
        let rows = try media(Fixture.json("probe")).qualities
        #expect(rows.map(\.name) == ["4K", "1080p", "360p"])
        #expect(rows.map(\.fps) == [60, 60, 30])
        #expect(rows.map(\.isHDR) == [true, false, false])
        #expect(rows.map(\.hasMacCodec) == [false, true, true])
        #expect(rows[0].codecs == [.av1, .vp9])
        // H.264 where there is any, AV1 above that, plus the sound that goes with it.
        #expect(rows[1].bytes == Int64(435_000_000 + 9_712_000))
        #expect(rows[0].bytes == Int64(1_425_000_000 + 9_712_000))
        #expect(rows[2].bytes == Int64(45_000_000 + 9_712_000))
    }

    @Test func downloadsTheVersionBehindTheRow() throws {
        let info = try media(Fixture.json("probe"))
        var options = VideoOptions()
        options.shortSide = 1080
        #expect(info.stream(for: options)?.id == "299")
        options.shortSide = 2160
        #expect(info.stream(for: options)?.id == "701")
        options.shortSide = 720
        #expect(info.stream(for: options) == nil)
        options.shortSide = 1080
        options.container = .mkv
        #expect(info.stream(for: options) == nil)
        options.container = .mp4
        options.streamID = "303"
        #expect(info.stream(for: options) == nil)
    }

    @Test func listsEveryVersion() throws {
        let versions = try media(Fixture.json("probe")).versions
        #expect(versions.map(\.id) == ["701", "401", "315", "299", "399", "303", "134"])
    }

    @Test func namesTallAndWideVideosTheWayPeopleDo() throws {
        let tall = try media(formats: """
            {"format_id":"a","ext":"mp4","width":1080,"height":1920,"fps":30,"vcodec":"avc1","acodec":"none","format_note":"1080p","filesize":10},
            {"format_id":"b","ext":"mp4","width":720,"height":1280,"fps":30,"vcodec":"avc1","acodec":"none","format_note":"720p","filesize":5}
            """)
        #expect(tall.qualities.map(\.name) == ["1080p", "720p"])
        #expect(tall.qualities.map(\.shortSide) == [1080, 720])
        let wide = try media(formats: """
            {"format_id":"a","ext":"webm","width":2560,"height":1072,"fps":24,"vcodec":"vp9","acodec":"none","format_note":"1440p"},
            {"format_id":"b","ext":"mp4","width":1920,"height":804,"fps":24,"vcodec":"avc1","acodec":"none","format_note":"1080p"},
            {"format_id":"c","ext":"mp4","width":1280,"height":536,"fps":24,"vcodec":"avc1","acodec":"none","format_note":"720p"}
            """)
        #expect(wide.qualities.map(\.name) == ["1440p", "1080p", "720p"])
        // Someone who usually picks 1080p gets the 1080p row, not the 1440p one that happens to have 1072 lines.
        #expect(wide.quality(upTo: 1080)?.shortSide == 804)
        #expect(wide.quality(upTo: 0)?.shortSide == 1072)
        #expect(wide.quality(upTo: 144)?.shortSide == 536)
        var options = VideoOptions()
        options.shortSide = 1072
        #expect(wide.stream(for: options)?.id == "a")
    }

    @Test func guessesMissingSizes() throws {
        let info = try media(formats: """
            {"format_id":"a","ext":"mp4","width":1280,"height":720,"vcodec":"avc1","acodec":"none","tbr":1000},
            {"format_id":"b","ext":"mp4","width":640,"height":360,"vcodec":"avc1","acodec":"none","filesize_approx":1234.5},
            {"format_id":"c","ext":"m4a","vcodec":"none","acodec":"mp4a.40.2","abr":128}
            """)
        #expect(info.streams[0].bytes == 12_500_000)
        #expect(info.streams[1].bytes == 1234)
        #expect(info.streams[2].bytes == 1_600_000)
        #expect(info.qualities[0].bytes == 14_100_000)
    }

    @Test func survivesMissingFields() throws {
        let bare = try media(JSON(text: #"{"id":"x"}"#))
        #expect(bare.title == "Untitled")
        #expect(bare.duration == nil)
        #expect(bare.qualities.isEmpty)
        #expect(bare.versions.isEmpty)
        #expect(bare.page == asked)
        #expect(throws: Problem.self) { try ProbeResult(json: JSON(text: "{}"), asked: asked) }
    }

    @Test func readsPlainFilesWithoutCodecs() throws {
        let clip = try media(formats: #"{"format_id":"mp4","ext":"mp4","vcodec":null,"video_ext":"mp4","audio_ext":"none","abr":null}"#)
        #expect(clip.streams.first?.video == .other)
        #expect(clip.qualities.isEmpty)
        let sound = try media(formats: #"{"format_id":"0","ext":"m4a","vcodec":"none","video_ext":"none","audio_ext":"m4a","abr":null}"#)
        #expect(sound.streams.first?.isSoundOnly == true)
        let picture = try media(formats: #"{"format_id":"hd","ext":"mp4","width":1280,"height":720}"#)
        #expect(picture.qualities.map(\.name) == ["720p"])
    }

    @Test func dropsTheNumberOfASingleFilm() throws {
        #expect(try media(JSON(text: #"{"id":"walk-1","title":"A walk (1)","extractor_key":"HTML5MediaEmbed"}"#)).title == "A walk")
        #expect(try media(JSON(text: #"{"id":"x","title":"A walk (1)","extractor_key":"Vimeo"}"#)).title == "A walk (1)")
    }

    @Test func completesShortPictureAddresses() throws {
        func picture(_ address: String) throws -> String? {
            try media(JSON(text: #"{"id":"x","webpage_url":"https://example.com/films/one","thumbnail":"\#(address)"}"#)).artwork?.absoluteString
        }
        #expect(try picture("https://cdn.example.com/a.jpg") == "https://cdn.example.com/a.jpg")
        #expect(try picture("/covers/a.jpg") == "https://example.com/covers/a.jpg")
        #expect(try picture("//cdn.example.com/a.jpg") == "https://cdn.example.com/a.jpg")
        #expect(try picture("a.jpg") == "https://example.com/films/a.jpg")
    }

    @Test func noticesLiveAndUpcoming() throws {
        #expect(try media(JSON(text: #"{"id":"x","live_status":"is_live"}"#)).isLive)
        #expect(try media(JSON(text: #"{"id":"x","live_status":"is_upcoming"}"#)).isUpcoming)
    }

    @Test func readsSongsOnYouTubeMusic() throws {
        let info = try media(JSON(text: #"{"id":"x","title":"Paper Lanterns","track":"Paper Lanterns","artists":["Mara Quill","Østen"],"album":"Garden Tapes"}"#))
        #expect(info.song == "Paper Lanterns")
        #expect(info.artist == "Mara Quill, Østen")
        #expect(info.album == "Garden Tapes")
    }

    @Test func readsAPlaylist() throws {
        let json = try JSON(text: """
            {"_type":"playlist","id":"PL1","title":"Walks","channel":"Somebody","extractor_key":"YoutubeTab","entries":[
            {"_type":"url","ie_key":"Youtube","id":"aaaaaaaaaaa","url":"https://www.youtube.com/watch?v=aaaaaaaaaaa","title":"One","duration":61,"channel":"C"},
            {"_type":"url","ie_key":"Youtube","id":"bbbbbbbbbbb","url":"https://www.youtube.com/watch?v=bbbbbbbbbbb","title":"[Private video]","duration":null},
            {"_type":"url","ie_key":"Youtube","id":"ccccccccccc","url":"https://www.youtube.com/watch?v=ccccccccccc","title":"Members","availability":"subscriber_only"},
            {"title":"No id"}]}
            """)
        guard case .playlist(let list) = try ProbeResult(json: json, asked: asked) else { Issue.record("not a playlist"); return }
        #expect(list.title == "Walks")
        #expect(list.entries.map(\.title) == ["One", "[Private video]", "Members"])
        #expect(list.entries.map(\.isAvailable) == [true, false, false])
        #expect(list.entries[0].page.absoluteString == "https://www.youtube.com/watch?v=aaaaaaaaaaa")
        #expect(list.entries[1].channel == "Somebody")
    }

    @Test func keepsPagesOfOtherSites() throws {
        let json = try JSON(text: """
            {"_type":"playlist","id":"post","title":"Post","extractor_key":"Site","entries":[
            {"id":"12345678901","extractor_key":"Site","title":"Clip","url":"https://cdn.example.com/a.mp4?expires=1","webpage_url":"https://example.com/post/1"}]}
            """)
        guard case .playlist(let list) = try ProbeResult(json: json, asked: asked) else { Issue.record("not a playlist"); return }
        #expect(list.entries.first?.page.absoluteString == "https://example.com/post/1")
    }
}
