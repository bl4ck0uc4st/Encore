import AVFoundation
import Foundation
import Testing
@testable import Encore

struct SetListTests {
    private func list(_ count: Int, at index: Int = 0) -> SetList {
        SetList((0..<count).map { StagePiece(id: $0, file: URL(filePath: "/x/\($0).m4a"), title: "Song \($0)") }, startingAt: index)
    }

    @Test func movesThroughTheSongs() {
        var set = list(3)
        let moves = [set.advance(), set.advance(), set.advance()]
        #expect(moves == [true, true, false])
        #expect(set.index == 2)
        let wentBack = set.goBack(from: 1)
        #expect(wentBack)
        #expect(set.index == 1)
    }

    @Test func startsOverWhenMostOfItWasHeard() {
        var set = list(3, at: 1)
        let late = set.goBack(from: 40)
        #expect(!late)
        #expect(set.index == 1)
        let early = set.goBack(from: 2)
        #expect(early)
        #expect(set.index == 0)
        let atTheTop = set.goBack(from: 0)
        #expect(!atTheTop)
    }

    @Test func skipsFilesThatWontPlay() {
        var set = list(4)
        set.refuse(1)
        set.advance()
        #expect(set.index == 2)
        let wentBack = set.goBack(from: 0)
        #expect(wentBack)
        #expect(set.index == 0)
    }

    @Test func survivesOddPlaces() {
        var set = list(2, at: 9)
        #expect(set.index == 0)
        let picked = set.pick(5)
        #expect(!picked)
        set.refuse(7)
        #expect(SetList([]).current == nil)
    }

    @Test(arguments: [("The Night Ferry - Glass Harbour.m4a", "Glass Harbour", "The Night Ferry"), ("03 Low Tide.mp3", "Low Tide", ""),
                      ("Encore.wav", "Encore", ""), ("99 Red.m4a", "Red", ""), ("1999.m4a", "1999", "")])
    func readsFileNames(_ name: String, _ title: String, _ artist: String) {
        let found = SongName.read(URL(filePath: "/x/\(name)"))
        #expect(found.title == title)
        #expect(found.artist == artist)
    }

    @Test func knowsWhatItCanShow() {
        #expect(StagePiece.kind(of: URL(filePath: "/a.MP4")) == .film)
        #expect(StagePiece.kind(of: URL(filePath: "/a.gif")) == .picture)
        #expect(StagePiece.kind(of: URL(filePath: "/a.opus")) == .sound)
    }
}

@MainActor
struct StageLightTests {
    @Test func curtainArrivesAndSettles() {
        let start = Date(timeIntervalSince1970: 1000)
        let closed = CurtainMotion.resting(at: CurtainPose.closed)
        let opening = closed.turned(to: 0.2, at: start, duration: 2)
        #expect(opening.pose(at: start).rail == CurtainPose.closed)
        #expect(opening.pose(at: start.addingTimeInterval(1)).rail < 0.75)
        let end = opening.pose(at: opening.end)
        #expect(abs(end.rail - 0.2) < 0.001)
        #expect(abs(end.swing) < 0.03)
        // Turning around halfway starts from where the cloth is.
        let back = opening.turned(to: CurtainPose.closed, at: start.addingTimeInterval(1), duration: 2)
        #expect(abs(back.pose(at: start.addingTimeInterval(1)).rail - opening.pose(at: start.addingTimeInterval(1)).rail) < 0.01)
    }

    @Test func closedCurtainLetsNoLightThrough() {
        let pose = CurtainPose(rail: CurtainPose.closed)
        for step in 0...20 { #expect(pose.edge(Double(step) / 20) >= 1) }
    }

    @Test(arguments: [CGSize(width: 940, height: 640), CGSize(width: 1240, height: 820), CGSize(width: 1900, height: 1000), CGSize(width: 1100, height: 1300)])
    func everythingFitsOnTheStage(_ size: CGSize) {
        for count in [1, 3, 40] {
            let plan = StagePlan.songs(in: size, count: count)
            #expect(plan.inner.contains(plan.act))
            #expect(plan.lip < size.height - StagePlan.transport + 1)
            #expect(plan.gathered > 0 && plan.gathered < 0.4)
        }
        for ratio in [16.0 / 9, 9.0 / 16, 2.39, 1] {
            let plan = StagePlan.film(in: size, ratio: ratio)
            #expect(plan.act.minX >= plan.wall && plan.act.maxX <= size.width - plan.wall)
            #expect(plan.act.minY >= StagePlan.valance && plan.act.maxY <= plan.lip)
            #expect(abs(plan.act.width / plan.act.height - ratio) < 0.03)
        }
    }

    @Test func lightsFollowAndFade() {
        let board = LightBoard()
        var now = Date(timeIntervalSince1970: 0)
        board.reading = { Bands(low: 1, mid: 0.5, high: 0.2) }
        for _ in 0..<60 { now.addTimeInterval(1.0 / 60); _ = board.cue(at: now, calm: false) }
        let bright = board.cue(at: now, calm: false)
        #expect(bright.low > 0.9 && bright.power > 0.8)
        board.reading = { nil }
        for _ in 0..<Int(LightBoard.settling * 60) { now.addTimeInterval(1.0 / 60); _ = board.cue(at: now, calm: false) }
        #expect(board.cue(at: now, calm: false).low < 0.05)
    }

    @Test func calmLightsDontFlash() {
        let board = LightBoard()
        var now = Date(timeIntervalSince1970: 0), last = 0.0, biggest = 0.0, beat = 0
        board.reading = { beat += 1; return beat % 20 < 3 ? Bands(low: 1, mid: 1, high: 1) : Bands() }
        for _ in 0..<240 {
            now.addTimeInterval(1.0 / 60)
            let low = board.cue(at: now, calm: true).low
            biggest = max(biggest, abs(low - last))
            last = low
        }
        #expect(biggest < 0.03)
    }
}

/// Sound made up on the spot: a low thump twice a second, with a quiet high tone in between.
private enum Tone {
    static func file(seconds: Double, beats: Bool = true) throws -> URL {
        let url = Sandbox.fresh("tone").appending(path: "tone.wav")
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
        let file = try AVAudioFile(forWriting: url, settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 16])
        let count = AVAudioFrameCount(seconds * 44_100)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count)!
        buffer.frameLength = count
        for frame in 0..<Int(count) {
            let time = Double(frame) / 44_100, into = time.truncatingRemainder(dividingBy: 0.5)
            let thump = beats ? 0.8 * exp(-into * 18) * sin(2 * .pi * 70 * time) : 0.5 * sin(2 * .pi * 70 * time)
            let value = Float(thump + 0.02 * sin(2 * .pi * 8000 * time))
            buffer.floatChannelData![0][frame] = value
            buffer.floatChannelData![1][frame] = value
        }
        try file.write(from: buffer)
        return url
    }
}

@Suite(.timeLimit(.minutes(2)))
struct StageSoundTests {
    @Test func tellsBassFromTreble() throws {
        let splitter = try #require(BandSplitter(sampleRate: 48_000))
        func bands(_ pitch: Double) -> Bands { splitter.split((0..<BandSplitter.size).map { Float(sin(2 * .pi * pitch * Double($0) / 48_000)) }) }
        let bass = bands(80), voice = bands(900), cymbal = bands(8000)
        #expect(bass.low > 0.5 && bass.mid < 0.05 && bass.high < 0.05)
        #expect(voice.mid > 0.5 && voice.low < 0.05)
        #expect(cymbal.high > 0.5 && cymbal.mid < 0.05)
        #expect(BandSplitter(sampleRate: 0) == nil)
    }

    @Test func seesTheBeatComing() async throws {
        let score = LightScore(try Tone.file(seconds: 6))
        _ = score.bands(at: 3)
        try await Task.sleep(for: .seconds(1))
        var onBeat = 0.0, between = 0.0
        for beat in 6..<9 {
            onBeat += score.bands(at: Double(beat) * 0.5 + 0.03).low
            between += score.bands(at: Double(beat) * 0.5 + 0.4).low
        }
        #expect(onBeat > between * 2)
        #expect(onBeat > 0.9)
    }

    @Test @MainActor func playsAndKnowsWhereItIs() async throws {
        let player = SongPlayer(isOffline: true)
        try await player.open(try Tone.file(seconds: 3))
        #expect(abs(player.duration - 3) < 0.01)
        try player.play()
        #expect(player.isPlaying)
        let loudest = try player.render(1)
        #expect(loudest > 0.2)
        #expect(abs(player.position - 1) < 0.15)
        player.seek(to: 2)
        _ = try player.render(0.5)
        #expect(abs(player.position - 2.5) < 0.15)
        player.pause()
        #expect(!player.isPlaying)
        #expect(abs(player.position - 2.5) < 0.15)
        player.release()
    }

    @Test @MainActor func explainsWhatItCantPlay() async throws {
        let note = Sandbox.fresh("note").appending(path: "note.m4a")
        try Data("not a song".utf8).write(to: note)
        await #expect(throws: StageTrouble.format) { try await SongPlayer(isOffline: true).open(note) }
        await #expect(throws: StageTrouble.missing) { try await SongPlayer(isOffline: true).open(URL(filePath: "/nowhere.m4a")) }
        await #expect(throws: StageTrouble.missing) { try await FilmPlayer().open(URL(filePath: "/nowhere.mp4")) }
        await #expect(throws: StageTrouble.format) { try await FilmPlayer().open(note) }
    }

    @Test func catchesTheColoursOfTheScreen() throws {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, 64, 36, kCVPixelFormatType_32BGRA, nil, &made)
        let picture = try #require(made)
        CVPixelBufferLockBaseAddress(picture, [])
        let base = CVPixelBufferGetBaseAddress(picture)!.assumingMemoryBound(to: UInt8.self), stride = CVPixelBufferGetBytesPerRow(picture)
        for row in 0..<36 {
            for column in 0..<64 {
                let place = row * stride + column * 4
                base[place] = column < 32 ? 0 : 255
                base[place + 1] = 0
                base[place + 2] = column < 32 ? 255 : 0
                base[place + 3] = 255
            }
        }
        CVPixelBufferUnlockBaseAddress(picture, [])
        let edges = try #require(FilmPlayer.edges(of: picture))
        #expect(edges.left.x > 0.99 && edges.left.z < 0.01)
        #expect(edges.right.z > 0.99 && edges.right.x < 0.01)
    }
}
