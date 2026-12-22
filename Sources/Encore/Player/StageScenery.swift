import SwiftUI

/// The empty stage: the drape at the back, the floor and the front edge. It only changes with the size
/// of the window.
struct Scenery: View {
    let plan: StagePlan
    let gel: Gel
    /// The house is darker for a film.
    let isFilm: Bool

    var body: some View {
        let velvet = Image(decorative: Velvet.image(gel), scale: 1)
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(hex: isFilm ? 0x100A0F : 0x130D12)))
            drawWall(context, velvet, width: size.width)
            drawFloor(context, width: size.width)
            drawEdge(context, width: size.width)
        }
        .accessibilityHidden(true)
    }

    private func drawWall(_ context: GraphicsContext, _ velvet: Image, width: CGFloat) {
        let wall = CGRect(x: 0, y: 0, width: width, height: plan.horizon), shape = Path(wall)
        context.draw(velvet, in: wall)
        context.fill(shape, with: .color(Color(hex: 0x0A050A, opacity: isFilm ? 0.92 : 0.86)))
        let shade = Gradient(stops: [.init(color: Color(hex: 0x080408, opacity: 0.55), location: 0.08), .init(color: Color(hex: 0x080408, opacity: 0), location: 0.42),
                                     .init(color: Color(hex: 0x080408, opacity: 0), location: 0.86), .init(color: Color(hex: 0x080408, opacity: 0.55), location: 1)])
        context.fill(shape, with: .linearGradient(shade, startPoint: .zero, endPoint: CGPoint(x: 0, y: plan.horizon)))
    }

    private func drawFloor(_ context: GraphicsContext, width: CGFloat) {
        let floor = CGRect(x: 0, y: plan.horizon, width: width, height: plan.lip - plan.horizon)
        let boards = Gradient(colors: isFilm ? [Color(hex: 0x0D090C), Color(hex: 0x171014)] : [Color(hex: 0x150E14), Color(hex: 0x24181D)])
        context.fill(Path(floor), with: .linearGradient(boards, startPoint: CGPoint(x: 0, y: floor.minY), endPoint: CGPoint(x: 0, y: floor.maxY)))
        var gaps = Path(), edges = Path()
        let near = max(44, width * 0.062), far = near * (isFilm ? 0.64 : 0.55)
        for board in -26...26 {
            let top = plan.centre + CGFloat(board) * far, bottom = plan.centre + CGFloat(board) * near
            gaps.move(to: CGPoint(x: top, y: floor.minY))
            gaps.addLine(to: CGPoint(x: bottom, y: floor.maxY))
            edges.move(to: CGPoint(x: top + 1, y: floor.minY))
            edges.addLine(to: CGPoint(x: bottom + 1.4, y: floor.maxY))
        }
        var clipped = context
        clipped.clip(to: Path(floor))
        clipped.stroke(gaps, with: .color(.black.opacity(0.42)), lineWidth: 1.1)
        clipped.stroke(edges, with: .color(Color(hex: 0xFFDCBE, opacity: 0.045)), lineWidth: 1)
    }

    private func drawEdge(_ context: GraphicsContext, width: CGFloat) {
        let edge = CGRect(x: 0, y: plan.lip - 2, width: width, height: 9)
        let wood = Gradient(colors: isFilm ? [Color(hex: 0x2A1C1A), Color(hex: 0x120B0D)] : [Color(hex: 0x3E2A22), Color(hex: 0x150D0F)])
        context.fill(Path(edge), with: .linearGradient(wood, startPoint: CGPoint(x: 0, y: edge.minY), endPoint: CGPoint(x: 0, y: edge.maxY)))
        guard !isFilm else { return }
        // The small lamps along the edge warm the front a little.
        let front = CGRect(x: 0, y: edge.maxY, width: width, height: 56)
        let warmth = Gradient(colors: [Color(hex: LightPainter.amber, opacity: 0.10), Color(hex: LightPainter.amber, opacity: 0)])
        context.fill(Path(front), with: .linearGradient(warmth, startPoint: CGPoint(x: 0, y: front.minY), endPoint: CGPoint(x: 0, y: front.maxY)))
    }
}

/// The short curtain that hides the rail and the light bar.
struct Valance: View {
    let gel: Gel
    let isFilm: Bool

    var body: some View {
        let swag = LightPainter.swag(gel)
        Canvas { context, size in
            let count = max(5, Int((size.width / 150).rounded()) | 1)
            let width = size.width / CGFloat(count)
            let shadow = Gradient(colors: [.black.opacity(0.55), .clear])
            context.fill(Path(CGRect(x: 0, y: 26, width: size.width, height: 34)),
                         with: .linearGradient(shadow, startPoint: CGPoint(x: 0, y: 30), endPoint: CGPoint(x: 0, y: 60)))
            for index in 0..<count {
                context.draw(swag, in: CGRect(x: CGFloat(index) * width, y: 0, width: width + 0.5, height: StagePlan.valance + 9))
            }
        }
        .frame(height: 62)
        .brightness(isFilm ? -0.05 : 0)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

/// The two halves of the main curtain, from the side curtains of an open stage to a closed one with the
/// follow spot on it.
struct CurtainView: View {
    let plan: StagePlan
    let gel: Gel
    let motion: CurtainMotion
    let isMoving: Bool
    let isFilm: Bool

    var body: some View {
        TimelineView(.animation(paused: !isMoving)) { time in
            Cloth(plan: plan, gel: gel, pose: isMoving ? motion.pose(at: time.date) : CurtainPose(rail: motion.to), isFilm: isFilm, isFine: !isMoving)
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    struct Cloth: View {
        let plan: StagePlan
        let gel: Gel
        let pose: CurtainPose
        let isFilm: Bool
        /// Still cloth gets more detail than cloth that's moving.
        let isFine: Bool

        var body: some View {
            let columns = Int(plan.size.width) * (isFine ? 2 : 1), rows = isFine ? 72 : 56
            let picture = ClothPainter.painter(for: gel).image(pose, gathered: plan.gathered, columns: columns, rows: rows)
            // The follow spot shows the same folds in full light. It fades as the curtain opens.
            let spot = 1 - LightPainter.smooth(0.10, 0.55, openness)
            let lit = spot > 0 ? ClothPainter.painter(for: gel, isLit: true).image(pose, gathered: plan.gathered, columns: columns, rows: rows) : nil
            Canvas { context, size in
                guard let picture else { return }
                draw(context, Image(decorative: picture, scale: 1), lit.map { Image(decorative: $0, scale: 1) }, spot, in: CGRect(origin: .zero, size: size))
            }
            .frame(width: plan.size.width, height: plan.lip)
        }

        private var openness: Double { min(1, max(0, (1 - pose.rail) / max(0.01, 1 - plan.gathered))) }

        private func draw(_ context: GraphicsContext, _ cloth: Image, _ litCloth: Image?, _ spot: Double, in area: CGRect) {
            let whole = Path(area), halves = outline(in: area)
            let open = openness
            var shadow = context
            shadow.addFilter(.shadow(color: .black.opacity(0.85), radius: 16))
            shadow.fill(halves, with: .color(.black))

            var lit = context
            lit.clip(to: halves)
            lit.draw(cloth, in: area)
            lit.fill(whole, with: .color(gel.dim.opacity(isFilm ? 0.70 : 0.62)))

            if let litCloth, spot > 0 {
                let centre = plan.spotlight.centre, radius = plan.spotlight.radius
                func disc(_ radius: CGFloat) -> Path { Path(ellipseIn: CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2)) }
                lit.drawLayer { layer in
                    layer.opacity = spot
                    layer.addFilter(.blur(radius: 46))
                    layer.fill(disc(radius + 20), with: .color(gel.halo.opacity(0.42)))
                }
                lit.drawLayer { layer in
                    layer.opacity = spot
                    layer.clipToLayer { mask in
                        mask.addFilter(.blur(radius: 6))
                        mask.fill(disc(radius), with: .color(.white))
                    }
                    layer.draw(litCloth, in: area)
                    let warmth = Gradient(stops: [.init(color: Color(hex: 0xFFF4DC, opacity: 0.86), location: 0), .init(color: Color(hex: 0xFFF0D0, opacity: 0.54), location: 0.5),
                                                  .init(color: Color(hex: 0xFFE8C0, opacity: 0.18), location: 0.84), .init(color: Color(hex: 0xFFE8C0, opacity: 0), location: 1)])
                    layer.fill(whole, with: .radialGradient(warmth, center: centre, startRadius: 0, endRadius: radius))
                }
            }

            // Light from the stage catches the folds next to the opening.
            if !isFilm, open > 0 {
                let edge = pose.edge(0.5) * area.width / 2, reach = max(40, edge * 0.9)
                let glow = Gradient(colors: [Color(hex: LightPainter.amber, opacity: 0.20 * open), Color(hex: LightPainter.amber, opacity: 0)])
                lit.fill(whole, with: .linearGradient(glow, startPoint: CGPoint(x: edge, y: 0), endPoint: CGPoint(x: edge - reach, y: 0)))
                lit.fill(whole, with: .linearGradient(glow, startPoint: CGPoint(x: area.width - edge, y: 0), endPoint: CGPoint(x: area.width - edge + reach, y: 0)))
            }
            let shade = Gradient(stops: [.init(color: .black.opacity(0.5), location: 0), .init(color: .clear, location: 0.26),
                                         .init(color: .clear, location: 0.78), .init(color: .black.opacity(0.48), location: 1)])
            lit.fill(whole, with: .linearGradient(shade, startPoint: .zero, endPoint: CGPoint(x: 0, y: area.height)))
        }

        private func outline(in area: CGRect) -> Path {
            let steps = 48
            func edge(_ step: Int, isRight: Bool) -> CGPoint {
                let drop = Double(step) / Double(steps), reach = CGFloat(pose.edge(drop)) * area.width / 2
                return CGPoint(x: isRight ? area.maxX - reach : area.minX + reach, y: area.minY + CGFloat(drop) * area.height)
            }
            var path = Path()
            path.move(to: CGPoint(x: area.minX - 2, y: area.minY))
            for step in 0...steps { path.addLine(to: edge(step, isRight: false)) }
            path.addLine(to: CGPoint(x: area.minX - 2, y: area.maxY))
            path.closeSubpath()
            // This half goes round the same way as the other. Where they overlap, opposite ways would
            // cancel each other out and leave a gap in the closed curtain.
            path.move(to: CGPoint(x: area.maxX + 2, y: area.maxY))
            for step in (0...steps).reversed() { path.addLine(to: edge(step, isRight: true)) }
            path.addLine(to: CGPoint(x: area.maxX + 2, y: area.minY))
            path.closeSubpath()
            return path
        }
    }
}
