import AVFoundation
import SwiftUI

/// The moment that's showing. It changes many times a second, so only the few views that need it listen.
@MainActor
final class PlayClock: ObservableObject {
    @Published var now = 0.0
}

/// Plays a video from the web before anything of it is saved.
@MainActor
final class PreviewPlayer: ObservableObject {
    enum State: Equatable {
        case empty, opening, ready
        /// Nothing plays, but the timeline's pictures still show what's where.
        case unavailable
    }

    @Published private(set) var state = State.empty
    @Published private(set) var isPlaying = false
    @Published private(set) var isWaiting = false { didSet { if isWaiting != oldValue { checkPatience() } } }
    @Published var isMuted = false { didSet { player.isMuted = isMuted } }

    let player = AVPlayer()
    let clock = PlayClock()
    private(set) var duration = 0.0
    /// While something plays inside this part, it starts over at the end.
    var loop: ClipRange?
    /// Told when the preview starts to make a sound.
    var onPlay: (() -> Void)?

    /// Every way to play it, and those that haven't been tried yet.
    private var ways: [PreviewSource] = []
    private var others: [PreviewSource] = []
    private var opening: Task<Void, Never>?
    /// It was playing when it broke off.
    private var goesOn = false
    /// Hands out playlists for as long as the film is open.
    private var stream: PairStream?
    private var ticking: Any?
    private var watching: [NSKeyValueObservation] = []
    private var endings: [NSObjectProtocol] = []
    private var goal: (seconds: Double, isExact: Bool)?
    private var isSeeking = false
    private var patience: Task<Void, Never>?
    /// Waiting longer than this for one way is worse than trying the next.
    private static let longest = 12.0

    init() {
        player.actionAtItemEnd = .pause
        // Nothing here should show up on a television or in Control Center.
        player.allowsExternalPlayback = false
    }

    // MARK: Opening

    func open(_ sources: [PreviewSource], duration: Double, at start: Double) {
        close()
        self.duration = duration
        clock.now = start
        ways = sources
        others = sources
        tryNext()
    }

    func close() {
        letGo()
        ways = []
        others = []
        goesOn = false
        state = .empty
    }

    /// There's a way to play it, even if none worked just now.
    var canTryAgain: Bool { state == .unavailable && !ways.isEmpty }

    private func tryNext() {
        guard !others.isEmpty else { return state = .unavailable }
        state = .opening
        opening = Task { [weak self] in
            while let self, !Task.isCancelled, !self.others.isEmpty {
                if await self.opens(self.others.removeFirst()) { return }
            }
            guard !Task.isCancelled else { return }
            self?.state = .unavailable
        }
    }

    /// Apple's player waits forever for a piece that never comes, without calling that a failure.
    private func checkPatience(startingOver: Bool = false) {
        if startingOver || !(state == .ready && (isSeeking || (isPlaying && isWaiting))) {
            patience?.cancel()
            patience = nil
        }
        guard patience == nil, state == .ready, isSeeking || (isPlaying && isWaiting) else { return }
        patience = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.longest))
            guard !Task.isCancelled, let self else { return }
            self.patience = nil
            self.brokeOff(self.player.currentItem)
        }
    }

    /// A preview can end in the middle, for example when YouTube stops handing out one of its files. Another
    /// way takes over at the same moment.
    private func brokeOff(_ item: AVPlayerItem?) {
        guard state == .ready, item === player.currentItem else { return }
        NSLog("The preview broke off: \(item?.error?.localizedDescription ?? "no reason given")")
        let wasPlaying = isPlaying
        letGo()
        goesOn = wasPlaying
        tryNext()
    }

    private func letGo() {
        opening?.cancel()
        opening = nil
        halt()
        watching = []
        if let ticking { player.removeTimeObserver(ticking) }
        ticking = nil
        endings.forEach { NotificationCenter.default.removeObserver($0) }
        endings = []
        player.replaceCurrentItem(with: nil)
        stream = nil
        goal = nil
        isSeeking = false
        isWaiting = false
        checkPatience(startingOver: true)
    }

    private func opens(_ source: PreviewSource) async -> Bool {
        let asset: AVURLAsset
        switch source {
        case .film(let address, let agent):
            asset = AVURLAsset(url: address, options: agent.map { [AVURLAssetHTTPUserAgentKey: $0] })
        case .pair(let picture, let sound, let agent):
            guard let (film, stream) = try? await PairStream.open(picture: picture, sound: sound, agent: agent), !Task.isCancelled else { return false }
            asset = film
            self.stream = stream
        }
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = 8
        player.replaceCurrentItem(with: item)
        for _ in 0..<Int(Self.longest * 10) {
            switch item.status {
            case .readyToPlay:
                begin(with: item)
                return true
            case .failed:
                NSLog("The preview doesn't open this way: \(item.error?.localizedDescription ?? "no reason given")")
                return false
            default: break
            }
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled else { return false }
        }
        return false
    }

    private func begin(with item: AVPlayerItem) {
        ticking = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.tick(time.seconds) }
        }
        endings = [
            NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.ended() }
            },
            NotificationCenter.default.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main) { [weak self, weak item] _ in
                MainActor.assumeIsolated { self?.brokeOff(item) }
            },
        ]
        watching = [player.observe(\.timeControlStatus) { [weak self] player, _ in
            let isWaiting = player.timeControlStatus == .waitingToPlayAtSpecifiedRate
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.isWaiting = isWaiting } }
        }, item.observe(\.status) { [weak self] item, _ in
            guard item.status == .failed else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.brokeOff(item) } }
        }]
        state = .ready
        let start = clock.now
        if start > 0 { seek(to: start) }
        if goesOn { play() }
        goesOn = false
    }

    // MARK: Playing

    func toggle() {
        if canTryAgain {
            others = ways
            return tryNext()
        }
        isPlaying ? halt() : play()
    }

    func play() {
        guard state == .ready, !isPlaying else { return }
        if let loop, clock.now >= loop.end - 0.05, clock.now <= loop.end + 0.05 {
            seek(to: loop.start)
        } else if clock.now >= duration - 0.1 {
            seek(to: 0)
        }
        isPlaying = true
        onPlay?()
        player.play()
        checkPatience()
    }

    func halt() {
        if isPlaying { isPlaying = false }
        player.pause()
        checkPatience()
    }

    private func tick(_ seconds: Double) {
        guard isPlaying, !isSeeking, seconds.isFinite else { return }
        if let loop, clock.now >= loop.start - 0.05, clock.now < loop.end, seconds >= loop.end - 0.03 {
            seek(to: loop.start)
        } else {
            clock.now = min(duration, seconds)
        }
    }

    private func ended() {
        guard isPlaying else { return }
        if let loop, loop.end >= duration - 0.2 {
            seek(to: loop.start)
            player.play()
        } else {
            isPlaying = false
            clock.now = duration
        }
    }

    /// For previews and screenshots.
    func pretend(at seconds: Double) {
        state = .ready
        clock.now = seconds
    }

    // MARK: Going somewhere

    /// Goes to a moment. While something is dragged the picture follows as closely as it can, and the last
    /// place is always reached. A rough seek is quicker, because any frame nearby will do.
    func seek(to seconds: Double, isExact: Bool = true) {
        let place = min(duration, max(0, seconds))
        clock.now = place
        guard state == .ready else { return }
        goal = (place, isExact)
        if !isSeeking { follow() }
    }

    private func follow() {
        guard let next = goal else { return }
        goal = nil
        isSeeking = true
        checkPatience()
        // The very last moment has no frame.
        let time = CMTime(seconds: min(next.seconds, max(0, duration - 1.0 / 90_000)), preferredTimescale: 90_000)
        let slack = next.isExact ? CMTime.zero : CMTime(value: 1, timescale: 4)
        player.seek(to: time, toleranceBefore: slack, toleranceAfter: slack) { [weak self] _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.isSeeking = false
                    self.checkPatience(startingOver: true)
                    self.follow()
                }
            }
        }
    }
}
