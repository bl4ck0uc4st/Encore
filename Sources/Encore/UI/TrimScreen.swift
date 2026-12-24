import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Trim: paste a link, find the moment on the film, and download only that.
struct TrimScreen: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var desk: MediaDesk

    var body: some View {
        switch desk.state {
        case .empty:
            start(nil)
        case .failed(let problem):
            start(problem)
        case .search(let page):
            if case .failed(let problem) = page.phase { start(problem) } else { SearchScreen(page: page) }
        case .list(let list):
            // One video at a time goes on the table, so a playlist is a list to pick from.
            SearchScreen(page: SearchPage(picking: list))
        case .reading(let preview):
            TrimReading(preview: preview)
        case .ready(let media):
            if (media.duration ?? 0) >= 1 {
                TrimPage(media: media).environmentObject(model.trim)
            } else {
                start(Problem(.noLength))
            }
        }
    }

    private func start(_ problem: Problem?) -> some View {
        DropZone(sketch: .clip, title: "Paste a link to trim it", hint: "See the whole video on a timeline, pick the part you want, and download only that.",
                 search: "Search YouTube", problem: problem, retry: desk.retry, back: problem == nil ? nil : model.wayBack)
    }
}

/// The same layout with nothing in it yet.
private struct TrimReading: View {
    let preview: MediaDesk.Preview
    @EnvironmentObject private var model: AppModel

    var body: some View {
        TrimLayout(ratio: 16.0 / 9) {
            ZStack {
                Color(hex: 0x0C071A)
                if let artwork = preview.artwork { Artwork([artwork]).opacity(0.45).blur(radius: 14) }
                VStack(spacing: 14) {
                    ProgressView().controlSize(.regular).tint(.white)
                    Text(preview.isSlow ? "Still reading. YouTube can be slow." : "Getting the timeline").font(.app(15, .bold)).foregroundStyle(.white)
                }
                .environment(\.colorScheme, .dark)
            }
            .rounded(18)
        } title: {
            if let title = preview.title { TrimTitle(title: title, channel: preview.channel ?? "") } else { Placeholder().frame(width: 280, height: 20) }
        } side: {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(0..<5, id: \.self) { row in Placeholder().frame(width: 150 + CGFloat((row * 53) % 100), height: 18) }
                Spacer()
                Button("Cancel") { model.goBack() }.buttonStyle(LineButton(isSmall: true))
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
        } tools: { _ in
            Color.clear
        } film: { size in
            Placeholder(radius: 10).frame(height: size.film).padding(.horizontal, TimelineLane.edge).padding(.top, size.above)
                .frame(height: size.height, alignment: .top)
        } bar: {
            ActionBar { EmptyView() } action: { EmptyView() }
        }
    }
}

/// How the window is shared out. The preview gets the shape of the video, the list beside it goes as far down
/// as the buttons, and the film takes what's left.
struct TrimRoom: Equatable {
    /// Height of the preview.
    let stage: CGFloat
    /// Width of the list.
    let side: CGFloat
    /// Height of both together.
    let columns: CGFloat
    let film: FilmSize
    /// All buttons fit next to each other.
    let hasOneRow: Bool

    static let gap: CGFloat = 20, below: CGFloat = 13
    static func buttons(inOneRow isOneRow: Bool) -> CGFloat { isOneRow ? 40 : 40 + 10 + 34 }

    init(in size: CGSize, ratio: CGFloat) {
        let ratio = max(0.1, ratio), narrow: CGFloat = 324, isOneRow = size.width - narrow - Self.gap >= 760
        let rows = 11 + 20 + 12 + Self.buttons(inOneRow: isOneRow)
        let most = max(rows + 60, size.height - Self.below - FilmSize.small.height)
        var stage = (size.width - narrow - Self.gap) / ratio, side = narrow
        if stage > most - rows {
            // More width than the preview can use. The list can, as long as the buttons still fit.
            stage = most - rows
            side = min(440, max(narrow, size.width - Self.gap - max(460, stage * ratio)))
        }
        // The list needs this much for its choices and a few lines.
        let film = FilmSize.fitting(size.height - Self.below - min(most, max(stage + rows, 345)))
        let columns = max(rows + 60, size.height - Self.below - film.height)
        // A little that's left goes between the rows. More than that goes to the preview.
        if columns - rows - stage > 44 { stage = columns - rows }
        (self.stage, self.side, self.columns, self.film, hasOneRow) = (stage, side, columns, film, isOneRow)
    }
}

/// The preview with the choices beside it, the film under both across the whole width.
private struct TrimLayout<Preview: View, Title: View, Side: View, Tools: View, Film: View, Bar: View>: View {
    let ratio: CGFloat
    @ViewBuilder let preview: Preview
    @ViewBuilder let title: Title
    @ViewBuilder let side: Side
    /// Told whether everything goes into one row.
    @ViewBuilder let tools: (Bool) -> Tools
    @ViewBuilder let film: (FilmSize) -> Film
    @ViewBuilder let bar: Bar

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { space in
                let room = TrimRoom(in: space.size, ratio: ratio)
                VStack(spacing: 0) {
                    HStack(alignment: .top, spacing: TrimRoom.gap) {
                        VStack(alignment: .leading, spacing: 0) {
                            preview.frame(maxWidth: .infinity).frame(height: room.stage)
                            Spacer(minLength: 11)
                            title.frame(maxWidth: .infinity, alignment: .leading).frame(height: 20)
                            Spacer(minLength: 12)
                            tools(room.hasOneRow).frame(height: TrimRoom.buttons(inOneRow: room.hasOneRow))
                        }
                        side.frame(width: room.side).frame(maxHeight: .infinity, alignment: .top).cardStyle(18, lifted: true)
                    }
                    .frame(height: room.columns)
                    Spacer(minLength: 0)
                    film(room.film).zIndex(1)
                }
            }
            .padding(.horizontal, 32)
            .padding(.top, 4)
            .padding(.bottom, 12)
            bar
        }
    }
}

private struct TrimTitle: View {
    let title: String
    let channel: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title).font(.app(15, .bold)).tracking(-0.3).lineLimit(1).layoutPriority(1).accessibilityAddTraits(.isHeader)
            Text(channel).font(.app(13)).foregroundStyle(Theme.quiet).lineLimit(1)
        }
    }
}

// MARK: - The page

struct TrimPage: View {
    let media: MediaInfo
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var desk: MediaDesk
    @EnvironmentObject private var trim: TrimDesk
    @AppStorage(Pref.audioFormat) private var formatName = AudioFormat.m4a.rawValue

    private var format: AudioFormat { AudioFormat(rawValue: formatName) ?? .m4a }

    var body: some View {
        TrimLayout(ratio: TrimPreview.ratio(of: media)) {
            TrimPreview(trim: trim)
        } title: {
            TrimTitle(title: trim.saving == .sound ? (media.song ?? media.title) : media.title, channel: media.channel)
        } side: {
            TrimSide(media: media)
        } tools: { isOneRow in
            TrimButtons(trim: trim, isOneRow: isOneRow)
        } film: { size in
            FilmTimeline(trim: trim, size: size)
        } bar: {
            ActionBar(summary: summary) {
                FolderButton(isMusic: trim.saving == .sound)
            } action: {
                Button { model.download(trim.requests()) } label: { Label(buttonTitle, systemImage: "arrow.down.to.line") }
                    .buttonStyle(MainButton()).keyboardShortcut(.defaultAction).disabled(isTooLong)
            }
        }
        .background { KeyListener(hear: press) }
        .task(id: media.id) { trim.open(media, at: desk.takeMoment()) }
        .onDisappear { trim.player.halt() }
    }

    /// GIFs get huge, so they end at half a minute.
    private var isTooLong: Bool {
        guard trim.saving == .gif else { return false }
        return trim.isJoined ? trim.plan.total > 30.5 : trim.plan.parts.contains { $0.length > 30.5 }
    }

    private var summary: String {
        let length = Wording.stretch(trim.plan.total), row = media.qualities.first { $0.shortSide == trim.quality }
        switch (trim.saving, trim.shape) {
        case (.sound, _): return "\(length), \(format.label)"
        case (.gif, _): return "\(length), GIF"
        case (.video, .original): return "\(length), \(row?.name ?? "Video") MP4"
        case (.video, .tall): return "\(length), tall MP4"
        case (.video, .square): return "\(length), square MP4"
        }
    }

    private var buttonTitle: String {
        let count = trim.plan.parts.count
        if trim.saving == .gif { return count > 1 && !trim.isJoined ? "Make \(count) GIFs" : "Make the GIF" }
        if trim.saving == .sound, format == .ringtone, count == 1 { return "Make the ringtone" }
        if trim.plan.isWhole { return "Download" }
        return count > 1 && !trim.isJoined ? "Download \(count) parts" : (count > 1 ? "Download as one" : "Download this part")
    }

    /// Keys for both hands, so nobody has to aim at buttons.
    private func press(_ event: NSEvent) -> Bool {
        let held = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard !model.isPlayerOpen, held.isEmpty || held == .shift || held == .option else { return false }
        let player = trim.player
        switch Int(event.keyCode) {
        case kVK_Space: if !event.isARepeat { player.toggle() }
        case kVK_LeftArrow, kVK_RightArrow:
            let way = Int(event.keyCode) == kVK_LeftArrow ? -1.0 : 1
            player.halt()
            player.seek(to: trim.now + way * (held == .shift ? 5 : (held == .option ? 1.0 / 30 : 1)))
            trim.span.follow(trim.now)
        case kVK_Delete, kVK_ForwardDelete:
            guard trim.plan.parts.count > 1 else { return false }
            trim.removeActive()
        default:
            let letter = event.charactersIgnoringModifiers?.lowercased()
            guard held.isEmpty || letter == "+" else { return false }
            switch letter {
            case "i": trim.startHere()
            case "o": trim.endHere()
            case "s": trim.cutHere()
            case "l": trim.isLooping.toggle()
            case "m": player.isMuted.toggle()
            case "+", "=": withAnimation(.snappy(duration: 0.2)) { trim.span.zoom(1.6, around: trim.now) }
            case "-": withAnimation(.snappy(duration: 0.2)) { trim.span.zoom(1 / 1.6, around: trim.now) }
            default: return false
            }
        }
        return true
    }
}

// MARK: - Preview

/// The video itself, or its pictures as long as nothing plays.
private struct TrimPreview: View {
    @ObservedObject var trim: TrimDesk
    @ObservedObject var player: PreviewPlayer
    @LocalState private var hovering = false

    init(trim: TrimDesk) {
        self.trim = trim
        player = trim.player
    }

    static func ratio(of media: MediaInfo?) -> CGFloat { CGFloat(min(3, max(0.4, media?.ratio ?? 16.0 / 9))) }
    private var ratio: CGFloat { Self.ratio(of: trim.media) }

    var body: some View {
        ZStack {
            Color(hex: 0x0C071A)
            GeometryReader { space in
                // A hair's breadth of black at the edge would look like a mistake.
                let shown = space.size.width / max(1, space.size.height), fits = abs(shown / ratio - 1) < 0.012
                ZStack {
                    TrimStill(trim: trim, clock: player.clock, pictures: trim.pictures, needsSharp: player.state == .unavailable)
                    if player.state == .ready { FilmSurface(player: player.player, fills: fits) }
                    if trim.shape != .original { SliceFrame(trim: trim, ratio: ratio) }
                }
                .aspectRatio(fits ? shown : ratio, contentMode: .fit)
                .clipped()
                .frame(width: space.size.width, height: space.size.height)
            }
            if player.state == .opening || (player.isWaiting && player.isPlaying) {
                ProgressView().controlSize(.regular).tint(.white).padding(14).background(Circle().fill(.black.opacity(0.45)))
            } else if player.state == .ready, !player.isPlaying, trim.shape == .original {
                PlayShape().fill(.white).frame(width: 28, height: 28).offset(x: 2).frame(width: 64, height: 64)
                    .background(Circle().fill(Color(hex: 0x14051E, opacity: hovering ? 0.72 : 0.5)))
            }
        }
        .environment(\.colorScheme, .dark)
        .overlay(alignment: .topLeading) {
            if player.state == .unavailable {
                Label(player.canTryAgain ? "Pictures only. Click to try again." : "Pictures only, this one can't be played before it's saved", systemImage: "photo.on.rectangle")
                    .labelStyle(TightLabel()).font(.app(12, .semibold)).foregroundStyle(.white).padding(.horizontal, 11).frame(height: 28)
                    .background(Capsule().fill(Color(hex: 0x14051E, opacity: 0.7))).padding(12)
            }
        }
        .rounded(18)
        .contentShape(Rectangle())
        .onTapGesture { player.toggle() }
        .onHover { hovering = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Preview")
        .accessibilityAction { player.toggle() }
    }
}

/// The timeline's picture of this moment, stretched to the size of the preview.
private struct TrimStill: View {
    @ObservedObject var trim: TrimDesk
    @ObservedObject var clock: PlayClock
    @ObservedObject var pictures: TimelinePictures
    let needsSharp: Bool

    var body: some View {
        GeometryReader { space in
            Group {
                if let still = trim.still {
                    Image(nsImage: still).resizable().interpolation(.high).scaledToFill()
                } else if let picture = pictures.picture(at: clock.now), trim.media?.hasPicture != false {
                    Image(decorative: picture, scale: 1).resizable().interpolation(.high).scaledToFill()
                } else {
                    Artwork([trim.media?.artwork], symbol: trim.media?.hasPicture == false ? "waveform" : "movieclapper")
                }
            }
            .frame(width: space.size.width, height: space.size.height)
            .clipped()
        }
        .onChange(of: clock.now) { if needsSharp { pictures.sharpen(at: clock.now) } }
        .onChange(of: needsSharp) { if needsSharp { pictures.sharpen(at: clock.now) } }
        .accessibilityHidden(true)
    }
}

/// The piece of the picture that stays when a film gets another shape. It can be dragged.
private struct SliceFrame: View {
    @ObservedObject var trim: TrimDesk
    let ratio: CGFloat
    @LocalState private var before: Double? = nil

    var body: some View {
        GeometryReader { space in
            let slice = trim.shape.slice(of: Double(ratio), at: trim.framing)
            let window = CGRect(x: slice.minX * space.size.width, y: slice.minY * space.size.height, width: slice.width * space.size.width, height: slice.height * space.size.height)
            ZStack(alignment: .topLeading) {
                Path { path in
                    path.addRect(CGRect(origin: .zero, size: space.size))
                    path.addRect(window)
                }
                .fill(.black.opacity(0.62), style: FillStyle(eoFill: true))
                Rectangle().strokeBorder(.white, lineWidth: 2.5).frame(width: window.width, height: window.height).offset(x: window.minX, y: window.minY)
                Label("Drag", systemImage: "arrow.left.and.right").labelStyle(TightLabel()).font(.app(12, .bold)).foregroundStyle(.white)
                    .padding(.horizontal, 10).frame(height: 26).background(Capsule().fill(Color(hex: 0x14051E, opacity: 0.6)))
                    .position(x: window.midX, y: window.maxY - 24)
                    .opacity(before == nil ? 1 : 0)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 3).onChanged { change in
                let start = before ?? trim.framing
                before = start
                let free = slice.width < 0.999 ? space.size.width - window.width : space.size.height - window.height
                let way = slice.width < 0.999 ? change.translation.width : change.translation.height
                if free > 1 { trim.framing = min(1, max(0, start + Double(way / free))) }
            }.onEnded { _ in before = nil })
        }
        .accessibilityElement()
        .accessibilityLabel("The part of the picture that stays")
        .accessibilityAdjustableAction { trim.framing = min(1, max(0, trim.framing + ($0 == .increment ? 0.05 : -0.05))) }
    }
}
