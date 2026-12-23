import AppKit
import SwiftUI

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
                    Rectangle().fill(Theme.track)
                    Image(systemName: symbol)
                        .font(.system(size: min(space.size.width, space.size.height) * 0.3, weight: .medium))
                        .foregroundStyle(Theme.faint.opacity(0.6))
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

/// A short label on a picture, such as a length or a format.
struct PictureTag: View {
    let text: String

    init(_ text: String) { self.text = text }
    init(seconds: Double) { text = Wording.clock(seconds) }

    var body: some View {
        Text(text)
            .font(.app(11.5, .bold))
            .monospacedDigit()
            .lineLimit(1)
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .frame(height: 22)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color(hex: 0x180822, opacity: 0.74)))
    }
}

/// Grey shapes with light passing over them, while something is on its way.
struct Placeholder: View {
    var radius: CGFloat = 10
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { time in
            let turn = time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(LinearGradient(colors: [Theme.track, Theme.hover, Theme.track],
                                     startPoint: UnitPoint(x: turn * 3 - 1.5, y: 0.4), endPoint: UnitPoint(x: turn * 3 - 0.5, y: 0.6)))
        }
        .accessibilityHidden(true)
    }
}
