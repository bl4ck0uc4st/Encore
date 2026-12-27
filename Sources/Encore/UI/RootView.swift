import SwiftUI
import UniformTypeIdentifiers

/// The whole window: the sidebar, the field at the top, and the screen under it.
struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @LocalState private var dropping = false

    var body: some View {
        HStack(spacing: 0) {
            Sidebar().frame(width: 220)
            ZStack(alignment: .bottom) {
                VStack(spacing: 0) {
                    TopBar().environmentObject(model.current).environmentObject(model.spotify)
                    screen.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
                ToastBar().padding(.bottom, 84)
            }
        }
        .foregroundStyle(Theme.text)
        .font(.app(14))
        .tint(Theme.main)
        .background(Theme.desk)
        .frame(minWidth: 960, minHeight: 660)
        // Buttons behind the player would still answer to Return and Escape.
        .disabled(model.isPlayerOpen)
        .overlay {
            if model.isPlayerOpen, let stage = model.stage {
                PlayerView(stage: stage, leave: model.hidePlayer).transition(.opacity)
            }
        }
        .overlay { if dropping { DropHint() } }
        .ignoresSafeArea()
        .onDrop(of: [.url, .plainText, .utf8PlainText], isTargeted: $dropping, perform: accept)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: dropping)
        .sheet(isPresented: $model.showMove) { MoveSheet().quitsAnytime().environmentObject(model) }
        .sheet(isPresented: $model.showSetup) { SetupSheet().quitsAnytime().environmentObject(model).environmentObject(model.tools) }
        .sheet(isPresented: $model.showUninstall) { UninstallSheet().quitsAnytime().environmentObject(model) }
        .sheet(isPresented: $model.showPhone) { PhoneSheet().quitsAnytime().environmentObject(model).environmentObject(model.phone) }
        .sheet(isPresented: $model.showUpdate) { UpdateSheet().quitsAnytime().environmentObject(model).environmentObject(model.updater).environmentObject(model.queue) }
        .confirmationDialog("You already have this.", isPresented: hasDuplicate, titleVisibility: .visible, presenting: model.duplicate) { item in
            Button("Show in Finder") { model.reveal(item) }
            Button("Download Again") { model.downloadAgain() }
            Button("Cancel", role: .cancel) {}
        } message: { item in
            Text("“\(item.title)” was saved on \(item.date.formatted(date: .abbreviated, time: .omitted)).")
        }
        .onChange(of: model.section) { model.rememberSection() }
    }

    private var hasDuplicate: Binding<Bool> {
        Binding(get: { model.duplicate != nil }, set: { if !$0 { model.duplicate = nil } })
    }

    @ViewBuilder
    private var screen: some View {
        switch model.section {
        case .home: HomeScreen().environmentObject(model.queue).environmentObject(model.history)
        case .video: MediaScreen(isAudio: false).environmentObject(model.desk)
        case .audio: MediaScreen(isAudio: true).environmentObject(model.desk)
        case .trim: TrimScreen().environmentObject(model.source)
        case .spotify: SpotifyScreen().environmentObject(model.spotify)
        case .instagram: InstagramScreen().environmentObject(model.instagram)
        case .downloads: DownloadsScreen().environmentObject(model.queue).environmentObject(model.history)
        }
    }

    private func accept(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        if provider.canLoadObject(ofClass: URL.self) {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url, !url.isFileURL else { return }
                DispatchQueue.main.async { model.open(text: url.absoluteString) }
            }
            return true
        }
        if provider.canLoadObject(ofClass: String.self) {
            _ = provider.loadObject(ofClass: String.self) { text, _ in
                guard let text else { return }
                DispatchQueue.main.async { model.open(text: text) }
            }
            return true
        }
        return false
    }
}

private struct DropHint: View {
    var body: some View {
        ZStack {
            Theme.desk.opacity(0.82)
            VStack(spacing: 16) {
                EchoMark(height: 84)
                Text("Drop the link").headline(30)
            }
        }
        .foregroundStyle(Theme.text)
        .allowsHitTesting(false)
        .transition(.opacity)
    }
}

// MARK: - Sidebar

struct Sidebar: View {
    @EnvironmentObject private var model: AppModel
    @LocalState private var height: CGFloat = 820

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The three window buttons lie here.
            WindowHandle().frame(height: 42)
            Button { model.section = .home } label: {
                HStack(spacing: 10) {
                    EchoMark(height: 30)
                    Text("Encore").font(.app(26, .bold)).tracking(-1.2)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.leading, 9)
            .padding(.bottom, 22)
            .accessibilityLabel("Encore, home")
            // With an update waiting and music playing, the smallest window can't show every row at once.
            ScrollView {
                VStack(spacing: 3) {
                    ForEach(AppSection.allCases, id: \.self) { section in
                        SidebarRow(title: section.title, symbol: section.symbol, isSelected: model.section == section, action: { model.section = section }) {
                            if section == .downloads { QueueBadge(isSelected: model.section == .downloads).environmentObject(model.queue) }
                        }
                    }
                    Rectangle().fill(Theme.line).frame(height: 1).padding(.vertical, isLow ? 9 : 15)
                    PhoneRow().environmentObject(model.phone)
                    SidebarRow(title: "Settings", symbol: "slider.horizontal.3", isSelected: false, action: { SettingsWindow.shared.show() }) { EmptyView() }
                }
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: .infinity, alignment: .top)
            VStack(spacing: 12) {
                UpdateCard().environmentObject(model.updater)
                if let stage = model.stage, !model.isPlayerOpen { NowPlayingCard(stage: stage) }
                LookSwitch()
            }
            .padding(.top, 12)
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 16)
        .frame(maxHeight: .infinity)
        .background(Theme.chrome)
        .overlay(alignment: .trailing) { Rectangle().fill(Theme.line).frame(width: 1) }
        .environment(\.sidebarRowHeight, isLow ? 36 : 41)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
    }

    private var isLow: Bool { height < 760 }
}

private struct SidebarRowHeight: EnvironmentKey { static let defaultValue: CGFloat = 41 }

extension EnvironmentValues {
    /// Rows move closer together in a low window.
    var sidebarRowHeight: CGFloat {
        get { self[SidebarRowHeight.self] }
        set { self[SidebarRowHeight.self] = newValue }
    }
}

struct SidebarRow<End: View>: View {
    let title: String
    let symbol: String
    let isSelected: Bool
    let action: () -> Void
    @ViewBuilder let end: End
    @LocalState private var hovering = false
    @Environment(\.sidebarRowHeight) private var height

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 14.5, weight: isSelected ? .semibold : .medium)).frame(width: 21)
                Text(title).font(.app(14, isSelected ? .bold : .medium)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(isSelected ? Theme.softInk : (hovering ? Theme.text : Theme.quiet))
            .padding(.leading, 12)
            .frame(height: height)
            .overlay(alignment: .trailing) { end.padding(.trailing, 10) }
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(isSelected ? Theme.soft : (hovering ? Theme.hover : .clear)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct QueueBadge: View {
    let isSelected: Bool
    @EnvironmentObject private var queue: DownloadQueue

    var body: some View {
        let count = queue.unfinished.count
        if count > 0 {
            Text(count, format: .number)
                .font(.app(12, .bold))
                .foregroundStyle(isSelected ? Theme.onMain : Theme.softInk)
                .padding(.horizontal, 6)
                .frame(minWidth: 22, minHeight: 20)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(isSelected ? Theme.main : Theme.soft))
                .accessibilityLabel(Wording.count(count, "download") + " to go")
        } else if queue.items.contains(where: { if case .failed = $0.phase { true } else { false } }) {
            Image(systemName: "exclamationmark")
                .font(.system(size: 11, weight: .heavy))
                .foregroundStyle(Tint.amber.ink)
                .frame(width: 22, height: 20)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Tint.amber.wash))
                .accessibilityLabel("A download didn't work")
        }
    }
}

private struct LookSwitch: View {
    @AppStorage(Pref.look) private var look = Look.system.rawValue
    @Environment(\.colorScheme) private var scheme

    /// What's showing now, whoever chose it.
    private var isDark: Binding<Bool> {
        Binding(get: { scheme == .dark }, set: {
            look = ($0 ? Look.dark : .light).rawValue
            Look.apply()
        })
    }

    var body: some View {
        Segments(symbols: [(false, "Light", "sun.max"), (true, "Dark", "moon")], selection: isDark, label: "Look")
    }
}

// MARK: - The top

/// Back, the field for links and searches, and whether everything is up to date.
struct TopBar: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var desk: MediaDesk
    @EnvironmentObject private var spotify: SpotifyDesk
    /// What's typed on screens that hold nothing themselves.
    @LocalState private var loose = ""

    private var text: Binding<String> {
        switch model.section {
        case .home, .downloads: return $loose
        case .video, .audio, .trim, .instagram: return $desk.text
        case .spotify: return $spotify.text
        }
    }

    private var isBusy: Bool {
        switch model.section {
        case .home, .downloads: return false
        case .spotify: return spotify.state == .reading
        case .video, .audio, .trim, .instagram:
            if case .search(let page) = desk.state { return page.isLooking }
            return desk.isReading
        }
    }

    private var searched: String? {
        guard holdsMedia, case .search(let page) = desk.state else { return nil }
        return page.words
    }

    private var holdsMedia: Bool { [.video, .audio, .trim, .instagram].contains(model.section) }
    private var back: (() -> Void)? { holdsMedia ? model.wayBack : nil }

    var body: some View {
        HStack(spacing: 12) {
            if let back {
                Button(action: back) { Image(systemName: "chevron.left").font(.system(size: 13, weight: .bold)).frame(width: 8) }
                    .buttonStyle(LineButton())
                    .keyboardShortcut(.cancelAction)
                    .help("Back (Esc)")
                    .accessibilityLabel("Back")
            }
            LinkField(text: text, prompt: prompt, searched: searched, isBusy: isBusy) { typed in
                loose = ""
                model.submit(typed)
            }
            .frame(maxWidth: 600)
            if holdsMedia, desk.canRefreshInstagram {
                Button(action: desk.retry) {
                    Image(systemName: "arrow.clockwise").font(.system(size: 14, weight: .semibold))
                }
                .buttonStyle(LineButton())
                .keyboardShortcut("r", modifiers: .command)
                .accessibilityLabel("Refresh Instagram link")
                .help("Refresh Instagram link (Command R)")
            }
            Button { model.openClipboard() } label: { Label("Paste", systemImage: "doc.on.clipboard") }
                .buttonStyle(LineButton())
                .help("Open the copied link (Command Shift V)")
            Spacer(minLength: 0)
            StatusChip().environmentObject(model.tools).environmentObject(model.updater)
        }
        .padding(.horizontal, 32)
        .frame(height: 70)
        .background(WindowHandle())
    }

    private var prompt: String {
        switch model.section {
        case .audio: return "Paste a link or search for a song"
        case .trim: return "Paste a link to trim, or search YouTube"
        case .spotify: return "Paste a Spotify playlist, album or song"
        case .instagram: return "Paste a link to a reel or a post"
        default: return "Paste a link or search YouTube"
        }
    }
}

/// One quiet line about Encore and its tools, which turns into a button when something needs doing.
private struct StatusChip: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var tools: HelperTools
    @EnvironmentObject private var updater: Updater

    var body: some View {
        switch tools.phase {
        case .installing:
            chip("Getting tools, \(Int(100 * Double(tools.received) / Double(tools.total)))%", busy: true) { model.showSetup = true }
        case .missing, .failed:
            Button(tools.phase == .missing ? "Set up downloads" : "Retry setup") { model.showSetup = true }.buttonStyle(MainButton(isSmall: true))
        case .checking, .ready:
            if tools.isUpdating {
                chip("Updating tools", busy: true) {}
            } else if case .looking = updater.phase {
                chip("Checking", busy: true) {}
            } else if updater.hasNews {
                chip("Update ready", symbol: "arrow.down.circle.fill", colour: Theme.main) { model.showUpdate = true }
            } else {
                chip("Up to date", symbol: "checkmark.seal", colour: Tint.green.ink) { model.checkForUpdates() }
                    .help("Encore \(updater.current.description). Click to check for updates.")
            }
        }
    }

    private func chip(_ text: String, symbol: String = "", colour: Color = Theme.quiet, busy: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if busy { ProgressView().controlSize(.small).scaleEffect(0.8) } else { Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(colour) }
                Text(text).font(.app(13, .semibold)).monospacedDigit().foregroundStyle(Theme.quiet).lineLimit(1).fixedSize()
            }
            .frame(height: 34)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Messages

struct ToastBar: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if let toast = model.toast {
            HStack(spacing: 10) {
                Image(systemName: toast.symbol).foregroundStyle(toast.isProblem ? Theme.warning : Tint.green.ink)
                Text(toast.text).lineLimit(2)
                if let item = toast.item {
                    Button("Play") {
                        model.dismissToast()
                        model.play(item)
                    }
                    .buttonStyle(LineButton(isSmall: true))
                }
                if let file = toast.file {
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([file])
                        model.dismissToast()
                    }
                    .buttonStyle(LineButton(isSmall: true))
                }
            }
            .font(.app(13.5, .semibold))
            .padding(.leading, 16)
            .padding(.trailing, toast.file == nil ? 16 : 8)
            .padding(.vertical, toast.file == nil ? 12 : 8)
            .frame(maxWidth: 580)
            .fixedSize(horizontal: true, vertical: false)
            .floatingGlass()
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .id(toast.id)
            .accessibilityElement(children: .combine)
        }
    }
}
