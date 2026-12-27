import SwiftUI

// MARK: - Encore's mark

/// A play button, or the same play button cut into an E. Drawn in a box 100 high.
/// Design/shapes.py makes the app icon from the same numbers.
struct PlayShape: Shape {
    var isE = false
    /// How far an echo stands to the right.
    var shift: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let left: CGFloat = 4, top: CGFloat = 7, bottom: CGFloat = 93, tip: CGFloat = 82, round: CGFloat = 12, point: CGFloat = 9
        var corners: [(CGFloat, CGFloat, CGFloat)] = [(left, top, round), (tip, 50, point), (left, bottom, round)]
        if isE {
            let gap: CGFloat = 7.5, arm: CGFloat = 15.5, inner: CGFloat = 3, ends: CGFloat = 2.6, stem = left + 22
            func edge(_ y: CGFloat) -> CGFloat { left + (tip - left) * (1 - abs(y - 50) / 43) }
            let a = 50 - arm / 2 - gap, b = 50 - arm / 2, c = 100 - b, d = 100 - a
            corners = [(left, top, round), (edge(a), a, ends), (stem, a, inner), (stem, b, inner), (edge(b), b, ends), (tip, 50, point),
                       (edge(c), c, ends), (stem, c, inner), (stem, d, inner), (edge(d), d, ends), (left, bottom, round)]
        }
        let scale = rect.height / 100
        func place(_ index: Int) -> CGPoint {
            let corner = corners[(index + corners.count) % corners.count]
            return CGPoint(x: rect.minX + (corner.0 + shift) * scale, y: rect.minY + corner.1 * scale)
        }
        var path = Path()
        let last = place(-1), first = place(0)
        path.move(to: CGPoint(x: (last.x + first.x) / 2, y: (last.y + first.y) / 2))
        for index in corners.indices { path.addArc(tangent1End: place(index), tangent2End: place(index + 1), radius: corners[index].2 * scale) }
        path.closeSubpath()
        return path
    }
}

struct EchoMark: View {
    var height: CGFloat = 30

    var body: some View {
        ZStack(alignment: .leading) {
            PlayShape(shift: 20).fill(Color(hex: 0xFFC57F))
            PlayShape(shift: 10).fill(Color(hex: 0xFF9152))
            PlayShape(isE: true).fill(LinearGradient(colors: [Color(hex: 0xFF6A55), Color(hex: 0xCF2470)], startPoint: .topLeading, endPoint: UnitPoint(x: 0.75, y: 1)))
        }
        .frame(width: height * 1.08, height: height)
        .accessibilityHidden(true)
    }
}

// MARK: - The little pictures on Home

enum Sketch: Hashable {
    case video, audio, list, clip, reel, phone

    var tint: Tint {
        switch self {
        case .video: return .rose
        case .audio: return .amber
        case .list: return .green
        case .clip: return .violet
        case .reel: return .orchid
        case .phone: return .sky
        }
    }
}

/// Flat drawings in one colour on white cards, laid out on a sheet of 96 by 72.
struct SketchView: View {
    let sketch: Sketch
    var width: CGFloat = 96

    var body: some View {
        let ink = sketch.tint.ink
        ZStack(alignment: .topLeading) {
            switch sketch {
            case .video: video(ink)
            case .audio: audio(ink)
            case .list: list(ink)
            case .clip: clip(ink)
            case .reel: reel(ink)
            case .phone: phone(ink)
            }
        }
        .frame(width: 96, height: 72, alignment: .topLeading)
        .compositingGroup()
        .shadow(color: Color(hex: 0x320A32, opacity: 0.10), radius: 3.6, y: 3.6)
        .scaleEffect(width / 96, anchor: .topLeading)
        .frame(width: width, height: width * 0.75, alignment: .topLeading)
        .accessibilityHidden(true)
    }

    // MARK: Pens

    private func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, _ colour: Color) -> some View {
        RoundedRectangle(cornerRadius: r, style: .continuous).fill(colour).frame(width: w, height: h).offset(x: x, y: y)
    }

    /// White paper with a fine edge.
    private func paper(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, _ ink: Color) -> some View {
        let shape = RoundedRectangle(cornerRadius: r, style: .continuous)
        return shape.fill(.white).overlay(shape.strokeBorder(ink.opacity(0.28))).frame(width: w, height: h).offset(x: x, y: y)
    }

    private func disc(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ colour: Color) -> some View {
        Circle().fill(colour).frame(width: 2 * r, height: 2 * r).offset(x: x - r, y: y - r)
    }

    private func line(_ points: [CGPoint], _ width: CGFloat, _ colour: Color) -> some View {
        Path { $0.addLines(points) }.stroke(colour, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    private func play(_ x: CGFloat, _ y: CGFloat, _ height: CGFloat, _ colour: Color) -> some View {
        PlayShape().fill(colour).frame(width: height, height: height).offset(x: x - height * 0.36, y: y - height / 2)
    }

    private func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

    // MARK: Pictures

    @ViewBuilder
    private func video(_ ink: Color) -> some View {
        paper(13, 9, 70, 48, 9, ink)
        box(19, 15, 58, 36, 5, ink.opacity(0.17))
        play(48, 33, 21, ink)
        disc(80, 54, 13.5, ink)
        line([at(80, 47.5), at(80, 59.5)], 2.7, .white)
        line([at(75, 54.7), at(80, 59.7), at(85, 54.7)], 2.7, .white)
    }

    @ViewBuilder
    private func audio(_ ink: Color) -> some View {
        disc(60, 36, 26, ink)
        ForEach([CGFloat(21), 16], id: \.self) { r in
            Circle().strokeBorder(.white.opacity(0.32), lineWidth: 1.4).frame(width: 2 * r, height: 2 * r).offset(x: 60 - r, y: 36 - r)
        }
        disc(60, 36, 9, Color(hex: 0xFFD9A8))
        disc(60, 36, 2.2, ink)
        paper(11, 10, 46, 52, 8, ink)
        line([at(29.5, 47), at(29.5, 29.5), at(43.5, 26.5), at(43.5, 43)], 3, ink)
        disc(25.8, 47, 4.3, ink)
        disc(39.8, 43.2, 4.3, ink)
    }

    @ViewBuilder
    private func list(_ ink: Color) -> some View {
        paper(17, 6, 58, 60, 9, ink)
        ForEach(0..<3, id: \.self) { row in
            let y = CGFloat(15 + 16 * row)
            box(25, y, 11, 11, 3, ink.opacity([1, 0.62, 0.34][row]))
            line([at(43, y + 5.5), at([65, 59, 55][row], y + 5.5)], 3, ink.opacity(0.8))
        }
        disc(77, 53, 13.5, ink)
        line([at(71.5, 53.3), at(75.4, 57.2), at(82.7, 49.5)], 2.8, .white)
    }

    @ViewBuilder
    private func clip(_ ink: Color) -> some View {
        paper(8, 15, 80, 42, 8, ink)
        box(26, 15, 40, 42, 0, ink.opacity(0.18))
        ForEach(0..<4, id: \.self) { hole in box(hole % 2 == 0 ? 13 : 77, hole < 2 ? 20 : 47, 6, 5, 1.5, ink.opacity(0.34)) }
        play(47, 36, 21, ink)
        ForEach([CGFloat(21), 62], id: \.self) { x in
            box(x, 9, 9, 54, 4.5, ink)
            line([at(x + 4.5, 32), at(x + 4.5, 40)], 2, .white)
        }
    }

    @ViewBuilder
    private func reel(_ ink: Color) -> some View {
        paper(13, 13, 33, 48, 7, ink)
        box(17.5, 17.5, 24, 39, 4, ink.opacity(0.12))
        paper(30, 5, 38, 62, 9, ink)
        box(34.5, 9.5, 29, 53, 5.5, ink.opacity(0.17))
        play(49, 34.5, 18, ink)
        disc(74, 53, 13.5, ink)
        Path { heart in
            heart.move(to: at(74, 60))
            heart.addCurve(to: at(67.2, 50.7), control1: at(70.4, 57.1), control2: at(67.2, 54.4))
            heart.addCurve(to: at(74, 49.4), control1: at(67.2, 46.7), control2: at(72.1, 45.9))
            heart.addCurve(to: at(80.8, 50.7), control1: at(75.9, 45.9), control2: at(80.8, 46.7))
            heart.addCurve(to: at(74, 60), control1: at(80.8, 54.4), control2: at(77.6, 57.1))
        }
        .fill(.white)
    }

    @ViewBuilder
    private func phone(_ ink: Color) -> some View {
        paper(16, 5, 35, 62, 9, ink)
        box(21, 13, 25, 40, 3.5, ink.opacity(0.17))
        line([at(29, 60), at(38, 60)], 2.6, ink.opacity(0.7))
        line([at(27.5, 33), at(39.5, 33)], 2.7, ink)
        line([at(34.8, 28.3), at(39.5, 33), at(34.8, 37.7)], 2.7, ink)
        ForEach(0..<3, id: \.self) { wave in
            Path { $0.addArc(center: at(48, 33.5), radius: 14 + 9.5 * CGFloat(wave), startAngle: .degrees(-38), endAngle: .degrees(38), clockwise: false) }
                .stroke(ink.opacity([1, 0.62, 0.32][wave]), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        }
    }
}
