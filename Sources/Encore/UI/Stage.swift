import AppKit
import SwiftUI

/// Draws hanging velvet once per colour and keeps the picture.
@MainActor
enum Velvet {
    private static var cache: [Gel: CGImage] = [:]

    static func image(_ gel: Gel) -> CGImage {
        if let ready = cache[gel] { return ready }
        let made = draw(gel, width: 1500, height: 480, folds: 15)
        cache[gel] = made
        return made
    }

    /// Every pixel's shade depends on where it falls across a fold. The folds sway a little and
    /// vary in width on the way down, so the cloth doesn't look like stripes.
    private static func draw(_ gel: Gel, width: Int, height: Int, folds: Double) -> CGImage {
        let steps = 512
        var ramp = [SIMD3<Float>](repeating: .zero, count: steps)
        let stops = gel.folds
        for index in 0..<steps {
            let place = Double(index) / Double(steps - 1)
            let upper = stops.firstIndex { $0.at >= place } ?? stops.count - 1
            let lower = max(0, upper - 1)
            let span = max(0.0001, stops[upper].at - stops[lower].at)
            let mix = Float(min(1, max(0, (place - stops[lower].at) / span)))
            let smooth = mix * mix * (3 - 2 * mix)
            func parts(_ hex: UInt32) -> SIMD3<Float> { SIMD3(Float(hex >> 16 & 255), Float(hex >> 8 & 255), Float(hex & 255)) }
            ramp[index] = parts(stops[lower].hex) * (1 - smooth) + parts(stops[upper].hex) * smooth
        }

        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            let drop = Double(y) / Double(height)
            for x in 0..<width {
                var fold = Double(x) / Double(width) * folds
                fold += 0.16 * sin(drop * 2.4 + fold * 0.9) * (0.35 + drop) + 0.13 * sin(fold * 2.1 + 0.6) + 0.05 * sin(fold * 5.3)
                let phase = fold - fold.rounded(.down)
                // A slow change from fold to fold, as if some hang further forward.
                let depth = Float(0.9 + 0.12 * sin(fold * 0.73 + 1.3))
                let shade = ramp[min(steps - 1, Int(phase * Double(steps)))] * depth
                let offset = (y * width + x) * 4
                pixels[offset] = UInt8(min(255, shade.x))
                pixels[offset + 1] = UInt8(min(255, shade.y))
                pixels[offset + 2] = UInt8(min(255, shade.z))
            }
        }
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let provider = CGDataProvider(data: Data(pixels) as CFData)!
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider,
                       decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    }
}

/// Where the follow spot points.
struct Spot: Equatable {
    var center = UnitPoint(x: 0.5, y: 0.5)
    var radius: CGFloat = 240
    var isSearching = false
    var brightness = 1.0
}

/// The curtain with one follow spot on it. While a link is being read, the light sweeps across
/// the cloth looking for the act.
struct StageBackdrop: View {
    let gel: Gel
    let spot: Spot
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { space in
            ZStack {
                curtain
                Color(hex: 0x12040A).opacity(0.62)
                if spot.isSearching && !reduceMotion {
                    TimelineView(.animation) { time in
                        light(at: sweep(time.date, in: space.size))
                    }
                } else {
                    light(at: CGPoint(x: space.size.width * spot.center.x, y: space.size.height * spot.center.y))
                }
                LinearGradient(colors: [.black.opacity(0.38), .clear, .clear, .black.opacity(0.28)], startPoint: .top, endPoint: .bottom)
            }
            .frame(width: space.size.width, height: space.size.height)
            .clipped()
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private var curtain: some View {
        Image(decorative: Velvet.image(gel), scale: 1)
            .resizable()
            .interpolation(.high)
    }

    private func light(at point: CGPoint) -> some View {
        ZStack {
            // A glow around the edge, then the lit cloth itself.
            Circle()
                .fill(Theme.light.opacity(0.34))
                .frame(width: spot.radius * 2.1, height: spot.radius * 2.1)
                .blur(radius: 44)
                .position(point)
            ZStack {
                curtain
                RadialGradient(colors: [Color(hex: 0xFFE8C4, opacity: 0.72), Color(hex: 0xFFCF98, opacity: 0.42), Color(hex: 0xFFBE8C, opacity: 0.30)],
                               center: .center, startRadius: 0, endRadius: spot.radius)
                    .frame(width: spot.radius * 2, height: spot.radius * 2)
                    .position(point)
            }
            .mask {
                Circle()
                    .frame(width: spot.radius * 2, height: spot.radius * 2)
                    .blur(radius: 5)
                    .position(point)
            }
        }
        .opacity(spot.brightness)
    }

    private func sweep(_ date: Date, in size: CGSize) -> CGPoint {
        let time = date.timeIntervalSinceReferenceDate
        return CGPoint(x: size.width * (0.5 + 0.33 * sin(time * 1.25)), y: size.height * (0.56 + 0.12 * sin(time * 2.1 + 0.8)))
    }
}

// MARK: - Artwork

/// Loads thumbnails and covers once and shares them between views.
@MainActor
final class ArtworkCache {
    static let shared = ArtworkCache()
    private let store = NSCache<NSURL, NSImage>()

    init() { store.countLimit = 400 }

    func ready(_ url: URL) -> NSImage? { store.object(forKey: url as NSURL) }

    func image(_ url: URL) async -> NSImage? {
        if let known = ready(url) { return known }
        let data = url.isFileURL ? try? Data(contentsOf: url) : try? await Web.get(url)
        guard let data, let image = NSImage(data: data), image.size.width > 0 else { return nil }
        // YouTube answers with a small grey picture when a large thumbnail doesn't exist.
        if url.lastPathComponent == "maxresdefault.jpg", image.size.width < 200 { return nil }
        store.setObject(image, forKey: url as NSURL)
        return image
    }
}

/// Shows the first address that loads, starting with whatever is already here.
struct Artwork: View {
    let urls: [URL]
    var symbol = "play.rectangle"
    @LocalState private var image: NSImage? = nil

    init(_ urls: [URL?], symbol: String = "play.rectangle") {
        self.urls = urls.compactMap { $0 }
        self.symbol = symbol
    }

    var body: some View {
        GeometryReader { space in
            ZStack {
                if let image = image ?? urls.lazy.compactMap({ ArtworkCache.shared.ready($0) }).first {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                } else {
                    Rectangle().fill(Color(hex: 0x2B272E))
                    Image(systemName: symbol)
                        .font(.system(size: min(space.size.width, space.size.height) * 0.3, weight: .light))
                        .foregroundStyle(.white.opacity(0.35))
                }
            }
            .frame(width: space.size.width, height: space.size.height)
            .clipped()
        }
        .task(id: urls) {
            // Show the quick, small one while the sharp one loads.
            for url in urls.reversed() where image == nil {
                if let found = await ArtworkCache.shared.image(url) { image = found }
            }
            for url in urls {
                guard !Task.isCancelled else { return }
                if let found = await ArtworkCache.shared.image(url) {
                    image = found
                    return
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// Encore's progress bar: the picture itself. The part that has arrived is lit, the rest is dark.
struct LitArtwork: View {
    let urls: [URL?]
    let progress: Double
    var symbol = "play.rectangle"
    var cornerRadius: CGFloat = 8
    /// A finishing step has no exact progress, so the light sweeps slowly instead.
    var isFinishing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { space in
            let edge = space.size.width * min(1, max(0, progress))
            ZStack(alignment: .leading) {
                Artwork(urls, symbol: symbol)
                    .saturation(0.12)
                    .brightness(-0.12)
                    .overlay(Color.black.opacity(0.58))
                Artwork(urls, symbol: symbol)
                    .mask(alignment: .leading) {
                        LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.9), .init(color: .clear, location: 1)],
                                       startPoint: .leading, endPoint: .trailing)
                            .frame(width: progress >= 1 ? space.size.width * 1.2 : edge)
                    }
                if progress > 0 && progress < 1 {
                    LinearGradient(colors: [.clear, Theme.light.opacity(0.85), .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 12)
                        .offset(x: edge - 9)
                        .blendMode(.plusLighter)
                }
                if isFinishing && !reduceMotion {
                    TimelineView(.animation) { time in
                        let turn = time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.2) / 2.2
                        LinearGradient(colors: [.clear, Theme.light.opacity(0.4), .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: space.size.width * 0.5)
                            .offset(x: space.size.width * (turn * 1.6 - 0.55))
                            .blendMode(.plusLighter)
                    }
                }
            }
            .animation(reduceMotion ? nil : .linear(duration: 0.25), value: progress)
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .accessibilityHidden(true)
    }
}
