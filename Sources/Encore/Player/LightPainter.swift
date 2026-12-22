import CoreGraphics
import SwiftUI

extension Gel {
    /// The colour of a lamp behind this gel.
    var lamp: UInt32 {
        switch self {
        case .velvet: return 0xFF4A6E
        case .peacock: return 0x39B4F2
        case .fern: return 0x4BE08C
        case .house: return 0xFFB45E
        }
    }
}

/// Paints beams and pools of light once. After that they're only moved, stretched and dimmed, which
/// costs next to nothing.
@MainActor
enum LightPainter {
    /// The light every gel shines into.
    nonisolated static let amber: UInt32 = 0xFFC98A

    private static var beams: [UInt32: Image] = [:]
    private static var glows: [UInt32: Image] = [:]
    private static var spots: [Gel: Image] = [:]
    private static var swags: [Gel: Image] = [:]

    nonisolated static func parts(_ hex: UInt32) -> SIMD3<Float> { SIMD3(Float(hex >> 16 & 255), Float(hex >> 8 & 255), Float(hex & 255)) }

    /// A cone of light in slightly dusty air. The lamp is at the top in the middle.
    static func beam(_ hex: UInt32) -> Image {
        if let ready = beams[hex] { return ready }
        let colour = parts(hex) / 255, narrow = 0.055
        let made = paint(width: 256, height: 512) { x, y in
            let reach = narrow + (1 - narrow) * y
            let across = (x * 2 - 1) / reach
            guard abs(across) < 1 else { return .zero }
            let along = pow(narrow / reach, 0.5) * (1 - smooth(0.62, 1, y))
            let dust = 1 + 0.05 * sin(across * 11 + 1) + 0.04 * sin(across * 23 + 0.4)
            let body = 0.55 * pow(1 - across * across, 1.5) + 0.45 * exp(-across * across * 7)
            let white = Float(0.55 * exp(-across * across * 9) * (0.35 + 0.65 * (1 - y)))
            let lit = colour * (1 - white) + SIMD3(repeating: white)
            return SIMD4(lit, Float(min(1, max(0, body * along * dust))))
        }
        beams[hex] = made
        return made
    }

    /// A soft round light, used for pools on the floor and the glow of a lamp.
    static func glow(_ hex: UInt32) -> Image {
        if let ready = glows[hex] { return ready }
        let colour = parts(hex) / 255
        let made = paint(width: 128, height: 128) { x, y in
            let away = min(1, hypot(x * 2 - 1, y * 2 - 1))
            let fall = 1 - away
            return SIMD4(colour, Float(fall * fall * (0.55 + 0.45 * fall)))
        }
        glows[hex] = made
        return made
    }

    /// The follow spot where it falls on the velvet at the back: lit folds in a circle, and a glow around it.
    static func spot(_ gel: Gel) -> Image {
        if let ready = spots[gel] { return ready }
        let shades = VelvetRamp.shades(gel, isLit: true), warm = SIMD3<Float>(1, 0.93, 0.78)
        let made = paint(width: 512, height: 512) { x, y in
            let away = hypot(x * 2 - 1, y * 2 - 1) * spotSpread
            let fold = x * 6.5 + 0.10 * sin(y * 2.2 + x * 5) + 0.13 * sin(x * 13)
            let shade = shades[min(VelvetRamp.count - 1, Int((fold - fold.rounded(.down)) * Double(VelvetRamp.count)))] / 255
            // Bright light washes the colour out of the cloth in the middle.
            let wash = Float(0.52 - 0.34 * min(1, away))
            let cloth = shade * (1 - wash) + warm * wash
            let disc = Float(1 - smooth(0.95, 1.03, away))
            let halo = Float(0.20 * exp(-max(0, away - 1) * 4.5) * (1 - smooth(1.2, spotSpread, away)))
            let strength = max(disc * 0.80, halo)
            return SIMD4(cloth * disc + warm * (1 - disc), strength)
        }
        spots[gel] = made
        return made
    }

    /// The picture of the spot reaches this much further than the circle itself.
    static let spotSpread = 1.7

    /// One swag of the short curtain above the stage, with its amber trim.
    static func swag(_ gel: Gel) -> Image {
        if let ready = swags[gel] { return ready }
        let shades = VelvetRamp.shades(gel), trim = parts(0xD9A15E) / 255
        let made = paint(width: 420, height: 112) { x, y in
            let hang = sin(.pi * x)
            let hem = 0.62 + 0.36 * pow(hang, 0.8)
            // Pleats fan out from the two points the cloth hangs from.
            let fold = (x - 0.5) * (1 - 0.45 * y * hang) * 9 + 20
            let shade = shades[min(VelvetRamp.count - 1, Int((fold - fold.rounded(.down)) * Double(VelvetRamp.count)))] / 255
            let points = smooth(0, 0.07, x) * smooth(0, 0.07, 1 - x)
            let light = Float((0.42 + 0.58 * smooth(0, 1, y / hem)) * (0.66 + 0.34 * hang) * (0.45 + 0.55 * points) * 0.66)
            let braid = Float(smooth(hem - 0.14, hem - 0.10, y))
            let gold = trim * Float(0.52 + 0.34 * hang)
            return SIMD4(shade * light * (1 - braid) + gold * braid, Float(1 - smooth(hem - 0.03, hem, y)))
        }
        swags[gel] = made
        return made
    }

    nonisolated static func smooth(_ from: Double, _ to: Double, _ value: Double) -> Double {
        let share = min(1, max(0, (value - from) / (to - from)))
        return share * share * (3 - 2 * share)
    }

    /// Asks for the colour and opacity of every point. Both run from 0 to 1, and so do the places.
    private static func paint(width: Int, height: Int, _ colour: (_ x: Double, _ y: Double) -> SIMD4<Float>) -> Image {
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for row in 0..<height {
            for column in 0..<width {
                let found = colour((Double(column) + 0.5) / Double(width), (Double(row) + 0.5) / Double(height))
                let alpha = min(1, max(0, found.w)), offset = (row * width + column) * 4
                pixels[offset] = UInt8(min(255, max(0, found.x * alpha * 255)))
                pixels[offset + 1] = UInt8(min(255, max(0, found.y * alpha * 255)))
                pixels[offset + 2] = UInt8(min(255, max(0, found.z * alpha * 255)))
                pixels[offset + 3] = UInt8(alpha * 255)
            }
        }
        guard let picture = picture(pixels, width: width, height: height, hasAlpha: true) else { return Image(systemName: "circle") }
        return Image(decorative: picture, scale: 1)
    }

    nonisolated static func picture(_ pixels: [UInt8], width: Int, height: Int, hasAlpha: Bool) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        let info: CGImageAlphaInfo = hasAlpha ? .premultipliedLast : .noneSkipLast
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: info.rawValue), provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
