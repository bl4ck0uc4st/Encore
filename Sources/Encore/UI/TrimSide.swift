import SwiftUI

/// Playing, setting the ends, splitting and zooming, right above the film. In one row where there's room, in two otherwise.
struct TrimButtons: View {
    @ObservedObject var trim: TrimDesk
    let isOneRow: Bool

    var body: some View {
        if isOneRow {
            ViewThatFits(in: .horizontal) {
                row(showsKeys: true)
                row(showsKeys: false)
            }
        } else {
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    PlayControls(trim: trim, player: trim.player, clock: trim.player.clock)
                    Spacer(minLength: 4)
                    ZoomButtons(trim: trim)
                }
                .frame(height: 40)
                ViewThatFits(in: .horizontal) {
                    ends(isShort: false, showsKeys: true, isWide: true)
                    ends(isShort: false, showsKeys: false, isWide: true)
                    ends(isShort: true, showsKeys: true, isWide: true)
                    ends(isShort: true, showsKeys: false, isWide: true)
                }
                .frame(height: 34)
            }
        }
    }

    private func row(showsKeys: Bool) -> some View {
        HStack(spacing: 8) {
            PlayControls(trim: trim, player: trim.player, clock: trim.player.clock)
            Spacer(minLength: 10)
            ends(isShort: false, showsKeys: showsKeys, isWide: false)
            Spacer(minLength: 10)
            ZoomButtons(trim: trim)
        }
    }

    private func ends(isShort: Bool, showsKeys: Bool, isWide: Bool) -> some View {
        HStack(spacing: 8) {
            Button { trim.startHere() } label: {
                KeyLabel(title: isShort ? "Start" : "Start here", symbol: "arrow.right.to.line", key: showsKeys ? "I" : nil, isWide: isWide)
            }
            .buttonStyle(LineButton(isSmall: true)).help("The part starts at this moment (I)").accessibilityLabel("Start here")
            Button { trim.endHere() } label: {
                KeyLabel(title: isShort ? "End" : "End here", symbol: "arrow.left.to.line", key: showsKeys ? "O" : nil, isWide: isWide)
            }
            .buttonStyle(LineButton(isSmall: true)).help("The part ends at this moment (O)").accessibilityLabel("End here")
            CutButton(trim: trim, clock: trim.player.clock, isShort: isShort, showsKey: showsKeys, isWide: isWide)
        }
    }
}

private struct ZoomButtons: View {
    @ObservedObject var trim: TrimDesk

    var body: some View {
        HStack(spacing: 2) {
            RoundButton(symbol: "minus.magnifyingglass", label: "See more of the film (-)", size: 32) {
                withAnimation(.snappy(duration: 0.2)) { trim.span.zoom(1 / 1.8, around: trim.now) }
            }
            .disabled(trim.span.isWhole).opacity(trim.span.isWhole ? 0.4 : 1)
            RoundButton(symbol: "plus.magnifyingglass", label: "Go closer (+)", size: 32) {
                withAnimation(.snappy(duration: 0.2)) { trim.span.zoom(1.8, around: trim.now) }
            }
            .disabled(trim.span.isClosest).opacity(trim.span.isClosest ? 0.4 : 1)
        }
    }
}

private struct PlayControls: View {
    @ObservedObject var trim: TrimDesk
    @ObservedObject var player: PreviewPlayer
    @ObservedObject var clock: PlayClock

    var body: some View {
        HStack(spacing: 6) {
            Button { player.toggle() } label: {
                Group {
                    if player.isPlaying { Image(systemName: "pause.fill").font(.system(size: 15, weight: .bold)) } else { PlayShape().fill(Theme.onMain).frame(width: 15, height: 15).offset(x: 1) }
                }
                .foregroundStyle(Theme.onMain)
                .frame(width: 38, height: 38)
                .background(Circle().fill(Theme.main))
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(player.state != .ready && !player.canTryAgain)
            .opacity(player.state == .ready ? 1 : 0.45)
            .help(player.isPlaying ? "Pause (Space)" : "Play (Space)")
            .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
            HStack(spacing: 0) {
                Text(player.isPlaying ? Wording.moment(clock.now) : Wording.cutTime(clock.now)).font(.app(14.5, .bold))
                Text(" / \(Wording.clock(trim.duration))").font(.app(13)).foregroundStyle(Theme.quiet)
            }
            .monospacedDigit()
            .fixedSize()
            .padding(.leading, 5)
            RoundButton(symbol: "repeat", label: trim.isLooping ? "Repeats the part (L)" : "Plays on after the part (L)", isFilled: trim.isLooping, size: 30) { trim.isLooping.toggle() }
                .opacity(trim.isLooping ? 1 : 0.6)
            RoundButton(symbol: player.isMuted ? "speaker.slash" : "speaker.wave.2", label: player.isMuted ? "Sound on (M)" : "Sound off (M)", size: 30) { player.isMuted.toggle() }
        }
    }
}

/// Says what one press does at this very moment: split a part, or add another.
private struct CutButton: View {
    @ObservedObject var trim: TrimDesk
    @ObservedObject var clock: PlayClock
    let isShort: Bool
    let showsKey: Bool
    let isWide: Bool

    var body: some View {
        let cut = trim.plan.cut(at: clock.now), isAdding = { if case .add = cut { return true } else { return false } }()
        let title = isAdding ? (isShort ? "Add" : "Add a part") : (isShort ? "Split" : "Split here")
        Button { trim.cutHere() } label: { KeyLabel(title: title, symbol: isAdding ? "plus" : "scissors", key: showsKey ? "S" : nil, isWide: isWide) }
            .buttonStyle(LineButton(isSmall: true))
            .disabled(cut == .nothing)
            .help(isAdding ? "Another part starts here (S)" : "Two parts from here on (S)")
            .accessibilityLabel(isAdding ? "Add a part" : "Split here")
    }
}

/// The name of a button with the key that does the same.
private struct KeyLabel: View {
    let title: String
    let symbol: String
    let key: String?
    /// Shares a row evenly with the others.
    let isWide: Bool

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: symbol).font(.system(size: 11.5, weight: .bold))
            Text(title).fixedSize()
            if let key {
                Text(key).font(.app(11, .bold)).foregroundStyle(Theme.faint).frame(width: 18, height: 18)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Theme.sunken)).accessibilityHidden(true)
            }
        }
        .frame(maxWidth: isWide ? .infinity : nil)
    }
}

// MARK: - The side

/// The parts, the chapters or the words, and how it all will be saved.
struct TrimSide: View {
    let media: MediaInfo
    @EnvironmentObject private var trim: TrimDesk

    private var sides: [(TrimDesk.Side, String)] {
        [(.parts, "Parts")] + (media.chapters.count > 1 ? [(.chapters, "Chapters")] : []) + (media.words == nil ? [] : [(.words, "Words")])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if sides.count > 1 {
                    Segments(sides, selection: $trim.side, label: "Pick by")
                } else {
                    Text("Your part").headline(18).accessibilityAddTraits(.isHeader)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 10)
            Group {
                switch trim.side {
                case .parts: PartList(trim: trim)
                case .chapters: ChapterList(chapters: media.chapters, trim: trim, clock: trim.player.clock)
                case .words: WordList(trim: trim, clock: trim.player.clock)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            Rectangle().fill(Theme.line).frame(height: 1)
            SaveChoices(media: media).padding(14)
        }
    }
}

private struct PartList: View {
    @ObservedObject var trim: TrimDesk

    var body: some View {
        let plan = trim.plan, isOnly = plan.parts.count == 1
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(plan.parts.enumerated()), id: \.element.id) { index, part in
                    PartRow(trim: trim, part: part, number: isOnly ? nil : index + 1, isActive: !isOnly && part.id == plan.activeID)
                }
                if !plan.isWhole {
                    Button("Start over") { trim.startOver() }.buttonStyle(WordButton()).padding(.leading, 7).padding(.top, 6)
                }
                if !trim.highlights.isEmpty { MostReplayed(trim: trim).padding(.top, plan.isWhole ? 6 : 14) }
                if plan.isWhole {
                    VStack(alignment: .leading, spacing: 9) {
                        tip("arrow.left.and.right", "Drag the two ends of the film to the part you want.")
                        tip("keyboard", "Or play it and press I where the part starts and O where it ends.")
                        tip("scissors", "S splits it, so you can take something out of the middle.")
                    }
                    .padding(.horizontal, 6)
                    .padding(.top, 12)
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 10)
        }
        .scrollIndicators(.automatic)
    }

    private func tip(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            Image(systemName: symbol).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Tint.violet.ink).frame(width: 18)
            Text(text).font(.app(13)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The three moments people go back to most, from YouTube's own numbers.
private struct MostReplayed: View {
    @ObservedObject var trim: TrimDesk

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Image(systemName: "flame.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(Tint.amber.ink)
                Text("Most replayed").font(.app(12.5, .bold))
            }
            .padding(.leading, 7)
            .padding(.bottom, 3)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ForEach(Array(trim.highlights.enumerated()), id: \.offset) { index, range in
                SideRow(time: range.start, text: Wording.stretch(range.length) + (index == 0 ? ", the favourite" : ""), isNow: false,
                        isPicked: trim.plan.parts.contains { abs($0.start - range.start) < 0.1 && abs($0.end - range.end) < 0.1 },
                        action: { trim.take(range) }) {
                    if !trim.plan.isWhole { SideButton(title: "Add", help: "Add this moment as another part") { trim.take(range, asAnother: true) } }
                }
            }
        }
        .help("The moments people watch again and again")
    }
}

private struct PartRow: View {
    @ObservedObject var trim: TrimDesk
    let part: TrimPlan.Part
    let number: Int?
    let isActive: Bool
    @LocalState private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 7) {
                if let number {
                    Text("\(number)").font(.app(12, .bold)).foregroundStyle(isActive ? Theme.card : Tint.violet.ink)
                        .frame(width: 22, height: 22).background(Circle().fill(isActive ? Tint.violet.ink : Tint.violet.wash))
                }
                MomentField(label: "Start", value: part.start) { value in set { $0.setStart(value, of: part.id) } }
                Image(systemName: "arrow.right").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.faint).accessibilityHidden(true)
                MomentField(label: "End", value: part.end) { value in set { $0.setEnd(value, of: part.id) } }
                Spacer(minLength: 2)
                // Hour-long timestamps need the extra space in a narrow sidebar.
                ViewThatFits(in: .horizontal) {
                    Text(Wording.stretch(part.length)).font(.app(12, .semibold)).monospacedDigit().foregroundStyle(Theme.quiet).fixedSize()
                    Color.clear.frame(width: 0, height: 0)
                }
                .layoutPriority(-1)
                if number != nil {
                    Button { trim.change { $0.remove(part.id) } } label: {
                        Image(systemName: "xmark").font(.system(size: 9.5, weight: .bold)).foregroundStyle(Theme.faint).frame(width: 18, height: 22).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help("Take this part out").accessibilityLabel("Take part \(number ?? 1) out")
                }
            }
            if let name = part.name { Text(name).font(.app(12)).foregroundStyle(Theme.quiet).lineLimit(1).padding(.leading, number == nil ? 4 : 30) }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(isActive ? Tint.violet.wash.opacity(0.7) : (hovering && number != nil ? Theme.hover : .clear)))
        .contentShape(Rectangle())
        .onTapGesture {
            trim.change { $0.select(part.id) }
            withAnimation(.snappy(duration: 0.3)) { trim.span.reveal(part.range) }
            trim.player.seek(to: part.start)
        }
        .onHover { hovering = $0 }
    }

    private func set(_ work: (inout TrimPlan) -> Void) {
        let before = part
        trim.change(work)
        let after = trim.plan.active
        trim.player.seek(to: after.start != before.start ? after.start : trim.lastFrame)
        withAnimation(.snappy(duration: 0.3)) { trim.span.reveal(after.range) }
    }
}

/// The cut time, editable to the millisecond.
private struct MomentField: View {
    let label: String
    let value: Double
    let set: (Double) -> Void
    @LocalState private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(label, text: $text)
            .textFieldStyle(.plain)
            .font(.app(13, .semibold))
            .monospacedDigit()
            .multilineTextAlignment(.center)
            .frame(width: value >= 3600 ? 88 : 73, height: 28)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.sunken))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(isFocused ? Theme.ring : .clear, lineWidth: 2))
            .focused($isFocused)
            .onAppear { text = Wording.cutTime(value) }
            .onChange(of: value) { if !isFocused { text = Wording.cutTime(value) } }
            .onChange(of: isFocused) { if !isFocused { commit() } }
            // Without the focus, the keys belong to the film again.
            .onSubmit { isFocused = false }
            .accessibilityLabel("\(label) of the part")
    }

    private func commit() {
        // Focusing the field without editing it must not round a frame boundary.
        guard text != Wording.cutTime(value) else { return }
        if let typed = Wording.seconds(from: text) { set(typed) }
        text = Wording.cutTime(value)
    }
}

// MARK: Chapters

private struct ChapterList: View {
    let chapters: [Chapter]
    @ObservedObject var trim: TrimDesk
    @ObservedObject var clock: PlayClock

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                Button { trim.takeAllChapters() } label: { Label("One file for each of the \(chapters.count) chapters", systemImage: "square.stack") }
                    .buttonStyle(LineButton(isSmall: true)).padding(.bottom, 6).padding(.leading, 4)
                ForEach(Array(chapters.enumerated()), id: \.offset) { _, chapter in
                    let range = ClipRange(start: chapter.start, end: chapter.end)
                    SideRow(time: chapter.start, text: chapter.title, isNow: clock.now >= chapter.start && clock.now < chapter.end,
                            isPicked: trim.plan.parts.contains { abs($0.start - range.start) < 0.1 && abs($0.end - range.end) < 0.1 },
                            action: { trim.take(range, name: chapter.title) }) {
                        SideButton(title: "Add", help: "Add this chapter as another part") { trim.take(range, name: chapter.title, asAnother: true) }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 10)
        }
    }
}

/// A line with a time in front, and something to press that shows up under the mouse.
private struct SideRow<Buttons: View>: View {
    let time: Double
    let text: String
    let isNow: Bool
    let isPicked: Bool
    let action: () -> Void
    @ViewBuilder let buttons: Buttons
    @LocalState private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Text(Wording.clock(time)).font(.app(12, .semibold)).monospacedDigit().foregroundStyle(isNow ? Theme.softInk : Theme.faint).frame(minWidth: 34, alignment: .trailing)
                Text(text).font(.app(13, isNow ? .semibold : .regular)).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(isPicked ? Tint.violet.wash : (hovering ? Theme.hover : .clear)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .trailing) { if hovering { HStack(spacing: 4) { buttons }.padding(.trailing, 5) } }
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }
}

private struct SideButton: View {
    let title: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(.app(11.5, .bold)).foregroundStyle(Theme.onMain).padding(.horizontal, 8).frame(height: 22)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.main))
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

// MARK: Words

/// Everything that's said, with a field to find a word. The part can start and end at any line.
private struct WordList: View {
    @ObservedObject var trim: TrimDesk
    @ObservedObject var clock: PlayClock
    @LocalState private var find = ""

    var body: some View {
        Group {
            switch trim.words {
            case .none, .loading:
                VStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Getting the words").font(.app(13)).foregroundStyle(Theme.quiet)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed:
                VStack(spacing: 12) {
                    Text("YouTube didn't hand out the words just now.").font(.app(13)).foregroundStyle(Theme.quiet).multilineTextAlignment(.center)
                    Button("Try again") { trim.listen() }.buttonStyle(LineButton(isSmall: true))
                }
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .ready(let lines):
                list(lines)
            }
        }
        .onAppear { trim.listen() }
    }

    private func list(_ lines: [SpokenLine]) -> some View {
        let wanted = find.trimmingCharacters(in: .whitespaces)
        let shown = wanted.isEmpty ? lines : lines.filter { $0.text.localizedCaseInsensitiveContains(wanted) }
        let now = lines.last { $0.start <= clock.now + 0.05 }?.id
        return VStack(spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.faint)
                TextField("Find a word", text: $find).textFieldStyle(.plain).font(.app(13))
                if !wanted.isEmpty { Text("\(shown.count)").font(.app(12, .semibold)).monospacedDigit().foregroundStyle(Theme.faint) }
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.sunken))
            .padding(.horizontal, 14)
            .padding(.bottom, 8)
            ScrollViewReader { scroller in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        if shown.isEmpty { Text("Nobody says that here.").font(.app(13)).foregroundStyle(Theme.quiet).padding(8) }
                        ForEach(shown) { line in
                            SideRow(time: line.start, text: line.text, isNow: line.id == now,
                                    isPicked: !trim.plan.isWhole && trim.plan.parts.contains { line.start < $0.end - 0.05 && line.end > $0.start + 0.05 },
                                    action: { go(to: line.start) }) {
                                SideButton(title: "Start", help: "The part starts with this line") { trim.change { $0.setStart(line.start, of: $0.activeID, carrying: true) }; show() }
                                SideButton(title: "End", help: "The part ends after this line") { trim.change { $0.setEnd(line.end, of: $0.activeID, carrying: true) }; show() }
                            }
                            .id(line.id)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
                }
                // Reads along while it plays.
                .onChange(of: now) { if wanted.isEmpty, trim.player.isPlaying, let now { withAnimation(.easeOut(duration: 0.3)) { scroller.scrollTo(now, anchor: .center) } } }
                .onChange(of: find) { if wanted.isEmpty, let now { scroller.scrollTo(now, anchor: .center) } }
            }
        }
    }

    private func go(to seconds: Double) {
        trim.player.seek(to: seconds)
        withAnimation(.snappy(duration: 0.3)) { trim.span.follow(seconds) }
    }

    private func show() { withAnimation(.snappy(duration: 0.3)) { trim.span.reveal(trim.plan.active.range) } }
}

// MARK: - Saving

private struct SaveChoices: View {
    let media: MediaInfo
    @EnvironmentObject private var trim: TrimDesk
    @AppStorage(Pref.audioFormat) private var formatName = AudioFormat.m4a.rawValue
    @AppStorage(Pref.quickCut) private var isQuick = false

    private var canBeQuick: Bool {
        trim.shape == .original && !(trim.isJoined && trim.plan.parts.count > 1) && !trim.plan.isWhole && media.canStayAsItIs(trim.quality)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            Segments(kinds, selection: $trim.saving, label: "Save as")
            switch trim.saving {
            case .video:
                HStack(spacing: 10) {
                    ChoiceMenu(options: media.qualities.map { (Optional($0.shortSide), $0.name) }, selection: $trim.quality, label: "Quality")
                    Segments(symbols: shapes, selection: $trim.shape, label: "Shape", showsNames: false)
                }
                if canBeQuick {
                    Segments([(false, "Exact"), (true, "Quick")], selection: $isQuick, label: "Way of cutting")
                }
                note(videoNote)
            case .sound:
                ChoiceMenu(options: formats.map { ($0.rawValue, $0.label) }, selection: Binding(get: { format.rawValue }, set: { formatName = $0 }), label: "Format")
                note(isTooLong ? "A ringtone can be 40 seconds long at most. Make the part shorter." : format.note, isWarning: isTooLong)
            case .gif:
                note(isTooLong ? "A GIF can be 30 seconds long at most. Make the part shorter." : "Loops without sound, up to 30 seconds long.", isWarning: isTooLong)
            }
            if trim.plan.parts.count > 1 {
                ChoiceChip(title: "One file with all \(trim.plan.parts.count) parts", symbol: "link", isOn: Binding(get: { trim.isJoined }, set: { trim.join($0) }))
            }
        }
    }

    private var kinds: [(TrimDesk.Saving, String)] { media.hasPicture ? [(.video, "Video"), (.sound, "Sound"), (.gif, "GIF")] : [(.sound, "Sound")] }
    private var shapes: [(FrameShape, String, String)] {
        let isUpright = (media.ratio ?? 1.6) < 0.7
        // One that was filmed upright is ready for a phone as it is.
        return [(.original, FrameShape.original.label, isUpright ? "rectangle.portrait" : "rectangle")]
            + (isUpright ? [] : [(.tall, FrameShape.tall.label, "rectangle.portrait")]) + [(.square, FrameShape.square.label, "square")]
    }
    private var format: AudioFormat { trim.soundFormat(formatName) }
    private var formats: [AudioFormat] { trim.isJoined ? AudioFormat.songFormats : AudioFormat.allCases }
    private var isTooLong: Bool { trim.isTooLong(format) }

    private var videoNote: String {
        switch trim.shape {
        case .tall: return "1080 by 1920, ready for Shorts, Reels and TikTok. Drag the frame to what matters." + (betterQuality.map { " \($0) looks sharper." } ?? "")
        case .square: return "1080 by 1080. Drag the frame to what matters."
        case .original:
            guard canBeQuick else { return trim.plan.isWhole ? "Nothing is cut off yet." : "Cut to the frame, for every app." }
            return isQuick ? "Ready in seconds, with the original picture. Some apps show a moment before the start." : "Starts and ends on the very frame, in every app."
        }
    }

    /// A slice of a wide film has few pixels left, so a larger one helps.
    private var betterQuality: String? {
        guard (media.ratio ?? 1) > 1, let now = trim.quality, now < 1440 else { return nil }
        return media.qualities.last { $0.shortSide >= 1440 }?.name
    }

    private func note(_ text: String, isWarning: Bool = false) -> some View {
        Text(text).font(.app(12.5)).foregroundStyle(isWarning ? Theme.warning : Theme.quiet).fixedSize(horizontal: false, vertical: true)
    }
}
