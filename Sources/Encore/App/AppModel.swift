import AppKit
import SwiftUI

enum AppSection: String, Hashable, CaseIterable {
    case home, video, audio, trim, spotify, instagram, downloads

    var title: String { rawValue.capitalized }

    var symbol: String {
        switch self {
        case .home: return "house"
        case .video: return "movieclapper"
        case .audio: return "waveform"
        case .trim: return "scissors"
        case .spotify: return "music.note.list"
        case .instagram: return "play.square.stack"
        case .downloads: return "arrow.down.to.line"
        }
    }

    var tint: Tint {
        switch self {
        case .home, .video, .downloads: return .rose
        case .audio: return .amber
        case .trim: return .violet
        case .spotify: return .green
        case .instagram: return .orchid
        }
    }
}

struct Toast: Equatable, Identifiable {
    let id = UUID()
    var text: String
    var symbol = "checkmark.circle.fill"
    var isProblem = false
    var file: URL?
    /// Something that can be played right away.
    var item: HistoryItem?
}

/// Ties the screens, the queue and the Mac together.
@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published var section: AppSection {
        didSet {
            if section == .video || section == .audio { desk.turn(to: section == .audio ? .songs : .videos) }
            if oldValue == .trim, section != .trim { trim.player.halt() }
            guard section == .trim else { return }
            // Whatever is open on the last screen comes along, so it needn't be read again.
            // Follow the visible list or pending read, too. Its result belongs on this timeline.
            if oldValue == .instagram { source = instagram }
            if oldValue == .video || oldValue == .audio { source = desk }
            if let media = source.media { trim.open(media, at: source.takeMoment()) }
        }
    }
    /// Whose video is on the cutting table: the one from Video and Audio, or the one from Instagram.
    @Published var source: MediaDesk
    @Published private(set) var toast: Toast?
    @Published var showSetup = false {
        // Declining setup, including with Escape, also abandons the action that opened it.
        didSet { if !showSetup { pendingAfterSetup = nil } }
    }
    @Published var showUninstall = false
    @Published var showPhone = false
    @Published var showUpdate = false
    /// Encore runs from its disk image and could move to Applications.
    @Published var showMove = false
    /// A supported link sitting on the clipboard, offered but never opened by itself.
    @Published private(set) var clipboardOffer: ClipboardOffer?
    @Published var duplicate: HistoryItem?
    /// What's playing, if anything. Music goes on in the sidebar while the player is put away.
    @Published var stage: StageModel?
    /// The player covers the whole window.
    @Published private(set) var isPlayerOpen = false

    let tools: HelperTools
    let history: HistoryStore
    let queue: DownloadQueue
    let desk: MediaDesk
    /// Reels have a desk of their own, so a video from YouTube stays open while someone looks at one.
    let instagram: MediaDesk
    let spotify: SpotifyDesk
    let trim = TrimDesk()
    let phone = PhoneDesk()
    let updater = Updater()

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
        instagram = MediaDesk(tools: tools)
        source = desk
        spotify = SpotifyDesk(tools: tools)
        section = .home
        queue.onFinish = { [weak self] item in self?.finished(item) }
        queue.onIdle = { [weak self] saved, failed in self?.idle(saved: saved, failed: failed) }
        phone.attach(self)
        for place in [desk, instagram] {
            place.onReady = { [weak self, weak place] media in
                guard let self, let place, self.section == .trim, self.source === place else { return }
                self.trim.open(media, at: place.takeMoment())
            }
        }
        // Two sounds at once help nobody.
        trim.player.onPlay = { [weak self] in self?.stage?.rest() }
    }

    func start() {
        Places.create()
        PageStore.tidy()
        tools.check()
        if Mover.shared.isNeeded {
            showMove = true
        } else if tools.isReady {
            tools.updateIfDue()
        }
        phone.startIfWanted()
        updater.watch()
        greetNewVersion()
        #if DEBUG
        // Presses the buttons that nobody can press on a build machine.
        let test = ProcessInfo.processInfo.environment
        if test["ENCORE_TEST_INSTALL"] != nil {
            Task {
                await updater.look()
                guard updater.hasNews else { return }
                showSetup = false
                try? await Task.sleep(for: .seconds(1))
                showUpdate = true
                try? await Task.sleep(for: .seconds(2))
                installUpdate()
            }
        }
        if test["ENCORE_TEST_MOVE"] != nil {
            Task {
                try? await Task.sleep(for: .seconds(3))
                NSLog("Encore should move: \(showMove)")
                moveToApplications()
            }
        }
        if test["ENCORE_TEST_ICON"] != nil {
            Task {
                await DesktopIcon.shared.set(true)
                NSLog("The icon on the Desktop: \(DesktopIcon.shared.isOn), \(DesktopIcon.shared.problem ?? "no problem")")
            }
        }
        if test["ENCORE_TEST_TOOLS"] != nil {
            tools.install()
            Task { showSetup = false }
        }
        if test["ENCORE_TEST_UNINSTALL"] != nil {
            Task {
                showSetup = false
                try? await Task.sleep(for: .seconds(1))
                showUninstall = true
                try? await Task.sleep(for: .seconds(2))
                do { try await Uninstaller.run(model: self, includingDownloads: false) } catch { NSLog("Uninstalling failed: \(error)") }
            }
        }
        #endif
    }

    /// Picks up where the version before this one left off.
    private func greetNewVersion() {
        let defaults = UserDefaults.standard, before = defaults.string(forKey: Pref.lastVersion)
        defaults.set(AppInfo.version, forKey: Pref.lastVersion)
        if defaults.bool(forKey: Pref.carryOn) {
            defaults.removeObject(forKey: Pref.carryOn)
            if tools.isReady { queue.resumeAll() }
        }
        let hasMoved = defaults.bool(forKey: Pref.hasMoved)
        defaults.removeObject(forKey: Pref.hasMoved)
        if let before, let old = AppVersion(before), old < updater.current {
            show(Toast(text: "Encore is now version \(updater.current).", symbol: "sparkles"))
        } else if hasMoved {
            show(Toast(text: "Encore is in Applications now. You can throw the disk image away.", symbol: "sparkles"))
        }
    }

    // MARK: Moving in

    func moveToApplications() {
        Task { await Mover.shared.move { [self] in await windDown(isMoving: true) } }
    }

    /// For people who want to look around first.
    func stayInDiskImage() {
        showMove = false
    }

    /// Stops everything gently, so the next Encore can carry on with it.
    private func windDown(isMoving: Bool = false) async {
        let wasBusy = queue.isBusy
        UserDefaults.standard.set(wasBusy, forKey: Pref.carryOn)
        if isMoving { UserDefaults.standard.set(true, forKey: Pref.hasMoved) }
        closePlayer()
        queue.stopForQuit()
        // Give yt-dlp a moment to close its files so they can resume.
        if wasBusy { try? await Task.sleep(for: .seconds(1)) }
    }

    // MARK: Updates

    /// What "Check for Updates" does: opens the news, or says there are none.
    func checkForUpdates() {
        Task {
            await updater.look()
            if updater.hasNews {
                hidePlayer()
                showUpdate = true
            } else if case .failed(let problem) = updater.phase {
                show(Toast(text: problem.kind == .offline ? problem.message : "Encore couldn't check for updates. Try again later.", symbol: "wifi.exclamationmark", isProblem: true))
            } else {
                show(Toast(text: "You have the newest version, \(updater.current)."))
            }
        }
    }

    func installUpdate() {
        Task {
            await updater.install { [self] in await windDown(isMoving: updater.isPassing) }
            if case .failed = updater.phase {
                UserDefaults.standard.removeObject(forKey: Pref.carryOn)
                showUpdate = true
            }
        }
    }

    // MARK: Opening links

    /// The desk behind the screen that's showing.
    var current: MediaDesk { section == .instagram ? instagram : (section == .trim ? source : desk) }

    /// Both sign-in controls use this path. Changing browser must also forget what was on screen.
    func setInstagramBrowser(_ browser: BrowserCookies) {
        guard browser != Pref.engineSettings().instagramCookies else { return }
        UserDefaults.standard.set(browser.rawValue, forKey: Pref.instagramCookies)
        PageStore.invalidateInstagram()
        instagram.instagramSignInChanged()
        if trim.media?.site == .instagram { trim.close() }
    }

    /// Handles pasted, dropped and sent links. Nothing downloads until the person says so.
    @discardableResult
    func open(text: String, interrupting: Bool = true, toTrim: Bool = false) -> Bool {
        let links = LinkParser.all(in: text)
        guard let first = links.first else {
            show(Toast(text: "That doesn't look like a link. Copy the address from your browser and try again.", symbol: "link", isProblem: true))
            return false
        }
        clipboardOffer = nil
        if interrupting { hidePlayer() }
        let songs = links.filter(\.isSpotify)
        whenToolsAreReady { [self] in
            if first.isSpotify {
                section = .spotify
                spotify.open(songs)
            } else if first.isInstagram {
                // Whoever comes from Audio wants the sound.
                let wantsSound = section == .audio
                if toTrim || section == .trim {
                    section = .trim
                    source = instagram
                } else {
                    section = .instagram
                }
                instagram.open(first, at: LinkParser.moment(in: text), forSound: wantsSound)
            } else {
                if toTrim || section == .trim {
                    section = .trim
                    source = desk
                } else if case .video(_, _, true) = first {
                    section = .audio
                } else if section != .video && section != .audio {
                    section = UserDefaults.standard.string(forKey: Pref.lastSection) == AppSection.audio.rawValue ? .audio : .video
                }
                desk.open(first, at: LinkParser.moment(in: text))
            }
        }
        return true
    }

    /// Puts the video that's open on the cutting table.
    func openTrim(forSound: Bool = false) {
        section = .trim
        if let media = source.media, media.hasPicture { trim.saving = forSound && !media.isSilent ? .sound : .video }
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
        guard tools.isReady || tools.phase == .installing else { return }
        // Readers and the queue wait for tools.ready() when setup continues in the background.
        let action = pendingAfterSetup
        showSetup = false
        action?()
    }

    // MARK: Clipboard

    func checkClipboard() {
        guard UserDefaults.standard.bool(forKey: Pref.clipboard) else { return }
        let board = NSPasteboard.general
        guard board.changeCount != seenClipboard else { return }
        seenClipboard = board.changeCount
        ClipboardOffer.look(at: board) { [weak self] offer in
            guard let self, offer != self.clipboardOffer else { return }
            // Don't offer what's open already.
            if case .link(let link)? = offer, link == self.desk.link || link == self.instagram.link { return }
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

    /// Two parts of the same video are two different things.
    func earlierDownload(of request: DownloadRequest) -> HistoryItem? {
        request.isPart ? nil : history.earlier(page: request.page, kind: request.isVideo ? .video : (request.isSong ? .song : .audio), summary: request.summary)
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
        trim.player.halt()
        let next = StageModel(item)
        stage = next
        showPlayer()
        next.begin()
    }

    func showPlayer() {
        guard stage != nil else { return }
        withAnimation(.easeOut(duration: 0.35)) { isPlayerOpen = true }
    }

    /// Back to the app. Songs play on, films wait.
    func hidePlayer() {
        guard isPlayerOpen else { return }
        if stage?.isFilm == true || stage?.scene != .show { stage?.rest() }
        withAnimation(.easeOut(duration: 0.3)) { isPlayerOpen = false }
    }

    /// Stops whatever plays.
    func closePlayer() {
        guard stage != nil else { return }
        stage?.leave()
        withAnimation(.easeOut(duration: 0.3)) {
            isPlayerOpen = false
            stage = nil
        }
    }

    /// For pictures: puts something in the player without starting it.
    func pretend(playing stage: StageModel, open: Bool) {
        self.stage = stage
        isPlayerOpen = open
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
