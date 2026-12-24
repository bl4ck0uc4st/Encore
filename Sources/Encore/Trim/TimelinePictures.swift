import AVFoundation
import ImageIO
import SwiftUI

/// The pictures on the timeline. The small ones come first, in a fraction of a second, and sharper ones take
/// their place.
@MainActor
final class TimelinePictures: ObservableObject {
    /// Goes up whenever there's something new to draw.
    @Published private(set) var version = 0

    private var boards: [Storyboard] = []
    private var sheets: [URL: CGImage] = [:]
    private var asked: Set<URL> = []
    private var tiles: [URL: [Int: CGImage]] = [:]
    /// Frames taken from the film itself, for sites without a board.
    private var frames: [(seconds: Double, picture: CGImage)] = []
    private var tasks: [Task<Void, Never>] = []

    var isEmpty: Bool { sheets.isEmpty && frames.isEmpty }

    /// More sheets than this would take long to load and a lot of memory. A video has to run for hours to have them.
    private static let most = 48

    func open(_ media: MediaInfo) {
        close()
        let sorted = media.storyboards.sorted { $0.width < $1.width }
        if let quick = Storyboard.quickest(of: sorted) {
            var wanted = [quick]
            if let sharp = Storyboard.fitting(sorted.filter { $0.sheets.count <= Self.most }), sharp != quick { wanted.append(sharp) }
            boards = sorted
            tasks.append(Task { [weak self] in
                for board in wanted { await self?.load(board.sheets) }
            })
        } else if case .film(let address, let agent)? = media.previews.first(where: { if case .film(let place, _) = $0 { place.pathExtension != "m3u8" } else { false } }),
                  media.hasPicture, let duration = media.duration {
            tasks.append(Task { [weak self] in await self?.takeFrames(address, agent, duration) })
        }
    }

    func close() {
        tasks.forEach { $0.cancel() }
        tasks = []
        boards = []
        sheets = [:]
        asked = []
        tiles = [:]
        frames = []
        version += 1
    }

    // MARK: Looking

    /// The best picture of a moment that's here already.
    func picture(at seconds: Double) -> CGImage? {
        for board in boards.reversed() {
            let number = board.number(at: seconds), place = board.place(of: number)
            guard board.sheets.indices.contains(place.sheet), let sheet = sheets[board.sheets[place.sheet]] else { continue }
            let address = board.sheets[place.sheet], spot = place.row * board.columns + place.column
            if let known = tiles[address]?[spot] { return known }
            // The last sheet can be shorter than the others, and some are drawn larger than announced.
            let width = CGFloat(sheet.width) / CGFloat(board.columns), height = width * CGFloat(board.height) / CGFloat(board.width)
            let area = CGRect(x: CGFloat(place.column) * width, y: CGFloat(place.row) * height, width: width, height: height).integral
            guard area.maxY <= CGFloat(sheet.height) + 2, let tile = sheet.cropping(to: area) else { continue }
            tiles[address, default: [:]][spot] = tile
            return tile
        }
        return frames.min { abs($0.seconds - seconds) < abs($1.seconds - seconds) }?.picture
    }

    /// Fetches the largest picture of one moment, for when nothing can be played.
    func sharpen(at seconds: Double) {
        guard let board = boards.last else { return }
        let place = board.place(of: board.number(at: seconds))
        guard board.sheets.indices.contains(place.sheet), !asked.contains(board.sheets[place.sheet]) else { return }
        let sheet = board.sheets[place.sheet]
        tasks.append(Task { [weak self] in await self?.load([sheet]) })
    }

    // MARK: Fetching

    private func load(_ addresses: [URL]) async {
        let missing = addresses.filter { asked.insert($0).inserted }
        await withTaskGroup(of: (URL, CGImage?).self) { group in
            var waiting = missing.makeIterator()
            for _ in 0..<5 { if let next = waiting.next() { group.addTask { (next, await Self.fetch(next)) } } }
            for await (address, sheet) in group {
                guard !Task.isCancelled else { return }
                if let sheet {
                    sheets[address] = sheet
                    version += 1
                }
                if let next = waiting.next() { group.addTask { (next, await Self.fetch(next)) } }
            }
        }
    }

    private nonisolated static func fetch(_ address: URL) async -> CGImage? {
        guard let data = address.isFileURL ? try? Data(contentsOf: address) : try? await Web.get(address),
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }

    private func takeFrames(_ address: URL, _ agent: String?, _ duration: Double) async {
        let maker = AVAssetImageGenerator(asset: AVURLAsset(url: address, options: agent.map { [AVURLAssetHTTPUserAgentKey: $0] }))
        maker.appliesPreferredTrackTransform = true
        maker.maximumSize = CGSize(width: 320, height: 320)
        let count = 16, step = duration / Double(count)
        maker.requestedTimeToleranceBefore = CMTime(seconds: step / 2, preferredTimescale: 600)
        maker.requestedTimeToleranceAfter = CMTime(seconds: step / 2, preferredTimescale: 600)
        for await result in maker.images(for: (0..<count).map { CMTime(seconds: (Double($0) + 0.5) * step, preferredTimescale: 600) }) {
            guard !Task.isCancelled else { return }
            if case .success(let time, let picture, _) = result {
                frames.append((time.seconds, picture))
                version += 1
            }
        }
    }
}
