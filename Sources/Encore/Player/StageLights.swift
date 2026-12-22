import SwiftUI

private enum FrameRate {
    /// Sixty times a second is plenty for light, even on faster screens. Less when the battery is low or
    /// the person wants little motion.
    static func interval(calm: Bool) -> Double {
        calm ? 1.0 / 15 : (ProcessInfo.processInfo.isLowPowerModeEnabled ? 1.0 / 30 : 1.0 / 60)
    }
}

/// Everything the lamps do behind the act: the spot on the drape, the beams and the pools on the floor.
struct BackLights: View {
    let plan: StagePlan
    let gel: Gel
    let board: LightBoard
    let isMoving: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let rig = Lamp.rig(for: plan, gel: gel).map { (lamp: $0, beam: LightPainter.beam($0.colour), glow: LightPainter.glow($0.colour)) }
        let spot = LightPainter.spot(gel)
        TimelineView(.animation(minimumInterval: FrameRate.interval(calm: reduceMotion), paused: !isMoving)) { time in
            let cue = board.cue(at: time.date, calm: reduceMotion)
            Canvas { context, _ in
                context.clip(to: Path(CGRect(x: 0, y: 0, width: plan.size.width, height: plan.lip)))
                context.blendMode = .plusLighter
                drawSpot(context, spot, cue)
                for light in rig { drawPool(context, light.lamp, light.glow, cue) }
                for light in rig { drawBeam(context, light.lamp, light.beam, cue) }
            }
        }
        .blendMode(.plusLighter)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func drawSpot(_ context: GraphicsContext, _ picture: Image, _ cue: LightCue) {
        let reach = plan.act.width * (0.80 + 0.035 * cue.low) * LightPainter.spotSpread
        var wall = context
        wall.clip(to: Path(CGRect(x: 0, y: 0, width: plan.size.width, height: plan.horizon)))
        wall.opacity = (0.40 + 0.50 * cue.low) * (0.55 + 0.45 * cue.power)
        wall.draw(picture, in: CGRect(x: plan.act.midX - reach, y: plan.act.midY - reach, width: reach * 2, height: reach * 2))
    }

    /// Where a beam lands on the floor. Seen from the seats, the circle is flat.
    private func drawPool(_ context: GraphicsContext, _ lamp: Lamp, _ picture: Image, _ cue: LightCue) {
        let light = lamp.lit(by: cue), bar = Lamp.bar(plan)
        let y = plan.horizon + (plan.lip - plan.horizon) * (lamp.role == .main ? 0.56 : 0.46)
        let x = lamp.x - tan(light.angle) * (y - bar)
        let width = (y - bar) / cos(light.angle) * light.spread * 1.8
        var floor = context
        floor.opacity = min(1, light.brightness * 0.62)
        floor.draw(picture, in: CGRect(x: x - width, y: y - width * 0.36, width: width * 2, height: width * 0.72))
    }

    private func drawBeam(_ context: GraphicsContext, _ lamp: Lamp, _ picture: Image, _ cue: LightCue) {
        let light = lamp.lit(by: cue), bar = Lamp.bar(plan)
        let length = (plan.lip - bar) * 1.16, width = length * light.spread
        var air = context
        air.translateBy(x: lamp.x, y: bar)
        air.rotate(by: .radians(light.angle))
        air.opacity = min(1, light.brightness)
        air.draw(picture, in: CGRect(x: -width, y: 0, width: width * 2, height: length))
    }
}

/// The lamps themselves and the small lights along the front edge, which sparkle with the cymbals.
struct FrontLights: View {
    let plan: StagePlan
    let gel: Gel
    let board: LightBoard
    let isMoving: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let rig = Lamp.rig(for: plan, gel: gel).map { (lamp: $0, glow: LightPainter.glow($0.colour)) }
        let warm = LightPainter.glow(LightPainter.amber)
        TimelineView(.animation(minimumInterval: FrameRate.interval(calm: reduceMotion), paused: !isMoving)) { time in
            let cue = board.cue(at: time.date, calm: reduceMotion)
            Canvas { context, _ in
                drawBar(context)
                for light in rig { drawLamp(context, light.lamp, light.glow, cue) }
                drawEdge(context, warm, cue)
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func drawBar(_ context: GraphicsContext) {
        let bar = CGRect(x: 0, y: Lamp.bar(plan) - 13, width: plan.size.width, height: 4)
        context.fill(Path(bar), with: .color(Color(hex: 0x0A070A)))
        context.fill(Path(CGRect(x: 0, y: bar.minY, width: bar.width, height: 1)), with: .color(Color(hex: 0xFFE6CD, opacity: 0.12)))
    }

    private func drawLamp(_ context: GraphicsContext, _ lamp: Lamp, _ glow: Image, _ cue: LightCue) {
        let light = lamp.lit(by: cue), size = min(1.35, max(0.9, plan.size.width / 1000))
        var can = context
        can.translateBy(x: lamp.x, y: Lamp.bar(plan))
        can.rotate(by: .radians(light.angle))
        can.scaleBy(x: size, y: size)
        let body = Path { path in
            path.move(to: CGPoint(x: -6, y: -16))
            path.addLine(to: CGPoint(x: 6, y: -16))
            path.addQuadCurve(to: CGPoint(x: 8.4, y: -13), control: CGPoint(x: 8, y: -16))
            path.addLine(to: CGPoint(x: 10, y: 2))
            path.addLine(to: CGPoint(x: -10, y: 2))
            path.addLine(to: CGPoint(x: -8.4, y: -13))
            path.addQuadCurve(to: CGPoint(x: -6, y: -16), control: CGPoint(x: -8, y: -16))
            path.closeSubpath()
        }
        can.fill(body, with: .color(Color(hex: 0x0D090D)))
        can.stroke(body, with: .color(Color(hex: 0xFFE1C8, opacity: 0.20)), lineWidth: 0.8)
        can.blendMode = .plusLighter
        can.opacity = min(1, 0.25 + light.brightness * 0.75)
        can.draw(glow, in: CGRect(x: -30, y: -28, width: 60, height: 60))
        can.opacity = min(1, 0.4 + light.brightness * 0.6)
        can.fill(Path(ellipseIn: CGRect(x: -8.6, y: -0.8, width: 17.2, height: 5.6)), with: .color(Color(hex: 0xFFF4E4)))
    }

    private func drawEdge(_ context: GraphicsContext, _ glow: Image, _ cue: LightCue) {
        let inner = plan.inner, count = max(8, Int(inner.width / 30)), y = plan.lip - 4
        for lamp in 0..<count {
            let x = inner.minX + inner.width * (CGFloat(lamp) + 0.5) / CGFloat(count), light = cue.sparkle(lamp)
            var bulb = context
            bulb.blendMode = .plusLighter
            bulb.opacity = min(1, light)
            bulb.draw(glow, in: CGRect(x: x - 24, y: y - 24, width: 48, height: 48))
            bulb.opacity = min(1, 0.35 + 0.65 * light)
            bulb.fill(Path(ellipseIn: CGRect(x: x - 2.4, y: y - 2.4, width: 4.8, height: 4.8)), with: .color(Color(hex: 0xFFF0D8)))
        }
    }
}
