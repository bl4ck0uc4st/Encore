import AVFoundation
import SwiftUI

/// Plays what Encore saved, in the open air. A song's cover is the moon and the skyline moves with the
/// music. Films are shown on a big screen in the meadow.
struct PlayerView: View {
    @ObservedObject var stage: StageModel
    /// Back to the app, with the music playing on.
    let leave: () -> Void
    @FocusState private var isFocused: Bool
    @LocalState private var isFilling = false
    @LocalState private var showsList = false
    /// The mouse has been still for a while, so nothing covers the film.
    @LocalState private var isIdle = false
    @LocalState private var resting: Task<Void, Never>? = nil

    private var fillsWindow: Bool { isFilling && stage.isFilm }

    var body: some View {
        GeometryReader { space in
            let plan = ScenePlan(size: space.size, ratio: stage.ratio)
            ZStack(alignment: .topLeading) {
                if fillsWindow {
                    FillingFilm(stage: stage)
                } else {
                    NightSky(plan: plan)
                    if stage.isFilm {
                        OpenAirScreen(stage: stage, plan: plan)
                    } else {
                        MoonGlow(plan: plan, board: stage.board, tint: stage.glow, isMoving: stage.areLightsMoving, isUp: stage.scene == .show)
                        Moon(stage: stage, plan: plan)
                        SkylineView(plan: plan, board: stage.board, isMoving: stage.areLightsMoving)
                    }
                    Meadow(plan: plan)
                }
                Ending(stage: stage, leave: leave)
                    .frame(width: space.size.width, height: fillsWindow ? space.size.height : plan.horizon)
                VStack(spacing: 0) {
                    WindowHandle().frame(height: 52)
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        if showsList, stage.list.isPlaylist, !stage.isFilm {
                            UpNext(stage: stage).frame(width: 320).padding(.trailing, 20).transition(.move(edge: .trailing).combined(with: .opacity))
                        }
                    }
                    .frame(maxHeight: .infinity)
                    PlayerControls(stage: stage, isFilling: $isFilling, showsList: $showsList).frame(height: ScenePlan.controls)
                }
                .overlay(alignment: .topLeading) {
                    Button(action: leave) { Label("Encore", systemImage: "chevron.left") }
                        .buttonStyle(SceneButton())
                        .help("Back to Encore (Esc)")
                        .padding(.leading, ScenePlan.wayBack.minX)
                        .padding(.top, ScenePlan.wayBack.minY)
                }
                .opacity(fillsWindow && isIdle ? 0 : 1)
            }
            .frame(width: space.size.width, height: space.size.height, alignment: .topLeading)
            .clipped()
        }
        .background(Color(hex: 0x0C071A))
        .environment(\.colorScheme, .dark)
        .focusable()
        .focusEffectDisabled()
        .focused($isFocused)
        .onAppear {
            isFocused = true
            showsList = stage.list.isPlaylist
        }
        .onContinuousHover { _ in wake() }
        .onChange(of: fillsWindow) { wake() }
        .onKeyPress(.space) { stage.toggle(); return .handled }
        .onKeyPress(.escape) {
            if fillsWindow { withAnimation(.easeInOut(duration: 0.3)) { isFilling = false } } else { leave() }
            return .handled
        }
        .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
            let isBack = press.key == .leftArrow
            if press.modifiers.contains(.command) {
                if isBack { stage.previous() } else { stage.next() }
            } else {
                stage.skip(isBack ? -5 : 5)
            }
            return .handled
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Player")
    }

    private func wake() {
        if isIdle { withAnimation(.easeOut(duration: 0.2)) { isIdle = false } }
        resting?.cancel()
        guard fillsWindow else { return }
        resting = Task {
            try? await Task.sleep(for: .seconds(2.6))
            guard !Task.isCancelled, stage.isPlaying else { return }
            withAnimation(.easeOut(duration: 0.4)) { isIdle = true }
            NSCursor.setHiddenUntilMouseMoves(true)
        }
    }
}

/// Buttons that lie on the scene.
struct SceneButton: ButtonStyle {
    var isMain = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        configuration.label
            .labelStyle(TightLabel())
            .font(.app(13.5, isMain ? .bold : .semibold))
            .lineLimit(1)
            .padding(.horizontal, isMain ? 20 : 13)
            .frame(height: isMain ? 42 : 34)
            .foregroundStyle(isMain ? Color(hex: 0x35132A) : .white)
            .background(shape.fill(isMain ? Theme.apricot : .white.opacity(configuration.isPressed ? 0.26 : 0.14)))
            .brightness(isMain && configuration.isPressed ? -0.08 : 0)
            .contentShape(shape)
    }
}

// MARK: - The night

/// The part of the sky that never moves.
private struct NightSky: View {
    let plan: ScenePlan

    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(stops: [.init(color: Color(hex: 0x110A2A), location: 0), .init(color: Color(hex: 0x2B1A58), location: 0.42),
                                   .init(color: Color(hex: 0x5E3482), location: 0.77), .init(color: Color(hex: 0xB4567F), location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: plan.horizon + 60)
            Canvas { context, _ in
                for star in 0..<Stars.count {
                    let place = Stars.place(star, in: plan)
                    context.fill(Path(ellipseIn: CGRect(x: place.x, y: place.y, width: place.size, height: place.size)),
                                 with: .color(.white.opacity(0.22 + 0.5 * LightCue.chance(star, 3))))
                }
            }
            .frame(height: plan.horizon)
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

private enum Stars {
    static let count = 130

    static func place(_ star: Int, in plan: ScenePlan) -> (x: CGFloat, y: CGFloat, size: CGFloat) {
        (plan.size.width * CGFloat(LightCue.chance(star, 1)), plan.horizon * 0.86 * CGFloat(LightCue.chance(star, 2)), 1.4 + 1.3 * CGFloat(LightCue.chance(star, 5)))
    }
}

/// The hills with the people in front, and the dark grass the buttons lie on.
private struct Meadow: View {
    let plan: ScenePlan

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let picture = Assets.scene("meadow.png") {
                Image(nsImage: picture).resizable().interpolation(.high)
                    .frame(width: plan.meadow.width, height: plan.meadow.height)
                    .offset(x: plan.meadow.minX, y: plan.meadow.minY)
            }
            let start = plan.size.height - ScenePlan.controls - 44
            LinearGradient(stops: [.init(color: Color(hex: 0x0C071A, opacity: 0), location: 0), .init(color: Color(hex: 0x0C071A), location: 0.36)],
                           startPoint: .top, endPoint: .bottom)
                .frame(width: plan.size.width, height: plan.size.height - start)
                .offset(y: start)
        }
        .frame(width: plan.size.width, height: plan.size.height, alignment: .topLeading)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

private enum FrameRate {
    /// Sixty times a second is plenty for light, even on faster screens. Less when the battery is low or
    /// the person wants little motion.
    static func interval(calm: Bool) -> Double {
        calm ? 1.0 / 15 : (ProcessInfo.processInfo.isLowPowerModeEnabled ? 1.0 / 30 : 1.0 / 60)
    }
}

/// The light around the moon, rings that swell with the bass, and stars that twinkle with the cymbals.
private struct MoonGlow: View {
    let plan: ScenePlan
    let board: LightBoard
    let tint: Color
    let isMoving: Bool
    let isUp: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Slower and slower towards the outside. A straight way down to nothing would show where it ends.
    private static func glow(_ tint: Color, _ strength: Double) -> Gradient {
        Gradient(stops: [(1, 0.36), (0.42, 0.52), (0.20, 0.66), (0.08, 0.78), (0.02, 0.90), (0, 1)].map { .init(color: tint.opacity(strength * $0.0), location: $0.1) })
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: FrameRate.interval(calm: reduceMotion), paused: !isMoving)) { time in
            let cue = board.cue(at: time.date, calm: reduceMotion)
            Canvas { context, _ in
                for star in stride(from: 0, to: Stars.count, by: 3) {
                    let place = Stars.place(star, in: plan), light = max(0, cue.sparkle(star) - 0.3)
                    guard light > 0.02 else { continue }
                    let size = place.size + 1.6 * CGFloat(light)
                    context.fill(Path(ellipseIn: CGRect(x: place.x - size / 2 + place.size / 2, y: place.y - size / 2 + place.size / 2, width: size, height: size)),
                                 with: .color(.white.opacity(min(1, light))))
                }
                let centre = CGPoint(x: plan.moon.midX, y: plan.moon.midY), radius = plan.moon.width / 2
                let reach = radius * (2.35 + 0.30 * cue.low), strength = 0.50 + 0.30 * cue.low
                context.fill(Path(ellipseIn: CGRect(x: centre.x - reach, y: centre.y - reach, width: 2 * reach, height: 2 * reach)),
                             with: .radialGradient(Self.glow(tint, strength),
                                                   center: centre, startRadius: 0, endRadius: reach))
                for ring in 0..<8 {
                    let r = radius * (1.07 + 0.105 * CGFloat(ring)) * (1 + 0.020 * CGFloat(cue.low) * CGFloat(ring + 1) / 4)
                    context.stroke(Path(ellipseIn: CGRect(x: centre.x - r, y: centre.y - r, width: 2 * r, height: 2 * r)),
                                   with: .color(Color(hex: 0xFFC79A, opacity: (0.42 - 0.050 * Double(ring)) * (0.75 + 0.45 * cue.low))), lineWidth: 1.3)
                }
            }
        }
        .frame(width: plan.size.width, height: plan.size.height)
        .opacity(isUp ? 1 : 0)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

/// The song's cover. It comes up from behind the hills when the music starts and goes down after it.
private struct Moon: View {
    @ObservedObject var stage: StageModel
    let plan: ScenePlan

    var body: some View {
        let place = stage.list.index
        ZStack {
            Circle().fill(Color(hex: 0x2A1B52))
            Group {
                if let cover = stage.covers[place] {
                    Image(nsImage: cover).resizable().interpolation(.high).scaledToFill()
                } else {
                    Image(systemName: "music.note").font(.system(size: plan.moon.width * 0.26, weight: .medium)).foregroundStyle(Theme.apricot.opacity(0.8))
                }
            }
            .frame(width: plan.moon.width, height: plan.moon.height)
            .id(place)
            .transition(.opacity)
        }
        .frame(width: plan.moon.width, height: plan.moon.height)
        .clipShape(Circle())
        .overlay(Circle().stroke(Color(hex: 0xFFD6AA, opacity: 0.92), lineWidth: 5).padding(-2.5))
        .shadow(color: stage.glow.opacity(0.45), radius: 34)
        .animation(.easeInOut(duration: 0.6), value: place)
        .offset(x: plan.moon.minX, y: stage.scene == .show ? plan.moon.minY : plan.horizon + 30)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

/// The song as a row of towers behind the hills, lit from the moon.
private struct SkylineView: View {
    let plan: ScenePlan
    let board: LightBoard
    let isMoving: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: FrameRate.interval(calm: reduceMotion), paused: !isMoving)) { time in
            let cue = board.cue(at: time.date, calm: reduceMotion)
            Canvas { context, _ in
                var towers = Path()
                for bar in plan.skyline(cue.bars, power: cue.power) { towers.addRoundedRect(in: bar, cornerSize: CGSize(width: bar.width / 2, height: bar.width / 2)) }
                context.fill(towers, with: .linearGradient(Gradient(stops: [.init(color: Color(hex: 0xFFC285), location: 0), .init(color: Color(hex: 0xFF6E6B), location: 0.45),
                                                                            .init(color: Color(hex: 0x8A3A8E), location: 1)]),
                                                           startPoint: CGPoint(x: 0, y: plan.horizon * 0.56), endPoint: CGPoint(x: 0, y: plan.horizon)))
            }
        }
        .frame(width: plan.size.width, height: plan.horizon + 26)
        .mask {
            LinearGradient(stops: [.init(color: .white.opacity(0.35), location: 0), .init(color: .white.opacity(0.94), location: 0.32),
                                   .init(color: .white.opacity(0.94), location: 0.68), .init(color: .white.opacity(0.35), location: 1)],
                           startPoint: .leading, endPoint: .trailing)
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

// MARK: - Films

/// The screen in the meadow, and its light on the night around it.
private struct OpenAirScreen: View {
    @ObservedObject var stage: StageModel
    let plan: ScenePlan

    var body: some View {
        let screen = plan.screen
        ZStack(alignment: .topLeading) {
            ScreenGlow(film: stage.film, plan: plan, isPlaying: stage.isPlaying)
            ForEach([CGFloat(0.16), 0.84], id: \.self) { place in
                Rectangle().fill(Color(hex: 0x150C2C))
                    .frame(width: 9, height: max(0, plan.horizon + 70 - screen.maxY))
                    .offset(x: screen.minX + screen.width * place - 4.5, y: screen.maxY)
            }
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(hex: 0x1B1136))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color(hex: 0xFFD2AA, opacity: 0.3)))
                .frame(width: screen.width + 14, height: screen.height + 14)
                .offset(x: screen.minX - 7, y: screen.minY - 7)
            Picture(stage: stage)
                .frame(width: screen.width, height: screen.height)
                .rounded(8)
                .contentShape(Rectangle())
                .onTapGesture { stage.toggle() }
                .offset(x: screen.minX, y: screen.minY)
        }
        .frame(width: plan.size.width, height: plan.size.height, alignment: .topLeading)
    }
}

/// The film, or an animated GIF, or a still while it loads.
private struct Picture: View {
    @ObservedObject var stage: StageModel

    var body: some View {
        ZStack {
            Color.black
            if let film = stage.film {
                FilmSurface(player: film.player)
            } else if let picture = stage.picture {
                MovingPicture(picture: picture)
            } else if let still = stage.covers[stage.list.index] {
                Image(nsImage: still).resizable().interpolation(.high).scaledToFill()
            }
        }
        .accessibilityLabel(stage.piece?.title ?? "Film")
        .accessibilityAddTraits(.isImage)
    }
}

/// Nothing but the film, as large as the window.
private struct FillingFilm: View {
    @ObservedObject var stage: StageModel

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black
            Picture(stage: stage).contentShape(Rectangle()).onTapGesture { stage.toggle() }
            LinearGradient(colors: [.clear, .black.opacity(0.86)], startPoint: .top, endPoint: .bottom).frame(height: 190).allowsHitTesting(false)
        }
    }
}

/// The picture of a film, and nothing around it.
struct FilmSurface: NSViewRepresentable {
    let player: AVPlayer
    /// Covers all of its place, for a place that has the shape of the film already.
    var fills = false

    func makeNSView(context: Context) -> Surface { Surface(player) }

    func updateNSView(_ view: Surface, context: Context) {
        if view.picture.player !== player { view.picture.player = player }
        view.picture.videoGravity = fills ? .resizeAspectFill : .resizeAspect
    }

    final class Surface: NSView {
        let picture = AVPlayerLayer()

        init(_ player: AVPlayer) {
            super.init(frame: .zero)
            wantsLayer = true
            picture.player = player
            picture.videoGravity = .resizeAspect
            picture.masksToBounds = true
            layer?.addSublayer(picture)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("Not used") }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            picture.frame = bounds
            CATransaction.commit()
        }

        /// Clicks belong to the screen around it.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

private struct MovingPicture: NSViewRepresentable {
    let picture: NSImage

    func makeNSView(context: Context) -> NSImageView {
        let view = NSImageView(image: picture)
        view.imageScaling = .scaleProportionallyUpOrDown
        view.animates = true
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return view
    }

    func updateNSView(_ view: NSImageView, context: Context) { if view.image !== picture { view.image = picture } }
}

/// The film's own colours in the air around the screen.
private struct ScreenGlow: View {
    let film: FilmPlayer?
    let plan: ScenePlan
    let isPlaying: Bool
    @LocalState private var light = GlowMemory()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !isPlaying)) { time in
            let colours = light.follow(film?.edges(), at: time.date)
            Canvas { context, _ in
                context.blendMode = .plusLighter
                let screen = plan.screen, reach = screen.height * 0.95
                for (colour, x) in [(colours.left, screen.minX + screen.width * 0.2), (colours.right, screen.maxX - screen.width * 0.2)] {
                    let shade = Color(.sRGB, red: colour.x, green: colour.y, blue: colour.z), centre = CGPoint(x: x, y: screen.midY)
                    context.fill(Path(ellipseIn: CGRect(x: x - reach, y: screen.midY - reach, width: 2 * reach, height: 2 * reach)),
                                 with: .radialGradient(Gradient(stops: [.init(color: shade.opacity(0.5), location: 0.3), .init(color: shade.opacity(0.14), location: 0.66),
                                                                        .init(color: shade.opacity(0), location: 1)]), center: centre, startRadius: 0, endRadius: reach))
                }
            }
        }
        .frame(width: plan.size.width, height: plan.size.height)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    /// Smooths the colours, so cuts in the film glide through the air.
    final class GlowMemory {
        private var left = SIMD3<Double>(0.45, 0.32, 0.62), right = SIMD3<Double>(0.45, 0.32, 0.62), last: Date?

        func follow(_ now: (left: SIMD3<Double>, right: SIMD3<Double>)?, at date: Date) -> (left: SIMD3<Double>, right: SIMD3<Double>) {
            let passed = min(0.2, max(0, last.map { date.timeIntervalSince($0) } ?? 0.2))
            last = date
            if let now {
                let step = 1 - exp(-passed / 0.28)
                left += (now.left - left) * step
                right += (now.right - right) * step
            }
            return (left, right)
        }
    }
}

// MARK: - After the show

/// What stands in the sky when the moon has gone down.
private struct Ending: View {
    @ObservedObject var stage: StageModel
    let leave: () -> Void

    var body: some View {
        ZStack {
            switch stage.scene {
            case .before, .show:
                EmptyView()
            case .after:
                VStack(spacing: 18) {
                    Text("Encore?").headline(76).lineLimit(1).minimumScaleFactor(0.4)
                    Button(stage.list.isPlaylist ? "Play them again" : "Play it again") { stage.again() }.buttonStyle(SceneButton(isMain: true))
                }
            case .trouble(let trouble):
                VStack(spacing: 14) {
                    Text(Self.title(for: trouble)).headline(38).lineLimit(1).minimumScaleFactor(0.4)
                    Text(Self.words(for: trouble)).font(.app(15, .medium)).frame(maxWidth: 420).fixedSize(horizontal: false, vertical: true)
                    if trouble == .format || trouble == .picture, let file = stage.piece?.file {
                        Button("Open in another app") {
                            NSWorkspace.shared.open(file)
                            leave()
                        }
                        .buttonStyle(SceneButton(isMain: true))
                        .padding(.top, 4)
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .shadow(color: Color(hex: 0x110A2A, opacity: 0.6), radius: 10)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .transition(.opacity)
    }

    private static func title(for trouble: StageTrouble) -> String {
        switch trouble {
        case .format, .picture: return "This Mac can't play it"
        case .missing: return "The file is gone"
        case .silent: return "No speakers"
        }
    }

    private static func words(for trouble: StageTrouble) -> String {
        switch trouble {
        case .format: return "macOS can't play this kind of file by itself. IINA and VLC can."
        case .picture: return "This Mac can't show this video's picture. IINA and VLC can, or download it again with the QuickTime option on."
        case .missing: return "It was moved or deleted."
        case .silent: return "There's nothing to play sound through. Connect speakers or headphones, then try again."
        }
    }
}
