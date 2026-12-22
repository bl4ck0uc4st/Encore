import AppKit
import SwiftUI

/// One visit to the stage: what's on, who plays it, and where the curtain is.
@MainActor
final class StageModel: ObservableObject {
    enum Scene: Equatable {
        /// The curtain is closed and the title stands in the light.
        case before
        case show
        /// Everything has been played. The curtain is closed again.
        case after
        case trouble(StageTrouble)
    }

    let item: HistoryItem
    let gel: Gel
    let board: LightBoard

    @Published private(set) var list: SetList
    @Published private(set) var scene = Scene.before
    @Published private(set) var isPlaying = false
    @Published private(set) var isReady = false
    @Published private(set) var ratio = 16.0 / 9
    @Published private(set) var covers: [Int: NSImage] = [:]
    @Published private(set) var film: FilmPlayer?
    /// An animated GIF, which plays by itself.
    @Published private(set) var picture: NSImage?
    @Published private(set) var curtain = CurtainMotion.resting(at: CurtainPose.closed)
    @Published private(set) var isCurtainMoving = false
    @Published private(set) var areLightsMoving = false
    @Published var volume: Double {
        didSet {
            player?.volume = volume
            UserDefaults.standard.set(volume, forKey: Self.volumeKey)
        }
    }

    /// For pictures: holds the clock still.
    private(set) var frozenPosition: Double?

    private static let volumeKey = "stageVolume"
    private let calm: Bool
    private var player: StagePlayer?
    private var score: LightScore?
    private var loading: Task<Void, Never>?
    private var curtainTimer: Task<Void, Never>?
    private var lightsTimer: Task<Void, Never>?
    private var gathered = 0.2
    private let remote = RemoteControl()

    init(_ item: HistoryItem, list: SetList? = nil, board: LightBoard? = nil) {
        let board = board ?? LightBoard()
        self.item = item
        self.list = list ?? SetList(item)
        self.board = board
        gel = item.kind == .video ? .velvet : (item.kind == .audio ? .peacock : (item.subtitle == "Spotify" || item.kind == .song ? .fern : .velvet))
        volume = UserDefaults.standard.object(forKey: Self.volumeKey) as? Double ?? 0.85
        calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        board.reading = { [weak self] in self?.heard() }
    }

    /// Whether the stage can show a saved item. The rest opens in whatever app the Mac uses for it.
    static func canShow(_ item: HistoryItem) -> Bool {
        guard let first = SetList(item).current else { return false }
        return !["mkv", "webm", "avi"].contains(first.file.pathExtension.lowercased())
    }

    var piece: StagePiece? { list.current }
    /// The house goes dark and the screen comes down for anything with a picture.
    var isFilm: Bool { piece?.kind != .sound }
    var isPicture: Bool { piece?.kind == .picture }
    var duration: Double { frozenPosition == nil ? (player?.duration ?? 0) : (piece?.duration ?? 0) }
    var position: Double { frozenPosition ?? player?.position ?? 0 }

    private func heard() -> Bands? {
        guard isPlaying, let score, let player else { return nil }
        return score.bands(at: player.position)
    }

    // MARK: The evening

    func begin() {
        remote.connect(self)
        load(after: 1.15)
    }

    /// Opens the current piece and starts it. The first one waits long enough for people to read the title.
    private func load(after pause: Double = 0) {
        loading?.cancel()
        let earlier = player
        isReady = false
        guard let piece else { return stop(for: .missing) }
        let place = list.index
        loading = Task { [weak self] in
            earlier?.pause()
            async let patience: Void? = try? await Task.sleep(for: .seconds(pause))
            guard let self else { return }
            do {
                if piece.kind == .picture {
                    guard let picture = NSImage(contentsOf: piece.file), picture.size.height > 0 else { throw StageTrouble.format }
                    self.take(nil)
                    self.picture = picture
                    self.ratio = Double(picture.size.width / picture.size.height)
                } else {
                    let player: StagePlayer = piece.kind == .film ? (self.film ?? FilmPlayer()) : ((earlier as? SongPlayer) ?? SongPlayer())
                    try await player.open(piece.file)
                    guard !Task.isCancelled else { return }
                    self.take(player)
                }
                _ = await patience
                guard !Task.isCancelled, place == self.list.index else { return }
                self.isReady = true
                self.raise()
                if self.scene != .show { withAnimation(.easeOut(duration: 0.35)) { self.scene = .show } }
                // The first note comes as the cloth starts to move.
                if !self.calm, self.isCurtainMoving { try? await Task.sleep(for: .seconds(0.45)) }
                guard !Task.isCancelled else { return }
                try self.player?.play()
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                self.refused(place, (error as? StageTrouble) ?? .format)
            }
        }
        describe(place, piece)
    }

    private func take(_ next: StagePlayer?) {
        if let player, player !== next {
            player.onEnd = nil
            player.onChange = nil
            player.onTrouble = nil
            player.release()
        }
        player = next
        film = next as? FilmPlayer
        picture = nil
        ratio = (next as? FilmPlayer)?.ratio ?? 1
        score = next is SongPlayer ? piece.map { LightScore($0.file) } : nil
        next?.volume = volume
        next?.onChange = { [weak self] in self?.refresh() }
        next?.onEnd = { [weak self] in self?.finished() }
        next?.onTrouble = { [weak self] trouble in self?.stop(for: trouble) }
        refresh()
    }

    /// Fills in what the file says about itself, and its cover.
    private func describe(_ place: Int, _ piece: StagePiece) {
        guard covers[place] == nil else { return }
        let fallback = item.artworkURL
        Task { [weak self] in
            if piece.kind == .sound {
                let tags = await SongTags.read(piece.file)
                if let self, self.list.isPlaylist { self.list.describe(place, with: tags) }
                if let data = await SongTags.cover(piece.file), let picture = NSImage(data: data) {
                    self?.covers[place] = picture
                    self?.remote.update()
                    return
                }
            }
            guard let fallback, let picture = await ArtworkCache.shared.image(fallback) else { return }
            self?.covers[place] = picture
            self?.remote.update()
        }
    }

    private func finished() {
        if list.advance() {
            load(after: 0.4)
        } else {
            lower()
            withAnimation(.easeOut(duration: 0.5).delay(calm ? 0 : 1.5)) { scene = .after }
            remote.update()
        }
    }

    private func refused(_ place: Int, _ trouble: StageTrouble) {
        list.refuse(place)
        // One bad file shouldn't end the evening.
        if list.isPlaylist, trouble != .silent, list.advance() { return load() }
        stop(for: trouble)
    }

    private func stop(for trouble: StageTrouble) {
        player?.pause()
        lower()
        withAnimation(.easeOut(duration: 0.4)) { scene = .trouble(trouble) }
    }

    private func refresh() {
        let playing = player?.isPlaying ?? false
        if playing != isPlaying { isPlaying = playing }
        lightsTimer?.cancel()
        if playing {
            areLightsMoving = true
        } else if areLightsMoving {
            lightsTimer = Task { [weak self] in
                try? await Task.sleep(for: .seconds(LightBoard.settling))
                guard !Task.isCancelled else { return }
                self?.areLightsMoving = false
            }
        }
        remote.update()
        objectWillChange.send()
    }

    /// Lets go of everything when the stage closes.
    func leave() {
        loading?.cancel()
        curtainTimer?.cancel()
        lightsTimer?.cancel()
        remote.disconnect()
        player?.onEnd = nil
        player?.onChange = nil
        player?.onTrouble = nil
        player?.release()
        player = nil
        film = nil
        isPlaying = false
    }

    // MARK: Controls

    func toggle() {
        switch scene {
        case .after: again()
        case .show:
            guard let player, isReady else { return }
            if player.isPlaying { player.pause() } else { do { try player.play() } catch { stop(for: .silent) } }
        default: break
        }
    }

    /// What the app is named after.
    func again() {
        list.pick(0)
        load(after: 0.1)
    }

    func next() {
        if list.advance() { load() }
    }

    func previous() {
        if list.goBack(from: position) { load() } else { seek(to: 0) }
    }

    func pick(_ place: Int) {
        guard place != list.index || scene != .show else { return toggle() }
        if list.pick(place) { load() }
    }

    func seek(to seconds: Double) { player?.seek(to: seconds) }
    func skip(_ seconds: Double) { seek(to: position + seconds) }

    // MARK: The curtain

    /// How far the open curtain gathers depends on the size of the window.
    func fit(_ gathered: Double) {
        guard abs(gathered - self.gathered) > 0.0005 else { return }
        self.gathered = gathered
        if !isCurtainMoving, curtain.to < 0.9 { curtain = .resting(at: gathered) }
    }

    private func raise() { move(to: gathered, over: 2.0) }
    private func lower() { move(to: CurtainPose.closed, over: 1.9) }

    private func move(to place: Double, over seconds: Double) {
        guard abs(curtain.to - place) > 0.001 else { return }
        curtainTimer?.cancel()
        guard !calm else {
            withAnimation(.easeInOut(duration: 0.3)) { curtain = .resting(at: place) }
            return
        }
        curtain = curtain.turned(to: place, at: Date(), duration: seconds)
        isCurtainMoving = true
        curtainTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds + CurtainMotion.settling))
            guard !Task.isCancelled, let self else { return }
            self.isCurtainMoving = false
            self.curtain = .resting(at: self.curtain.to)
        }
    }

    // MARK: Pictures

    /// Sets a scene that doesn't move, for the pictures in the README.
    func pretend(_ scene: Scene, covers: [Int: NSImage], position: Double) {
        self.scene = scene
        self.covers = covers
        frozenPosition = position
        isPlaying = scene == .show
        isReady = true
        ratio = covers[list.index].map { Double($0.size.width / max(1, $0.size.height)) } ?? ratio
        curtain = .resting(at: scene == .show ? gathered : CurtainPose.closed)
    }
}
