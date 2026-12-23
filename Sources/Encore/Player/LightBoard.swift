import Foundation

/// What the lights and the skyline do at one moment.
struct LightCue: Equatable {
    /// Bass, middle and treble, softened into light.
    var low = 0.0
    var mid = 0.0
    var high = 0.0
    /// How tall each bar of the skyline is, from 0 to 1.
    var bars = [Double](repeating: 0, count: BandSplitter.bars)
    /// Seconds on a clock that only drives the stars.
    var time = 0.0
    /// 1 while something plays. The lights sink to a glow when it pauses.
    var power = 0.0

    /// How bright a star is. Each has its own rhythm, and treble decides how often it twinkles.
    func sparkle(_ lamp: Int) -> Double {
        let step = Int((time / Self.beat).rounded(.down))
        var best = 0.0
        for back in 0..<4 where Self.chance(lamp, step - back) > 1 - 0.42 * high {
            best = max(best, exp(-(time - Double(step - back) * Self.beat) / 0.13))
        }
        return min(1, (0.22 + 0.10 * low) * (0.4 + 0.6 * power) + best * power)
    }

    private static let beat = 0.09

    /// Always the same number from 0 to 1 for the same lamp and step.
    static func chance(_ lamp: Int, _ step: Int) -> Double {
        var mixed = UInt32(truncatingIfNeeded: lamp) &* 374_761_393 &+ UInt32(truncatingIfNeeded: step) &* 668_265_263
        mixed = (mixed ^ (mixed >> 13)) &* 1_274_126_177
        mixed ^= mixed >> 16
        return Double(mixed) / Double(UInt32.max)
    }
}

/// The lighting desk. It follows the song and remembers how bright everything was a moment ago, so pausing,
/// jumping and changing songs all look like someone moved a fader.
@MainActor
final class LightBoard {
    private var low = Envelope(attack: 0.018, release: 0.20)
    private var mid = Envelope(attack: 0.06, release: 0.38)
    private var high = Envelope(attack: 0.006, release: 0.11)
    private var power = Envelope(attack: 0.35, release: 0.45)
    private var bars = [Envelope](repeating: Envelope(attack: 0.028, release: 0.24), count: BandSplitter.bars)
    private var last: Date?
    private var cue = LightCue()
    private let frozen: LightCue?

    /// The light for what's being heard now, or nil while nothing plays.
    var reading: () -> Bands? = { nil }

    /// With `frozen`, the lights hold one pose. For pictures.
    init(frozen: LightCue? = nil) { self.frozen = frozen }

    /// How long the lights keep moving after the music stops.
    static let settling = 1.8

    /// `calm` is for people who asked their Mac for less motion: the lights only breathe.
    func cue(at date: Date, calm: Bool) -> LightCue {
        if let frozen { return frozen }
        // Views that draw the same moment get the same answer.
        guard date != last else { return cue }
        let passed = min(0.1, max(0, last.map { date.timeIntervalSince($0) } ?? 0))
        last = date
        let heard = reading()
        var target = heard ?? Bands()
        var heights = target.bars.count == bars.count ? target.bars : [Double](repeating: 0, count: bars.count)
        if calm {
            // The same loudness, but spread over seconds and without flashes.
            let level = heard.map { 0.35 + 0.25 * ($0.low + $0.mid) / 2 } ?? 0
            let share = min(1, passed / 1.6)
            target = Bands(low: cue.low + (level - cue.low) * share, mid: 0, high: 0)
            heights = zip(cue.bars, heights).map { $0 + ($1 - $0) * share }
        }
        cue.low = low.follow(target.low, after: passed)
        cue.mid = mid.follow(target.mid, after: passed)
        cue.high = high.follow(target.high, after: passed)
        cue.power = power.follow(heard == nil ? 0 : 1, after: passed)
        for bar in bars.indices { cue.bars[bar] = bars[bar].follow(heights[bar], after: passed) }
        if !calm { cue.time += passed }
        return cue
    }
}
