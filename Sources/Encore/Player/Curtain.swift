import CoreGraphics
import SwiftUI

/// How the two halves hang at one moment. Distances are shares of half the stage, measured from the
/// side: 1 is closed.
struct CurtainPose: Equatable {
    /// The top, held by the rail.
    var rail: Double
    /// How far the hem is from hanging straight down.
    var swing = 0.0
    /// A quicker wave between rail and hem.
    var ripple = 0.0

    /// Where the leading edge is at a height, from 0 at the rail to 1 at the hem.
    func edge(_ drop: Double) -> Double {
        min(1.06, max(0, rail + swing * pow(sin(drop * .pi / 2), 1.3) + ripple * 0.6 * sin(drop * .pi * 1.5)))
    }

    /// The halves overlap a little, so no light gets through.
    static let closed = 1.02
}

/// One trip along the rail. The rail pulls the top of the cloth; the hem follows like a pendulum, so it
/// trails behind, swings past and settles.
struct CurtainMotion: Equatable {
    struct Sway: Equatable {
        var swing = 0.0, swingSpeed = 0.0
        var ripple = 0.0, rippleSpeed = 0.0
    }

    var from: Double
    var to: Double
    var start: Date
    var duration: Double
    /// What was still swinging when this trip began.
    var carried = Sway()

    static let settling = 2.4

    var end: Date { start.addingTimeInterval(duration + Self.settling) }

    static func resting(at place: Double) -> CurtainMotion {
        CurtainMotion(from: place, to: place, start: .distantPast, duration: 0)
    }

    func pose(at date: Date) -> CurtainPose { state(after: date.timeIntervalSince(start)).pose }

    /// The same cloth, sent somewhere else from wherever it is now.
    func turned(to place: Double, at date: Date, duration: Double) -> CurtainMotion {
        let now = state(after: date.timeIntervalSince(start))
        return CurtainMotion(from: now.pose.rail, to: place, start: date, duration: duration, carried: now.sway)
    }

    func state(after seconds: Double) -> (pose: CurtainPose, sway: Sway) {
        guard seconds > 0 else { return (CurtainPose(rail: from, swing: carried.swing, ripple: carried.ripple), carried) }
        guard seconds < duration + 8 else { return (CurtainPose(rail: to), Sway()) }
        let step = 1.0 / 240
        var sway = carried, place = from, speed = 0.0, time = 0.0
        while time < seconds {
            let next = rail(time + step)
            let newSpeed = (next - place) / step
            let push = (newSpeed - speed) / step
            place = next
            speed = newSpeed
            // Two damped pendulums: the whole cloth, and the wave running through it.
            sway.swingSpeed += (-27 * sway.swing - 3.9 * sway.swingSpeed - push) * step
            sway.swing += sway.swingSpeed * step
            sway.rippleSpeed += (-182 * sway.ripple - 6.5 * sway.rippleSpeed - 1.4 * push) * step
            sway.ripple += sway.rippleSpeed * step
            time += step
        }
        return (CurtainPose(rail: rail(seconds), swing: sway.swing, ripple: sway.ripple), sway)
    }

    /// Slow to start and slow to stop, like something heavy.
    private func rail(_ seconds: Double) -> Double {
        guard duration > 0 else { return to }
        let share = min(1, max(0, seconds / duration))
        let eased = share < 0.5 ? 4 * share * share * share : 1 - pow(2 - 2 * share, 3) / 2
        return from + (to - from) * eased
    }
}

// MARK: - Cloth

/// Paints velvet that is being gathered. Folds the leading edge hasn't reached hang where they always
/// did; the ones it has pushed together get narrow and deep.
@MainActor
final class ClothPainter {
    private static var painters: [String: ClothPainter] = [:]
    static func painter(for gel: Gel, isLit: Bool = false) -> ClothPainter {
        let key = gel.rawValue + (isLit ? "+" : "")
        if let ready = painters[key] { return ready }
        let made = ClothPainter(gel, isLit)
        painters[key] = made
        return made
    }

    /// The same number of folds as the curtain on every other screen.
    private static let folds = 15.0
    private static let steps = 1024
    private static let points = 72

    private let ramp: [SIMD3<Float>]
    /// For each half, everything about the folds that doesn't depend on the height.
    private let base: [[Float]]
    private let sine: [[Float]]
    private let cosine: [[Float]]
    private let depth: [[Float]]

    private init(_ gel: Gel, _ isLit: Bool) {
        ramp = VelvetRamp.shades(gel, isLit: isLit)
        var base = [[Float]](), sine = [[Float]](), cosine = [[Float]](), depth = [[Float]]()
        for isRight in [false, true] {
            let places = (0..<Self.steps).map { index -> Double in
                let along = Double(index) / Double(Self.steps - 1) * Self.folds / 2
                return isRight ? Self.folds - along : along
            }
            base.append(places.map { Float($0 + 0.13 * sin($0 * 2.1 + 0.6) + 0.05 * sin($0 * 5.3)) })
            sine.append(places.map { Float(sin($0 * 0.9)) })
            cosine.append(places.map { Float(cos($0 * 0.9)) })
            depth.append(places.map { Float(0.9 + 0.12 * sin($0 * 0.73 + 1.3)) })
        }
        (self.base, self.sine, self.cosine, self.depth) = (base, sine, cosine, depth)
    }

    /// `gathered` is how much of half the stage one half takes up when it's fully open. The picture is
    /// opaque; whoever draws it cuts out the leading edges.
    func image(_ pose: CurtainPose, gathered: Double, columns: Int, rows: Int) -> CGImage? {
        let half = max(1, columns / 2), columns = half * 2, rows = max(2, rows)
        var pixels = [UInt8](repeating: 255, count: columns * rows * 4)
        var ends = [Float](repeating: 0, count: Self.points + 1)
        var widths = [Float](repeating: 0, count: Self.points)
        let points = Float(Self.points), last = Float(Self.steps - 1), tight = Float(gathered)

        pixels.withUnsafeMutableBufferPointer { out in
            for row in 0..<rows {
                let drop = Double(row) / Double(rows - 1)
                let edge = Float(max(0.02, pose.edge(drop)))
                let done = Float(min(1, max(0, (1 - Double(edge)) / max(0.01, 1 - gathered))))
                var total: Float = 0
                for point in 0..<Self.points {
                    let along = (Float(point) + 0.5) / points
                    let ease = min(1, max(0, (along - (1.08 - done * 1.16) + 0.16) / 0.32))
                    let width = 1 + (tight - 1) * ease * ease * (3 - 2 * ease)
                    widths[point] = width
                    total += width
                    ends[point + 1] = total
                }
                let scale = edge * points / total
                let sway = Float(0.16 * (0.35 + drop)), sineDrop = Float(sin(drop * 2.4)), cosineDrop = Float(cos(drop * 2.4))

                var point = 0
                for column in 0..<half {
                    let place = min(total, (Float(column) + 0.5) / Float(half) * points / scale)
                    while point < Self.points - 1, ends[point + 1] < place { point += 1 }
                    let along = min(1, (Float(point) + (place - ends[point]) / widths[point]) / points)
                    let index = Int(along * last)
                    // Gathered cloth has deeper shadows between its folds.
                    let squeeze = 1 - min(1, widths[point] * scale)
                    for side in 0..<2 {
                        let fold = base[side][index] + sway * (sineDrop * cosine[side][index] + cosineDrop * sine[side][index])
                        let phase = fold - fold.rounded(.down)
                        let hollow = abs(phase - 0.5) * 2
                        let light = depth[side][index] * (1 - 0.42 * squeeze * hollow * hollow)
                        let shade = ramp[min(VelvetRamp.count - 1, Int(phase * Float(VelvetRamp.count)))] * light
                        let offset = (row * columns + (side == 0 ? column : columns - 1 - column)) * 4
                        out[offset] = UInt8(min(255, max(0, shade.x)))
                        out[offset + 1] = UInt8(min(255, max(0, shade.y)))
                        out[offset + 2] = UInt8(min(255, max(0, shade.z)))
                    }
                }
            }
        }
        return LightPainter.picture(pixels, width: columns, height: rows, hasAlpha: false)
    }
}

/// The shades across one fold, as `Velvet` mixes them.
enum VelvetRamp {
    static let count = 512

    static func shades(_ gel: Gel, isLit: Bool = false) -> [SIMD3<Float>] {
        let stops = isLit ? gel.lit : gel.cloth
        return (0..<count).map { index in
            let place = Double(index) / Double(count - 1)
            let upper = stops.firstIndex { $0.at >= place } ?? stops.count - 1
            let lower = max(0, upper - 1)
            let share = Float(min(1, max(0, (place - stops[lower].at) / max(0.0001, stops[upper].at - stops[lower].at))))
            let mix = share * share * (3 - 2 * share)
            return LightPainter.parts(stops[lower].hex) * (1 - mix) + LightPainter.parts(stops[upper].hex) * mix
        }
    }
}
