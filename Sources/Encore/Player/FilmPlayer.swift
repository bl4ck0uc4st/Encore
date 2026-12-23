import AVFoundation
import QuartzCore

/// Plays one film at a time.
@MainActor
final class FilmPlayer: StagePlayer {
    let player = AVPlayer()
    private(set) var isPlaying = false
    private(set) var duration = 0.0
    /// Width over height, the way the film is meant to be seen.
    private(set) var ratio = 16.0 / 9
    var onChange: (() -> Void)?
    var onEnd: (() -> Void)?
    var onTrouble: ((StageTrouble) -> Void)?
    /// Ears hear loudness on a curve, so the middle of the slider should sound like half.
    var volume = 1.0 { didSet { if fade == nil { player.volume = loudness } } }

    private var loudness: Float { Float(volume * volume) }
    private var watchers: [NSObjectProtocol] = []
    private var fade: Task<Void, Never>?
    private var hasEnded = false
    private var frames: AVPlayerItemVideoOutput?

    init() { player.actionAtItemEnd = .pause }

    // MARK: Opening

    private struct Facts: Sendable {
        var seconds = 0.0
        var ratio: Double?
    }

    private nonisolated static func facts(_ asset: AVURLAsset) async throws -> Facts {
        guard (try? await asset.load(.isPlayable)) == true else { throw StageTrouble.format }
        var facts = Facts()
        if let length = try? await asset.load(.duration), length.isNumeric { facts.seconds = length.seconds }
        guard let picture = try? await asset.loadTracks(withMediaType: .video).first else { return facts }
        // Some films open but stay black, because this Mac has no decoder for them.
        guard (try? await picture.load(.isDecodable)) == true else { throw StageTrouble.picture }
        if let (size, turn) = try? await picture.load(.naturalSize, .preferredTransform) {
            let shown = CGRect(origin: .zero, size: size).applying(turn)
            if shown.width > 0, shown.height > 0 { facts.ratio = Double(shown.width / shown.height) }
        }
        return facts
    }

    func open(_ file: URL) async throws {
        silence()
        guard FileManager.default.fileExists(atPath: file.path) else { throw StageTrouble.missing }
        let asset = AVURLAsset(url: file)
        let facts = try await Self.facts(asset)
        try Task.checkCancellation()
        duration = facts.seconds
        ratio = facts.ratio ?? 16.0 / 9

        let item = AVPlayerItem(asset: asset)
        // Tiny copies of the picture tell the night around the screen which colours to catch.
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: 64, kCVPixelBufferHeightKey as String: 36,
        ])
        item.add(output)
        frames = output
        player.replaceCurrentItem(with: item)
        player.volume = loudness
        watch(item)
        hasEnded = false
        onChange?()
    }

    private func watch(_ item: AVPlayerItem) {
        let center = NotificationCenter.default
        watchers.append(center.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.ended() }
        })
        watchers.append(center.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.isPlaying = false
                self?.onTrouble?(.picture)
            }
        })
    }

    // MARK: Playing

    var position: Double {
        if hasEnded { return duration }
        let now = player.currentTime()
        return now.isNumeric ? min(max(0, now.seconds), max(duration, 0)) : 0
    }

    func play() throws {
        guard !isPlaying, player.currentItem != nil else { return }
        fade?.cancel()
        fade = nil
        player.volume = loudness
        if hasEnded {
            // At the very end, playing means from the top.
            hasEnded = false
            player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
        }
        isPlaying = true
        player.play()
        onChange?()
    }

    func pause(over seconds: Double) {
        guard isPlaying else { return }
        isPlaying = false
        let from = player.volume, steps = max(4, Int(seconds * 50))
        fade?.cancel()
        fade = Task { [weak self] in
            for step in 1...steps {
                try? await Task.sleep(for: .seconds(seconds / Double(steps)))
                guard !Task.isCancelled, let self else { return }
                self.player.volume = from * (1 - Float(step) / Float(steps))
            }
            guard let self else { return }
            self.player.pause()
            self.player.volume = self.loudness
            self.fade = nil
        }
        onChange?()
    }

    func seek(to seconds: Double) {
        hasEnded = false
        let moment = CMTime(seconds: min(duration, max(0, seconds)), preferredTimescale: 600)
        player.seek(to: moment, toleranceBefore: CMTime(seconds: 0.2, preferredTimescale: 600), toleranceAfter: CMTime(seconds: 0.2, preferredTimescale: 600))
        onChange?()
    }

    func release() {
        silence()
        player.replaceCurrentItem(with: nil)
        frames = nil
    }

    private func ended() {
        guard isPlaying else { return }
        isPlaying = false
        hasEnded = true
        onChange?()
        onEnd?()
    }

    private func silence() {
        fade?.cancel()
        fade = nil
        watchers.forEach { NotificationCenter.default.removeObserver($0) }
        watchers = []
        isPlaying = false
        player.pause()
    }

    // MARK: Light from the screen

    /// The average colours near the left and right edge of the frame showing now, from 0 to 1.
    func edges() -> (left: SIMD3<Double>, right: SIMD3<Double>)? {
        guard let frames else { return nil }
        let moment = frames.itemTime(forHostTime: CACurrentMediaTime())
        guard frames.hasNewPixelBuffer(forItemTime: moment),
              let picture = frames.copyPixelBuffer(forItemTime: moment, itemTimeForDisplay: nil) else { return nil }
        return Self.edges(of: picture)
    }

    nonisolated static func edges(of picture: CVPixelBuffer) -> (left: SIMD3<Double>, right: SIMD3<Double>)? {
        guard CVPixelBufferGetPixelFormatType(picture) == kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(picture, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(picture, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(picture) else { return nil }
        let width = CVPixelBufferGetWidth(picture), height = CVPixelBufferGetHeight(picture), stride = CVPixelBufferGetBytesPerRow(picture)
        guard width >= 8, height >= 4 else { return nil }

        func average(_ from: Double, _ to: Double) -> SIMD3<Double> {
            var sum = SIMD3<Double>.zero
            for row in 0..<8 {
                let line = base.advanced(by: (height * (2 * row + 1) / 16) * stride).assumingMemoryBound(to: UInt8.self)
                for column in 0..<6 {
                    let place = min(width - 1, Int(Double(width) * (from + (to - from) * (Double(column) + 0.5) / 6))) * 4
                    sum += SIMD3(Double(line[place + 2]), Double(line[place + 1]), Double(line[place]))
                }
            }
            return sum / (8 * 6 * 255)
        }
        return (average(0, 0.3), average(0.7, 1))
    }
}
