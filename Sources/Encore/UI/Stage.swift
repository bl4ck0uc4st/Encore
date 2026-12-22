import AppKit
import SwiftUI

/// Draws hanging velvet once per colour and keeps the picture.
@MainActor
enum Velvet {
    private static var cache: [String: CGImage] = [:]

    static func image(_ gel: Gel, isLit: Bool = false) -> CGImage {
        let key = gel.rawValue + (isLit ? "+" : "")
        if let ready = cache[key] { return ready }
        let made = draw(isLit ? gel.lit : gel.cloth, width: 1500, height: 480, folds: 15)
        cache[key] = made
        return made
    }

    /// Every pixel's shade depends on where it falls across a fold. The folds sway a little and
    /// vary in width on the way down, so the cloth doesn't look like stripes.
    private static func draw(_ stops: Gel.Ramp, width: Int, height: Int, folds: Double) -> CGImage {
        let steps = 512
        var ramp = [SIMD3<Float>](repeating: .zero, count: steps)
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
                Cloth(gel: gel, isLit: false)
                gel.dim.opacity(0.62)
                if spot.isSearching && !reduceMotion {
                    TimelineView(.animation) { time in
                        light(at: sweep(time.date, in: space.size))
                    }
                } else {
                    light(at: CGPoint(x: space.size.width * spot.center.x, y: space.size.height * spot.center.y))
                }
                LinearGradient(stops: [.init(color: .black.opacity(0.30), location: 0), .init(color: .clear, location: 0.3),
                                       .init(color: .clear, location: 0.65), .init(color: .black.opacity(0.26), location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .frame(width: space.size.width, height: space.size.height)
            .clipped()
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func light(at point: CGPoint) -> some View {
        let size = spot.radius * 2
        return ZStack {
            Circle()
                .fill(gel.halo.opacity(0.42))
                .frame(width: size + 40, height: size + 40)
                .blur(radius: 46)
                .position(point)
            ZStack {
                Cloth(gel: gel, isLit: true)
                RadialGradient(stops: [.init(color: Color(hex: 0xFFF4DC, opacity: 0.86), location: 0), .init(color: Color(hex: 0xFFF0D0, opacity: 0.54), location: 0.5),
                                       .init(color: Color(hex: 0xFFE8C0, opacity: 0.18), location: 0.84), .init(color: Color(hex: 0xFFE8C0, opacity: 0), location: 1)],
                               center: .center, startRadius: 0, endRadius: spot.radius)
                    .frame(width: size, height: size)
                    .position(point)
            }
            .mask {
                Circle()
                    .frame(width: size, height: size)
                    .blur(radius: 6)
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

/// A stretch of velvet, lit or not. Both have exactly the same folds, so light can move over them.
struct Cloth: View {
    let gel: Gel
    let isLit: Bool

    var body: some View {
        Image(decorative: Velvet.image(gel, isLit: isLit), scale: 1)
            .resizable()
            .interpolation(.high)
    }
}

/// A curtain that is itself a progress bar: gold light creeps across as everything comes in.
struct ProgressCurtain: View {
    let gel: Gel
    /// Nil when nothing is running.
    let progress: Double?

    var body: some View {
        GeometryReader { space in
            ZStack(alignment: .leading) {
                Cloth(gel: gel, isLit: false)
                gel.dim.opacity(progress == nil ? 0.25 : 0.5)
                if let progress {
                    let edge = space.size.width * min(1, max(0.03, progress))
                    Cloth(gel: gel, isLit: true)
                        .mask(alignment: .leading) {
                            HStack(spacing: 0) {
                                Rectangle()
                                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 46)
                            }
                            .frame(width: edge + 23)
                        }
                }
                LinearGradient(colors: [.black.opacity(0.34), .black.opacity(0.08), .black.opacity(0.36)], startPoint: .top, endPoint: .bottom)
            }
            .animation(.easeInOut(duration: 0.6), value: progress)
        }
        .clipped()
        .accessibilityHidden(true)
        .allowsHitTesting(false)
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

/// Encore's progress bar: the picture itself. The part that has arrived is lit, the rest is dark,
/// and a bright edge marks where the light has reached.
struct LitArtwork: View {
    enum Mode { case moving, resting, finishing }

    let urls: [URL?]
    let progress: Double
    var symbol = "play.rectangle"
    var cornerRadius: CGFloat = 8
    var mode = Mode.moving
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { space in
            let width = space.size.width
            let shown = min(1, max(0, progress))
            ZStack(alignment: .leading) {
                if mode == .moving, shown > 0, shown < 1 {
                    Ellipse()
                        .fill(RadialGradient(colors: [Color(hex: 0xFFBE78, opacity: 0.6), .clear], center: .center, startRadius: 0, endRadius: space.size.height * 0.62))
                        .frame(width: space.size.height, height: space.size.height * 1.4)
                        .offset(x: width * shown - space.size.height / 2)
                }
                ZStack(alignment: .leading) {
                    Artwork(urls, symbol: symbol)
                        .saturation(0.1)
                        .overlay(Color.black.opacity(0.62))
                    Artwork(urls, symbol: symbol)
                        .overlay(Color.black.opacity(mode == .resting && shown < 1 ? 0.3 : 0))
                        .mask(alignment: .leading) {
                            HStack(spacing: 0) {
                                Rectangle()
                                if shown < 1 { LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 5) }
                            }
                            .frame(width: shown >= 1 ? width : max(0, width * shown))
                        }
                }
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                switch mode {
                case .moving where shown > 0 && shown < 1:
                    LightEdge().offset(x: width * shown - 20)
                case .finishing where !reduceMotion:
                    TimelineView(.animation) { time in
                        // Two edges meet in the middle, like the halves of a file being joined.
                        let turn = time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.8) / 1.8
                        let reach = 0.5 - 0.5 * cos(turn * .pi)
                        ZStack(alignment: .leading) {
                            LightEdge().offset(x: width * 0.5 * reach - 20)
                            LightEdge().offset(x: width * (1 - 0.5 * reach) - 20)
                        }
                        .opacity(1 - pow(turn, 6))
                    }
                default:
                    EmptyView()
                }
            }
            // The glow is taller than the picture and must not push it out of its row.
            .frame(width: width, height: space.size.height, alignment: .leading)
            .animation(reduceMotion ? nil : .linear(duration: 0.25), value: shown)
        }
        .accessibilityHidden(true)
    }

    private struct LightEdge: View {
        var body: some View {
            ZStack {
                LinearGradient(colors: [.clear, Theme.light.opacity(0.62), .clear], startPoint: .leading, endPoint: .trailing)
                Rectangle().fill(Color(hex: 0xFFEED0)).frame(width: 2)
            }
            .frame(width: 40)
            .blendMode(.plusLighter)
        }
    }
}
