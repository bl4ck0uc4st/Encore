import Accelerate
import AVFoundation

/// How much bass, middle and treble there is at one moment. As light, each goes from 0 to 1.
struct Bands: Equatable, Sendable {
    var low = 0.0
    var mid = 0.0
    var high = 0.0
    /// The same moment in finer steps, from the deepest tones to the highest, for the skyline.
    var bars: [Double] = []
}

/// Splits a short stretch of sound into bass, middle and treble. The result is loudness, where 1 is
/// the loudest tone a file can hold.
final class BandSplitter {
    static let size = 2048
    /// Kick drums and bass lines, voices and guitars, cymbals.
    static let edges: [ClosedRange<Double>] = [35...150, 250...2500, 5000...14000]
    /// How many bars the skyline knows. Each covers the same musical distance.
    static let bars = 30
    private static let steps: [ClosedRange<Double>] = (0..<bars).map { bar in
        func pitch(_ step: Int) -> Double { 42 * pow(13_000 / 42, Double(step) / Double(bars)) }
        return pitch(bar)...pitch(bar + 1)
    }

    private static let power = vDSP_Length(11)
    private let setup: FFTSetup
    private let bins: [ClosedRange<Int>]
    private let fine: [ClosedRange<Int>]
    private var window = [Float](repeating: 0, count: BandSplitter.size)
    private var shaped = [Float](repeating: 0, count: BandSplitter.size)
    private var real = [Float](repeating: 0, count: BandSplitter.size / 2)
    private var imaginary = [Float](repeating: 0, count: BandSplitter.size / 2)
    private var energy = [Float](repeating: 0, count: BandSplitter.size / 2)

    init?(sampleRate: Double) {
        guard sampleRate > 0, let setup = vDSP_create_fftsetup(Self.power, FFTRadix(kFFTRadix2)) else { return nil }
        self.setup = setup
        let width = sampleRate / Double(Self.size)
        func range(_ edge: ClosedRange<Double>) -> ClosedRange<Int> {
            let first = min(Self.size / 2 - 1, max(1, Int((edge.lowerBound / width).rounded())))
            return first...min(Self.size / 2 - 1, max(first, Int((edge.upperBound / width).rounded())))
        }
        bins = Self.edges.map(range)
        fine = Self.steps.map(range)
        vDSP_hann_window(&window, vDSP_Length(Self.size), Int32(vDSP_HANN_DENORM))
    }

    deinit { vDSP_destroy_fftsetup(setup) }

    /// `samples` holds at least `size` values.
    func split(_ samples: UnsafePointer<Float>) -> Bands {
        let half = vDSP_Length(Self.size / 2)
        vDSP_vmul(samples, 1, window, 1, &shaped, 1, vDSP_Length(Self.size))
        real.withUnsafeMutableBufferPointer { realPart in
            imaginary.withUnsafeMutableBufferPointer { imaginaryPart in
                var pair = DSPSplitComplex(realp: realPart.baseAddress!, imagp: imaginaryPart.baseAddress!)
                shaped.withUnsafeBytes { raw in
                    vDSP_ctoz(raw.bindMemory(to: DSPComplex.self).baseAddress!, 2, &pair, 1, half)
                }
                vDSP_fft_zrip(setup, &pair, 1, Self.power, FFTDirection(FFT_FORWARD))
                vDSP_zvmags(&pair, 1, &energy, 1, half)
            }
        }
        return Bands(low: loudness(bins[0]), mid: loudness(bins[1]), high: loudness(bins[2]), bars: fine.map(loudness))
    }

    private func loudness(_ range: ClosedRange<Int>) -> Double {
        var sum: Float = 0
        energy.withUnsafeBufferPointer { vDSP_sve($0.baseAddress! + range.lowerBound, 1, &sum, vDSP_Length(range.count)) }
        // A full-scale tone adds up to this much under the window.
        let whole = 0.375 * Double(Self.size) * Double(Self.size)
        return (Double(sum) / whole).squareRoot()
    }
}

/// Turns loudness into light for one band. Quiet songs still fill the sky, and a beat stands out
/// from whatever was going on around it.
struct Dimmer {
    /// Decibels below which there's no light, and how many it takes from dark to full.
    let floor: Double
    let span: Double
    private var peak: Double
    private var usual = 0.0

    init(floor: Double, span: Double, expecting peak: Double) {
        self.floor = floor
        self.span = span
        self.peak = peak
    }

    mutating func light(_ loudness: Double, after seconds: Double) -> Double {
        let decibels = 20 * log10(max(loudness, 0.000_001))
        // The loudest moment lately counts as full light, and is slowly forgotten.
        peak = max(decibels, peak - 1.2 * seconds, floor)
        let level = min(1, max(0, (decibels - (peak - span)) / span))
        usual += (level - usual) * (1 - exp(-seconds / 0.7))
        return min(1, 0.52 * pow(level, 1.5) + 1.25 * max(0, level - usual))
    }
}

/// Turns the loudness of every bar into a height from 0 to 1, compared with the loudest one lately.
struct Skyline {
    private var peak = -30.0
    private static let span = 36.0

    mutating func heights(_ loudness: [Double], after seconds: Double) -> [Double] {
        // High tones carry less energy in almost all music. This evens them out by about 3 decibels an octave.
        let levels = loudness.enumerated().map { 20 * log10(max($1, 0.000_001)) + Double($0) * 0.85 }
        peak = max(levels.max() ?? -60, peak - 2.5 * seconds, -46)
        return levels.map { pow(min(1, max(0, ($0 - (peak - Self.span)) / Self.span)), 1.7) }
    }
}

/// Follows a value the way a warm lamp does: up quickly, down slowly.
struct Envelope {
    /// Seconds to cover about two thirds of the way.
    let attack: Double
    let release: Double
    private(set) var value = 0.0

    init(attack: Double, release: Double, value: Double = 0) {
        self.attack = attack
        self.release = release
        self.value = value
    }

    @discardableResult
    mutating func follow(_ target: Double, after seconds: Double) -> Double {
        let time = target > value ? attack : release
        value += (target - value) * (1 - exp(-max(0, seconds) / max(0.001, time)))
        return value
    }
}

/// Reads a song a few seconds ahead of the speakers and knows the light for every moment near them.
///
/// Listening to the speakers instead would mean waiting for each tenth of a second of sound to be
/// over, so the lights would always trail the beat. Reading ahead keeps them on it, even when
/// wireless headphones play late.
final class LightScore: @unchecked Sendable {
    /// Readings for every second of the song.
    static let rate = 60.0
    private static let ahead = 300
    private static let batch = 60
    private static let capacity = 1024

    private struct Reading {
        var number = -1
        var bands = Bands()
    }

    private let queue = DispatchQueue(label: "Encore.LightScore", qos: .userInitiated)
    private let lock = NSLock()
    // Guarded by the lock.
    private var readings = [Reading](repeating: Reading(), count: LightScore.capacity)
    private var first = 0
    private var next = 0
    private var isReading = false
    private var hasEnded = false
    // Used on the queue only.
    private let url: URL
    private var file: AVAudioFile?
    private var splitter: BandSplitter?
    private var dimmers = [Dimmer(floor: -34, span: 20, expecting: -20), Dimmer(floor: -38, span: 20, expecting: -24),
                           Dimmer(floor: -52, span: 22, expecting: -40)]
    private var skyline = Skyline()

    init(_ url: URL) { self.url = url }

    /// The light for a moment of the song, dark when it hasn't been read yet.
    func bands(at seconds: Double) -> Bands {
        let number = max(0, Int((seconds * Self.rate).rounded()))
        keepAhead(of: number)
        lock.lock()
        defer { lock.unlock() }
        let reading = readings[number % Self.capacity]
        return reading.number == number ? reading.bands : Bands()
    }

    private func keepAhead(of number: Int) {
        lock.lock()
        // After a jump, reading starts again at the new place.
        if number < first || number > next {
            first = number
            next = number
            hasEnded = false
        }
        let wanted = !isReading && !hasEnded && next < number + Self.ahead
        if wanted { isReading = true }
        let place = next
        lock.unlock()
        guard wanted else { return }
        queue.async { [weak self] in self?.read(from: place) }
    }

    private func read(from place: Int) {
        let found = analyse(from: place)
        lock.lock()
        defer { lock.unlock() }
        isReading = false
        // Someone may have jumped elsewhere in the meantime.
        guard next == place else { return }
        for (offset, bands) in found.enumerated() { readings[(place + offset) % Self.capacity] = Reading(number: place + offset, bands: bands) }
        next = place + found.count
        first = max(first, next - Self.capacity)
        hasEnded = found.count < Self.batch
    }

    /// Works out one batch of readings. Fewer come back at the end of the song.
    private func analyse(from place: Int) -> [Bands] {
        if file == nil { file = try? AVAudioFile(forReading: url) }
        guard let file else { return [] }
        let format = file.processingFormat
        if splitter == nil { splitter = BandSplitter(sampleRate: format.sampleRate) }
        guard let splitter else { return [] }

        let half = BandSplitter.size / 2
        func centre(_ number: Int) -> Int64 { Int64((Double(number) * format.sampleRate / Self.rate).rounded()) }
        let count = (0..<Self.batch).prefix(while: { centre(place + $0) < file.length }).count
        guard count > 0 else { return [] }

        // Before the start and after the end there's silence.
        let from = centre(place) - Int64(half)
        let length = Int(centre(place + count - 1) - from) + half
        var mono = [Float](repeating: 0, count: length + 1)
        let skipped = Int(max(0, -from))
        let wanted = AVAudioFrameCount(max(0, min(Int64(length - skipped), file.length - max(0, from))))
        guard wanted > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: wanted) else { return [] }
        file.framePosition = max(0, from)
        guard (try? file.read(into: buffer, frameCount: wanted)) != nil, let channels = buffer.floatChannelData else { return [] }
        let share = 1 / Float(max(1, format.channelCount))
        let stride = buffer.stride
        for channel in 0..<Int(format.channelCount) {
            let samples = channels[channel]
            for index in 0..<Int(buffer.frameLength) { mono[skipped + index] += samples[index * stride] * share }
        }

        return mono.withUnsafeBufferPointer { samples in
            (0..<count).map { offset in
                let heard = splitter.split(samples.baseAddress! + Int(centre(place + offset) - from) - half)
                return Bands(low: dimmers[0].light(heard.low, after: 1 / Self.rate),
                             mid: dimmers[1].light(heard.mid, after: 1 / Self.rate),
                             high: dimmers[2].light(heard.high, after: 1 / Self.rate),
                             bars: skyline.heights(heard.bars, after: 1 / Self.rate))
            }
        }
    }
}
