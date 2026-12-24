import Foundation

/// The shape a part is saved in. Phones want tall films, so only a slice of a wide one is kept for them.
enum FrameShape: String, Codable, Hashable, CaseIterable, Identifiable {
    case original, tall, square

    var id: String { rawValue }

    var label: String {
        switch self {
        case .original: return "As it is"
        case .tall: return "Tall, for Shorts and Reels"
        case .square: return "Square"
        }
    }

    /// Width and height of the finished film.
    var size: (width: Int, height: Int)? {
        switch self {
        case .original: return nil
        case .tall: return (1080, 1920)
        case .square: return (1080, 1080)
        }
    }

    private var ratio: Double? { size.map { Double($0.width) / Double($0.height) } }

    /// The slice that stays, in parts of the whole picture. `place` runs from 0, the left or top end, to 1.
    func slice(of picture: Double, at place: Double) -> CGRect {
        guard let ratio, picture > 0, abs(picture - ratio) > 0.01 else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
        let place = min(1, max(0, place))
        if picture > ratio {
            let width = ratio / picture
            return CGRect(x: (1 - width) * place, y: 0, width: width, height: 1)
        }
        let height = picture / ratio
        return CGRect(x: 0, y: (1 - height) * place, width: 1, height: height)
    }

    /// The same slice in FFmpeg's words, brought to the size phones expect.
    func filter(for picture: Double, at place: Double) -> String? {
        guard let size, let ratio, picture > 0, abs(picture - ratio) > 0.01 else { return nil }
        let shape = "\(size.width)/\(size.height)", spot = String(format: "%.4f", min(1, max(0, place)))
        let cut = picture > ratio ? "crop=2*trunc(ih*\(shape)/2):ih:(iw-ow)*\(spot):0" : "crop=iw:2*trunc(iw/(\(shape))/2):0:(ih-oh)*\(spot)"
        return "\(cut),scale=\(size.width):\(size.height):flags=lanczos,setsar=1"
    }
}
