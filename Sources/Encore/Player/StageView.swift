import AVFoundation
import SwiftUI

/// Plays what Encore saved, on a stage. The curtain opens, the lights follow the music, and at the end
/// it closes and offers an encore.
struct StageView: View {
    @ObservedObject var stage: StageModel
    let leave: () -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        GeometryReader { space in
            let plan = stage.isFilm ? StagePlan.film(in: space.size, ratio: stage.ratio) : StagePlan.songs(in: space.size, count: stage.list.pieces.count)
            ZStack(alignment: .topLeading) {
                Scenery(plan: plan, gel: stage.gel, isFilm: stage.isFilm)
                if stage.isFilm {
                    Screen(stage: stage, plan: plan)
                } else {
                    BackLights(plan: plan, gel: stage.gel, board: stage.board, isMoving: stage.areLightsMoving)
                    Act(stage: stage, plan: plan)
                    FrontLights(plan: plan, gel: stage.gel, board: stage.board, isMoving: stage.areLightsMoving)
                }
                CurtainView(plan: plan, gel: stage.gel, motion: stage.curtain, isMoving: stage.isCurtainMoving, isFilm: stage.isFilm)
                if stage.isFilm, let film = stage.film { ScreenGlow(film: film, plan: plan, isPlaying: stage.isPlaying) }
                Valance(gel: stage.gel, isFilm: stage.isFilm)
                Announcement(stage: stage, leave: leave)
                    .frame(width: plan.spotlight.radius * 1.62, height: plan.spotlight.radius * 1.5)
                    .position(plan.spotlight.centre)
                StageControls(stage: stage, plan: plan)
                    .frame(width: space.size.width, height: max(0, space.size.height - plan.lip - 8))
                    .offset(y: plan.lip + 8)
                Button(action: leave) { Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).frame(width: 6) }
                    .buttonStyle(StageButton(isDark: true))
                    .help("Close the stage")
                    .accessibilityLabel("Close the stage")
                    .position(x: space.size.width - 40, y: StagePlan.valance + 34)
            }
            .frame(width: space.size.width, height: space.size.height, alignment: .topLeading)
            .clipped()
            .onAppear { stage.fit(plan.gathered) }
            .onChange(of: plan.gathered) { stage.fit(plan.gathered) }
        }
        .background(Color(hex: 0x130D12))
        .environment(\.colorScheme, .dark)
        .focusable()
        .focusEffectDisabled()
        .focused($isFocused)
        .onAppear { isFocused = true }
        .onKeyPress(.space) { stage.toggle(); return .handled }
        .onKeyPress(.escape) { leave(); return .handled }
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
        .accessibilityLabel("Stage")
    }
}

// MARK: - The act

/// The cover, standing on the boards with a faint reflection.
private struct Act: View {
    @ObservedObject var stage: StageModel
    let plan: StagePlan

    var body: some View {
        let place = stage.list.index
        ZStack(alignment: .topLeading) {
            cover(place)
                .scaleEffect(x: 1, y: -1)
                .frame(width: plan.act.width, height: plan.act.height)
                .mask { LinearGradient(colors: [.white.opacity(0.26), .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.34)) }
                .blur(radius: 1.5)
                .offset(x: plan.act.minX, y: plan.act.maxY + 2)
            cover(place)
                .frame(width: plan.act.width, height: plan.act.height)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.white.opacity(0.14)))
                .shadow(color: .black.opacity(0.62), radius: 26, y: 14)
                .offset(x: plan.act.minX, y: plan.act.minY)
        }
        .frame(width: plan.size.width, height: plan.lip, alignment: .topLeading)
        .clipped()
        .id(place)
        .transition(.opacity)
        .animation(.easeInOut(duration: 0.5), value: place)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func cover(_ place: Int) -> some View {
        if let picture = stage.covers[place] {
            Color.clear.overlay { Image(nsImage: picture).resizable().interpolation(.high).scaledToFill() }.clipped()
        } else {
            ZStack {
                Color(hex: 0x2A2028)
                Image(systemName: "music.note").font(.system(size: plan.act.width * 0.24, weight: .light)).foregroundStyle(Theme.light.opacity(0.7))
            }
        }
    }
}

/// The screen that hangs in front of the back wall.
private struct Screen: View {
    @ObservedObject var stage: StageModel
    let plan: StagePlan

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
        .frame(width: plan.act.width, height: plan.act.height)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.white.opacity(0.10)))
        .shadow(color: .black.opacity(0.7), radius: 24, y: 10)
        .contentShape(Rectangle())
        .onTapGesture { stage.toggle() }
        .offset(x: plan.act.minX, y: plan.act.minY)
        .accessibilityLabel(stage.piece?.title ?? "Film")
        .accessibilityAddTraits(.isImage)
    }
}

private struct FilmSurface: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> Surface { Surface(player) }
    func updateNSView(_ view: Surface, context: Context) { if view.picture.player !== player { view.picture.player = player } }

    final class Surface: NSView {
        let picture = AVPlayerLayer()

        init(_ player: AVPlayer) {
            super.init(frame: .zero)
            wantsLayer = true
            picture.player = player
            picture.videoGravity = .resizeAspect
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

/// The film's own colours on the curtains beside it.
private struct ScreenGlow: View {
    let film: FilmPlayer
    let plan: StagePlan
    let isPlaying: Bool
    @LocalState private var light = GlowMemory()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !isPlaying)) { time in
            let colours = light.follow(film.edges(), at: time.date)
            Canvas { context, _ in
                context.blendMode = .plusLighter
                let height = plan.lip, reach = plan.wall * 2.1
                for (colour, isLeft) in [(colours.left, true), (colours.right, false)] {
                    let shade = Color(.sRGB, red: colour.x, green: colour.y, blue: colour.z)
                    // The light is strongest at the edge of the opening and fades into the folds.
                    let near = isLeft ? plan.wall : plan.size.width - plan.wall, far = isLeft ? -reach * 0.2 : plan.size.width + reach * 0.2
                    let area = CGRect(x: isLeft ? 0 : near, y: StagePlan.valance, width: plan.wall, height: height - StagePlan.valance)
                    let fade = Gradient(colors: [shade.opacity(0.42), shade.opacity(0.08), .clear])
                    context.fill(Path(area), with: .linearGradient(fade, startPoint: CGPoint(x: near, y: 0), endPoint: CGPoint(x: far, y: 0)))
                }
                let middle = (colours.left + colours.right) / 2
                let floor = Color(.sRGB, red: middle.x, green: middle.y, blue: middle.z)
                context.fill(Path(ellipseIn: CGRect(x: plan.act.minX, y: plan.lip - 34, width: plan.act.width, height: 40)),
                             with: .radialGradient(Gradient(colors: [floor.opacity(0.30), .clear]), center: CGPoint(x: plan.centre, y: plan.lip - 14),
                                                   startRadius: 0, endRadius: plan.act.width * 0.5))
            }
        }
        .frame(width: plan.size.width, height: plan.lip)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    /// Smooths the colours, so cuts in the film glide across the cloth.
    final class GlowMemory {
        private var left = SIMD3<Double>.zero, right = SIMD3<Double>.zero, last: Date?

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

// MARK: - Words in the light

/// What stands in the spotlight while the curtain is closed.
private struct Announcement: View {
    @ObservedObject var stage: StageModel
    let leave: () -> Void

    private var ink: Color { stage.gel.ink }

    var body: some View {
        ZStack {
            switch stage.scene {
            case .show:
                EmptyView()
            case .before:
                VStack(spacing: 10) {
                    Text(stage.list.isPlaylist ? stage.item.title : stage.piece?.title ?? stage.item.title)
                        .font(Theme.poster(58, .black))
                        .lineLimit(3)
                        .minimumScaleFactor(0.35)
                    if let line { Text(line).font(.system(size: 16, weight: .semibold)).lineLimit(1) }
                }
                .accessibilityElement(children: .combine)
            case .after:
                VStack(spacing: 16) {
                    Text("Encore?").font(Theme.poster(84, .black)).lineLimit(1).minimumScaleFactor(0.4)
                    Button(stage.list.isPlaylist ? "Play them again" : "Play it again") { stage.again() }.buttonStyle(InkButton(gel: stage.gel))
                    Button("Back to Encore", action: leave).buttonStyle(.plain).font(.system(size: 13.5, weight: .semibold))
                }
            case .trouble(let trouble):
                VStack(spacing: 14) {
                    Text("No show tonight").font(Theme.poster(48, .black)).lineLimit(1).minimumScaleFactor(0.4)
                    Text(Self.words(for: trouble)).font(.system(size: 15, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        if trouble == .format || trouble == .picture, let file = stage.piece?.file {
                            Button("Open in another app") {
                                NSWorkspace.shared.open(file)
                                leave()
                            }
                            .buttonStyle(InkButton(gel: stage.gel))
                        }
                        Button("Close", action: leave).buttonStyle(InkButton(gel: stage.gel))
                    }
                }
            }
        }
        .foregroundStyle(ink)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .transition(.opacity)
    }

    private var line: String? {
        if stage.list.isPlaylist { return stage.item.summary }
        let artist = stage.piece?.artist ?? ""
        return artist.isEmpty ? nil : artist
    }

    private static func words(for trouble: StageTrouble) -> String {
        switch trouble {
        case .format: return "macOS can't play this kind of file by itself. IINA and VLC can."
        case .picture: return "This Mac can't show this video's picture. IINA and VLC can, or download it again with the QuickTime option on."
        case .missing: return "That file was moved or deleted."
        case .silent: return "There's nothing to play sound through. Connect speakers or headphones, then try again."
        }
    }
}
