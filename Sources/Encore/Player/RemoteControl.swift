import AppKit
import MediaPlayer

/// Connects the stage to the play and skip keys, headphones and the Now Playing box in Control Center.
@MainActor
final class RemoteControl {
    private weak var stage: StageModel?
    private var targets: [(MPRemoteCommand, Any)] = []

    func connect(_ stage: StageModel) {
        disconnect()
        self.stage = stage
        let center = MPRemoteCommandCenter.shared()
        on(center.togglePlayPauseCommand) { $0.toggle() }
        on(center.playCommand) { if !$0.isPlaying { $0.toggle() } }
        on(center.pauseCommand) { if $0.isPlaying { $0.toggle() } }
        on(center.nextTrackCommand) { $0.next() }
        on(center.previousTrackCommand) { $0.previous() }
        let move = center.changePlaybackPositionCommand
        targets.append((move, move.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let seconds = event.positionTime
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.stage?.seek(to: seconds) } }
            return .success
        }))
        update()
    }

    private func on(_ command: MPRemoteCommand, _ action: @escaping @MainActor (StageModel) -> Void) {
        targets.append((command, command.addTarget { [weak self] _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { if let stage = self?.stage { action(stage) } } }
            return .success
        }))
    }

    func update() {
        guard let stage, !targets.isEmpty, let piece = stage.piece else { return }
        MPRemoteCommandCenter.shared().nextTrackCommand.isEnabled = stage.list.following != nil
        var facts: [String: Any] = [
            MPMediaItemPropertyTitle: piece.title,
            MPMediaItemPropertyArtist: piece.artist,
            MPMediaItemPropertyPlaybackDuration: stage.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: stage.position,
            MPNowPlayingInfoPropertyPlaybackRate: stage.isPlaying ? 1.0 : 0.0,
        ]
        if let cover = stage.covers[stage.list.index], cover.size.width > 0 {
            facts[MPMediaItemPropertyArtwork] = Self.artwork(cover)
        }
        let center = MPNowPlayingInfoCenter.default()
        center.nowPlayingInfo = facts
        center.playbackState = stage.isPlaying ? .playing : (stage.scene == .show ? .paused : .stopped)
    }

    /// Control Center asks for the picture from a background thread, so this stays off the main one.
    private nonisolated static func artwork(_ cover: NSImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: cover.size) { _ in cover }
    }

    func disconnect() {
        guard !targets.isEmpty else { return }
        for (command, target) in targets { command.removeTarget(target) }
        targets = []
        stage = nil
        let center = MPNowPlayingInfoCenter.default()
        center.nowPlayingInfo = nil
        center.playbackState = .stopped
    }
}
