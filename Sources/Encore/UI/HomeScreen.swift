import SwiftUI

/// Where Encore opens: a greeting, the five things people come for, and what was saved lately.
struct HomeScreen: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var queue: DownloadQueue
    @EnvironmentObject private var history: HistoryStore
    @LocalState private var width: CGFloat = 960

    private var columns: Int { min(6, max(3, Int(width / 215))) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Hero()
                SectionHead("What do you need?").padding(.top, 22).padding(.bottom, 12)
                HStack(spacing: 14) {
                    action(.video, "Save a video") { model.section = .video }
                    action(.audio, "Just the sound") { model.section = .audio }
                    action(.list, "Spotify playlist") { model.section = .spotify }
                    action(.clip, "Clip or GIF") {
                        model.desk.wantsClip = true
                        model.section = .video
                    }
                    action(.phone, "From your phone") { model.showPhone = true }
                }
                recent
            }
            .padding(.horizontal, 32)
            .padding(.top, 2)
            .padding(.bottom, 30)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 - 64 }
        }
        .scrollIndicators(.never)
    }

    static func greeting(_ date: Date = Date(), _ calendar: Calendar = .current) -> String {
        switch calendar.component(.hour, from: date) {
        case 5..<12: return "Good morning."
        case 12..<18: return "Good afternoon."
        default: return "Good evening."
        }
    }

    private func action(_ sketch: Sketch, _ title: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            VStack(spacing: 5) {
                SketchView(sketch: sketch)
                Text(title).font(.app(14.5, .bold)).tracking(-0.3).lineLimit(1).minimumScaleFactor(0.8)
            }
        }
        .buttonStyle(ActionCard(tint: sketch.tint))
    }

    private struct ActionCard: ButtonStyle {
        let tint: Tint
        func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, tint: tint) }

        private struct Face: View {
            let configuration: Configuration
            let tint: Tint
            @LocalState private var hovering = false
            @Environment(\.accessibilityReduceMotion) private var reduceMotion

            var body: some View {
                let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
                configuration.label
                    .foregroundStyle(tint.ink)
                    .padding(.horizontal, 8)
                    .frame(maxWidth: .infinity)
                    .frame(height: 118)
                    .background(shape.fill(tint.wash))
                    .overlay(shape.strokeBorder(tint.ink.opacity(hovering ? 0.35 : 0), lineWidth: 1.5))
                    .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
                    .contentShape(shape)
                    .onHover { hovering = $0 }
            }
        }
    }

    // MARK: Recent

    /// What's coming in first, then what was saved, one row in all.
    private var recent: some View {
        let running = Array(queue.items.filter { $0.request.group == nil && ($0.phase.isRunning || $0.phase == .waiting) }.prefix(columns / 2))
        let saved = Array(history.items.prefix(columns - running.count))
        return VStack(alignment: .leading, spacing: 12) {
            SectionHead("Recent", count: history.items.isEmpty ? nil : history.items.count) {
                if !history.items.isEmpty { Button("Show all") { model.section = .downloads }.buttonStyle(WordButton()) }
            }
            if running.isEmpty, saved.isEmpty {
                HStack(spacing: 14) {
                    Emblem(symbol: "sparkles", tint: .rose)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Nothing saved yet").font(.app(15, .bold))
                        Text("Copy a link in any app and press \(GlobalShortcut.label). Encore saves it without opening this window.").foregroundStyle(Theme.quiet)
                    }
                    Spacer(minLength: 0)
                }
                .padding(16)
                .cardStyle()
            } else {
                HStack(alignment: .top, spacing: 16) {
                    ForEach(running) { RunningTile(item: $0) }
                    ForEach(saved) { SavedTile(item: $0) }
                    ForEach(0..<max(0, columns - running.count - saved.count), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity).frame(height: 1) }
                }
            }
        }
        .padding(.top, 24)
    }
}

/// The picture of the valley, by day or by night.
private struct Hero: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme

    private var isNight: Bool { scheme == .dark }

    var body: some View {
        ZStack(alignment: .leading) {
            GeometryReader { space in
                if let picture = Assets.scene(isNight ? "night.jpg" : "day.jpg") {
                    let height = max(space.size.height, space.size.width / 3)
                    Image(nsImage: picture).resizable().interpolation(.high)
                        .frame(width: height * 3, height: height)
                        // The stage on the right always stays in view.
                        .offset(x: space.size.width - height * 3, y: (space.size.height - height) * 0.42)
                } else {
                    LinearGradient(colors: isNight ? [Color(hex: 0x1A1140), Color(hex: 0x4A2A78)] : [Color(hex: 0xFFD3A6), Color(hex: 0xF58A7A)], startPoint: .topLeading, endPoint: .bottomTrailing)
                }
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(HomeScreen.greeting()).headline(42).lineLimit(1).accessibilityAddTraits(.isHeader)
                Text("Paste a link and it's yours to keep.").font(.app(15.5, .medium)).opacity(isNight ? 0.88 : 0.82).padding(.top, 4).padding(.bottom, 21)
                HStack(spacing: 11) {
                    Button { model.openClipboard() } label: { Label("Paste link", systemImage: "doc.on.clipboard") }.buttonStyle(MainButton())
                    Button { NotificationCenter.default.post(name: .focusLinkField, object: nil) } label: { Label("Search YouTube", systemImage: "magnifyingglass") }
                        .buttonStyle(HeroButton(isNight: isNight))
                }
                if let offer = model.clipboardOffer { ClipboardChip(offer: offer).padding(.top, 14).foregroundStyle(Theme.text) }
            }
            .foregroundStyle(isNight ? .white : Color(hex: 0x2A1631))
            .padding(.leading, 46)
        }
        .frame(height: 286)
        .rounded(22)
    }

    private struct HeroButton: ButtonStyle {
        let isNight: Bool
        func makeBody(configuration: Configuration) -> some View {
            let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
            configuration.label
                .labelStyle(TightLabel())
                .font(.app(14, .bold))
                .padding(.horizontal, 19)
                .frame(height: 42)
                .foregroundStyle(isNight ? .white : Color(hex: 0x43203F))
                .background(shape.fill(.white.opacity(isNight ? 0.15 : 0.86)))
                .opacity(configuration.isPressed ? 0.75 : 1)
                .contentShape(shape)
        }
    }
}

// MARK: - Tiles

/// A picture with two lines under it.
struct Tile<Corner: View, Cover: View>: View {
    let urls: [URL?]
    let symbol: String
    let title: String
    let detail: String
    let detailSymbol: String
    @ViewBuilder let corner: Corner
    @ViewBuilder let cover: Cover

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay { Artwork(urls, symbol: symbol) }
                .overlay { cover }
                .overlay(alignment: .topTrailing) { corner.padding(9) }
                .rounded(14)
            Text(title).font(.app(13.5, .bold)).tracking(-0.2).lineLimit(1).padding(.top, 9)
            HStack(spacing: 6) {
                Image(systemName: detailSymbol).font(.system(size: 11, weight: .semibold))
                Text(detail).font(.app(12.5)).monospacedDigit().lineLimit(1)
            }
            .foregroundStyle(Theme.quiet)
            .padding(.top, 1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// Something that's still coming in.
struct RunningTile: View {
    @ObservedObject var item: Download
    @EnvironmentObject private var model: AppModel

    private var tag: String { item.request.isVideo ? item.request.summary.replacingOccurrences(of: " video", with: "") : item.request.summary.components(separatedBy: " ")[0] }

    var body: some View {
        Button { model.section = .downloads } label: {
            Tile(urls: [item.artwork], symbol: item.request.isVideo ? "movieclapper" : "music.note", title: item.request.title, detail: item.status,
                 detailSymbol: item.phase == .waiting ? "clock" : "arrow.down") {
                PictureTag(tag)
            } cover: {
                ZStack(alignment: .bottom) {
                    LinearGradient(colors: [Color(hex: 0x14051E, opacity: 0), Color(hex: 0x14051E, opacity: 0.66)], startPoint: .center, endPoint: .bottom)
                    GeometryReader { space in
                        Capsule().fill(.white.opacity(0.36))
                        Capsule().fill(.white).frame(width: max(6, space.size.width * min(1, max(0, item.fraction))))
                    }
                    .frame(height: 6)
                    .padding(11)
                    .animation(.linear(duration: 0.25), value: item.fraction)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.request.title), \(item.status)")
        .accessibilityAddTraits(.isButton)
    }
}

/// Something that's here. A click plays it.
struct SavedTile: View {
    let item: HistoryItem
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var history: HistoryStore
    /// Size and date in place of the channel or artist.
    var showsFacts = false
    @LocalState private var hovering = false

    private var symbol: String {
        switch item.kind {
        case .video: return item.summary == "GIF" ? "photo" : "movieclapper"
        case .collection: return "music.note.list"
        default: return "music.note"
        }
    }

    private var tag: String {
        if item.kind == .collection { return item.summary }
        return item.summary.components(separatedBy: " ").first ?? item.summary
    }

    var body: some View {
        let isHere = item.exists
        Tile(urls: [item.artworkURL], symbol: symbol, title: item.title, detail: detail(isHere), detailSymbol: isHere ? symbol : "questionmark.folder") {
            PictureTag(tag)
        } cover: {
            if isHere, hovering {
                ZStack {
                    Color(hex: 0x14051E, opacity: 0.28)
                    PlayShape().fill(.white).frame(width: 26, height: 26).offset(x: 1.5).frame(width: 52, height: 52)
                        .background(Circle().fill(Color(hex: 0x14051E, opacity: 0.62)))
                }
                .transition(.opacity)
            }
        }
        .opacity(isHere ? 1 : 0.55)
        // A button would keep the drag to itself.
        .onTapGesture { if isHere { model.play(item) } }
        .onDrag { item.provider }
        .onHover { over in withAnimation(.easeOut(duration: 0.12)) { hovering = over } }
        .contextMenu { SavedMenu(item: item) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Play \(item.title)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if isHere { model.play(item) } }
    }

    private func detail(_ isHere: Bool) -> String {
        guard isHere else { return "Moved or deleted" }
        guard showsFacts || item.subtitle.isEmpty else { return item.subtitle }
        return "\(Wording.bytes(item.bytes)), \(item.date.formatted(.relative(presentation: .named)))"
    }
}

extension HistoryItem {
    /// For dragging the file somewhere else.
    var provider: NSItemProvider {
        guard let file = firstFile, exists, let provider = NSItemProvider(contentsOf: file) else { return NSItemProvider() }
        provider.suggestedName = file.lastPathComponent
        return provider
    }
}

struct SavedMenu: View {
    let item: HistoryItem
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var history: HistoryStore

    var body: some View {
        Button("Play") { model.play(item) }.disabled(!item.exists)
        Button("Show in Finder") { model.reveal(item) }
        if AppleMusic.canAdd(item) { Button("Add to Apple Music") { Task { await model.sendToAppleMusic(item) } } }
        if let page = item.page {
            Divider()
            Button("Copy Link") { page.copy() }
            Button("Open Page") { NSWorkspace.shared.open(page) }
        }
        Divider()
        Button("Remove from This List") { history.remove(item) }
    }
}

extension URL {
    @MainActor
    func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(absoluteString, forType: .string)
    }
}
