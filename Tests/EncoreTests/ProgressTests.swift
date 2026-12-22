import Foundation
import Testing
@testable import Encore

struct EngineLineTests {
    @Test func readsProgress() {
        let line = #"@@DL@@{"p":{"status": "downloading", "downloaded_bytes": 1047552, "total_bytes": 1244840, "speed": 3434169.1356, "eta": 0},"i":{"id": "clip", "format_id": "137", "vcodec": "avc1", "acodec": "none"}}"#
        guard case .progress(let sample)? = EngineLine.parse(line) else { Issue.record("no progress"); return }
        #expect(sample.stream == "137")
        #expect(!sample.finished)
        #expect(sample.received == 1_047_552)
        #expect(sample.total == 1_244_840)
        #expect(sample.speed == 3434169.1356)
        #expect(sample.partCount == nil)
    }

    @Test func distrustsGuessedTotalsOfParts() {
        let line = #"@@DL@@{"p":{"status": "downloading", "downloaded_bytes": 907920, "total_bytes_estimate": 9037968.0, "fragment_index": 3, "fragment_count": 4},"i":{"format_id": "0"}}"#
        guard case .progress(let sample)? = EngineLine.parse(line) else { Issue.record("no progress"); return }
        #expect(sample.total == nil)
        #expect(sample.partIndex == 3)
        #expect(sample.partCount == 4)
    }

    @Test func leavesSubtitlesOut() {
        #expect(EngineLine.parse(#"@@DL@@{"p":{"status": "finished", "downloaded_bytes": 93, "total_bytes": 93},"i":{}}"#) == nil)
    }

    @Test func countsFilesThatWereAlreadyThere() {
        let line = #"@@DL@@{"p":{"status": "finished", "total_bytes": 354100},"i":{"format_id": "140"}}"#
        guard case .progress(let sample)? = EngineLine.parse(line) else { Issue.record("no progress"); return }
        #expect(sample.received == 354_100)
        #expect(sample.finished)
    }

    @Test func readsThePlan() {
        let two = #"@@META@@{"i":{"id": "x", "title": "Sample: a/b test?", "format_id": "137+140", "duration": 40, "height": 720, "vcodec": "avc1.640028", "acodec": "mp4a.40.2", "ext": "mp4"},"f":[{"format_id": "137", "height": 720, "width": 1280, "vcodec": "avc1.640028", "acodec": "none", "filesize": 30107984}, {"format_id": "140", "vcodec": "none", "acodec": "mp4a.40.2", "filesize_approx": 354100.7}]}"#
        guard case .plan(let streams)? = EngineLine.parse(two) else { Issue.record("no plan"); return }
        #expect(streams.map(\.id) == ["137", "140"])
        #expect(streams.map(\.bytes) == [30_107_984, 354_100.7])
        #expect(streams.map(\.hasPicture) == [true, false])
        guard case .plan(let one)? = EngineLine.parse(#"@@META@@{"i":{"format_id": "18", "vcodec": "avc1", "height": 360},"f":[]}"#) else { Issue.record("no plan"); return }
        #expect(one.map(\.id) == ["18"])
        #expect(one[0].bytes == nil)
    }

    @Test func readsStepsAndFiles() {
        #expect(EngineLine.parse(#"@@PP@@{"p":{"status": "started", "postprocessor": "Merger"}}"#) == .stage("Merger", started: true))
        #expect(EngineLine.parse(#"@@PP@@{"p":{"status": "finished", "postprocessor": "Merger"}}"#) == .stage("Merger", started: false))
        #expect(EngineLine.parse(#"@@FILE@@"/tmp/Sample\uff1a a\u29f8b \"x\".mp4""#) == .file("/tmp/Sample： a⧸b \"x\".mp4"))
        #expect(EngineLine.stageName("Merger") == "Joining picture and sound")
        // This runs before the download starts, so it says nothing.
        #expect(EngineLine.stageName("ThumbnailsConvertor") == nil)
        #expect(EngineLine.stageName("MoveFiles") == nil)
    }

    @Test(arguments: ["", "[download] Destination: x", "@@DL@@", "@@DL@@{broken", "@@DL@@NA", "@@FILE@@NA", "@@PP@@{}", "@@OTHER@@{}", "ERROR: x"])
    func ignoresOtherLines(_ line: String) { #expect(EngineLine.parse(line) == nil) }

    @Test func readsFFmpegsClock() {
        #expect(EngineLine.clock(inStatus: "frame=  104 fps= 91 q=24.0 size=    1792kB time=00:00:03.94 bitrate=3719.0kbits/s speed=3.46x    ") == 3.94)
        #expect(EngineLine.clock(inStatus: "size=     256KiB time=00:01:04.50 bitrate= 422.8kbits/s speed=1.65x elapsed=0:00:03.01") == 64.5)
        #expect(EngineLine.clock(inStatus: "frame=    0 fps=0.0 q=0.0 size=       0kB time=N/A bitrate=N/A speed=N/A    ") == nil)
        #expect(EngineLine.clock(inStatus: "ERROR: the time=now") == nil)
    }
}

struct ProgressMeterTests {
    private func sample(_ stream: String, _ received: Double, total: Double? = nil, finished: Bool = false, speed: Double? = nil, part: Double? = nil, of count: Double? = nil) -> EngineLine.Sample {
        EngineLine.Sample(stream: stream, finished: finished, received: received, total: total, speed: speed, partIndex: part, partCount: count)
    }

    private func planned(_ id: String, _ bytes: Double?) -> EngineLine.Planned { EngineLine.Planned(id: id, bytes: bytes, hasPicture: true) }

    @Test func joinsTwoPassesIntoOneFigure() {
        var meter = ProgressMeter()
        meter.plan([planned("v", 900), planned("a", 100)])
        #expect(meter.add(sample("v", 0, total: 900)).fraction == 0)
        #expect(meter.add(sample("v", 450, total: 900)).fraction == 0.45)
        #expect(meter.add(sample("v", 900, total: 900, finished: true)).fraction == 0.9)
        let sound = meter.add(sample("a", 50, total: 100, speed: 25))
        #expect(abs(sound.fraction - 0.95) < 0.0001)
        #expect(sound.received == 950)
        #expect(sound.total == 1000)
        #expect(sound.secondsLeft.map { abs($0 - 2) < 0.01 } == true)
        #expect(meter.add(sample("a", 100, total: 100, finished: true)).fraction == 1)
    }

    @Test func neverGoesBack() {
        var meter = ProgressMeter()
        meter.plan([planned("v", 1000)])
        var last = 0.0
        for received in [100.0, 400, 350, 800, 20, 900, 1000, 0] {
            let now = meter.add(sample("v", received)).fraction
            #expect(now >= last)
            last = now
        }
        #expect(last == 1)
        // A new plan, after the site had to be asked again, doesn't start over either.
        meter.plan([planned("v2", 1000)])
        #expect(meter.add(sample("v2", 10)).fraction == 1)
    }

    @Test func countsPartsWhenSizesAreUnknown() {
        var meter = ProgressMeter()
        meter.plan([planned("v", nil), planned("a", nil)])
        #expect(meter.add(sample("v", 5, part: 0, of: 10)).fraction == 0)
        #expect(abs(meter.add(sample("v", 500, part: 5, of: 10)).fraction - 0.44) < 0.0001)
        #expect(meter.add(sample("v", 500, part: 5, of: 10)).total == nil)
        #expect(abs(meter.add(sample("v", 1000, total: 1000, finished: true)).fraction - 0.88) < 0.0001)
        #expect(meter.add(sample("a", 100, total: 100, finished: true)).fraction == 1)
    }

    @Test func worksWithoutAPlan() {
        var meter = ProgressMeter()
        #expect(meter.add(sample("x", 0)).fraction == 0)
        #expect(meter.add(sample("x", 50, total: 200)).fraction == 0.25)
        let reading = meter.add(sample("x", 300, total: 200))
        #expect(reading.fraction == 1)
        #expect(reading.received == 300)
    }

    @Test func smoothsTheSpeed() {
        var meter = ProgressMeter()
        meter.plan([planned("v", 10_000)])
        _ = meter.add(sample("v", 0, speed: 1000))
        let reading = meter.add(sample("v", 1000, speed: 2000))
        #expect(reading.speed.map { abs($0 - 1300) < 0.01 } == true)
        #expect(meter.add(sample("v", 1000, speed: 0)).speed == reading.speed)
    }

    @Test func survivesOddFigures() {
        var meter = ProgressMeter()
        meter.plan([planned("", 0), planned("a", -5)])
        #expect(meter.add(sample("b", 10, total: 0, part: 1, of: 0)).fraction == 0)
    }
}
