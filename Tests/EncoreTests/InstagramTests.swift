import Foundation
import Testing
@testable import Encore

struct InstagramLinkTests {
    @Test(arguments: [
        ("https://www.instagram.com/reel/Chunk8-jurw/?igsh=MWQ1ZGUxMzBkMA==", InstagramPost.Kind.reel, "Chunk8-jurw"),
        ("https://www.instagram.com/reels/Chunk8-jurw/", .reel, "Chunk8-jurw"),
        ("instagram.com/reel/Chunk8-jurw", .reel, "Chunk8-jurw"),
        ("look at instagram.com/reel/Chunk8-jurw!", .reel, "Chunk8-jurw"),
        ("https://www.instagram.com/harbour.light/reel/Chunk8-jurw/", .reel, "Chunk8-jurw"),
        ("https://www.instagram.com/p/BQ0eAlwhDrw/?utm_source=ig_web_copy_link&igsh=abc", .post, "BQ0eAlwhDrw"),
        // The address bar counts from 1 for every post that has just been opened.
        ("https://www.instagram.com/p/BQ0eAlwhDrw/?img_index=1", .post, "BQ0eAlwhDrw"),
        ("https://www.instagram.com/tv/BkfuX9UB-eK/", .post, "BkfuX9UB-eK"),
        ("https://instagr.am/p/BQ0eAlwhDrw/", .post, "BQ0eAlwhDrw"),
        ("http://instagram.com/p/9o6LshA7zy/embed/", .post, "9o6LshA7zy"),
    ])
    func readsReelsAndPosts(_ text: String, _ kind: InstagramPost.Kind, _ id: String) {
        #expect(LinkParser.first(in: text) == .instagram(InstagramPost(kind: kind, id: id)))
        #expect(LinkParser.first(in: text)?.url.absoluteString == "https://www.instagram.com/\(kind.rawValue)/\(id)/")
        #expect(Typed(text) == .link)
    }

    @Test func keepsTheVideoSomeoneWasLookingAt() {
        let link = LinkParser.first(in: "https://www.instagram.com/p/BQ0eAlwhDrw/?img_index=3&igsh=x")
        #expect(link == .instagram(InstagramPost(kind: .post, id: "BQ0eAlwhDrw", item: 3)))
        #expect(link?.url.absoluteString == "https://www.instagram.com/p/BQ0eAlwhDrw/?img_index=3")
        #expect(link?.shortName == "Instagram post")
        // Encore's own addresses mean the first one when they say so.
        let first = InstagramPost(kind: .post, id: "BQ0eAlwhDrw", item: 1)
        #expect(Link(page: first.page) == .instagram(first))
        #expect(first.whole.page.absoluteString == "https://www.instagram.com/p/BQ0eAlwhDrw/")
    }

    @Test(arguments: [
        "https://www.instagram.com/nasa/", "https://www.instagram.com/nasa/reels/", "https://www.instagram.com/stories/nasa/3570766765028588805/",
        "https://www.instagram.com/reels/audio/271328201351336/", "https://www.instagram.com/explore/tags/moon/", "https://www.instagram.com/reel/", "https://help.instagram.com/116024195217477",
    ])
    func saysWhatItCantUse(_ text: String) async throws {
        let link = try #require(LinkParser.first(in: text))
        #expect(link.isInstagram)
        do {
            // Nobody has to ask Instagram to know this.
            _ = try await Reader(tools: .imaginary, settings: EngineSettings()).read(link)
            Issue.record("\(text) can't be read")
        } catch let problem as Problem {
            #expect(problem.kind == .notAPost && problem.site == .instagram)
            #expect(!problem.canRetry)
        }
    }

    @Test func leavesOtherSitesAlone() {
        for text in ["https://notinstagram.com/reel/Chunk8-jurw/", "https://instagram.com.example.org/p/BQ0eAlwhDrw/", "https://vimeo.com/76979871"] {
            #expect(LinkParser.first(in: text)?.isInstagram == false)
        }
    }

    @Test func followsShareLinks() throws {
        let share = "https://www.instagram.com/share/reel/BAexample1"
        #expect(LinkParser.first(in: share) == .instagramShare(URL(string: share)!))
        func arrived(_ place: String, _ page: String = "") throws -> InstagramPost? { InstagramPost(arrivedAt: try #require(URL(string: place)), page: page) }
        let reel = InstagramPost(kind: .reel, id: "Chunk8-jurw")
        #expect(try arrived("https://www.instagram.com/reel/Chunk8-jurw/?igsh=abc") == reel)
        #expect(try arrived("https://www.instagram.com/accounts/login/?next=https%3A%2F%2Fwww.instagram.com%2Freel%2FChunk8-jurw%2F%3Figsh%3Dabc") == reel)
        #expect(try arrived("https://www.instagram.com/accounts/login/?next=%2Freel%2FChunk8-jurw%2F") == reel)
        #expect(try arrived(share, #"<meta property="og:url" content="https://www.instagram.com/harbour.light/reel/Chunk8-jurw/" />"#) == reel)
        #expect(try arrived(share, "<html>Page not found</html>") == nil)
    }
}

/// Answers as yt-dlp 2026.12.12 gives them, with made-up names and addresses.
struct InstagramAnswerTests {
    private let reel = InstagramPost(kind: .reel, id: "DabcdEFG123"), post = InstagramPost(kind: .post, id: "CabcdEFG456")

    private func file(_ name: String) -> URL { URL(string: "https://cdn.example.com/\(name).mp4")! }

    private func facts(_ width: Int, _ height: Int, _ seconds: Double, _ bytes: Int64, sound: String? = "aac") -> MediaKit.Facts {
        var facts = MediaKit.Facts()
        (facts.width, facts.height, facts.duration, facts.bytes, facts.kbps) = (width, height, seconds, bytes, Double(bytes) / seconds / 125)
        (facts.pictureCodec, facts.soundCodec, facts.fps) = ("h264", sound, 29.97)
        return facts
    }

    private func read(_ name: String, _ post: InstagramPost, _ facts: [URL: MediaKit.Facts]) throws -> ProbeResult {
        let whole = InstagramAnswer(try Fixture.json(name), post: post).completed(with: facts)
        // It has to survive being saved.
        let saved = try JSON(data: JSONSerialization.data(withJSONObject: whole))
        return try #require(InstagramReader.result(saved, post))
    }

    private func reelInfo() throws -> MediaInfo {
        guard case .media(let info) = try read("instagram-reel", reel, [file("reel"): facts(720, 1280, 40, 9_600_000)]) else { throw Problem(.unsupported) }
        return info
    }

    @Test func looksIntoEachFileOnce() throws {
        #expect(InstagramAnswer(try Fixture.json("instagram-reel"), post: reel).files.map(\.address) == [file("reel")])
        let answer = InstagramAnswer(try Fixture.json("instagram-post"), post: post)
        #expect(answer.files.map(\.address) == [file("two"), file("four")])
        #expect(answer.pieces.map(\.item) == [2, 4])
        #expect(answer.files.first?.agent?.contains("Chrome") == true)
    }

    @Test func fillsInWhatInstagramLeavesOut() throws {
        let info = try reelInfo()
        #expect(info.title == "Floating home before dark 🎈")
        #expect(info.channel == "@harbour.light")
        #expect(info.artist == "Harbour Light")
        #expect(info.caption?.hasSuffix("Music by Mara Quill") == true)
        #expect(info.duration == 40)
        #expect(info.page == reel.page)
        #expect(!info.isSilent && !info.isYouTube && info.siblings == 1)
        #expect(info.artwork?.lastPathComponent == "reel-1080.jpg")
        #expect(abs((info.ratio ?? 0) - 0.5625) < 0.001)
        // The film is listed three times, and it's one.
        #expect(info.streams.filter { $0.id == "1" || $0.id == "2" || $0.id == "3" }.count == 1)
        #expect(info.streams.allSatisfy { !$0.hasPicture || $0.fps == 29.97 })
    }

    @Test func offersWhatPlaysEverywhereWhereItCan() throws {
        let info = try reelInfo(), rows = info.qualities
        #expect(rows.map(\.name) == ["1080p", "720p", "540p"])
        #expect(rows.map(\.hasMacCodec) == [false, true, false])
        // The finished film for 720p, although the separate pictures come in that size too.
        #expect(rows[1].bytes == 9_600_000)
        #expect(info.needsConversion(1080) && !info.needsConversion(720))
        var options = VideoOptions()
        options.shortSide = 720
        #expect(info.stream(for: options)?.id == "1")
        options.shortSide = 1080
        #expect(info.stream(for: options)?.id == "dash-24v")
        // 1800 kbit/s of picture and 64 of sound, for 40 seconds.
        #expect(rows[0].bytes == 9_320_000)
        #expect((info.savedBytes(of: rows[0]) ?? 0) > (rows[0].bytes ?? 0))
        #expect(info.savedBytes(of: rows[1]) == rows[1].bytes)
        #expect(info.size(as: .m4a, bitrate: 320, clip: ClipRange(start: 0, end: 30)) == 320_000)
    }

    @Test func suitsTheChoicesToTheSite() throws {
        let info = try reelInfo()
        var options = VideoOptions()
        options.container = .webm
        options.shortSide = 1080
        options.clip = ClipRange(start: 1, end: 5)
        options.isQuick = true
        options.skipSponsors = true
        let suited = info.suited(options)
        #expect(suited.container == .mp4 && suited.convertForApple && !suited.skipSponsors)
        // Copied, the part would keep the format few apps open.
        #expect(suited.isQuick == nil)
        options.shortSide = 720
        #expect(info.suited(options).isQuick == true)
        var other = info
        other.page = URL(string: "https://vimeo.com/76979871")!
        #expect(other.suited(options) == options)
    }

    @Test func copiesOnlyWhatPlaysEverywhere() throws {
        let info = try reelInfo()
        #expect(!info.canStayAsItIs(1080) && info.canStayAsItIs(720))
        var other = info
        other.page = URL(string: "https://vimeo.com/76979871")!
        #expect(other.canStayAsItIs(1080))
    }

    @Test func canBeWatchedBeforeItsSaved() throws {
        guard case .film(let address, _)? = try reelInfo().previews.first else { Issue.record("no preview"); return }
        #expect(address == file("reel"))
    }

    @Test func listsTheVideosOfAPost() throws {
        let facts = [file("two"): facts(720, 900, 12, 3_000_000, sound: nil), file("four"): facts(720, 900, 31, 8_000_000)]
        guard case .playlist(let list) = try read("instagram-post", post, facts) else { Issue.record("not a list"); return }
        #expect(list.title == "Three evenings by the sea")
        #expect(list.entries.map(\.page.absoluteString) == ["https://www.instagram.com/p/CabcdEFG456/?img_index=2", "https://www.instagram.com/p/CabcdEFG456/?img_index=4"])
        #expect(list.entries.map(\.duration) == [12, 31])
        #expect(list.entries.map { $0.media?.isSilent } == [true, false])
        #expect(list.entries.allSatisfy { $0.media?.siblings == 2 })
        // A link to the second video of a post opens that one, and a link to one of its pictures opens the list.
        guard case .media(let one) = try read("instagram-post", InstagramPost(kind: .post, id: "CabcdEFG456", item: 4), facts) else { Issue.record("not one video"); return }
        #expect(one.id == "Cvideo00004")
        guard case .playlist = try read("instagram-post", InstagramPost(kind: .post, id: "CabcdEFG456", item: 3), facts) else { Issue.record("a picture isn't a video"); return }
    }

    @Test func worksWithoutALookIntoTheFiles() throws {
        guard case .media(let info) = try read("instagram-reel", reel, [:]) else { Issue.record("no video"); return }
        #expect(info.duration == nil)
        #expect(info.qualities.map(\.name) == ["1080p", "720p", "540p"])
        #expect(info.qualities.allSatisfy { $0.bytes == nil })
    }

    @Test func noticesPostsWithoutVideo() throws {
        let json = try JSON(text: #"{"_type":"playlist","id":"x","entries":[{"id":"a","formats":[]},{"id":"b","formats":[]}]}"#)
        #expect(InstagramAnswer(json, post: post).pieces.isEmpty)
        #expect(InstagramAnswer(try JSON(text: #"{"id":"x","formats":[]}"#), post: post).pieces.isEmpty)
    }

    // MARK: Layout

    @Test func fillsTheRowWithAFewVideos() {
        let upright: CGFloat = 0.5625, window = CGSize(width: 1000, height: 676), small = CGSize(width: 740, height: 517)
        let four = PostTiles(count: 4, shape: upright, in: window), twelve = PostTiles(count: 12, shape: upright, in: window)
        #expect(four.columns == 4 && four.width == 222)
        #expect(twelve.columns == 5 && twelve.width == 174)
        // Two of them don't become posters.
        let two = PostTiles(count: 2, shape: upright, in: window)
        #expect(two.columns == 2 && two.width == 300)
        let tight = PostTiles(count: 4, shape: upright, in: small)
        #expect(tight.columns == 3 && tight.width == 214)
    }

    @Test func leavesRoomForTheChoices() {
        let small = CGSize(width: 740, height: 517), window = CGSize(width: 1000, height: 676)
        #expect(ReelRoom.width(in: small, shape: 1, isSound: true) < 220)
        #expect(ReelRoom.width(in: window, shape: 1, isSound: true) == 270)
        let high = ReelRoom.width(in: small, shape: 0.5625, isSound: false) / 0.5625
        #expect(high < small.height)
    }

    // MARK: Titles

    @Test(arguments: [
        ("Warning: Objects in the sky may appear closer tonight 🌕 \nThe final full moon", "Warning: Objects in the sky may appear closer tonight 🌕"),
        ("We spotted Santa in low Earth orbit during yesterday's spacewalk.  We figured he was making his rounds and waved.", "We spotted Santa in low Earth orbit during yesterday's spacewalk"),
        ("worth the wait ❄️\n\n#InTheMoment", "worth the wait ❄️"),
        ("the floor is lava: extreme edition 🛹\u{2063}\n\u{2063}\nVideo by @someone", "the floor is lava: extreme edition 🛹"),
        (".\n.\n#fun #travel\n@someone\nThe actual caption #sea", "The actual caption"),
        ("@someone makes this look easy", "@someone makes this look easy"),
        ("Ready for some oddities?", "Ready for some oddities?"),
        ("Wait for it...", "Wait for it..."),
        ("👨‍👩‍👧 at the beach", "👨‍👩‍👧 at the beach"),
        ("", "Reel by harbour.light"),
        ("#one #two", "Reel by harbour.light"),
        ("🔥🔥🔥", "Reel by harbour.light"),
    ])
    func namesAPostByItsFirstWords(_ caption: String, _ title: String) {
        #expect(InstagramAnswer.title(of: caption, by: "harbour.light", isReel: true) == title)
    }

    @Test func keepsTitlesShort() {
        let long = "one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen"
        let title = InstagramAnswer.title(of: long, by: nil, isReel: true)
        #expect(title == "one two three four five six seven eight nine ten eleven twelve thirteen…")
        #expect(InstagramAnswer.title(of: String(repeating: "夜", count: 200), by: nil, isReel: true).count == 81)
        #expect(InstagramAnswer.title(of: nil, by: nil, isReel: false) == "Video from Instagram")
    }

    @Test func showsTheRestOfTheCaptionOnce() {
        let caption = "Floating home before dark. We left at six.\n\u{2063}\nMusic by Mara Quill"
        #expect(InstagramAnswer.rest(of: caption, after: "Floating home before dark") == "We left at six. Music by Mara Quill")
        #expect(InstagramAnswer.rest(of: "Short and sweet", after: "Short and sweet") == "")
        #expect(InstagramAnswer.rest(of: "one two three four", after: "one two…") == "one two three four")
    }
}

struct InstagramDownloadTests {
    private let part = InstagramPost(kind: .post, id: "CabcdEFG456", item: 4).page

    private func value(after flag: String, in list: [String]) -> String? {
        list.firstIndex(of: flag).flatMap { list.indices.contains($0 + 1) ? list[$0 + 1] : nil }
    }

    private func download(_ page: URL, _ settings: EngineSettings = EngineSettings()) -> [String] {
        EngineArguments.download(page, info: nil, selection: [], staging: URL(filePath: "/tmp/x"), tools: .imaginary, settings: settings, fast: true)
    }

    /// Read again, a post would hand out all of its videos.
    @Test func asksForOneVideoOfAPost() {
        #expect(value(after: "--playlist-items", in: download(part)) == "4")
        #expect(!download(InstagramPost(kind: .reel, id: "DabcdEFG123").page).contains("--playlist-items"))
        #expect(!download(URL(string: "https://example.com/?img_index=4")!).contains("--playlist-items"))
    }

    @Test func keepsTheTwoSignInsApart() {
        let youTube = URL(string: "https://www.youtube.com/watch?v=dQw4w9WgXcQ")!, settings = EngineSettings(cookies: .off, instagramCookies: .firefox)
        #expect(value(after: "--cookies-from-browser", in: download(part, settings)) == "firefox")
        #expect(!download(youTube, settings).contains("--cookies-from-browser"))
        let other = EngineSettings(cookies: .chrome)
        #expect(!download(part, other).contains("--cookies-from-browser"))
        #expect(value(after: "--cookies-from-browser", in: EngineArguments.probe(youTube, tools: .imaginary, settings: other, wholePlaylist: false)) == "chrome")
    }

    @Test func takesFilmsWithoutSound() {
        var options = VideoOptions()
        options.shortSide = 1080
        #expect(value(after: "-f", in: EngineArguments.video(options, isYouTube: false))?.hasSuffix("/bv*+ba/b/bv*") == true)
        #expect(value(after: "-f", in: EngineArguments.video(options, isYouTube: true))?.hasSuffix("/bv*+ba/b") == true)
        options.clip = ClipRange(start: 1, end: 2)
        #expect(value(after: "-f", in: EngineArguments.video(options, isYouTube: false))?.hasSuffix("/b/bv*") == true)
    }

    @Test func convertsForEveryone() {
        var facts = MediaKit.Facts()
        (facts.kbps, facts.coverIndex) = (2000, 1)
        let list = MediaKit.sharingArguments(URL(filePath: "/tmp/in.mp4"), URL(filePath: "/tmp/out.mp4"), facts)
        #expect(list.contains("libx264") && list.contains("6000k") && list.contains("0:v:1"))
        #expect(list.last == "/tmp/out.mp4")
        facts.kbps = 300
        #expect(MediaKit.sharingArguments(URL(filePath: "/tmp/in.mp4"), URL(filePath: "/tmp/out.mp4"), facts).contains("2500k"))
    }

    @MainActor @Test func putsSeveralVideosIntoAFolder() throws {
        _ = Sandbox.folder
        func media(_ item: Int, silent: Bool) -> MediaInfo {
            var info = MediaInfo(id: "v\(item)", page: InstagramPost(kind: .post, id: "CabcdEFG456", item: item).page, title: "Three evenings: by the sea", channel: "@harbour.light", duration: 12, isYouTube: false)
            info.artist = "Harbour Light"
            info.isSilent = silent
            return info
        }
        let videos = [media(1, silent: false), media(2, silent: true), media(4, silent: false)]
        let post = PlaylistInfo(id: "x", page: InstagramPost(kind: .post, id: "CabcdEFG456").page, title: "Three evenings: by the sea", channel: "@harbour.light",
                                entries: videos.map { PlaylistEntry(id: $0.id, page: $0.page, title: $0.title, channel: $0.channel, duration: $0.duration, media: $0) })
        let all = UsualChoice.requests(for: post, asAudio: false)
        #expect(all.count == 3)
        #expect(all.map(\.position) == [1, 2, 3])
        #expect(all.allSatisfy { $0.folder.lastPathComponent == "Three evenings - by the sea [CabcdEFG456]" && $0.numbersFile && !$0.isYouTube && $0.site == .instagram })
        #expect(Set(all.compactMap(\.group?.id)).count == 1)
        guard case .video(let options) = all[0].work else { Issue.record("not a video"); return }
        #expect(options.convertForApple && options.container == .mp4)
        // Nothing to hear in the second one.
        let sounds = UsualChoice.requests(for: post, asAudio: true)
        #expect(sounds.map(\.page) == [videos[0].page, videos[2].page])
        #expect(sounds[0].subtitle == "Harbour Light" && sounds[0].album == post.title)
        // One alone needs no folder.
        let one = UsualChoice.requests(for: post, picked: ["v4"], asAudio: false)
        #expect(one.count == 1 && one[0].group == nil && !one[0].numbersFile)
        #expect(one[0].folder == Pref.folder(forMusic: false))
    }
}
