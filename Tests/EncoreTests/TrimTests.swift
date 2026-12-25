import AVFoundation
import Foundation
import Testing
@testable import Encore

struct TrimPlanTests {
    private func plan(_ start: Double, _ end: Double, of duration: Double = 100) -> TrimPlan { TrimPlan(duration: duration, start: start, end: end) }

    @Test func startsWithTheWholeVideo() {
        var plan = TrimPlan(duration: 60)
        #expect(plan.isWhole)
        #expect(plan.ranges == [ClipRange(start: 0, end: 60)])
        plan.setStart(10, of: plan.activeID)
        #expect(!plan.isWhole)
        plan.reset()
        #expect(plan.isWhole)
        #expect(TrimPlan(duration: 30, start: 25, end: 90).ranges == [ClipRange(start: 25, end: 30)])
        #expect(TrimPlan(duration: 30, start: 40).active.length >= TrimPlan.shortest - 0.0001)
    }

    @Test func handlesStopAtEachOther() {
        var plan = plan(20, 40)
        plan.setStart(70, of: plan.activeID)
        #expect(abs(plan.active.start - 39.8) < 0.001)
        plan.setStart(-5, of: plan.activeID)
        #expect(plan.active.start == 0)
        plan.setEnd(500, of: plan.activeID)
        #expect(plan.active.end == 100)
        plan.setStart(50, of: plan.activeID)
        plan.setEnd(10, of: plan.activeID)
        #expect(abs(plan.active.end - 50.2) < 0.001)
    }

    /// "Start here" behind the end takes the part along, with its length.
    @Test func buttonsCarryThePart() {
        var plan = plan(20, 30)
        plan.setStart(60, of: plan.activeID, carrying: true)
        #expect(plan.active.range == ClipRange(start: 60, end: 70))
        plan.setEnd(40, of: plan.activeID, carrying: true)
        #expect(plan.active.range == ClipRange(start: 30, end: 40))
        plan.setStart(95, of: plan.activeID, carrying: true)
        #expect(plan.active.range == ClipRange(start: 95, end: 100))
        plan.setEnd(3, of: plan.activeID, carrying: true)
        #expect(plan.active.range == ClipRange(start: 0, end: 3))
    }

    @Test func splitsAndAdds() {
        var plan = TrimPlan(duration: 100)
        #expect(plan.cut(at: 0) == .nothing)
        #expect(plan.makeCut(at: 40) == .split(plan.parts[0].id))
        plan.makeCut(at: 60)
        #expect(plan.ranges == [ClipRange(start: 0, end: 40), ClipRange(start: 40, end: 60), ClipRange(start: 60, end: 100)])
        // The middle goes, the rest stays.
        plan.remove(plan.parts[1].id)
        #expect(plan.ranges == [ClipRange(start: 0, end: 40), ClipRange(start: 60, end: 100)])
        #expect(plan.total == 80)
        // In the gap there's room for a new part of ten seconds.
        #expect(plan.cut(at: 45) == .add(ClipRange(start: 45, end: 55)))
        #expect(plan.cut(at: 58) == .add(ClipRange(start: 50, end: 60)))
        plan.makeCut(at: 45)
        #expect(plan.active.range == ClipRange(start: 45, end: 55))
        #expect(plan.parts.map(\.start) == [0, 45, 60])
    }

    @Test func neighboursKeepTheirPlace() {
        var plan = plan(10, 20)
        plan.add(ClipRange(start: 40, end: 50))
        let first = plan.parts[0].id, second = plan.parts[1].id
        plan.setEnd(60, of: first)
        #expect(plan.parts[0].end == 40)
        plan.setStart(5, of: second)
        #expect(plan.parts[1].start == 40)
        plan.move(second, to: 97)
        #expect(plan.parts[1].range == ClipRange(start: 90, end: 100))
        plan.move(second, to: 0)
        #expect(plan.parts[1].range == ClipRange(start: 40, end: 50))
        #expect(plan.activeID == second)
        plan.remove(first)
        plan.remove(second)
        #expect(plan.parts.count == 1)
    }

    @Test func chosenStretchesMakeRoom() {
        var plan = plan(10, 30)
        plan.add(ClipRange(start: 25, end: 50), name: "Two")
        #expect(plan.ranges == [ClipRange(start: 10, end: 25), ClipRange(start: 25, end: 50)])
        #expect(plan.active.name == "Two")
        // Whatever lies under the new one goes.
        plan.choose(ClipRange(start: 0, end: 90))
        #expect(plan.ranges == [ClipRange(start: 0, end: 90)])
        // The untouched whole video counts as nothing picked yet.
        plan.reset()
        plan.add(ClipRange(start: 5, end: 9), name: "One")
        #expect(plan.ranges == [ClipRange(start: 5, end: 9)])
        plan.setEnd(8, of: plan.activeID)
        #expect(plan.active.name == nil)
        plan.replace(with: [(ClipRange(start: 0, end: 50), "A"), (ClipRange(start: 50, end: 130), "B"), (ClipRange(start: 200, end: 300), "C")])
        #expect(plan.parts.map(\.name) == ["A", "B"])
        #expect(plan.parts.last?.end == 100)
        #expect(plan.active.name == "A")
    }

    /// Whatever people do, parts stay in order, inside the video, and apart from each other.
    @Test func staysInOrder() {
        var random = SystemRandomNumberGenerator()
        for _ in 0..<200 {
            var plan = TrimPlan(duration: Double.random(in: 1...4000, using: &random))
            for _ in 0..<40 {
                let moment = Double.random(in: -10...(plan.duration + 10), using: &random), id = plan.parts.randomElement(using: &random)!.id
                switch Int.random(in: 0..<8, using: &random) {
                case 0: plan.setStart(moment, of: id, carrying: true)
                case 1: plan.setEnd(moment, of: id, carrying: true)
                case 2: plan.setStart(moment, of: id)
                case 3: plan.setEnd(moment, of: id)
                case 4: plan.move(id, to: moment)
                case 5: plan.makeCut(at: moment)
                case 6: plan.remove(id)
                default: plan.add(ClipRange(start: moment, end: moment + Double.random(in: 0...300, using: &random)))
                }
                #expect(!plan.parts.isEmpty && plan.parts.contains { $0.id == plan.activeID })
                #expect(Set(plan.parts.map(\.id)).count == plan.parts.count)
                var last = -0.0001
                for part in plan.parts {
                    #expect(part.start >= last - 0.0001 && part.length >= TrimPlan.shortest - 0.0001 && part.end <= plan.duration + 0.0001, "\(plan)")
                    last = part.end
                }
            }
        }
    }
}

struct TimelineTests {
    @Test func goesCloserAroundTheMouse() {
        var span = TimelineSpan(duration: 600)
        #expect(span.isWhole)
        span.zoom(2, around: 300)
        #expect(span.start == 150 && span.end == 450)
        #expect(span.place(of: 300) == 0.5)
        span.zoom(1000, around: 300)
        #expect(abs(span.length - TimelineSpan.closest) < 0.001 && span.isClosest)
        span.pan(1000)
        #expect(span.end == 600)
        span.zoom(0.0001, around: 0)
        #expect(span.isWhole)
        // A very short video can't be closer than whole.
        #expect(TimelineSpan(duration: 2).isClosest)
    }

    @Test func bringsPartsIntoView() {
        var span = TimelineSpan(duration: 3600)
        span.reveal(ClipRange(start: 1000, end: 1030))
        #expect(span.start < 1000 && span.end > 1030)
        #expect(abs(30 / span.length - 0.4) < 0.01)
        let before = span
        span.reveal(ClipRange(start: 1005, end: 1025))
        #expect(span == before)
        span.reveal(ClipRange(start: 10, end: 40))
        #expect(span.start <= 10 && span.end >= 40)
        span.follow(2000)
        #expect(span.start <= 2000 && span.end >= 2000)
    }

    @Test func writesRoundTimes() {
        #expect(TimelineSpan(duration: 768).marks(width: 900) == [0, 120, 240, 360, 480, 600, 720])
        var close = TimelineSpan(duration: 768)
        close.zoom(100, around: 100)
        let marks = close.marks(width: 900)
        #expect(marks.count > 5 && marks[1] - marks[0] == 0.5 || marks[1] - marks[0] == 1)
        #expect(marks.allSatisfy { $0 >= close.start && $0 <= close.end })
        #expect(TimelineSpan(duration: 40 * 3600).marks(width: 700).count > 1)
    }

    @Test func findsWhatIsUnderTheMouse() {
        var plan = TrimPlan(duration: 100, start: 20, end: 40)
        let lane = TimelineLane(span: TimelineSpan(duration: 100), width: 1028), film = lane.size.above + 20
        #expect(lane.x(0) == 14 && lane.x(100) == 1014)
        #expect(abs(lane.seconds(lane.x(37.5)) - 37.5) < 0.001)
        func grip(_ x: CGFloat, _ y: CGFloat) -> FilmTimeline.Grip { FilmTimeline.grip(at: CGPoint(x: x, y: y), plan: plan, lane: lane) }
        let first = plan.activeID
        #expect(grip(lane.x(20) - 5, film) == .start(first))
        #expect(grip(lane.x(40) + 5, film) == .end(first))
        #expect(grip(lane.x(30), film) == .playhead)
        #expect(grip(lane.x(80), film) == .playhead)
        #expect(grip(lane.x(30), 10) == .part(first, lane.seconds(lane.x(30)) - 20))
        // Two parts that touch: the one being worked on wins.
        plan.add(ClipRange(start: 40, end: 60))
        #expect(grip(lane.x(40) - 1, film) == .start(plan.activeID))
        plan.select(first)
        #expect(grip(lane.x(40) + 1, film) == .end(first))
        #expect(FilmTimeline.grip(at: CGPoint(x: 500, y: 10), plan: TrimPlan(duration: 100), lane: lane) == .playhead)
    }

    /// Nothing black around the preview in the window as it first opens, and no window that doesn't add up.
    @Test func sharesTheWindowOut() {
        let usual = TrimRoom(in: CGSize(width: 956, height: 664), ratio: 16.0 / 9)
        #expect(abs(usual.stage - usual.stageWithoutBars(956)) < 0.5)
        #expect(usual.film == .large && usual.side == 324 && !usual.hasOneRow)
        for size in [CGSize(width: 676, height: 530), CGSize(width: 956, height: 664), CGSize(width: 1156, height: 744), CGSize(width: 1636, height: 899), CGSize(width: 2276, height: 1200)] {
            for ratio: CGFloat in [0.5625, 1, 16.0 / 9, 2.4] {
                let room = TrimRoom(in: size, ratio: ratio), what: Comment = "\(size), \(ratio): \(room)"
                #expect(abs(room.columns + TrimRoom.below + room.film.height - size.height) < 0.5, what)
                #expect(room.columns >= 344, what)
                #expect(room.stage + 43 + TrimRoom.buttons(inOneRow: room.hasOneRow) <= room.columns + 0.5, what)
                #expect(size.width - TrimRoom.gap - room.side >= 332, what)
            }
        }
    }
}

private extension TrimRoom {
    func stageWithoutBars(_ width: CGFloat) -> CGFloat { (width - side - Self.gap) * 9 / 16 }
}

struct TrimReadingTests {
    @Test func readsTheMomentInALink() {
        func moment(_ text: String) -> [Double?]? { LinkParser.moment(in: text).map { [$0.start, $0.end] } }
        #expect(moment("https://youtu.be/dQw4w9WgXcQ?t=65") == [65, nil])
        #expect(moment("https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=1m5s") == [65, nil])
        #expect(moment("Look: https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=1h2m3s now") == [3723, nil])
        #expect(moment("youtube.com/watch?v=dQw4w9WgXcQ#t=90s") == [90, nil])
        #expect(moment("https://www.youtube.com/embed/dQw4w9WgXcQ?start=10&end=25") == [10, 25])
        #expect(moment("https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=0s") == nil)
        #expect(moment("https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=soon") == nil)
        #expect(moment("https://www.youtube.com/watch?v=dQw4w9WgXcQ") == nil)
        #expect(moment("no link") == nil)
    }

    @Test func readsStoryboards() throws {
        let json = try JSON(text: """
            {"format_id":"sb1","ext":"mhtml","protocol":"mhtml","width":160,"height":90,"rows":5,"columns":5,"fps":0.1,"vcodec":"none","acodec":"none",
             "fragments":[{"url":"https://i.ytimg.com/a.jpg","duration":250},{"url":"https://i.ytimg.com/b.jpg","duration":250},{"url":"https://i.ytimg.com/c.jpg","duration":100}]}
            """)
        let board = try #require(Storyboard(json: json))
        #expect(board.count == 60 && board.interval == 10 && board.sheets.count == 3)
        #expect(board.place(of: board.number(at: 0)) == .init(sheet: 0, column: 0, row: 0))
        #expect(board.place(of: board.number(at: 379)) == .init(sheet: 1, column: 2, row: 2))
        #expect(board.number(at: 9999) == 59)
        #expect(Storyboard(json: try JSON(text: #"{"protocol":"https","width":160,"height":90}"#)) == nil)
        var small = board, large = board
        (small.width, small.sheets) = (48, [board.sheets[0]])
        large.width = 320
        #expect(Storyboard.quickest(of: [large, board, small]) == small)
        #expect(Storyboard.fitting([large, board, small]) == board)
    }

    @Test func findsHighlights() {
        // It starts high and falls, as nearly all do. Then two hills.
        let values = (0..<100).map { index -> Double in
            let place = Double(index)
            return max(exp(-place / 4), 0.2, exp(-pow((place - 60) / 3, 2)) * 0.95, exp(-pow((place - 30) / 2, 2)) * 0.6)
        }
        let heat = values.enumerated().map { HeatSpot(start: Double($0.offset) * 6, end: Double($0.offset + 1) * 6, value: $0.element) }
        let found = Highlights.find(in: heat)
        #expect(found.count == 2)
        #expect(found[0].start < 361 && found[0].end > 361 && found[0].length <= 60)
        #expect(found[1].start < 181 && found[1].end > 181)
        // One hill in a video of 45 seconds. A highlight is longer than its top, so there's room for only one.
        let short = (0..<100).map { index -> HeatSpot in
            let place = Double(index), start: Double = 1 - place / 6, hill: Double = 1 - abs(place - 40) / 12
            return HeatSpot(start: place * 0.45, end: (place + 1) * 0.45, value: max(0.15, start, hill))
        }
        #expect(Highlights.find(in: short).count == 1)
        #expect(Highlights.find(in: short).first.map { $0.start < 18 && $0.end > 18 && $0.length >= 8 } == true)
        #expect(Highlights.find(in: []).isEmpty)
        #expect(Highlights.find(in: (0..<100).map { HeatSpot(start: Double($0), end: Double($0 + 1), value: 0.5) }).isEmpty)
        // Falling all the way means nobody goes back.
        #expect(Highlights.find(in: (0..<100).map { HeatSpot(start: Double($0), end: Double($0 + 1), value: 1 - Double($0) / 100) }).isEmpty)
    }

    @Test func readsWords() {
        let lines = Words.read(Data("""
            {"events":[{"tStartMs":0,"dDurationMs":9000,"id":1,"wpWinPosId":1},
             {"tStartMs":1200,"dDurationMs":4000,"segs":[{"utf8":"good"},{"utf8":" evening","tOffsetMs":300}]},
             {"tStartMs":3000,"dDurationMs":100,"aAppend":1,"segs":[{"utf8":"\\n"}]},
             {"tStartMs":3100,"dDurationMs":2500,"segs":[{"utf8":"one more\\nsong"}]}]}
            """.utf8))
        #expect(lines.map(\.text) == ["good evening", "one more song"])
        #expect(lines[0].start == 1.2 && lines[0].end == 3.1 && lines[1].end == 5.6)
        let web = Words.read(Data("WEBVTT\r\nKind: captions\r\n\r\n1\r\n00:00:01.000 --> 00:00:04.000 align:start\r\n<c>Good</c> &amp; warm\r\n\r\n00:04.000 --> 00:06.500\r\nGood &amp; warm\r\n\r\n00:07.000 --> 00:09.000\r\nBye\r\n".utf8))
        #expect(web.map(\.text) == ["Good & warm", "Bye"])
        #expect(web[0].start == 1 && web[0].end == 6.5)
        #expect(Words.read(Data("<html>no</html>".utf8)).isEmpty)
    }

    @Test func picksTheWordsThatAreSpoken() throws {
        func pick(_ text: String, _ languages: [String] = ["en-CA"]) throws -> WordsSource? { WordsSource(json: try JSON(text: text), liking: languages) }
        func track(_ name: String) -> String { #"[{"ext":"srv1","url":"https://x/\#(name).srv1"},{"ext":"json3","url":"https://x/\#(name)"}]"# }
        let heard = #""automatic_captions":{"en":\#(track("a-en")),"en-orig":\#(track("a-orig")),"fr":\#(track("a-fr"))}"#
        #expect(try pick("{\(heard)}")?.address.lastPathComponent == "a-orig")
        // Someone wrote them down properly.
        #expect(try pick("{\(heard),\"subtitles\":{\"en-GB\":\(track("w-en")),\"live_chat\":[]}}")?.address.lastPathComponent == "w-en")
        // Translations into another language come after what's really said.
        #expect(try pick("{\(heard),\"subtitles\":{\"fr\":\(track("w-fr"))}}")?.address.lastPathComponent == "a-orig")
        #expect(try pick("{\"subtitles\":{\"de\":\(track("w-de")),\"en\":\(track("w-en"))}}")?.address.lastPathComponent == "w-en")
        #expect(try pick(#"{"subtitles":{"en":[{"ext":"vtt","url":"https://x/list.m3u8","protocol":"m3u8_native"}]}}"#) == nil)
        #expect(try pick("{}") == nil)
    }

    @Test func findsWaysToPreview() throws {
        let json = try JSON(text: """
            {"formats":[
             {"format_id":"sb0","protocol":"mhtml","url":"https://x/sb"},
             {"format_id":"140","ext":"m4a","protocol":"http_dash_segments","url":"https://x/140","filesize":5000,"vcodec":"none","acodec":"mp4a.40.2","abr":129,"language_preference":10,"fragments":[{"url":"https://x/140&range=0-9"}]},
             {"format_id":"140-dub","ext":"m4a","protocol":"http_dash_segments","url":"https://x/dub","filesize":5000,"vcodec":"none","acodec":"mp4a.40.2","abr":129,"language_preference":-1,"fragments":[{"url":"https://x/dub&range=0-9"}]},
             {"format_id":"137","ext":"mp4","protocol":"http_dash_segments","url":"https://x/137","filesize":90000,"vcodec":"avc1.640028","acodec":"none","width":1920,"height":1080,"fragments":[{"url":"https://x/137&range=0-9"}]},
             {"format_id":"136","ext":"mp4","protocol":"http_dash_segments","url":"https://x/136","filesize":50000,"vcodec":"avc1.4d401f","acodec":"none","width":1280,"height":720,"fps":30,"http_headers":{"User-Agent":"Tester"},"fragments":[{"url":"https://x/136&range=0-9"}]},
             {"format_id":"96","ext":"mp4","protocol":"m3u8_native","url":"https://x/96.m3u8","manifest_url":"https://x/main.m3u8","vcodec":"avc1.640028","acodec":"mp4a.40.2","height":1080},
             {"format_id":"18","ext":"mp4","protocol":"https","url":"https://x/18","vcodec":"avc1.42001E","acodec":"mp4a.40.2","height":360}
            ]}
            """)
        let found = PreviewSource.all(in: json)
        try #require(found.count == 3)
        #expect(found[0] == .film(URL(string: "https://x/main.m3u8")!, agent: nil))
        #expect(found[1] == .film(URL(string: "https://x/18")!, agent: nil))
        guard case .pair(let picture, let sound, let agent) = found[2] else {
            Issue.record("\(found[2])")
            return
        }
        #expect(picture.address.absoluteString == "https://x/136" && picture.width == 1280 && picture.fps == 30)
        #expect(sound?.address.absoluteString == "https://x/140")
        #expect(agent == "Tester")
        // An ordinary film on a web page doesn't say what's in it.
        #expect(PreviewSource.all(in: try JSON(text: #"{"formats":[{"ext":"mp4","protocol":"https","url":"https://x/film.mp4"}]}"#)).count == 1)
        #expect(PreviewSource.all(in: try JSON(text: #"{"formats":[{"ext":"webm","protocol":"https","url":"https://x/film.webm","vcodec":"vp9","acodec":"none"}]}"#)).isEmpty)
    }

    @Test func readsTheIndexOfAFilm() throws {
        let data = try Data(contentsOf: Fixture.url("head", "mp4")), index = try MovieIndex(data)
        #expect(index.head == 786)
        #expect(index.pieces.count == 23)
        #expect(index.pieces[0].offset == 1102 && index.pieces[0].bytes == 675_218)
        #expect(index.pieces[1].offset == 1102 + 675_218)
        #expect(abs(index.length - 120) < 0.001)
        // With only the beginning of the index it says how much more it needs.
        #expect(throws: MovieIndex.Trouble.needsMore(1102)) { try MovieIndex(data.prefix(900)) }
        #expect(throws: MovieIndex.Trouble.self) { try MovieIndex(Data("not a film at all, just words".utf8)) }
        #expect(throws: MovieIndex.Trouble.self) { try MovieIndex(Data()) }

        let list = index.playlist(for: URL(string: "https://x/film?a=1&b=2")!)
        #expect(list.contains("#EXT-X-MAP:URI=\"https://x/film?a=1&b=2\",BYTERANGE=\"786@0\""))
        #expect(list.contains("#EXTINF:5.33333,\n#EXT-X-BYTERANGE:675218@1102\nhttps://x/film?a=1&b=2\n"))
        #expect(list.components(separatedBy: "#EXTINF").count == 24)
        #expect(list.contains("#EXT-X-TARGETDURATION:6\n") && list.hasSuffix("#EXT-X-ENDLIST\n"))
    }

    @Test func cutsOtherShapes() {
        let tall = FrameShape.tall.slice(of: 16.0 / 9, at: 0.5)
        #expect(abs(tall.width - 0.3164) < 0.001 && tall.height == 1 && abs(tall.midX - 0.5) < 0.001)
        #expect(FrameShape.tall.slice(of: 16.0 / 9, at: 1).maxX == 1)
        #expect(FrameShape.square.slice(of: 0.5625, at: 0).height == 0.5625)
        #expect(FrameShape.original.slice(of: 2, at: 0.3) == CGRect(x: 0, y: 0, width: 1, height: 1))
        #expect(FrameShape.tall.filter(for: 16.0 / 9, at: 0.25) == "crop=2*trunc(ih*1080/1920/2):ih:(iw-ow)*0.2500:0,scale=1080:1920:flags=lanczos,setsar=1")
        #expect(FrameShape.square.filter(for: 0.5625, at: 0.5)?.hasPrefix("crop=iw:2*trunc(iw/(1080/1080)/2):0:(ih-oh)*0.5000,") == true)
        #expect(FrameShape.tall.filter(for: 0.5625, at: 0.5) == nil)
        #expect(FrameShape.original.filter(for: 1.7, at: 0.5) == nil)
    }

    @Test func writesTenths() {
        #expect(Wording.moment(72.44) == "1:12.4")
        #expect(Wording.moment(59.96) == "1:00.0")
        #expect(Wording.moment(3723.5) == "1:02:03.5")
        #expect(Wording.seconds(from: Wording.moment(3723.5)) == 3723.5)
        #expect(Wording.stretch(4.26) == "4.3 sec")
        #expect(Wording.stretch(28.2) == "28 sec")
        #expect(Wording.stretch(125) == "2:05 min")
        #expect(Wording.stretch(3729) == "1:02:09 hr")
    }

    @Test func showsFrameBoundariesWithoutRoundingToTenths() {
        #expect(Wording.cutTime(1.0 / 60) == "0:00.017")
        #expect(Wording.cutTime(59.976) == "0:59.976")
        #expect(Wording.cutTime(59.99999) == "1:00.0")
        #expect(Wording.cutTime(3601.025) == "1:00:01.025")
        #expect(Wording.seconds(from: "inf") == nil)
        #expect(Wording.seconds(from: "1e308:59") == nil)
    }

    @Test func movingEitherRingtoneEdgeKeepsTheLimit() {
        var range = ClipRange(start: 0, end: 30)
        range.moveRingtoneEdge(starting: false, to: 150, duration: 180)
        #expect(range == ClipRange(start: 110, end: 150))
        range.moveRingtoneEdge(starting: true, to: -1, duration: 180)
        #expect(range == ClipRange(start: 0, end: 40))
        range.moveRingtoneEdge(starting: false, to: 190, duration: 180)
        #expect(range == ClipRange(start: 140, end: 180))
        range.moveRingtoneEdge(starting: true, to: 180, duration: 180)
        #expect(range.length == 0.5)
    }

    /// Downloads that were saved by an earlier Encore don't know about the new choices.
    @Test func readsOlderDownloads() throws {
        let old = #"{"container":"mp4","extras":true,"subtitles":false,"subtitleLanguage":"en","automaticSubtitles":true,"skipSponsors":false,"convertForApple":false,"gif":false,"shortSide":1080}"#
        let options = try JSONDecoder().decode(VideoOptions.self, from: Data(old.utf8))
        #expect(options.shortSide == 1080 && options.parts == nil && !options.isPart)
        let sound = #"{"format":"m4a","bitrate":320,"extras":true,"skipSponsors":false,"splitChapters":false}"#
        #expect(try JSONDecoder().decode(AudioOptions.self, from: Data(sound.utf8)).parts == nil)
    }
}

/// The desk, with a video that needs no internet.
@MainActor
@Suite(.serialized)
struct TrimDeskTests {
    private func media(_ duration: Double = 600, chapters: Int = 0) -> MediaInfo {
        var info = MediaInfo(id: "x\(duration)", page: URL(string: "https://www.youtube.com/watch?v=dQw4w9WgXcQ")!, title: "A video", channel: "Someone", duration: duration, isYouTube: true)
        var stream = MediaStream(id: "137")
        (stream.width, stream.height, stream.video) = (1920, 1080, .h264)
        info.streams = [stream]
        info.chapters = (0..<chapters).map { Chapter(title: "Chapter \($0 + 1)", start: Double($0) * duration / Double(chapters), end: Double($0 + 1) * duration / Double(chapters)) }
        return info
    }

    private func video(_ request: DownloadRequest) throws -> VideoOptions {
        guard case .video(let options) = request.work else { throw Problem(.unknown) }
        return options
    }

    @Test(arguments: [24.0, 25, 30, 60, 120, 24000.0 / 1001])
    func keepsOneFrameCuts(_ rate: Double) throws {
        var info = media(60)
        info.streams[0].fps = rate
        let desk = TrimDesk()
        desk.open(info)
        desk.stepFrame(forward: true)
        desk.startHere()
        #expect(abs(desk.now - 1 / rate) < 0.000001)
        #expect(!desk.plan.isWhole)
        #expect(try video(desk.requests()[0]).clip == desk.plan.active.range)
        desk.stepFrame(forward: false)
        #expect(desk.now == 0)
        desk.startOver()
        desk.player.seek(to: 60)
        desk.stepFrame(forward: false)
        desk.endHere()
        #expect(!desk.plan.isWhole)
        #expect(abs(desk.lastFrame + 1 / rate - desk.now) < 0.000001)
        #expect(try video(desk.requests()[0]).clip == desk.plan.active.range)
    }

    @Test func followsTheSelectedQualityForFrameSteps() {
        var info = media()
        info.streams[0].fps = 60
        var low = MediaStream(id: "136")
        (low.video, low.width, low.height, low.fps) = (.h264, 1280, 720, 25)
        info.streams.append(low)
        let desk = TrimDesk()
        desk.open(info)
        desk.quality = 720
        desk.player.seek(to: 3.015)
        desk.stepFrame(forward: true)
        #expect(desk.now == 3.04)
        desk.quality = 1080
        desk.stepFrame(forward: false)
        #expect(desk.now == 182.0 / 60)
        desk.open(media(20))
        #expect(desk.frameRate == 30)
    }

    @Test func doesNotCarryAGIFOrInvisibleCropToAnotherDownload() throws {
        let desk = TrimDesk()
        desk.open(media())
        desk.shape = .tall
        desk.saving = .sound
        #expect(!desk.showsCrop)
        #expect(desk.requests().first?.isPart == false)
        desk.saving = .gif
        #expect(desk.requests().isEmpty)
        desk.open(media(120))
        #expect(desk.saving == .video && desk.shape == .original)
        #expect(try !video(desk.requests()[0]).gif)
    }

    @Test func keepsTheWholeRingtoneAndRejectsOverruns() throws {
        let defaults = UserDefaults.standard, before = defaults.object(forKey: Pref.audioFormat)
        defaults.set("ringtone", forKey: Pref.audioFormat)
        defer { defaults.set(before, forKey: Pref.audioFormat) }
        let desk = TrimDesk()
        desk.open(media(37))
        desk.saving = .sound
        let request = try #require(desk.requests().first)
        guard case .audio(let options) = request.work else { Issue.record("Expected a ringtone"); return }
        #expect(options.clip == ClipRange(start: 0, end: 37))
        desk.open(media(41))
        desk.saving = .sound
        desk.change { $0.choose(ClipRange(start: 0, end: 40.1)) }
        #expect(desk.isTooLong(.ringtone) && desk.requests().isEmpty)
        desk.saving = .gif
        desk.change { $0.choose(ClipRange(start: 0, end: 30.1)) }
        #expect(desk.isTooLong(.m4a) && desk.requests().isEmpty)
        desk.change { $0.choose(ClipRange(start: 0, end: 30)) }
        #expect(desk.requests().count == 1)
    }

    @Test func savesPartsAsFiles() throws {
        UserDefaults.standard.set(false, forKey: Pref.quickCut)
        let desk = TrimDesk()
        #expect(desk.requests().isEmpty)
        desk.open(media())
        #expect(try video(desk.requests()[0]).clip == nil, "Untouched, it's an ordinary download")
        desk.change { $0.choose(ClipRange(start: 60, end: 80)) }
        desk.change { $0.add(ClipRange(start: 100, end: 110)) }
        let apart = desk.requests()
        #expect(apart.count == 2)
        #expect(try apart.map { try video($0).clip } == [ClipRange(start: 60, end: 80), ClipRange(start: 100, end: 110)])
        #expect(apart.map(\.duration) == [20, 10])
        #expect(apart.filter(\.isPart).count == 2)
        desk.join(true)
        let joined = desk.requests()
        #expect(joined.count == 1 && joined[0].duration == 30)
        #expect(try video(joined[0]).parts == [ClipRange(start: 60, end: 80), ClipRange(start: 100, end: 110)])
        #expect(joined[0].summary == "1080p video of 2 parts")
        desk.shape = .tall
        #expect(try video(desk.requests()[0]).shape == .tall)
        #expect(try video(desk.requests()[0]).ratio == 1920.0 / 1080)
    }

    @Test func savesSoundAndGIFs() throws {
        UserDefaults.standard.set(AudioFormat.mp3.rawValue, forKey: Pref.audioFormat)
        defer { UserDefaults.standard.set(AudioFormat.m4a.rawValue, forKey: Pref.audioFormat) }
        let desk = TrimDesk()
        desk.open(media())
        desk.change { $0.choose(ClipRange(start: 60, end: 80)) }
        desk.saving = .gif
        #expect(try video(desk.requests()[0]).gif)
        #expect(try video(desk.requests()[0]).shortSide == 720)
        desk.saving = .sound
        guard case .audio(let options) = desk.requests()[0].work else {
            Issue.record("Not a sound")
            return
        }
        #expect(options.format == .mp3 && options.clip == ClipRange(start: 60, end: 80))
    }

    @Test func goesCloserToATinyPart() {
        let desk = TrimDesk()
        desk.open(media(3 * 3600))
        desk.player.pretend(at: 3723)
        desk.startHere()
        #expect(desk.span.isWhole)
        desk.player.pretend(at: 3760)
        desk.endHere()
        #expect(desk.plan.ranges == [ClipRange(start: 3723, end: 3760)])
        #expect(desk.span.start < 3723 && desk.span.end > 3760 && desk.span.length < 200, "\(desk.span)")
    }

    /// Nothing gets shorter behind anyone's back.
    @Test func saysWhenAPartIsTooLong() {
        let desk = TrimDesk()
        desk.open(media())
        desk.change { $0.choose(ClipRange(start: 60, end: 95)) }
        #expect(!desk.isTooLong(.m4a))
        desk.saving = .gif
        #expect(desk.isTooLong(.m4a))
        desk.saving = .sound
        #expect(!desk.isTooLong(.ringtone) && !desk.isTooLong(.mp3))
        desk.change { $0.add(ClipRange(start: 100, end: 150)) }
        #expect(desk.isTooLong(.ringtone) && !desk.isTooLong(.mp3))
        // In one file with others, it's a song.
        desk.join(true)
        #expect(desk.soundFormat("ringtone") == .m4a && desk.soundFormat("mp3") == .mp3 && desk.soundFormat("") == .m4a)
    }

    @Test func savesEveryChapterInAFolder() throws {
        let desk = TrimDesk()
        desk.open(media(chapters: 6))
        desk.takeAllChapters()
        let requests = desk.requests()
        #expect(requests.count == 6)
        #expect(requests.map(\.title) == (1...6).map { "Chapter \($0)" })
        #expect(requests.map(\.position) == [1, 2, 3, 4, 5, 6])
        #expect(Set(requests.map(\.folder.lastPathComponent)) == ["A video"])
        #expect(requests[0].group?.count == 6)
        // One chapter alone goes by the video's name too.
        desk.startOver()
        desk.take(ClipRange(start: 100, end: 200), name: "Chapter 2")
        #expect(desk.requests().map(\.title) == ["A video, Chapter 2"])
        #expect(desk.requests()[0].group == nil)
    }

    @Test func startsWhereTheLinkWasCopied() {
        let desk = TrimDesk()
        desk.open(media(), at: (65, nil))
        #expect(desk.plan.active.range == ClipRange(start: 65, end: 95))
        #expect(desk.now == 65)
        #expect(!desk.span.isWhole)
        desk.open(media(601), at: (10, 25))
        #expect(desk.plan.active.range == ClipRange(start: 10, end: 25))
        // The same video again keeps what was picked.
        desk.open(media(601))
        #expect(desk.plan.active.range == ClipRange(start: 10, end: 25))
        desk.open(media(602), at: (5000, nil))
        #expect(desk.plan.isWhole)
    }

    @Test func splittingJoins() {
        let desk = TrimDesk()
        desk.open(media())
        desk.player.pretend(at: 200)
        desk.cutHere()
        #expect(desk.plan.parts.count == 2 && desk.isJoined)
        desk.removeActive()
        #expect(desk.plan.ranges == [ClipRange(start: 0, end: 200)] && !desk.isJoined)
        desk.player.pretend(at: 300)
        desk.cutHere()
        #expect(desk.plan.parts.count == 2 && !desk.isJoined, "Two separate parts stay two files")
        desk.startHere()
        #expect(desk.plan.active.start == 300)
    }
}
