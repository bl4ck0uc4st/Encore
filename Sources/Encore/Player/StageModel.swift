import AppKit
import SwiftUI

/// One evening in the open air: what's on, who plays it, and how far it has come.
@MainActor
final class StageModel: ObservableObject {
    enum Scene: Equatable {
        /// The moon is still behind the hills.
        case before
        case show
        /// Everything has been played.
        case after
        case trouble(StageTrouble)
    }

    let item: HistoryItem
    let board: LightBoard

    @Published private(set) var list: SetList
    @Published private(set) var scene = Scene.before
    @Published private(set) var isPlaying = false
    @Published private(set) var isReady = false
    @Published private(set) var ratio = 16.0 / 9
    @Published private(set) var covers: [Int: NSImage] = [:] {
        didSet { for (place, cover) in covers where colours[place] == nil { colours[place] = CoverColour.light(from: cover) } }
    }
    @Published private(set) var film: FilmPlayer?
    /// An animated GIF, which plays by itself.
    @Published private(set) var picture: NSImage?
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
    private var colours: [Int: Color] = [:]
    private let calm: Bool
    private var player: StagePlayer?
    private var score: LightScore?
    private var loading: Task<Void, Never>?
    private var lightsTimer: Task<Void, Never>?
    private let remote = RemoteControl()

    init(_ item: HistoryItem, list: SetList? = nil, board: LightBoard? = nil) {
        let board = board ?? LightBoard()
        self.item = item
        self.list = list ?? SetList(item)
        self.board = board
        volume = UserDefaults.standard.object(forKey: Self.volumeKey) as? Double ?? 0.85
        calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        board.reading = { [weak self] in self?.heard() }
    }

    /// Whether Encore can play a saved item itself. The rest opens in whatever app the Mac uses for it.
    static func canShow(_ item: HistoryItem) -> Bool {
        guard let first = SetList(item).current else { return false }
        return !["mkv", "webm", "avi"].contains(first.file.pathExtension.lowercased())
    }

    var piece: StagePiece? { list.current }
    /// Anything with a picture is shown on the big screen.
    var isFilm: Bool { piece?.kind != .sound }
    var isPicture: Bool { piece?.kind == .picture }
    var duration: Double { frozenPosition == nil ? (player?.duration ?? 0) : (piece?.duration ?? 0) }
    var position: Double { frozenPosition ?? player?.position ?? 0 }

    /// The colour of the light around the moon, taken from the cover.
    var glow: Color { colours[list.index] ?? Color(hex: 0xFF9A6A) }

    private func heard() -> Bands? {
        guard isPlaying, let score, let player else { return nil }
        return score.bands(at: player.position)
    }

    // MARK: The evening

    func begin() {
        remote.connect(self)
        load(after: 0.25)
    }

    /// Opens the current piece and starts it.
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
                if self.scene != .show { withAnimation(self.calm ? .easeOut(duration: 0.3) : .spring(duration: 1.3, bounce: 0.12)) { self.scene = .show } }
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
            withAnimation(calm ? .easeOut(duration: 0.3) : .easeInOut(duration: 1.4)) { scene = .after }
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

    /// Lets go of everything when the player closes.
    func leave() {
        loading?.cancel()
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
        list.restart()
        load()
    }

    /// Pauses without a word, when the player is put away.
    func rest() { if isPlaying { player?.pause() } }

    func shuffle() { list.shuffle(!list.isShuffled) }
    func repeatAll() { list.repeats.toggle() }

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

    // MARK: Pictures

    /// Sets a scene that doesn't move, for the pictures in the README.
    func pretend(_ scene: Scene, covers: [Int: NSImage], position: Double) {
        self.scene = scene
        self.covers = covers
        frozenPosition = position
        isPlaying = scene == .show
        isReady = true
        ratio = covers[list.index].map { Double($0.size.width / max(1, $0.size.height)) } ?? ratio
    }
}

/// Finds the colour a cover would shine in.
enum CoverColour {
    static func light(from cover: NSImage) -> Color {
        let side = 12
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return Color(hex: 0xFF9A6A) }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        cover.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        context.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()
        var sum = SIMD3<Double>.zero, weight = 0.0
        for x in 0..<side {
            for y in 0..<side {
                guard let colour = bitmap.colorAt(x: x, y: y) else { continue }
                let part = SIMD3(Double(colour.redComponent), Double(colour.greenComponent), Double(colour.blueComponent))
                // Vivid and bright spots say more about a cover than its background.
                let vivid = (part.max() - part.min()) * part.max()
                sum += part * (vivid + 0.02)
                weight += vivid + 0.02
            }
        }
        return shade(sum / max(weight, 0.0001))
    }

    /// Light is never dark, and a grey cover gives warm light.
    static func shade(_ colour: SIMD3<Double>) -> Color {
        let peak = max(colour.max(), 0.0001), vivid = (colour.max() - colour.min()) / peak
        let bright = colour / peak, warm = SIMD3(1.0, 0.62, 0.42)
        let mixed = bright * vivid + warm * (1 - vivid)
        return Color(.sRGB, red: mixed.x, green: mixed.y, blue: mixed.z)
    }
}
