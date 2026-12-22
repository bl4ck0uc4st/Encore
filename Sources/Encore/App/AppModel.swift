import AppKit
import SwiftUI

enum AppSection: String, Hashable, CaseIterable {
    case video, audio, spotify, downloads

    var title: String {
        switch self {
        case .video: return "Video"
        case .audio: return "Audio"
        case .spotify: return "Spotify"
        case .downloads: return "Downloads"
        }
    }

    var symbol: String {
        switch self {
        case .video: return "play.rectangle"
        case .audio: return "waveform"
        case .spotify: return "music.note.list"
        case .downloads: return "arrow.down.circle"
        }
    }
}

struct Toast: Equatable, Identifiable {
    let id = UUID()
    var text: String
    var symbol = "checkmark.circle.fill"
    var isProblem = false
    var file: URL?
    /// Something that can go straight onto the stage.
    var item: HistoryItem?
}

/// Ties the screens, the queue and the Mac together.
@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published var section: AppSection {
        didSet { if section == .video || section == .audio { desk.turn(to: section == .audio ? .songs : .videos) } }
    }
    @Published private(set) var toast: Toast?
    @Published var showSetup = false
    @Published var showUninstall = false
    @Published var showPhone = false
    /// A supported link sitting on the clipboard, offered but never opened by itself.
    @Published private(set) var clipboardOffer: ClipboardOffer?
    @Published var duplicate: HistoryItem?
    /// What's playing, if anything. It covers the whole window.
    @Published var stage: StageModel?

    let tools: HelperTools
    let history: HistoryStore
    let queue: DownloadQueue
    let desk: MediaDesk
    let spotify: SpotifyDesk
    let phone = PhoneDesk()

    private var toastTimer: Task<Void, Never>?
    private var seenClipboard = -1
    private var pendingAfterSetup: (() -> Void)?

    init(tools: HelperTools? = nil, history: HistoryStore? = nil, pretending items: [Download]? = nil) {
        let tools = tools ?? HelperTools()
        let history = history ?? HistoryStore()
        self.tools = tools
        self.history = history
        queue = DownloadQueue(tools: tools, history: history, pretending: items)
        desk = MediaDesk(tools: tools)
        spotify = SpotifyDesk(tools: tools)
        let last = UserDefaults.standard.string(forKey: Pref.lastSection).flatMap(AppSection.init(rawValue:)) ?? .video
        section = last == .downloads ? .video : last
        queue.onFinish = { [weak self] item in self?.finished(item) }
        queue.onIdle = { [weak self] saved, failed in self?.idle(saved: saved, failed: failed) }
        phone.attach(self)
    }

    func start() {
        Places.create()
        PageStore.tidy()
        tools.check()
        if !tools.isReady {
            showSetup = true
        } else {
            tools.updateIfDue()
        }
        phone.startIfWanted()
    }

    // MARK: Opening links

    /// Handles pasted, dropped and sent links. Nothing downloads until the person says so.
    @discardableResult
    func open(text: String, interrupting: Bool = true) -> Bool {
        let links = LinkParser.all(in: text)
        guard let first = links.first else {
            show(Toast(text: "That doesn't look like a link. Copy the address from your browser and try again.", symbol: "link", isProblem: true))
            return false
        }
        clipboardOffer = nil
        if interrupting { leaveStage() }
        let songs = links.filter(\.isSpotify)
        whenToolsAreReady { [self] in
            if first.isSpotify {
                section = .spotify
                spotify.open(songs)
            } else {
                if case .video(_, _, true) = first {
                    section = .audio
                } else if section != .video && section != .audio {
                    section = UserDefaults.standard.string(forKey: Pref.lastSection) == AppSection.audio.rawValue ? .audio : .video
                }
                desk.open(first)
            }
        }
        return true
    }

    func openClipboard() {
        guard let text = NSPasteboard.general.string(forType: .string) ?? NSPasteboard.general.string(forType: .URL) else {
            show(Toast(text: "There's no link on your clipboard.", symbol: "doc.on.clipboard", isProblem: true))
            return
        }
        seenClipboard = NSPasteboard.general.changeCount
        open(text: text)
    }

    func rememberSection() {
        if section == .video || section == .audio || section == .spotify {
            UserDefaults.standard.set(section.rawValue, forKey: Pref.lastSection)
        }
    }

    func whenToolsAreReady(_ action: @escaping () -> Void) {
        if tools.isReady || tools.phase == .installing {
            action()
        } else {
            pendingAfterSetup = action
            showSetup = true
        }
    }

    func setupFinished() {
        showSetup = false
        UserDefaults.standard.set(true, forKey: Pref.sawSetup)
        pendingAfterSetup?()
        pendingAfterSetup = nil
    }

    // MARK: Clipboard

    func checkClipboard() {
        guard UserDefaults.standard.bool(forKey: Pref.clipboard) else { return }
        let board = NSPasteboard.general
        guard board.changeCount != seenClipboard else { return }
        seenClipboard = board.changeCount
        ClipboardOffer.look(at: board) { [weak self] offer in
            guard let self, offer != self.clipboardOffer else { return }
            // Don't offer what's already on the stage.
            if case .link(let link)? = offer, link == self.desk.link { return }
            withAnimation(.snappy(duration: 0.3)) { self.clipboardOffer = offer }
        }
    }

    func dismissClipboardOffer() {
        withAnimation(.snappy(duration: 0.2)) { clipboardOffer = nil }
    }

    func takeClipboardOffer() {
        guard let offer = clipboardOffer else { return }
        switch offer {
        case .link(let link): open(text: link.url.absoluteString)
        case .something: openClipboard()
        }
        clipboardOffer = nil
    }

    // MARK: Downloading

    func download(_ requests: [DownloadRequest], confirmed: Bool = false) {
        guard !requests.isEmpty else { return }
        if !confirmed, requests.count == 1, let earlier = earlierDownload(of: requests[0]) {
            duplicate = earlier
            pendingDuplicate = requests
            return
        }
        whenToolsAreReady { [self] in
            queue.add(requests)
            let text = requests.count == 1 ? "Added to Downloads" : "Added \(requests.count) items to Downloads"
            show(Toast(text: text, symbol: "arrow.down.circle.fill"))
        }
    }

    private var pendingDuplicate: [DownloadRequest] = []

    func downloadAgain() {
        let requests = pendingDuplicate
        duplicate = nil
        pendingDuplicate = []
        download(requests, confirmed: true)
    }

    func earlierDownload(of request: DownloadRequest) -> HistoryItem? {
        history.earlier(page: request.page, kind: request.isVideo ? .video : (request.isSong ? .song : .audio), summary: request.summary)
    }

    private func finished(_ item: HistoryItem) {
        let folder = item.kind == .collection
        show(Toast(text: folder ? "\(item.title) is ready" : "Saved \(item.title)", file: item.firstFile, item: StageModel.canShow(item) ? item : nil))
        if UserDefaults.standard.bool(forKey: Pref.addToMusic), item.kind != .video, AppleMusic.canAdd(item) {
            Task { await sendToAppleMusic(item, quietly: true) }
        }
    }

    private func idle(saved: Int, failed: Int) {
        DockProgress.shared.update(nil, waiting: 0)
        Notifier.shared.finished(saved: saved, failed: failed, latest: history.items.first)
    }

    func sendToAppleMusic(_ item: HistoryItem, quietly: Bool = false) async {
        do {
            let count = try await AppleMusic.add(item)
            show(Toast(text: item.kind == .collection ? "\(item.title) is now a playlist in Apple Music" : "Added \(Wording.count(count, "song")) to Apple Music",
                       symbol: "music.note"))
        } catch {
            show(Toast(text: Problem.wrap(error).details.isEmpty ? "Apple Music didn't accept the songs." : Problem.wrap(error).details,
                       symbol: "music.note", isProblem: true))
        }
    }

    // MARK: Messages

    func show(_ toast: Toast) {
        toastTimer?.cancel()
        withAnimation(.snappy(duration: 0.3)) { self.toast = toast }
        toastTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(toast.isProblem ? 6 : 4))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { self?.toast = nil }
        }
    }

    func dismissToast() {
        toastTimer?.cancel()
        withAnimation(.easeOut(duration: 0.2)) { toast = nil }
    }

    func play(_ item: HistoryItem) {
        guard let file = item.fileURLs.first(where: { FileManager.default.fileExists(atPath: $0.path) }) else {
            show(Toast(text: "That file was moved or deleted.", symbol: "questionmark.folder", isProblem: true))
            return
        }
        // Formats macOS can't play by itself open in whatever app the person uses for them.
        guard StageModel.canShow(item) else {
            NSWorkspace.shared.open(file)
            return
        }
        self.stage?.leave()
        let next = StageModel(item)
        withAnimation(.easeOut(duration: 0.35)) { stage = next }
        next.begin()
    }

    func leaveStage() {
        guard stage != nil else { return }
        stage?.leave()
        withAnimation(.easeOut(duration: 0.3)) { stage = nil }
    }

    func reveal(_ item: HistoryItem) {
        let files = item.fileURLs.filter { FileManager.default.fileExists(atPath: $0.path) }
        if files.isEmpty {
            show(Toast(text: "That file was moved or deleted.", symbol: "questionmark.folder", isProblem: true))
        } else if item.kind == .collection {
            NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: item.folder, directoryHint: .isDirectory)])
        } else {
            NSWorkspace.shared.activateFileViewerSelecting(files)
        }
    }
}

/// What the clipboard seems to hold.
enum ClipboardOffer: Equatable {
    case link(Link)
    /// macOS says it's a web address, without letting Encore read it yet.
    case something

    var title: String {
        switch self {
        case .link(let link): return "\(link.shortName) on your clipboard"
        case .something: return "Link on your clipboard"
        }
    }

    @MainActor
    static func look(at board: NSPasteboard, _ answer: @escaping @MainActor (ClipboardOffer?) -> Void) {
        // Reading the clipboard uninvited can bring up a privacy alert, so newer systems are asked
        // whether there is a web address instead of what it says.
        if #available(macOS 15.4, *), board.accessBehavior != .alwaysAllow {
            Task {
                let hit = try? await board.detectedPatterns(for: [\.probableWebURL])
                answer(hit?.contains(\.probableWebURL) == true ? .something : nil)
            }
            return
        }
        guard let text = board.string(forType: .string) ?? board.string(forType: .URL), let link = LinkParser.first(in: text) else {
            answer(nil)
            return
        }
        if case .other = link { answer(nil) } else { answer(.link(link)) }
    }
}
