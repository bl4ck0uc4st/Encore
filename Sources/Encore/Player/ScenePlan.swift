import CoreGraphics
import Foundation

/// Where everything stands in the open air, worked out from the size of the space alone.
struct ScenePlan: Equatable {
    /// The strip with the buttons at the bottom.
    static let controls: CGFloat = 112
    /// The strip at the top that the window is moved by.
    static let top: CGFloat = 58
    /// How far the buttons stay away from the sides.
    static let margin: CGFloat = 36
    /// The button back to the app: as far from the top as from the side, and in line with everything at the bottom.
    /// In a window it lies below the three window buttons, and in full screen the title bar that slides in doesn't
    /// reach it. So it has the same place in both.
    static let wayBack = CGRect(x: margin, y: margin, width: 94, height: 34)
    /// Width over height of the drawn meadow, and how far down it the hills and the people are.
    static let shape: CGFloat = 1600.0 / 560
    static let hills: CGFloat = 0.507
    static let people: CGFloat = 0.79

    var size: CGSize
    /// The picture of the meadow, a little wider than the window.
    var meadow: CGRect
    /// The top of the hills in the middle, where the moon comes up.
    var horizon: CGFloat
    /// The cover, as the moon.
    var moon: CGRect
    /// The film, on a screen in the meadow.
    var screen: CGRect

    /// `ratio` is width over height of the film.
    init(size: CGSize, ratio: CGFloat = 16 / 9) {
        self.size = size
        let ground = max(200, size.height - Self.controls)
        // In a tall window the meadow grows beyond the sides, so it always looks like a meadow.
        let width = max(size.width + 60, ground * 0.62 * Self.shape), height = width / Self.shape
        meadow = CGRect(x: ((size.width - width) / 2).rounded(), y: (ground - Self.people * height).rounded(), width: width, height: height)
        horizon = (meadow.minY + height * Self.hills).rounded()

        let sky = max(120, horizon)
        let across = min(sky * 0.57, size.width * 0.34, 480).rounded()
        moon = CGRect(x: ((size.width - across) / 2).rounded(), y: max(Self.top + 6, (sky * 0.452 - across / 2).rounded()), width: across, height: across)

        let ratio = ratio.isFinite && ratio > 0 ? ratio : 16 / 9
        func film(below top: CGFloat) -> CGRect {
            let room = CGSize(width: size.width - 2 * max(56, size.width * 0.09), height: max(80, sky - top - 34))
            let wide = min(room.width, room.height * ratio).rounded(), tall = (wide / ratio).rounded()
            return CGRect(x: ((size.width - wide) / 2).rounded(), y: (top + 4 + (room.height - tall) / 2).rounded(), width: wide, height: tall)
        }
        screen = film(below: Self.top)
        // In a small window, a wide film would run under the button.
        if screen.insetBy(dx: -20, dy: -20).intersects(Self.wayBack) { screen = film(below: Self.wayBack.maxY + 18) }
    }

    /// The bars of the skyline from left to right. The deepest tones are in the middle, so the bars mirror each other.
    func skyline(_ heights: [Double], power: Double) -> [CGRect] {
        guard heights.count > 1 else { return [] }
        let count = heights.count, step = size.width * 0.95 / CGFloat(2 * count - 1), width = step * 0.56
        let tallest = horizon * 0.47, base = horizon + 26
        return (-(count - 1)..<count).map { place in
            let far = CGFloat(abs(place)) / CGFloat(count - 1)
            // Low hills of their own at the sides, and never quite flat.
            let shape = 0.30 + 0.70 * exp(-pow(far * 1.55, 2))
            let rest = 0.05 + 0.03 * CGFloat(LightCue.chance(abs(place), 7))
            let height = 26 + tallest * shape * (rest + (1 - rest) * CGFloat(heights[abs(place)]) * CGFloat(0.35 + 0.65 * power))
            return CGRect(x: size.width / 2 + CGFloat(place) * step - width / 2, y: base - height, width: width, height: height)
        }
    }
}
