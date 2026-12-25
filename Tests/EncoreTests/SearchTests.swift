import Foundation
import Testing
@testable import Encore

struct TypedTests {
    @Test(arguments: [
        ("lofi beats", "lofi beats"),
        ("  how to\ttie \n a bowline ", "how to tie a bowline"),
        ("AC/DC live", "AC/DC live"),
        ("mr. blue sky 1.5x", "mr. blue sky 1.5x"),
        ("what is 5:30 in spotify: a guide", "what is 5:30 in spotify: a guide"),
        ("see vimeo.com/76979871 please", "see vimeo.com/76979871 please"),
        ("youtube.communism", "youtube.communism"),
        ("夜のドライブ", "夜のドライブ"),
        ("dQw4w9WgXcQ", "dQw4w9WgXcQ"),
    ])
    func searchesForWords(_ text: String, _ words: String) {
        #expect(Typed(text) == .words(words))
    }

    @Test(arguments: [
        "https://www.youtube.com/watch?v=dQw4w9WgXcQ", "youtu.be/dQw4w9WgXcQ", "watch this https://youtu.be/dQw4w9WgXcQ now",
        "spotify:track:4uLU6hMCjMI75M1A2tKUQC", "vimeo.com/76979871",
        // Broken or unusable addresses get the message about links, not a search.
        "https://www.youtube.com/watch?v=short", "youtube.com", "www.youtube.com/watch", "https://", "http://localhost/x", "spotify:track",
        "https://open.spotify.com/episode/4uLU6hMCjMI75M1A2tKUQC", "open.spotify.com/", "ftp://example.com/a.mp4",
    ])
    func opensLinks(_ text: String) {
        #expect(Typed(text) == .link)
    }

    @Test func ignoresNothing() {
        #expect(Typed("") == .nothing)
        #expect(Typed(" \n\t ") == .nothing)
    }

    @Test func keepsSearchesShort() {
        #expect(Typed(String(repeating: "a", count: 900)) == .words(String(repeating: "a", count: 200)))
        // Cut right after a space, the space goes too.
        #expect(Typed(String(repeating: "a", count: 199) + " end") == .words(String(repeating: "a", count: 199)))
    }
}

/// Small invented answers in the shapes YouTube uses.
struct VideoResultTests {
    /// What comes out of these items, listed between things that aren't videos.
    private static func read(_ items: String...) throws -> [SearchResult] {
        let around = [#"{"adSlotRenderer":{"slotId":"x"}}"#] + items + [#"{"channelRenderer":{"channelId":"UC1"}}"#]
        let json = try JSON(text: """
            {"responseContext":{},"estimatedResults":"9","contents":{"twoColumnSearchResultsRenderer":{"primaryContents":{"sectionListRenderer":{"contents":[
            {"itemSectionRenderer":{"contents":[\(around.joined(separator: ","))]}},
            {"continuationItemRenderer":{"trigger":"CONTINUATION_TRIGGER_ON_ITEM_SHOWN"}}]}}}}}
            """)
        return VideoResults.videos(in: json)
    }

    private static func older(_ id: String, _ title: String, length: String? = "12:48", views: String? = "1,234,567 views", more: String? = nil) -> String {
        var fields = [
            #""videoId":"\#(id)""#,
            #""title":{"runs":[{"text":"\#(title)"}],"accessibility":{"accessibilityData":{"label":"\#(title) by Somebody"}}}"#,
            #""longBylineText":{"runs":[{"text":"Somebody"}]}"#,
            #""ownerText":{"runs":[{"text":"Somebody","navigationEndpoint":{"browseEndpoint":{"browseId":"UC1"}}}]}"#,
            #""publishedTimeText":{"simpleText":"3 years ago"}"#,
        ]
        if let length { fields.append(#""lengthText":{"accessibility":{},"simpleText":"\#(length)"}"#) }
        if let views { fields.append(#""viewCountText":{"simpleText":"\#(views)"},"shortViewCountText":{"simpleText":"1.2M views"}"#) }
        if let more { fields.append(more) }
        return #"{"videoRenderer":{"# + fields.joined(separator: ",") + "}}"
    }

    private static func newer(_ id: String, _ title: String, badge: String = "1:02:03", style: String = "THUMBNAIL_OVERLAY_BADGE_STYLE_DEFAULT",
                              rows: String? = nil, kind: String = "LOCKUP_CONTENT_TYPE_VIDEO") -> String {
        let plain = [
            #"{"metadataParts":[{"text":{"content":"34K views"}},{"text":{"content":"5 months ago"}}]}"#,
            #"{"metadataParts":[{"text":{"content":"Somebody Else","commandRuns":[\#(toChannel)]}}]}"#,
            #"{"metadataParts":[{"text":{"content":"What the video is about, in a sentence"}}]}"#,
        ].joined(separator: ",")
        let corner = #"{"thumbnailOverlayBadgeViewModel":{"thumbnailBadges":[{"thumbnailBadgeViewModel":{"text":"\#(badge)","badgeStyle":"\#(style)"}}]}}"#
        let details = #"{"title":{"content":"\#(title)"},"metadata":{"contentMetadataViewModel":{"metadataRows":[\#(rows ?? plain)]}}}"#
        return #"{"lockupViewModel":{"contentId":"\#(id)","contentType":"\#(kind)","contentImage":{"thumbnailViewModel":{"overlays":[\#(corner)]}},"#
            + #""metadata":{"lockupMetadataViewModel":\#(details)}}}"#
    }

    private static let toChannel = #"{"onTap":{"innertubeCommand":{"browseEndpoint":{"browseId":"UC2"}}}}"#

    @Test func readsBothKindsInOrder() throws {
        let results = try Self.read(Self.older("aaaaaaaaaaa", "Paper boats"), Self.newer("bbbbbbbbbbb", "A long walk"),
                                    Self.older("ccccccccccc", "Knots", length: "0:59", views: "950 views"), Self.newer("bbbbbbbbbbb", "The same walk again"))
        #expect(results.map(\.id) == ["aaaaaaaaaaa", "bbbbbbbbbbb", "ccccccccccc"])
        #expect(results.map(\.title) == ["Paper boats", "A long walk", "Knots"])
        #expect(results.map(\.channel) == ["Somebody", "Somebody Else", "Somebody"])
        #expect(results.map(\.duration) == [768, 3723, 59])
        #expect(results.map(\.views) == [1_234_567, 34_000, 950])
        #expect(results.map(\.note) == ["1.2M views, 3 years ago", "34K views, 5 months ago", "950 views, 3 years ago"])
        #expect(results[1].artwork?.absoluteString == "https://i.ytimg.com/vi/bbbbbbbbbbb/mqdefault.jpg")
        #expect(results[0].link == .video(id: "aaaaaaaaaaa", list: nil, music: false))
    }

    @Test func leavesOutWhatIsLiveOrStillToCome() throws {
        let onAir = #""viewCountText":{"runs":[{"text":"1,234"},{"text":" watching"}]},"thumbnailOverlays":[{"thumbnailOverlayTimeStatusRenderer":{"text":{"runs":[{"text":"LIVE"}]},"style":"LIVE"}}]"#
        let watched = #"{"metadataParts":[{"text":{"content":"Somebody"}}]},{"metadataParts":[{"text":{"content":"1.4K watching"}}]}"#
        let results = try Self.read(
            Self.older("aaaaaaaaaaa", "On air", length: nil, views: nil, more: onAir),
            Self.older("bbbbbbbbbbb", "Also on air", length: nil, more: #""badges":[{"metadataBadgeRenderer":{"style":"BADGE_STYLE_TYPE_LIVE_NOW","label":"LIVE"}}]"#),
            Self.older("ccccccccccc", "Tomorrow", length: nil, more: #""upcomingEventData":{"startTime":"1798000000"}"#),
            Self.newer("ddddddddddd", "Live too", badge: "LIVE", style: "THUMBNAIL_OVERLAY_BADGE_STYLE_LIVE"),
            Self.newer("eeeeeeeeeee", "Next week", badge: "UPCOMING"),
            Self.newer("fffffffffff", "Without a badge", rows: watched),
            Self.older("ggggggggggg", "Over by now", more: #""badges":[{"metadataBadgeRenderer":{"style":"BADGE_STYLE_TYPE_SIMPLE","label":"4K"}}]"#))
        #expect(results.map(\.title) == ["Over by now"])
    }

    @Test func survivesMissingFields() throws {
        let results = try Self.read(
            #"{"videoRenderer":{"videoId":"aaaaaaaaaaa","title":{"simpleText":"Bare"}}}"#,
            #"{"videoRenderer":{"videoId":"bbbbbbbbbbb"}}"#,
            #"{"videoRenderer":{"title":{"simpleText":"No id"}}}"#,
            #"{"videoRenderer":{"videoId":"short","title":{"simpleText":"Odd id"}}}"#,
            #"{"videoRenderer":null}"#, #"{"videoRenderer":"text"}"#,
            #"{"lockupViewModel":{"contentId":"ccccccccccc","metadata":{"lockupMetadataViewModel":{"title":{"content":"Bare too"}}}}}"#,
            #"{"lockupViewModel":{"contentId":"ddddddddddd"}}"#,
            Self.newer("PLeeeeeeeee", "A playlist", kind: "LOCKUP_CONTENT_TYPE_PLAYLIST"))
        #expect(results.map(\.title) == ["Bare", "Bare too"])
        #expect(results.map(\.channel) == ["", ""])
        #expect(results.allSatisfy { $0.duration == nil && $0.views == nil && $0.note.isEmpty })
        #expect(VideoResults.videos(in: JSON(nil)).isEmpty)
        let list = try JSON(text: #"{"contents":[1,"a",null]}"#)
        #expect(VideoResults.videos(in: list).isEmpty)
    }

    @Test func readsLengths() throws {
        let samples: [(String, Double?)] = [("0:07", 7), ("1:02:03", 3723), ("11:59:59", 43_199), ("100:00:00", 360_000), ("SHORTS", nil), ("", nil), ("1:2", nil), ("inf", nil)]
        for (text, seconds) in samples {
            let results = try Self.read(Self.older("aaaaaaaaaaa", "T", length: text), Self.newer("bbbbbbbbbbb", "T", badge: text))
            #expect(results.map(\.duration) == [seconds, seconds], "\(text)")
        }
        // Sometimes the length is only written in the corner of the picture.
        let corner = #""thumbnailOverlays":[{"thumbnailOverlayToggleButtonRenderer":{}},{"thumbnailOverlayTimeStatusRenderer":{"text":{"simpleText":"4:05"},"style":"DEFAULT"}}]"#
        let results = try Self.read(Self.older("aaaaaaaaaaa", "T", length: nil, more: corner))
        #expect(results.first?.duration == 245)
    }

    @Test func readsViews() throws {
        let samples: [(String, Double?)] = [("No views", 0), ("1 view", 1), ("12,345 views", 12_345), ("1.2B views", 1.2e9), ("34K\u{00A0}views", 34_000), ("Recommended for you", nil)]
        for (text, count) in samples {
            let results = try Self.read(Self.older("aaaaaaaaaaa", "T", views: text))
            #expect(results.map(\.views) == [count], "\(text)")
        }
    }

    /// Channels choose their own names, and a name can look like something else.
    @Test func readsOddChannelNames() throws {
        for name in ["inf views", "nan views", "Live", "Premiere", "5 waiting rooms", "views", "Long ago"] {
            let rows = #"{"metadataParts":[{"text":{"content":"\#(name)","commandRuns":[\#(Self.toChannel)]}}]}"#
            let result = try Self.read(Self.newer("aaaaaaaaaaa", "T", rows: rows)).first
            #expect(result?.channel == name)
            #expect(result?.note == "")
        }
        // Several channels made this one together, so there's no single page to lead to.
        let rows = #"{"metadataParts":[{"text":{"content":"Somebody and 2 more"}}]},{"metadataParts":[{"text":{"content":"9 views"}},{"text":{"content":"Streamed 1 day ago"}}]}"#
        let together = try Self.read(Self.newer("aaaaaaaaaaa", "T", rows: rows)).first
        #expect(together?.channel == "Somebody and 2 more")
        #expect(together?.note == "9 views, streamed 1 day ago")
    }

    @Test func readsTheToolsAnswer() throws {
        let json = try JSON(text: """
            {"_type":"playlist","entries":[
            {"id":"aaaaaaaaaaa","title":"One","channel":"C","duration":61.0,"view_count":1500,"live_status":null},
            {"id":"bbbbbbbbbbb","title":"On air","channel":"C","live_status":"is_live"},
            {"id":"ccccccccccc","title":"Later","live_status":"is_upcoming"},
            {"id":"ddddddddddd","title":"Was live","uploader":"U","live_status":"was_live"},
            {"id":"aaaaaaaaaaa","title":"One again"},{"id":"UC123","title":"A channel"},{"title":"No id"}]}
            """)
        let results = VideoResults.videos(fromTool: json)
        #expect(results.map(\.title) == ["One", "Was live"])
        #expect(results.map(\.channel) == ["C", "U"])
        #expect(results[0].duration == 61)
        #expect(results[0].note == "1.5K views")
        #expect(VideoResults.videos(fromTool: JSON(nil)).isEmpty)
    }

    @Test func turnsSongsIntoResults() {
        var song = SongCandidate(id: "aaaaaaaaaaa", title: "Paper Lanterns", channel: "Mara Quill", album: "Garden Tapes", duration: 214, views: 1_200_000, isSong: true)
        song.artwork = URL(string: "https://lh3.googleusercontent.com/abc=w800-h800-l90-rj")
        let result = SearchResult(song)
        #expect(result.note == "Garden Tapes")
        #expect(result.link == .video(id: "aaaaaaaaaaa", list: nil, music: true))
        #expect(result.thumbnail?.absoluteString == "https://lh3.googleusercontent.com/abc=w400-h400-l90-rj")
        #expect(result.spoken == "Paper Lanterns. Mara Quill. 3 minutes, 34 seconds. Garden Tapes")
        #expect(SearchResult(id: "a", title: "T", channel: "", age: "Streamed 2 days ago").note == "Streamed 2 days ago")
        #expect(SearchResult(id: "a", title: "T", channel: "", views: 3, age: "Streamed 2 days ago").note == "3 views, streamed 2 days ago")
    }

    @Test func wordsViewsShortly() {
        let samples: [(Double, String)] = [(0, "No views yet"), (1, "1 view"), (999, "999 views"), (1_000, "1K views"), (1_950, "1.9K views"), (34_567, "34K views"),
                                           (999_999, "999K views"), (1_000_000, "1M views"), (2_300_000, "2.3M views"), (123_456_789, "123M views"),
                                           (1_200_000_000, "1.2B views"), (-5, "No views yet"), (.nan, "No views yet"), (.infinity, "999B views")]
        for (count, text) in samples { #expect(Wording.views(count) == text) }
    }

    @Test func saysLengthsAloud() {
        #expect(Wording.spoken(768) == "12 minutes, 48 seconds")
        #expect(Wording.spoken(3601) == "1 hour, 1 second")
        #expect(Wording.spoken(0) == "")
    }
}

@MainActor
struct SearchDeskTests {
    private struct Asked: Equatable, Sendable {
        var words: String
        var kind: SearchKind
    }

    private let asked = Collector<Asked>()
    private let model: AppModel
    private let finds = [SearchResult(id: "aaaaaaaaaaa", title: "Paper boats", channel: "Somebody", duration: 768, artwork: URL(string: "https://example.com/a.jpg")),
                         SearchResult(id: "bbbbbbbbbbb", title: "A long walk", channel: "Somebody Else")]

    init() {
        _ = Sandbox.folder
        let tools = HelperTools()
        // As if the tools were still arriving, so nothing waits for the setup window.
        tools.pretend(.installing, rows: [:], versions: [:])
        model = AppModel(tools: tools, history: HistoryStore(items: []), pretending: [])
        model.section = .video
        model.desk.find = { [asked, finds] words, kind in
            asked.add(Asked(words: words, kind: kind))
            if words == "nothing" { return [] }
            if words == "broken" { throw Problem(.removed, details: "Odd answer") }
            return finds
        }
    }

    private var page: SearchPage? { if case .search(let page) = model.desk.state { return page } else { return nil } }

    @Test func abandoningSetupForgetsThePendingAction() {
        model.tools.pretend(.missing, rows: [:], versions: [:])
        var ran = 0
        model.whenToolsAreReady { ran += 1 }
        #expect(model.showSetup && ran == 0)
        model.showSetup = false
        model.tools.pretend(.installing, rows: [:], versions: [:])
        model.setupFinished()
        #expect(ran == 0)
    }

    @Test func backgroundSetupContinuesExactlyOnce() {
        model.tools.pretend(.missing, rows: [:], versions: [:])
        var ran = 0
        model.whenToolsAreReady { ran += 1 }
        model.tools.pretend(.installing, rows: [:], versions: [:])
        model.setupFinished()
        model.setupFinished()
        #expect(!model.showSetup && ran == 1)
    }

    @Test func setupOnlyCountsTheMissingTools() {
        model.tools.pretend(.missing, rows: [.ytdlp: .init(total: 56, isDone: true), .deno: .init(total: 40), .ffmpeg: .init(total: 33)], versions: [:])
        #expect(model.tools.bytesToInstall == 73)
    }

    @Test func searchesForWords() async throws {
        model.submit("  paper   boats ")
        #expect(page?.isLooking == true)
        #expect(model.desk.text == "paper boats")
        #expect(await eventually { page?.phase == .found })
        #expect(page?.results == finds)
        #expect(model.desk.picked == "aaaaaaaaaaa")
        #expect(asked.values == [Asked(words: "paper boats", kind: .videos)])
        #expect(model.section == .video)
    }

    @Test func ignoresAnEmptyField() {
        model.submit("  \n ")
        #expect(model.desk.state == .empty)
        #expect(asked.values.isEmpty)
        #expect(model.toast == nil)
    }

    @Test func goesBackWithoutAskingAgain() async throws {
        model.submit("paper boats")
        #expect(await eventually { page?.phase == .found })
        let results = page
        model.open(finds[1])
        guard case .reading(let preview) = model.desk.state else { Issue.record("not reading"); return }
        // Everything the results already told is there at once.
        #expect(preview.title == "A long walk")
        #expect(preview.channel == "Somebody Else")
        #expect(preview.artwork == YouTubeArtwork.standard("bbbbbbbbbbb"))
        #expect(model.desk.text == "https://www.youtube.com/watch?v=bbbbbbbbbbb")
        model.goBack()
        #expect(page == results)
        #expect(model.desk.text == "paper boats")
        #expect(model.desk.link == nil)
        #expect(model.desk.picked == "bbbbbbbbbbb")

        // The way back stays when the video doesn't open, also after trying again.
        model.open(finds[0])
        #expect(await eventually { if case .failed = model.desk.state { return true } else { return false } })
        #expect(model.wayBack != nil)
        model.desk.retry()
        #expect(model.wayBack != nil)
        model.goBack()
        #expect(page == results)
        #expect(asked.values.count == 1)

        // From the results it goes to the empty stage, and the words stay in the field.
        model.goBack()
        #expect(model.desk.state == .empty)
        #expect(model.desk.text == "paper boats")
        #expect(model.wayBack == nil)
    }

    @Test func goesBackToTheSectionOfTheResults() async throws {
        model.submit("paper boats")
        #expect(await eventually { page?.phase == .found })
        model.open(finds[0])
        model.section = .audio
        model.goBack()
        #expect(model.section == .video)
        #expect(page?.kind == .videos)
        #expect(asked.values.count == 1)
    }

    @Test func forgetsTheResultsForAPastedLink() async throws {
        model.submit("paper boats")
        #expect(await eventually { page?.phase == .found })
        #expect(model.open(text: "https://youtu.be/ccccccccccc"))
        #expect(model.wayBack == nil)
        model.goBack()
        #expect(model.desk.state == .empty)
        #expect(model.desk.text == "")
    }

    @Test func looksForTheSameWordsInTheOtherSection() async throws {
        model.submit("paper boats")
        #expect(await eventually { page?.phase == .found })
        model.section = .audio
        #expect(page?.isLooking == true)
        #expect(page?.results.isEmpty == true)
        #expect(await eventually { page?.phase == .found })
        #expect(asked.values == [Asked(words: "paper boats", kind: .videos), Asked(words: "paper boats", kind: .songs)])
        model.section = .downloads
        model.section = .audio
        #expect(asked.values.count == 2)
    }

    @Test func searchesSongsFromTheSpotifySection() async throws {
        model.section = .spotify
        model.spotify.text = "paper boats"
        model.submit("paper boats")
        #expect(model.section == .audio)
        #expect(model.spotify.text == "")
        #expect(await eventually { page?.phase == .found })
        #expect(asked.values == [Asked(words: "paper boats", kind: .songs)])
    }

    @Test func explainsWhenNothingComesUp() async throws {
        model.submit("paper boats")
        #expect(await eventually { page?.phase == .found })
        let results = page
        model.submit("nothing")
        // The earlier results stay while it looks.
        #expect(page?.results == finds)
        #expect(await eventually { page?.phase == .failed(Problem(.nothingFound)) })
        #expect(page?.results.isEmpty == true)
        model.goBack()
        #expect(page == results)
        model.submit("broken")
        #expect(await eventually { page?.phase == .failed(Problem(.search, details: "Odd answer")) })
        model.desk.retry()
        #expect(page?.isLooking == true)
        #expect(page?.words == "broken")
    }

    @Test func pastingWordsDoesNotSearch() {
        #expect(!model.open(text: "paper boats"))
        #expect(model.toast?.isProblem == true)
        #expect(model.desk.state == .empty)
        #expect(asked.values.isEmpty)
    }

    // MARK: Downloading right away

    @Test func queuesAResultWithTheUsualChoices() throws {
        model.download(finds[0], asAudio: false)
        #expect(model.queue.items.count == 1)
        let request = try #require(model.queue.items.first?.request)
        #expect(request.page.absoluteString == "https://www.youtube.com/watch?v=aaaaaaaaaaa")
        #expect(request.title == "Paper boats")
        #expect(request.subtitle == "Somebody")
        #expect(request.duration == 768)
        #expect(model.isComing(finds[0], asAudio: false))
        #expect(!model.isComing(finds[0], asAudio: true))
        // Once is enough, but the sound of the same video is something else.
        model.download(finds[0], asAudio: false)
        #expect(model.queue.items.count == 1)
        model.download(finds[0], asAudio: true)
        #expect(model.queue.items.count == 2)
    }

    @Test func keepsTheUsualSizeWithoutReadingThePage() {
        let defaults = UserDefaults.standard
        let quality = defaults.integer(forKey: Pref.quality)
        guard case .video(let options) = UsualChoice.request(for: finds[0], asAudio: false).work else { Issue.record("not a video"); return }
        #expect(options.shortSide == (quality > 0 ? quality : nil))
        #expect(options.streamID == nil)
        var song = finds[0]
        song.album = "Garden Tapes"
        let request = UsualChoice.request(for: song, asAudio: true)
        guard case .audio(let sound) = request.work else { Issue.record("not audio"); return }
        #expect(sound.format != .ringtone)
        #expect(sound.clip == nil)
        #expect(request.album == "Garden Tapes")
        #expect(request.folder == Pref.folder(forMusic: true))
    }
}
