import Foundation

/// What the stage needs from anything that plays, whether it's a song or a film.
@MainActor
protocol StagePlayer: AnyObject {
    var isPlaying: Bool { get }
    /// The moment being heard or seen now, in seconds.
    var position: Double { get }
    var duration: Double { get }
    /// From 0 to 1, as the slider shows it.
    var volume: Double { get set }
    /// Playing, paused or moved to another moment.
    var onChange: (() -> Void)? { get set }
    /// It played to its end.
    var onEnd: (() -> Void)? { get set }
    /// It had to stop, for example because the last speakers went away.
    var onTrouble: ((StageTrouble) -> Void)? { get set }

    func open(_ file: URL) async throws
    func play() throws
    /// Fades out first. Sound that stops dead makes a click.
    func pause(over seconds: Double)
    func seek(to seconds: Double)
    /// Lets go of the speakers and the file.
    func release()
}

extension StagePlayer {
    func pause() { pause(over: 0.16) }
}

/// Why something can't go on.
enum StageTrouble: Error, Equatable {
    /// macOS doesn't read this kind of file.
    case format
    /// The file opens, but this Mac can't show its picture.
    case picture
    case missing
    /// There's nothing to play sound through.
    case silent
}
