import SwiftUI

/// Everything below the stage: the running order of a playlist, and the buttons.
struct StageControls: View {
    @ObservedObject var stage: StageModel
    let plan: StagePlan

    var body: some View {
        VStack(spacing: 0) {
            if stage.list.isPlaylist, !stage.isFilm { RunningOrder(stage: stage) }
            Spacer(minLength: 0)
            transport.frame(height: stage.isFilm ? 62 : StagePlan.transport - 8)
        }
        .opacity(stage.scene == .show ? 1 : 0.35)
        .allowsHitTesting(stage.scene == .show)
        .animation(.easeOut(duration: 0.4), value: stage.scene)
    }

    private var transport: some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 2) {
                Text(stage.piece?.title ?? "").font(.system(size: 14, weight: .semibold)).lineLimit(1)
                Text(stage.piece?.artist ?? "").font(.system(size: 12.5)).foregroundStyle(Theme.cream.opacity(0.72)).lineLimit(1)
            }
            .frame(width: min(230, plan.size.width * 0.2), alignment: .leading)
            .accessibilityElement(children: .combine)
            HStack(spacing: 8) {
                if stage.list.isPlaylist { StageIcon(symbol: "backward.fill", label: "Previous") { stage.previous() } }
                StageIcon(symbol: stage.isPlaying ? "pause.fill" : "play.fill", label: stage.isPlaying ? "Pause" : "Play", isMain: true) { stage.toggle() }
                    .disabled(stage.isPicture)
                if stage.list.isPlaylist { StageIcon(symbol: "forward.fill", label: "Next") { stage.next() }.disabled(stage.list.following == nil) }
            }
            if stage.isPicture { Spacer() } else { Scrubber(stage: stage) }
            HStack(spacing: 8) {
                Image(systemName: stage.volume < 0.01 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 12)).foregroundStyle(Theme.cream.opacity(0.8)).frame(width: 18).accessibilityHidden(true)
                Slider(value: $stage.volume, in: 0...1).controlSize(.small).tint(Theme.light).frame(width: 92).accessibilityLabel("Volume")
            }
            .opacity(stage.isPicture ? 0 : 1)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 28)
    }
}

private struct StageIcon: View {
    let symbol: String
    let label: String
    var isMain = false
    let action: () -> Void
    @LocalState private var hovering = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: isMain ? 18 : 13, weight: .bold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: isMain ? 44 : 32, height: isMain ? 44 : 32)
                .foregroundStyle(isMain ? Color(hex: 0x2A0A12) : .white)
                .background(Circle().fill(isMain ? AnyShapeStyle(Theme.cream) : AnyShapeStyle(.white.opacity(hovering ? 0.22 : 0.12))))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.4)
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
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
            HStack(spacing: 12) {
                clock(share * duration).frame(width: 54, alignment: .trailing)
                GeometryReader { space in
                    let width = space.size.width, height: CGFloat = hovering || target != nil ? 7 : 5
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.18)).frame(height: height)
                        Capsule().fill(stage.gel.beam).frame(width: max(height, width * share), height: height)
                        Circle().fill(Color(hex: 0xFFF4E4)).frame(width: 13, height: 13)
                            .shadow(color: Theme.light.opacity(0.9), radius: 6)
                            .offset(x: width * share - 6.5)
                    }
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { target = min(1, max(0, $0.location.x / max(1, width))) }
                        .onEnded { change in
                            stage.seek(to: SongClock.moment(at: change.location.x / max(1, width), of: duration))
                            target = nil
                        })
                }
                .frame(height: 24)
                clock(duration).frame(width: 54, alignment: .leading)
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
        Text(Wording.clock(seconds)).font(.system(size: 12.5, weight: .medium)).monospacedDigit().foregroundStyle(Theme.cream.opacity(0.85))
    }
}

/// The songs of a playlist, like the sheet taped to the stage floor.
private struct RunningOrder: View {
    @ObservedObject var stage: StageModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(stage.item.title)
                .font(Theme.poster(17))
                .lineLimit(1)
                .foregroundStyle(Theme.cream)
                .padding(.horizontal, 40)
                .frame(height: StagePlan.listTitle, alignment: .leading)
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(stage.list.pieces) { piece in
                            Line(piece: piece, isCurrent: piece.id == stage.list.index, isPlaying: stage.isPlaying, gel: stage.gel) { stage.pick(piece.id) }
                                .id(piece.id)
                        }
                    }
                    .padding(.horizontal, 28)
                }
                .scrollIndicators(.automatic)
                .onChange(of: stage.list.index) { withAnimation { reader.scrollTo(stage.list.index, anchor: .center) } }
            }
        }
    }

    private struct Line: View {
        let piece: StagePiece
        let isCurrent: Bool
        let isPlaying: Bool
        let gel: Gel
        let action: () -> Void
        @LocalState private var hovering = false

        var body: some View {
            Button(action: action) {
                HStack(spacing: 14) {
                    Group {
                        if isCurrent {
                            Image(systemName: "speaker.wave.2.fill").symbolEffect(.variableColor.iterative, isActive: isPlaying).foregroundStyle(Theme.light)
                        } else {
                            Text("\(piece.id + 1)").monospacedDigit().foregroundStyle(.white.opacity(0.55))
                        }
                    }
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 26, alignment: .trailing)
                    Text(piece.title).font(.system(size: 13.5, weight: isCurrent ? .semibold : .regular)).lineLimit(1)
                    Text(piece.artist).font(.system(size: 12.5)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                    Spacer(minLength: 8)
                    if let duration = piece.duration { Text(Wording.clock(duration)).font(.system(size: 12.5)).monospacedDigit().foregroundStyle(.white.opacity(0.6)) }
                }
                .foregroundStyle(isCurrent ? Theme.cream : .white)
                .padding(.horizontal, 12)
                .frame(height: StagePlan.row)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(isCurrent ? AnyShapeStyle(gel.fill.opacity(0.55)) : AnyShapeStyle(.white.opacity(hovering ? 0.08 : 0))))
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
