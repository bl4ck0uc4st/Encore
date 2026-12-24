import SwiftUI

/// Everything below the meadow: where the song is, and the buttons.
struct PlayerControls: View {
    @ObservedObject var stage: StageModel
    @Binding var isFilling: Bool
    @Binding var showsList: Bool

    private var isOver: Bool { stage.scene != .show && stage.scene != .before }

    var body: some View {
        VStack(spacing: 10) {
            if stage.isPicture { Color.clear.frame(height: 20) } else { Scrubber(stage: stage) }
            HStack(spacing: 24) {
                about.frame(maxWidth: .infinity, alignment: .leading)
                transport.fixedSize()
                extras.frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, ScenePlan.margin)
        .padding(.bottom, 16)
        .opacity(isOver ? 0.45 : 1)
        .animation(.easeOut(duration: 0.4), value: isOver)
    }

    private var about: some View {
        HStack(spacing: 13) {
            Group {
                if let cover = stage.covers[stage.list.index] {
                    Image(nsImage: cover).resizable().interpolation(.high).scaledToFill()
                } else {
                    ZStack {
                        Color.white.opacity(0.1)
                        Image(systemName: stage.isFilm ? "movieclapper" : "music.note").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.apricot)
                    }
                }
            }
            .frame(width: stage.isFilm ? 78 : 46, height: stage.isFilm ? 44 : 46)
            .rounded(9)
            VStack(alignment: .leading, spacing: 1) {
                Text(stage.piece?.title ?? "").font(.app(15.5, .bold)).tracking(-0.3).lineLimit(1)
                Text(stage.piece?.artist ?? "").font(.app(13)).foregroundStyle(Color(hex: 0xC6B9E0)).lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var transport: some View {
        HStack(spacing: 10) {
            if stage.isFilm {
                SceneIcon(symbol: "gobackward.10", label: "Back 10 seconds") { stage.skip(-10) }.disabled(stage.isPicture)
            } else {
                SceneIcon(symbol: "shuffle", label: "Shuffle", isOn: stage.list.isShuffled) { stage.shuffle() }.disabled(!stage.list.isPlaylist)
            }
            SceneIcon(symbol: "backward.end.fill", label: "Previous", size: 17) { stage.previous() }
            Button { stage.toggle() } label: {
                Image(systemName: stage.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 21, weight: .bold))
                    .contentTransition(.symbolEffect(.replace))
                    .foregroundStyle(Color(hex: 0x35132A))
                    .frame(width: 52, height: 52)
                    .background(Circle().fill(Theme.apricot).shadow(color: Color(hex: 0xFF965A, opacity: 0.34), radius: 10, y: 4))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(stage.isPicture)
            .help(stage.isPlaying ? "Pause (Space)" : "Play (Space)")
            .accessibilityLabel(stage.isPlaying ? "Pause" : "Play")
            SceneIcon(symbol: "forward.end.fill", label: "Next", size: 17) { stage.next() }.disabled(stage.list.following == nil)
            if stage.isFilm {
                SceneIcon(symbol: "goforward.10", label: "Forward 10 seconds") { stage.skip(10) }.disabled(stage.isPicture)
            } else {
                SceneIcon(symbol: "repeat", label: "Repeat", isOn: stage.list.repeats) { stage.repeatAll() }
            }
        }
    }

    private var extras: some View {
        HStack(spacing: 4) {
            if !stage.isPicture {
                Image(systemName: stage.volume < 0.01 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(Color(hex: 0xD9CDF0)).frame(width: 24).accessibilityHidden(true)
                SlideBar(share: stage.volume, height: 5, colours: [Color(hex: 0xE9DFFA), Color(hex: 0xE9DFFA)]) { place, _ in stage.volume = place }
                    .frame(width: 92, height: 24)
                    .padding(.trailing, 8)
                    .accessibilityElement()
                    .accessibilityLabel("Volume")
                    .accessibilityValue("\(Int(stage.volume * 100)) percent")
                    .accessibilityAdjustableAction { stage.volume = min(1, max(0, stage.volume + ($0 == .increment ? 0.1 : -0.1))) }
            }
            if let file = stage.piece?.file {
                SceneIcon(symbol: "folder", label: "Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
            }
            if stage.isFilm {
                SceneIcon(symbol: isFilling ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", label: isFilling ? "Back to the meadow" : "Fill the window") {
                    withAnimation(.easeInOut(duration: 0.3)) { isFilling.toggle() }
                }
            } else if stage.list.isPlaylist {
                SceneIcon(symbol: "list.bullet", label: "Up next", isOn: showsList) { withAnimation(.snappy(duration: 0.3)) { showsList.toggle() } }
            }
        }
    }
}

private struct SceneIcon: View {
    let symbol: String
    let label: String
    var size: CGFloat = 15
    var isOn = false
    let action: () -> Void
    @LocalState private var hovering = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(isOn ? Theme.apricot : (hovering ? .white : Color(hex: 0xD9CDF0)))
                .frame(width: 36, height: 36)
                .background(Circle().fill(.white.opacity(hovering ? 0.12 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.35)
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A line to drag along. It says where, and whether the finger is still down.
struct SlideBar: View {
    let share: Double
    var height: CGFloat = 6
    var knob: CGFloat = 0
    var colours = [Color(hex: 0xFF7F6B), Color(hex: 0xFFB97E)]
    let move: (_ place: Double, _ isDone: Bool) -> Void

    var body: some View {
        GeometryReader { space in
            let width = max(1, space.size.width), place = width * min(1, max(0, share))
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.17)).frame(height: height)
                Capsule().fill(LinearGradient(colors: colours, startPoint: .leading, endPoint: .trailing)).frame(width: max(height, place), height: height)
                if knob > 0 {
                    Circle().fill(.white).frame(width: knob, height: knob).shadow(color: .black.opacity(0.4), radius: 3, y: 1).offset(x: place - knob / 2)
                }
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { move(min(1, max(0, $0.location.x / width)), false) }
                .onEnded { move(min(1, max(0, $0.location.x / width)), true) })
        }
    }
}

/// Where the song is. The part that has been heard is lit.
private struct Scrubber: View {
    @ObservedObject var stage: StageModel
    /// Where the finger is while someone drags, from 0 to 1.
    @LocalState private var target: Double? = nil
    @LocalState private var hovering = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 12, paused: !stage.isPlaying)) { _ in
            let duration = max(0, stage.duration)
            let share = target ?? (duration > 0 ? min(1, max(0, stage.position / duration)) : 0)
            HStack(spacing: 14) {
                clock(share * duration)
                SlideBar(share: share, height: hovering || target != nil ? 7 : 6, knob: 14) { place, isDone in
                    target = isDone ? nil : place
                    if isDone { stage.seek(to: SongClock.moment(at: place, of: duration)) }
                }
                .frame(height: 20)
                clock(duration)
            }
            .accessibilityElement()
            .accessibilityLabel("Position")
            .accessibilityValue("\(Wording.clock(share * duration)) of \(Wording.clock(duration))")
            .accessibilityAdjustableAction { stage.skip($0 == .increment ? 10 : -10) }
        }
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }

    private func clock(_ seconds: Double) -> some View {
        Text(Wording.clock(seconds)).font(.app(12.5, .semibold)).monospacedDigit().foregroundStyle(Color(hex: 0xC6B9E0)).fixedSize()
    }
}

/// The songs of a playlist, in the order they come.
struct UpNext: View {
    @ObservedObject var stage: StageModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 1) {
                Text(stage.item.title).headline(17).lineLimit(1)
                Text(Wording.count(stage.list.pieces.count, "song")).font(.app(12.5)).foregroundStyle(Color(hex: 0xC6B9E0))
            }
            .padding(.horizontal, 18)
            .padding(.top, 15)
            .padding(.bottom, 9)
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing: 1) {
                        ForEach(stage.list.order, id: \.self) { place in
                            Line(piece: stage.list.pieces[place], isCurrent: place == stage.list.index, isPlaying: stage.isPlaying) { stage.pick(place) }.id(place)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 8)
                }
                .scrollIndicators(.automatic)
                .onChange(of: stage.list.index) { withAnimation { reader.scrollTo(stage.list.index, anchor: .center) } }
            }
        }
        .foregroundStyle(.white)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(hex: 0x150D2E, opacity: 0.84)))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.1)))
        .rounded(18)
        .frame(maxHeight: 460)
        .frame(maxHeight: .infinity, alignment: .center)
        .padding(.vertical, 12)
    }

    private struct Line: View {
        let piece: StagePiece
        let isCurrent: Bool
        let isPlaying: Bool
        let action: () -> Void
        @LocalState private var hovering = false

        var body: some View {
            Button(action: action) {
                HStack(spacing: 11) {
                    Group {
                        if isCurrent {
                            Image(systemName: "waveform").symbolEffect(.variableColor.iterative, isActive: isPlaying).foregroundStyle(Theme.apricot)
                        } else {
                            Text("\(piece.id + 1)").monospacedDigit().foregroundStyle(.white.opacity(0.55))
                        }
                    }
                    .font(.app(12, .semibold))
                    .frame(width: 24)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(piece.title).font(.app(13.5, isCurrent ? .bold : .medium)).lineLimit(1)
                        if !piece.artist.isEmpty { Text(piece.artist).font(.app(12)).foregroundStyle(.white.opacity(0.62)).lineLimit(1) }
                    }
                    Spacer(minLength: 6)
                    if let duration = piece.duration { Text(Wording.clock(duration)).font(.app(12)).monospacedDigit().foregroundStyle(.white.opacity(0.6)) }
                }
                .foregroundStyle(isCurrent ? Theme.apricot : .white)
                .padding(.horizontal, 10)
                .frame(height: 44)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(.white.opacity(isCurrent ? 0.10 : (hovering ? 0.06 : 0))))
                .opacity(piece.isRefused ? 0.4 : 1)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
        }
    }
}

/// What's playing, at the bottom of the sidebar while the player is put away. The cover is the play button,
/// which leaves the title as much room as there is.
struct NowPlayingCard: View {
    @ObservedObject var stage: StageModel
    @EnvironmentObject private var model: AppModel
    @LocalState private var hovering = false

    var body: some View {
        HStack(spacing: 9) {
            Button { stage.toggle() } label: {
                Group {
                    if let cover = stage.covers[stage.list.index] {
                        Image(nsImage: cover).resizable().interpolation(.high).scaledToFill()
                    } else {
                        Color(hex: 0x5B2A6B)
                    }
                }
                .frame(width: 38, height: 38)
                .overlay(Color.black.opacity(0.4))
                .overlay {
                    Image(systemName: stage.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 14, weight: .bold)).foregroundStyle(.white).contentTransition(.symbolEffect(.replace))
                }
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(Theme.apricot, lineWidth: 2))
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(stage.isPlaying ? "Pause" : "Play")
            .accessibilityLabel(stage.isPlaying ? "Pause" : "Play")
            Button { model.showPlayer() } label: {
                VStack(alignment: .leading, spacing: 0) {
                    Text(stage.piece?.title ?? "").font(.app(12.5, .bold)).foregroundStyle(Theme.text).lineLimit(1)
                    Text(stage.piece?.artist ?? "").font(.app(11.5)).foregroundStyle(Theme.quiet).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Open the player")
            .accessibilityLabel("Open the player, \(stage.piece?.title ?? "")")
            if hovering { RoundButton(symbol: "xmark", label: "Stop", size: 24) { model.closePlayer() } }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.hover))
        .onHover { hovering = $0 }
    }
}
