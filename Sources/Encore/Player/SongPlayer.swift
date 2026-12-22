import AVFoundation

/// Plays one sound file at a time and knows which moment is being heard.
@MainActor
final class SongPlayer: StagePlayer {
    private(set) var isPlaying = false
    private(set) var duration = 0.0
    var onChange: (() -> Void)?
    var onEnd: (() -> Void)?
    var onTrouble: ((StageTrouble) -> Void)?
    var volume = 1.0 { didSet { if joined != nil { applyVolume() } } }

    /// Tests render into memory, so they need no speakers.
    private let isOffline: Bool
    private var engine = AVAudioEngine()
    private var node = AVAudioPlayerNode()
    private var file: AVAudioFile?
    /// The format the node was connected with. Nil means it has to be connected again.
    private var joined: AVAudioFormat?
    private var watcher: NSObjectProtocol?
    private var fade: Task<Void, Never>?

    /// Goes up with every start and stop, so late messages from earlier ones are ignored.
    private var turn = 0
    /// Where the song waits while it isn't playing.
    private var rest = 0.0
    /// Where in the song the current stretch began, and when.
    private var start = 0.0
    private var startedAt = 0.0
    private var latency = 0.0

    init(isOffline: Bool = false) { self.isOffline = isOffline }

    // MARK: Opening

    /// Carries the file back from the thread that opened it. Only one side ever uses it.
    private struct Opened: @unchecked Sendable { let file: AVAudioFile }

    private nonisolated static func opened(_ url: URL) async throws -> Opened {
        Opened(file: try AVAudioFile(forReading: url))
    }

    func open(_ url: URL) async throws {
        silence()
        let found: AVAudioFile
        do {
            found = try await Self.opened(url).file
        } catch {
            throw FileManager.default.fileExists(atPath: url.path) ? StageTrouble.format : StageTrouble.missing
        }
        try Task.checkCancellation()
        guard found.length > 0 else { throw StageTrouble.format }
        file = found
        duration = SongClock.seconds(found.length, rate: found.processingFormat.sampleRate)
        rest = 0
        onChange?()
    }

    // MARK: Playing

    var position: Double {
        guard isPlaying else { return rest }
        var moment = start + (isOffline ? 0 : Self.now - startedAt)
        if let last = node.lastRenderTime, last.isSampleTimeValid, let own = node.playerTime(forNodeTime: last), own.sampleRate > 0 {
            moment = start + Double(own.sampleTime) / own.sampleRate
            // The last render was a few thousandths of a second ago, and the speakers are a little behind it.
            if !isOffline, last.isHostTimeValid { moment += Self.now - AVAudioTime.seconds(forHostTime: last.hostTime) - latency }
        }
        return min(duration, max(start, moment))
    }

    func play() throws {
        guard !isPlaying, file != nil else { return }
        // At the very end, playing means from the top.
        try begin(at: rest >= duration - 0.05 ? 0 : rest)
        onChange?()
    }

    func pause(over seconds: Double) {
        guard isPlaying else { return }
        rest = position
        isPlaying = false
        turn += 1
        if isOffline {
            node.stop()
        } else {
            ramp(to: 0, over: seconds) { [weak self] in
                self?.node.stop()
                self?.engine.pause()
            }
        }
        onChange?()
    }

    func seek(to seconds: Double) {
        let moment = min(duration, max(0, seconds))
        if isPlaying {
            do { try begin(at: moment) } catch { onTrouble?(.silent) }
        } else {
            rest = moment
        }
        onChange?()
    }

    func release() {
        silence()
        if let watcher { NotificationCenter.default.removeObserver(watcher) }
        watcher = nil
        if joined != nil { engine.stop() }
        joined = nil
        file = nil
    }

    /// Plays the rest of the file from a moment. Pausing and moving around both end up here, because a
    /// fresh stretch always knows exactly where it started.
    private func begin(at seconds: Double) throws {
        guard let file else { return }
        fade?.cancel()
        turn += 1
        let mine = turn
        let first = SongClock.frame(at: seconds, rate: file.processingFormat.sampleRate, length: file.length)
        do {
            if joined != nil { node.stop() }
            try wake(for: file.processingFormat)
        } catch {
            isPlaying = false
            rest = seconds
            throw StageTrouble.silent
        }
        node.scheduleSegment(file, startingFrame: first, frameCount: AVAudioFrameCount(clamping: file.length - first), at: nil,
                             completionCallbackType: .dataPlayedBack) { [weak self] _ in
            guard let self else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { self.finished(mine) } }
        }
        node.volume = first == 0 || isOffline ? 1 : 0
        node.play()
        if node.volume < 1 { ramp(to: 1, over: 0.05) }
        start = SongClock.seconds(first, rate: file.processingFormat.sampleRate)
        startedAt = Self.now
        isPlaying = true
    }

    private func finished(_ number: Int) {
        guard number == turn, isPlaying else { return }
        isPlaying = false
        rest = duration
        onChange?()
        onEnd?()
        guard !isPlaying, !isOffline else { return }
        // Keep the speakers awake for the next song, and let them rest when there is none.
        fade = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self, !self.isPlaying else { return }
            self.engine.pause()
        }
    }

    private func silence() {
        fade?.cancel()
        turn += 1
        isPlaying = false
        if joined != nil { node.stop() }
    }

    // MARK: The engine

    /// Connects the player for this format and starts the engine if it isn't running.
    private func wake(for format: AVAudioFormat) throws {
        if isOffline {
            if !engine.isInManualRenderingMode { try engine.enableManualRenderingMode(.offline, format: Self.memory, maximumFrameCount: 4096) }
        } else {
            // Starting without any output raises an exception that can't be caught, so look first.
            let output = engine.outputNode.outputFormat(forBus: 0)
            guard output.sampleRate > 0, output.channelCount > 0 else { throw StageTrouble.silent }
        }
        if joined != format {
            if engine.isRunning { engine.stop() }
            if node.engine == nil { engine.attach(node) } else { engine.disconnectNodeOutput(node) }
            engine.connect(node, to: engine.mainMixerNode, format: format)
            joined = format
            watchOutput()
        }
        applyVolume()
        if !engine.isRunning {
            engine.prepare()
            try engine.start()
        }
        latency = isOffline ? 0 : engine.outputNode.presentationLatency
    }

    /// Ears hear loudness on a curve, so the middle of the slider should sound like half.
    private func applyVolume() { engine.mainMixerNode.outputVolume = Float(volume * volume) }

    private func ramp(to target: Float, over seconds: Double, then finish: @escaping @MainActor () -> Void = {}) {
        fade?.cancel()
        let from = node.volume, steps = max(4, Int(seconds * 50))
        fade = Task { [weak self] in
            for step in 1...steps {
                try? await Task.sleep(for: .seconds(seconds / Double(steps)))
                guard !Task.isCancelled, let self else { return }
                self.node.volume = from + (target - from) * Float(step) / Float(steps)
            }
            finish()
        }
    }

    private func watchOutput() {
        guard watcher == nil, !isOffline else { return }
        watcher = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            guard let self else { return }
            // The engine waits for this call to return, so nothing may touch it from here.
            DispatchQueue.main.async { MainActor.assumeIsolated { self.outputChanged() } }
        }
    }

    /// Headphones came or went and the engine has stopped itself. A new one picks up at the same moment.
    private func outputChanged() {
        guard joined != nil else { return }
        let moment = isPlaying ? min(duration, start + Self.now - startedAt) : rest
        if let watcher { NotificationCenter.default.removeObserver(watcher) }
        watcher = nil
        fade?.cancel()
        turn += 1
        engine.stop()
        engine = AVAudioEngine()
        node = AVAudioPlayerNode()
        joined = nil
        guard isPlaying else { return }
        do {
            try begin(at: moment)
        } catch {
            onTrouble?(.silent)
        }
        onChange?()
    }

    private nonisolated static var now: Double { AVAudioTime.seconds(forHostTime: mach_absolute_time()) }
    private static let memory = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!

    #if DEBUG
    /// Plays into memory for a while and returns the loudest sample. For tests.
    func render(_ seconds: Double) throws -> Float {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 4096) else { return 0 }
        var left = Int(seconds * Self.memory.sampleRate), loudest: Float = 0
        while left > 0 {
            guard try engine.renderOffline(AVAudioFrameCount(min(left, 4096)), to: buffer) == .success, let samples = buffer.floatChannelData else { break }
            for index in 0..<Int(buffer.frameLength) { loudest = max(loudest, abs(samples[0][index])) }
            left -= Int(buffer.frameLength)
        }
        return loudest
    }
    #endif
}
