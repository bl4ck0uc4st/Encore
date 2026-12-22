import CoreGraphics

/// Where everything stands, worked out from the size of the space alone.
struct StagePlan: Equatable {
    /// The short curtain across the top.
    static let valance: CGFloat = 40
    static let row: CGFloat = 34
    static let listTitle: CGFloat = 30
    static let transport: CGFloat = 80

    var size: CGSize
    /// The front edge of the stage. Below it are the controls.
    var lip: CGFloat
    /// Where the floor meets the back wall.
    var horizon: CGFloat
    /// How wide one half of the curtain is once it's gathered at the side.
    var wall: CGFloat
    /// The cover or the film.
    var act: CGRect

    var centre: CGFloat { size.width / 2 }
    var inner: CGRect { CGRect(x: wall, y: Self.valance, width: max(1, size.width - 2 * wall), height: max(1, lip - Self.valance)) }
    var floor: CGRect { CGRect(x: 0, y: horizon, width: size.width, height: max(1, lip - horizon)) }
    var apron: CGRect { CGRect(x: 0, y: lip, width: size.width, height: max(0, size.height - lip)) }
    /// The follow spot on the closed curtain. The title stands in it.
    var spotlight: (centre: CGPoint, radius: CGFloat) {
        let top = Self.valance, room = lip - top
        return (CGPoint(x: centre, y: top + room * 0.5), min(size.width * 0.36, room * 0.44, 300))
    }
    /// The share of half the stage that a gathered curtain takes up.
    var gathered: Double { Double(2 * wall / max(1, size.width)) }

    static func songs(in size: CGSize, count: Int) -> StagePlan {
        let isPlaylist = count > 1
        let wanted = CGFloat(count) * row + listTitle + 14
        let list = isPlaylist ? min(wanted, min(340, max(150, size.height * 0.30))) : 8
        let lip = max(260, (size.height - transport - list).rounded())
        let depth = lip - valance
        let side = min(depth * (isPlaylist ? 0.51 : 0.55), size.width * 0.42, 460).rounded()
        let horizon = (lip - depth * 0.30).rounded()
        let top = horizon + (depth * 0.045).rounded() - side
        return StagePlan(size: size, lip: lip, horizon: horizon, wall: min(150, max(56, size.width * 0.088)).rounded(),
                         act: CGRect(x: ((size.width - side) / 2).rounded(), y: top, width: side, height: side))
    }

    /// `ratio` is width over height of the film.
    static func film(in size: CGSize, ratio: CGFloat) -> StagePlan {
        let ratio = ratio.isFinite && ratio > 0 ? ratio : 16 / 9
        let lip = max(260, (size.height - 70).rounded())
        let depth = lip - valance
        let wall = min(120, max(44, size.width * 0.064)).rounded()
        let horizon = (lip - depth * 0.20).rounded()
        let room = CGSize(width: size.width - 2 * wall - 34, height: depth * 0.79)
        let width = min(room.width, room.height * ratio).rounded(), height = (width / ratio).rounded()
        // It hangs in front of the back wall, with its lower edge just over the floor.
        let highest = valance + 18, lowest = horizon + (lip - horizon) * 0.16 - height
        let middle = valance + 8 + (depth * 0.84 - height) / 2
        return StagePlan(size: size, lip: lip, horizon: horizon, wall: wall,
                         act: CGRect(x: ((size.width - width) / 2).rounded(), y: max(highest, min(lowest, middle)).rounded(), width: width, height: height))
    }
}

/// One stage light on the bar above the stage.
struct Lamp: Equatable {
    enum Role: Equatable {
        /// Points at the act. Bass makes it brighter and wider.
        case main
        /// Stands at the side and sways with voices and guitars, each at its own point in the turn.
        case side(Double)
    }

    var x: CGFloat
    var colour: UInt32
    var role: Role
    /// Radians from straight down. Positive points to the left.
    var angle: Double
    /// Half the width of the beam at its end, compared with its length.
    var spread: Double
    var brightness: Double

    /// Amber in the middle, the act's own colour beside it, the other two colours at the sides.
    static func rig(for plan: StagePlan, gel: Gel) -> [Lamp] {
        let others = [Gel.velvet, .peacock, .fern].filter { $0 != gel }.map(\.lamp)
        let bar = Self.bar(plan), inner = plan.inner
        func lamp(_ place: CGFloat, _ colour: UInt32, _ role: Role, at target: CGFloat, _ spread: Double, _ brightness: Double) -> Lamp {
            let x = inner.minX + inner.width * place
            return Lamp(x: x, colour: colour, role: role, angle: atan2(Double(x - target), Double(plan.lip - bar)), spread: spread, brightness: brightness)
        }
        func across(_ place: CGFloat) -> CGFloat { inner.minX + inner.width * place }
        return [
            lamp(0.5, LightPainter.amber, .main, at: plan.centre, 0.30, 0.80),
            lamp(0.335, gel.lamp, .main, at: plan.centre + plan.act.width * 0.10, 0.20, 0.95),
            lamp(0.665, gel.lamp, .main, at: plan.centre - plan.act.width * 0.10, 0.20, 0.95),
            lamp(0.19, others[0], .side(0), at: across(0.30), 0.135, 0.95),
            lamp(0.81, others[0], .side(.pi), at: across(0.70), 0.135, 0.95),
            lamp(0.07, others[1], .side(1.7), at: across(0.15), 0.125, 0.90),
            lamp(0.93, others[1], .side(1.7 + .pi), at: across(0.85), 0.125, 0.90),
        ]
    }

    static func bar(_ plan: StagePlan) -> CGFloat { StagePlan.valance + 17 }

    /// Where the beam points, how wide it is and how bright, for one moment of the music.
    func lit(by cue: LightCue) -> (angle: Double, spread: Double, brightness: Double) {
        let awake = 0.45 + 0.55 * cue.power
        switch role {
        case .main:
            return (angle, spread * (1 + 0.30 * cue.low), brightness * (0.40 + 0.72 * cue.low) * awake)
        case .side(let offset):
            return (angle + (0.05 + 0.26 * cue.mid) * sin(cue.turn * 1.15 + offset), spread, brightness * (0.40 + 0.62 * cue.mid) * awake)
        }
    }
}
