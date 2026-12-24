import AppKit
import SwiftUI

/// Where moments lie across the timeline. The handles need a little room at both ends.
struct TimelineLane: Equatable {
    static let edge: CGFloat = 14

    var span: TimelineSpan
    var width: CGFloat

    var track: CGFloat { max(1, width - 2 * Self.edge) }
    func x(_ seconds: Double) -> CGFloat { Self.edge + track * CGFloat(span.place(of: seconds)) }
    func seconds(_ x: CGFloat) -> Double { min(span.duration, max(0, span.seconds(at: Double((x - Self.edge) / track)))) }
    func isInView(_ x: CGFloat) -> Bool { x >= Self.edge - 1 && x <= width - Self.edge + 1 }
}

/// The video as a strip of film, with a window over every part that will be saved.
struct FilmTimeline: View {
    /// What the mouse has hold of.
    enum Grip: Equatable {
        case start(Int), end(Int)
        /// The whole part, held this many seconds after its start.
        case part(Int, Double)
        case playhead
    }

    static let above: CGFloat = 36
    static let film: CGFloat = 64
    static let below: CGFloat = 34
    static let height = above + film + below

    @ObservedObject var trim: TrimDesk
    @ObservedObject var pictures: TimelinePictures
    @LocalState private var held: Grip? = nil
    @LocalState private var pointer: CGPoint? = nil

    init(trim: TrimDesk) {
        self.trim = trim
        pictures = trim.pictures
    }

    var body: some View {
        GeometryReader { space in
            let lane = TimelineLane(span: trim.span, width: space.size.width)
            ZStack(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    if let heat = trim.media?.heat, !heat.isEmpty {
                        HeatCurve(heat: heat, span: lane.span)
                            .fill(LinearGradient(colors: [Tint.violet.ink.opacity(0.5), Tint.violet.ink.opacity(0.16)], startPoint: .top, endPoint: .bottom))
                            .frame(width: lane.track, height: Self.above - 10)
                            .offset(x: TimelineLane.edge, y: 10)
                    }
                    strip(lane)
                    shade(lane)
                    ForEach(trim.plan.parts) { part in
                        PartWindow(part: part, number: trim.plan.parts.count > 1 ? (trim.plan.parts.firstIndex(of: part) ?? 0) + 1 : nil,
                                   isActive: part.id == trim.plan.activeID, isWhole: trim.plan.isWhole, lane: lane)
                    }
                    ruler(lane)
                    if !lane.span.isWhole { Overview(trim: trim, lane: lane) }
                    Playhead(clock: trim.player.clock, trim: trim, lane: lane)
                }
                .frame(width: space.size.width, height: Self.height, alignment: .topLeading)
                .clipped()
                if let pointer { bubble(at: pointer, lane) }
                handles(lane)
            }
            .frame(width: space.size.width, height: Self.height, alignment: .topLeading)
            .contentShape(Rectangle())
            .gesture(drag(lane))
            .onContinuousHover(coordinateSpace: .local) { hover($0, lane) }
            .background { WheelListener { wheel($0, at: $1, lane) } }
        }
        .frame(height: Self.height)
    }

    // MARK: The film

    /// Width over height of one picture. Very wide and very tall ones are cropped.
    private var shape: CGFloat { CGFloat(min(2.4, max(0.56, trim.media?.ratio ?? 16.0 / 9))) }

    private func strip(_ lane: TimelineLane) -> some View {
        let count: CGFloat = max(1, (lane.track / (Self.film * shape)).rounded())
        // Every frame keeps its place on the film, so the strip glides along when it's moved.
        let each: Double = lane.span.length / Double(count), width: CGFloat = lane.track / count
        let first = Int((lane.span.start / each + 0.001).rounded(.down)), last = max(first + 1, Int((lane.span.end / each - 0.001).rounded(.up)))
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(Theme.track).frame(width: lane.track, height: Self.film)
            ForEach(first..<last, id: \.self) { index in
                let from = Double(index) * each
                still(at: min(trim.duration, from + each / 2))
                    .frame(width: width + 0.5, height: Self.film)
                    .clipped()
                    .offset(x: lane.x(from) - TimelineLane.edge)
            }
            // Chapters are separate pieces of film.
            ForEach(cuts(lane), id: \.self) { cut in
                Rectangle().fill(Theme.desk).frame(width: 2.5, height: Self.film).offset(x: lane.x(cut) - TimelineLane.edge - 1.25)
            }
        }
        .frame(width: lane.track, height: Self.film, alignment: .topLeading)
        .rounded(10)
        .offset(x: TimelineLane.edge, y: Self.above)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func still(at seconds: Double) -> some View {
        if let picture = pictures.picture(at: seconds) {
            Image(decorative: picture, scale: 1).resizable().interpolation(.medium).scaledToFill()
        } else {
            Artwork([trim.media?.artwork], symbol: trim.media?.hasPicture == false ? "waveform" : "film").opacity(0.5)
        }
    }

    private func cuts(_ lane: TimelineLane) -> [Double] {
        (trim.media?.chapters ?? []).map(\.start).filter { $0 > 0.5 && lane.isInView(lane.x($0)) }
    }

    /// Everything that won't be saved steps back.
    private func shade(_ lane: TimelineLane) -> some View {
        var gaps: [(Double, Double)] = [], last = 0.0
        for part in trim.plan.parts {
            if part.start > last { gaps.append((last, part.start)) }
            last = part.end
        }
        if last < trim.duration { gaps.append((last, trim.duration)) }
        let low = TimelineLane.edge, high = lane.width - TimelineLane.edge
        return ForEach(Array(gaps.enumerated()), id: \.offset) { _, gap in
            let left = max(low, lane.x(gap.0)), right = min(high, lane.x(gap.1))
            if right > left { Rectangle().fill(Theme.desk.opacity(0.72)).frame(width: right - left, height: Self.film).offset(x: left, y: Self.above) }
        }
        .allowsHitTesting(false)
    }

    private func ruler(_ lane: TimelineLane) -> some View {
        let marks = lane.span.marks(width: lane.track), isFine = marks.count > 1 && marks[1] - marks[0] < 1
        return ForEach(marks, id: \.self) { mark in
            let x = lane.x(mark)
            Text(isFine ? Wording.moment(mark) : Wording.clock(mark))
                .font(.app(11.5, .medium))
                .monospacedDigit()
                .foregroundStyle(Theme.faint)
                .fixedSize()
                .position(x: min(lane.width - 16, max(16, x)), y: Self.above + Self.film + 13)
        }
        .accessibilityHidden(true)
    }

    // MARK: The mouse

    /// What lies under the mouse. The handles of the part that's being worked on come before all others.
    static func grip(at point: CGPoint, plan: TrimPlan, lane: TimelineLane) -> Grip {
        if point.y > above - 8, point.y < above + film + 8 {
            var best: (grip: Grip, far: CGFloat)?
            for part in [plan.active] + plan.parts.filter({ $0.id != plan.activeID }) {
                for (grip, x) in [(Grip.start(part.id), lane.x(part.start) - TimelineLane.edge / 2), (.end(part.id), lane.x(part.end) + TimelineLane.edge / 2)] {
                    let far = abs(point.x - x)
                    if far <= 12, far < (best?.far ?? .infinity) - 0.5 { best = (grip, far) }
                }
            }
            if let best { return best.grip }
        }
        // Above the film is the label of a part. It moves all of it.
        if point.y <= above - 8, !plan.isWhole {
            let moment = lane.seconds(point.x)
            if let part = plan.parts.first(where: { lane.x($0.start) - 14 <= point.x && point.x <= lane.x($0.end) + 14 }) { return .part(part.id, moment - part.start) }
        }
        return .playhead
    }

    private func drag(_ lane: TimelineLane) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { change in
                let grip = held ?? Self.grip(at: change.startLocation, plan: trim.plan, lane: lane)
                if held == nil {
                    held = grip
                    if grip == .playhead, let part = trim.plan.part(at: lane.seconds(change.startLocation.x)) { trim.change { $0.select(part.id) } }
                }
                pointer = change.location
                // At the edge of a closer view, the film moves along.
                if !lane.span.isWhole {
                    if change.location.x < 6 { trim.span.pan(-lane.span.length * 0.02) } else if change.location.x > lane.width - 6 { trim.span.pan(lane.span.length * 0.02) }
                }
                move(grip, to: change.location.x, lane, isLast: false)
            }
            .onEnded { change in
                if let held { move(held, to: change.location.x, lane, isLast: true) }
                held = nil
            }
    }

    private func move(_ grip: Grip, to x: CGFloat, _ lane: TimelineLane, isLast: Bool) {
        let half = TimelineLane.edge / 2
        switch grip {
        case .start(let id):
            trim.change { $0.setStart(snap(lane.seconds(x + half), lane), of: id) }
            trim.player.seek(to: trim.plan.active.start, isExact: isLast)
        case .end(let id):
            trim.change { $0.setEnd(snap(lane.seconds(x - half), lane), of: id) }
            trim.player.seek(to: max(0, trim.plan.active.end - 0.04), isExact: isLast)
        case .part(let id, let offset):
            trim.change { $0.move(id, to: lane.seconds(x) - offset) }
            trim.player.seek(to: trim.plan.active.start, isExact: isLast)
        case .playhead:
            trim.player.seek(to: lane.seconds(x), isExact: isLast)
        }
    }

    /// A handle that comes near the start of a chapter jumps to it.
    private func snap(_ seconds: Double, _ lane: TimelineLane) -> Double {
        let reach = 5 / Double(lane.track) * lane.span.length
        let near = (trim.media?.chapters ?? []).flatMap { [$0.start, $0.end] }.min { abs($0 - seconds) < abs($1 - seconds) }
        return near.flatMap { abs($0 - seconds) <= reach ? $0 : nil } ?? seconds
    }

    private func hover(_ phase: HoverPhase, _ lane: TimelineLane) {
        guard case .active(let point) = phase else {
            pointer = nil
            NSCursor.arrow.set()
            return
        }
        pointer = point
        switch Self.grip(at: point, plan: trim.plan, lane: lane) {
        case .start, .end: NSCursor.resizeLeftRight.set()
        case .part: NSCursor.openHand.set()
        case .playhead: NSCursor.arrow.set()
        }
    }

    /// Pinching or a mouse wheel goes closer, two fingers sideways move along.
    private func wheel(_ event: NSEvent, at point: CGPoint, _ lane: TimelineLane) -> Bool {
        let moment = lane.seconds(point.x)
        if event.type == .magnify {
            trim.span.zoom(1 + event.magnification, around: moment)
            return true
        }
        let (dx, dy) = (event.scrollingDeltaX, event.scrollingDeltaY)
        if event.hasPreciseScrollingDeltas, event.modifierFlags.intersection([.command, .option]).isEmpty {
            guard !lane.span.isWhole, abs(dx) > abs(dy) else { return false }
            trim.span.pan(-Double(dx / lane.track) * lane.span.length)
        } else {
            guard dy != 0 else { return false }
            trim.span.zoom(exp(Double(dy) * (event.hasPreciseScrollingDeltas ? 0.01 : 0.12)), around: moment)
        }
        return true
    }

    // MARK: The bubble

    /// A larger picture of the moment under the mouse. While a handle is dragged the preview shows that already.
    @ViewBuilder
    private func bubble(at point: CGPoint, _ lane: TimelineLane) -> some View {
        let seconds = lane.seconds(point.x), isHandle = held != nil && held != .playhead
        let picture = isHandle ? nil : pictures.picture(at: seconds)
        let height: CGFloat = 92, width: CGFloat = max(64, height * shape)
        let chapter = trim.media?.chapters.last { $0.start <= seconds && seconds < $0.end }?.title
        VStack(spacing: 5) {
            if let picture {
                Image(decorative: picture, scale: 1).resizable().interpolation(.high).scaledToFill().frame(width: width, height: height).rounded(9)
            }
            Text(label(seconds, trim.plan.active, isHandle ? held : nil)).font(.app(12.5, .bold)).monospacedDigit()
            if let chapter, picture != nil { Text(chapter).font(.app(11.5)).foregroundStyle(Theme.quiet).lineLimit(1).frame(maxWidth: width) }
        }
        .padding(picture == nil ? 8 : 6)
        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Theme.raised).shadow(color: Color(hex: 0x14051E, opacity: 0.28), radius: 12, y: 5))
        .fixedSize()
        .frame(width: 0, height: 0, alignment: .bottom)
        .offset(x: min(lane.width - width / 2 - 6, max(width / 2 + 6, point.x)), y: Self.above - 8)
        .allowsHitTesting(false)
        .transition(.opacity)
        .accessibilityHidden(true)
    }

    private func label(_ seconds: Double, _ part: TrimPlan.Part, _ grip: Grip?) -> String {
        switch grip {
        case .start: return Wording.moment(part.start)
        case .end: return Wording.moment(part.end)
        case .part: return "\(Wording.moment(part.start)) to \(Wording.moment(part.end))"
        default: return Wording.moment(seconds)
        }
    }

    // MARK: Without a mouse

    /// The handles for VoiceOver. They lie where the drawn ones are.
    private func handles(_ lane: TimelineLane) -> some View {
        ForEach(trim.plan.parts) { part in
            ForEach([true, false], id: \.self) { isStart in
                let x = isStart ? lane.x(part.start) - TimelineLane.edge : lane.x(part.end)
                Color.clear
                    .frame(width: TimelineLane.edge, height: Self.film)
                    .offset(x: x, y: Self.above)
                    .accessibilityElement()
                    .accessibilityLabel(isStart ? "Start of the part" : "End of the part")
                    .accessibilityValue(Wording.moment(isStart ? part.start : part.end))
                    .accessibilityAdjustableAction { step in
                        let change = step == .increment ? 1.0 : -1
                        trim.change { if isStart { $0.setStart(part.start + change, of: part.id) } else { $0.setEnd(part.end + change, of: part.id) } }
                    }
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - On the film

/// The frame around a part, with a handle at each end and its length above.
private struct PartWindow: View {
    let part: TrimPlan.Part
    let number: Int?
    let isActive: Bool
    let isWhole: Bool
    let lane: TimelineLane

    var body: some View {
        let edge = TimelineLane.edge, left = lane.x(part.start), right = lane.x(part.end), ink = isActive ? Tint.violet.ink : Tint.violet.ink.opacity(0.62)
        let seen = (low: max(edge, left), high: min(lane.width - edge, right))
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(ink, lineWidth: 3)
                .frame(width: max(2 * edge, right - left + 2 * edge), height: FilmTimeline.film)
                .offset(x: left - edge, y: FilmTimeline.above)
            grip(isStart: true, ink).offset(x: left - edge, y: FilmTimeline.above)
            grip(isStart: false, ink).offset(x: right, y: FilmTimeline.above)
            if seen.high > seen.low, !isWhole { label(ink).position(x: min(lane.width - 40, max(40, (seen.low + seen.high) / 2)), y: 17) }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func grip(isStart: Bool, _ ink: Color) -> some View {
        ZStack {
            UnevenRoundedRectangle(topLeadingRadius: isStart ? 11 : 0, bottomLeadingRadius: isStart ? 11 : 0,
                                   bottomTrailingRadius: isStart ? 0 : 11, topTrailingRadius: isStart ? 0 : 11, style: .continuous).fill(ink)
            Capsule().fill(Theme.card).frame(width: 2.5, height: 20)
        }
        .frame(width: TimelineLane.edge, height: FilmTimeline.film)
    }

    @ViewBuilder
    private func label(_ ink: Color) -> some View {
        if isActive || number != nil {
            HStack(spacing: 6) {
                if let number { Text("\(number)").font(.app(11.5, .bold)) }
                if isActive { Text(Wording.stretch(part.length)).font(.app(11.5, .bold)).monospacedDigit() }
            }
            .foregroundStyle(Theme.card)
            .padding(.horizontal, 9)
            .frame(minWidth: 22)
            .frame(height: 22)
            .background(Capsule().fill(ink))
            .fixedSize()
        }
    }
}

/// The moment that's showing now.
private struct Playhead: View {
    @ObservedObject var clock: PlayClock
    let trim: TrimDesk
    let lane: TimelineLane

    var body: some View {
        let x = lane.x(clock.now)
        ZStack(alignment: .top) {
            Capsule().fill(.white).frame(width: 3, height: FilmTimeline.film + 10).shadow(color: .black.opacity(0.5), radius: 2)
            Circle().fill(Theme.main).overlay(Circle().strokeBorder(.white, lineWidth: 2)).frame(width: 13, height: 13).offset(y: -5)
        }
        .frame(width: 13)
        .offset(x: x - 6.5, y: FilmTimeline.above - 5)
        .opacity(lane.isInView(x) ? 1 : 0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: clock.now) { if trim.player.isPlaying { trim.span.follow(clock.now) } }
    }
}

/// How often each moment is watched again, as YouTube draws it.
private struct HeatCurve: Shape {
    let heat: [HeatSpot]
    let span: TimelineSpan

    func path(in rect: CGRect) -> Path {
        let all = heat.map { spot -> CGPoint in
            let place = CGFloat(span.place(of: (spot.start + spot.end) / 2)), high = CGFloat(0.06 + 0.94 * spot.value)
            return CGPoint(x: rect.minX + rect.width * place, y: rect.maxY - rect.height * high)
        }
        let points = all.filter { $0.x > rect.minX - rect.width && $0.x < rect.maxX + rect.width }
        guard let first = points.first, let last = points.last else { return Path() }
        var path = Path()
        path.move(to: CGPoint(x: min(rect.minX, first.x), y: rect.maxY))
        path.addLine(to: CGPoint(x: min(rect.minX, first.x), y: first.y))
        var before = first
        path.addLine(to: first)
        for point in points.dropFirst() {
            path.addQuadCurve(to: CGPoint(x: (before.x + point.x) / 2, y: (before.y + point.y) / 2), control: before)
            before = point
        }
        path.addLine(to: CGPoint(x: max(rect.maxX, last.x), y: last.y))
        path.addLine(to: CGPoint(x: max(rect.maxX, last.x), y: rect.maxY))
        path.closeSubpath()
        return path.intersection(Path(rect))
    }
}

/// The whole video as a thin line, with the piece the timeline shows. It can be dragged along.
private struct Overview: View {
    let trim: TrimDesk
    let lane: TimelineLane
    @LocalState private var before: Double? = nil

    var body: some View {
        let scale = lane.track / CGFloat(lane.span.duration), shown = max(18, CGFloat(lane.span.length) * scale)
        ZStack(alignment: .leading) {
            Capsule().fill(Theme.track).frame(height: 5)
            ForEach(trim.plan.parts) { part in
                Capsule().fill(Tint.violet.ink.opacity(0.45)).frame(width: max(3, CGFloat(part.length) * scale), height: 5).offset(x: CGFloat(part.start) * scale)
            }
            Capsule().fill(Theme.faint).frame(width: shown, height: 5).opacity(0.75).offset(x: min(lane.track - shown, CGFloat(lane.span.start) * scale))
        }
        .frame(width: lane.track, height: 11)
        .contentShape(Rectangle())
        .highPriorityGesture(DragGesture(minimumDistance: 0).onChanged { change in
            let start = before ?? trim.span.start
            before = start
            trim.span.pan(start + Double(change.translation.width / scale) - trim.span.start)
        }.onEnded { _ in before = nil })
        .offset(x: TimelineLane.edge, y: FilmTimeline.above + FilmTimeline.film + 23)
    }
}

// MARK: - Wheel and pinch

/// SwiftUI doesn't pass on scrolling over an ordinary view, so this asks the window for it.
private struct WheelListener: NSViewRepresentable {
    /// Gets the place in this view, and says whether it had a use for the event.
    let hear: (NSEvent, CGPoint) -> Bool

    final class Ear: NSView {
        var hear: ((NSEvent, CGPoint) -> Bool)?
        private var monitor: Any?
        override var isFlipped: Bool { true }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .magnify]) { [weak self] event in
                guard let self, let window = self.window, event.window === window, window.attachedSheet == nil else { return event }
                let point = self.convert(event.locationInWindow, from: nil)
                guard self.bounds.contains(point), self.hear?(event, point) == true else { return event }
                return nil
            }
        }
    }

    func makeNSView(context: Context) -> Ear { Ear() }
    func updateNSView(_ ear: Ear, context: Context) { ear.hear = hear }
}
