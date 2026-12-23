import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI

/// A QR code as a grid of squares, so it can be drawn sharp at any size.
struct QRCode: Equatable {
    /// Squares on each side, without the empty border.
    let size: Int
    private let dark: [Bool]

    init?(_ text: String) {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let picture = filter.outputImage, picture.extent.width >= 21, picture.extent.width == picture.extent.height,
              let image = CIContext(options: [.useSoftwareRenderer: true]).createCGImage(picture, from: picture.extent) else { return nil }
        // One grey byte per square, starting at the top left.
        let side = image.width
        var grey = [UInt8](repeating: 255, count: side * side)
        let isDrawn = grey.withUnsafeMutableBytes { place -> Bool in
            guard let context = CGContext(data: place.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.interpolationQuality = .none
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        // The first dark square is the corner of the code. The border around it is the same on every side.
        guard isDrawn, let first = grey.firstIndex(where: { $0 < 128 }) else { return nil }
        let border = first / side, size = side - border * 2
        guard first % side == border, size >= 21 else { return nil }
        self.size = size
        dark = (0..<size * size).map { grey[($0 / size + border) * side + $0 % size + border] < 128 }
    }

    func isDark(_ x: Int, _ y: Int) -> Bool { dark[y * size + x] }

    /// The three big squares a camera looks for first.
    func isEye(_ x: Int, _ y: Int) -> Bool { (x < 7 && (y < 7 || y >= size - 7)) || (x >= size - 7 && y < 7) }
}

/// The code in velvet and ink. Every square covers whole pixels, so its edges stay sharp.
struct QRCodeView: View {
    let code: QRCode

    var body: some View {
        Canvas { context, space in
            let square = (min(space.width, space.height) / CGFloat(code.size)).rounded(.down)
            let left = ((space.width - square * CGFloat(code.size)) / 2).rounded()
            let top = ((space.height - square * CGFloat(code.size)) / 2).rounded()
            var eyes = Path(), rest = Path()
            for y in 0..<code.size {
                for x in 0..<code.size where code.isDark(x, y) {
                    let spot = CGRect(x: left + CGFloat(x) * square, y: top + CGFloat(y) * square, width: square, height: square)
                    if code.isEye(x, y) { eyes.addRect(spot) } else { rest.addRect(spot) }
                }
            }
            let sharp = FillStyle(eoFill: false, antialiased: false)
            context.fill(rest, with: .color(Color(hex: 0x2A1631)), style: sharp)
            context.fill(eyes, with: .color(Color(hex: 0x8A0F2B)), style: sharp)
        }
        .accessibilityElement()
        .accessibilityLabel("Code to scan with your phone's camera")
        .accessibilityAddTraits(.isImage)
    }
}
