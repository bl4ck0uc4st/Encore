import AppKit
import AVFoundation
import Foundation
import SwiftUI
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

    @Test func shufflesAroundWhatPlays() {
        var set = list(30, at: 12)
        set.shuffle(true)
        #expect(set.index == 12)
        #expect(set.order.first == 12)
        #expect(set.order.sorted() == Array(0..<30))
        var heard = [set.index]
        while set.advance() { heard.append(set.index) }
        #expect(heard == set.order)
        set.shuffle(false)
        #expect(set.order == Array(0..<30))
        #expect(set.index == heard.last)
        var empty = SetList([])
        empty.shuffle(true)
        #expect(empty.order.isEmpty)
        #expect(empty.following == nil)
    }

    @Test func repeatsWhenAsked() {
        var set = list(2, at: 1)
        #expect(set.following == nil)
        set.repeats = true
        #expect(set.following == 0)
        var single = list(1)
        single.repeats = true
        let again = single.advance()
        #expect(again)
        #expect(single.index == 0)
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
struct SceneTests {
    @Test(arguments: [CGSize(width: 960, height: 660), CGSize(width: 1240, height: 820), CGSize(width: 1900, height: 1000), CGSize(width: 1100, height: 1300), CGSize(width: 2560, height: 1300)])
    func everythingFitsUnderTheSky(_ size: CGSize) {
        let plan = ScenePlan(size: size), ground = size.height - ScenePlan.controls
        #expect(plan.meadow.minX <= 0 && plan.meadow.maxX >= size.width)
        #expect(plan.horizon > size.height * 0.35 && plan.horizon < ground)
        // The people sit right above the buttons, and nothing hangs over the way back.
        #expect(abs(plan.meadow.minY + plan.meadow.height * ScenePlan.people - ground) < 2)
        #expect(plan.moon.minY >= ScenePlan.top)
        #expect(plan.moon.maxY < plan.horizon)
        #expect(abs(plan.moon.width - plan.moon.height) < 0.01)
        for ratio in [16.0 / 9, 9.0 / 16, 2.39, 1, 0, .nan] {
            let screen = ScenePlan(size: size, ratio: ratio).screen
            #expect(screen.minX >= 0 && screen.maxX <= size.width)
            #expect(screen.minY >= ScenePlan.top && screen.maxY < plan.horizon)
            if ratio > 0 { #expect(abs(screen.width / screen.height - ratio) < 0.03) }
        }
    }

    /// The button back to the app has one place in a window and in full screen, in line with what's at the bottom.
    @Test func nothingLiesUnderTheWayBack() {
        #expect(ScenePlan.wayBack.minX == ScenePlan.margin && ScenePlan.wayBack.minY == ScenePlan.margin)
        for width in stride(from: CGFloat(960), through: 3840, by: 60) {
            for height in stride(from: CGFloat(660), through: 2160, by: 50) {
                for ratio in [9.0 / 16, 1, 4.0 / 3, 16.0 / 9, 2, 2.39, 2.76] {
                    let plan = ScenePlan(size: CGSize(width: width, height: height), ratio: ratio)
                    // The film has a frame around it.
                    #expect(!plan.screen.insetBy(dx: -13, dy: -13).intersects(ScenePlan.wayBack), "\(width) by \(height), \(ratio)")
                    #expect(!plan.moon.insetBy(dx: -13, dy: -13).intersects(ScenePlan.wayBack))
                    #expect(plan.screen.maxY < plan.horizon)
                }
            }
        }
    }

    @Test func skylineMirrorsTheMusic() {
        let plan = ScenePlan(size: CGSize(width: 1240, height: 820))
        let flat = plan.skyline([Double](repeating: 0, count: BandSplitter.bars), power: 0)
        let bass = plan.skyline((0..<BandSplitter.bars).map { $0 < 4 ? 1 : 0 }, power: 1)
        #expect(flat.count == 2 * BandSplitter.bars - 1)
        for (left, right) in zip(bass, bass.reversed()) { #expect(abs(left.height - right.height) < 0.01) }
        #expect(bass[BandSplitter.bars - 1].height > flat[BandSplitter.bars - 1].height * 3)
        #expect(bass.allSatisfy { $0.minX >= 0 && $0.maxX <= 1240 && $0.minY > 0 })
        #expect(plan.skyline([], power: 1).isEmpty)
    }

    @Test func greetsByTheClock() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Edmonton")!
        func greeting(_ hour: Int) -> String { HomeScreen.greeting(calendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: hour))!, calendar) }
        #expect(greeting(7) == "Good morning.")
        #expect(greeting(13) == "Good afternoon.")
        #expect(greeting(21) == "Good evening.")
        #expect(greeting(2) == "Good evening.")
    }

    @Test func coversShineInTheirOwnColour() throws {
        func light(_ red: Double, _ green: Double, _ blue: Double) throws -> NSColor { try #require(NSColor(CoverColour.shade(SIMD3(red, green, blue))).usingColorSpace(.sRGB)) }
        let blue = try light(0.05, 0.1, 0.4), grey = try light(0.3, 0.3, 0.3)
        #expect(blue.blueComponent > 0.9 && blue.redComponent < 0.5)
        #expect(grey.redComponent > 0.95 && grey.blueComponent < 0.5)
    }

    @Test func lightsFollowAndFade() {
        let board = LightBoard()
        var now = Date(timeIntervalSince1970: 0)
        board.reading = { Bands(low: 1, mid: 0.5, high: 0.2, bars: [Double](repeating: 0.8, count: BandSplitter.bars)) }
        for _ in 0..<60 { now.addTimeInterval(1.0 / 60); _ = board.cue(at: now, calm: false) }
        let bright = board.cue(at: now, calm: false)
        #expect(bright.low > 0.9 && bright.power > 0.8)
        #expect(bright.bars.count == BandSplitter.bars)
        board.reading = { nil }
        for _ in 0..<Int(LightBoard.settling * 60) { now.addTimeInterval(1.0 / 60); _ = board.cue(at: now, calm: false) }
        #expect(board.cue(at: now, calm: false).low < 0.05)
        #expect(board.cue(at: now, calm: false).bars.allSatisfy { $0 < 0.05 })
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
        // The bars know where a tone is.
        func tallest(_ bands: Bands) -> Int { bands.bars.indices.max { bands.bars[$0] < bands.bars[$1] } ?? -1 }
        #expect(tallest(bass) < tallest(voice) && tallest(voice) < tallest(cymbal))
        var skyline = Skyline()
        let heights = skyline.heights(voice.bars, after: 1.0 / 60)
        #expect(heights.allSatisfy { $0 >= 0 && $0 <= 1 })
        #expect(heights[tallest(voice)] > 0.8 && heights[2] < 0.1)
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
