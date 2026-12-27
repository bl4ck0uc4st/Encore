import AppKit
import Foundation

/// One download as the window shows it.
@MainActor
final class Download: ObservableObject, Identifiable {
    enum Phase: Equatable {
        case waiting, finding, starting, downloading, paused
        case finishing(String, Double?)
        case done
        case failed(Problem)

        var isRunning: Bool {
            switch self {
            case .finding, .starting, .downloading, .finishing: return true
            default: return false
            }
        }
    }

    nonisolated let id: UUID
    private(set) var request: DownloadRequest
    @Published fileprivate(set) var phase: Phase
    @Published fileprivate(set) var fraction = 0.0
    @Published fileprivate(set) var received: Int64 = 0
    @Published fileprivate(set) var total: Int64?
    @Published fileprivate(set) var speed: Double?
    @Published fileprivate(set) var secondsLeft: Double?
    @Published fileprivate(set) var artwork: URL?

    fileprivate var task: Task<Void, Never>?
    /// The run before this one, which may still be closing its files.
    fileprivate var ending: Task<Void, Never>?
    /// Goes up with every start and stop, so late news from an earlier run is recognised and dropped.
    fileprivate var run = 0
    fileprivate var triedUpdate = false
    fileprivate var started = Date.distantPast
    fileprivate var files: [URL] = []
    fileprivate var bytes: Int64 = 0

    init(_ request: DownloadRequest, phase: Phase = .waiting) {
        id = request.id
        self.request = request
        self.phase = phase
        artwork = request.artwork
    }

    /// For previews and screenshots.
    func pretend(_ phase: Phase, fraction: Double, speed: Double? = nil, secondsLeft: Double? = nil, received: Int64 = 0, total: Int64? = nil) {
        self.phase = phase
        self.fraction = fraction
        self.speed = speed
        self.secondsLeft = secondsLeft
        self.received = received
        self.total = total
    }

    fileprivate func apply(_ report: EngineReport) {
        guard phase.isRunning else { return }
        switch report {
        case .finding:
            phase = .finding
        case .matched(let match):
            if case .song(let track, _, let format, let bitrate) = request.work {
                request.work = .song(track, match, format, bitrate: bitrate)
            }
            if artwork == nil { artwork = match.candidate.artwork }
            phase = .starting
        case .progress(let reading):
            if phase != .downloading { phase = .downloading }
            fraction = max(fraction, reading.fraction)
            received = reading.received
            total = reading.total
            speed = reading.speed
            secondsLeft = reading.secondsLeft
        case .stage(let name, let part):
            speed = nil
            secondsLeft = nil
            phase = .finishing(name, part)
        case .artwork(let url):
            artwork = url
        }
    }

    /// One line under the title.
    var status: String {
        switch phase {
        case .waiting: return "Waiting"
        case .finding: return "Finding this song"
        case .starting: return "Starting"
        case .downloading:
            var parts = ["\(Int(fraction * 100))%"]
            if let speed { parts.append(Wording.speed(speed)) }
            if let secondsLeft { parts.append(Wording.timeLeft(secondsLeft)) }
            return parts.joined(separator: ", ")
        case .paused: return fraction > 0 ? "Paused at \(Int(fraction * 100))%" : "Paused"
        case .finishing(let step, let part):
            guard let part, part > 0 else { return step }
            return "\(step), \(Int(part * 100))%"
        case .done: return "Saved"
        case .failed(let problem): return problem.message
        }
    }
}

/// Runs downloads a few at a time, remembers unfinished ones, and hands finished ones to the history.
@MainActor
final class DownloadQueue: ObservableObject {
    @Published private(set) var items: [Download] = []
    /// Bumped a few times a second while something moves, for totals in the header and the Dock.
    @Published private(set) var pulse = 0

    var onFinish: ((HistoryItem) -> Void)?
    var onIdle: ((_ saved: Int, _ failed: Int) -> Void)?

    private let tools: HelperTools
    private let history: HistoryStore
    private let isPretend: Bool
    private var savedSinceIdle = 0
    private var activity: NSObjectProtocol?
    private let beat = Throttle(every: 0.25)

    /// Songs are small and spend most of their time waiting for answers, so more of them run at once.
    private let songLimit = 6

    init(tools: HelperTools, history: HistoryStore, pretending items: [Download]? = nil) {
        self.tools = tools
        self.history = history
        isPretend = items != nil
        if let items { self.items = items } else { restore() }
    }

    // MARK: Figures

    var running: [Download] { items.filter(\.phase.isRunning) }
    var unfinished: [Download] { items.filter { $0.phase.isRunning || $0.phase == .waiting } }
    var isBusy: Bool { items.contains { $0.phase.isRunning || $0.phase == .waiting } }
    var isPaused: Bool { !isBusy && items.contains { $0.phase == .paused } }
    var totalSpeed: Double { running.compactMap(\.speed).reduce(0, +) }

    var overall: Double? {
        let relevant = items.filter { $0.phase.isRunning || $0.phase == .waiting || $0.phase == .done }
        guard !relevant.isEmpty, isBusy else { return nil }
        return relevant.reduce(0) { $0 + ($1.phase == .done ? 1 : $1.fraction) } / Double(relevant.count)
    }

    /// A rough guess: waiting items take as long as the average running one.
    var secondsLeft: Double? {
        let times = running.compactMap(\.secondsLeft)
        guard let longest = times.max() else { return nil }
        let waiting = items.filter { $0.phase == .waiting }.count
        guard waiting > 0 else { return longest }
        let average = running.compactMap { item in item.speed.flatMap { speed in item.total.map { Double($0) / max(speed, 1) } } }
        guard !average.isEmpty else { return nil }
        return longest + average.reduce(0, +) / Double(average.count) * Double(waiting) / Double(max(1, running.count))
    }

    // MARK: Adding and controlling

    func add(_ requests: [DownloadRequest]) {
        items.append(contentsOf: requests.map { Download($0) })
        save()
        pump()
    }

    func pause(_ item: Download) {
        guard halt(item) else { return }
        changed()
    }

    /// Stops the current run. Partial files stay.
    @discardableResult
    private func halt(_ item: Download) -> Bool {
        guard item.phase.isRunning || item.phase == .waiting else { return false }
        item.run += 1
        item.phase = .paused
        item.speed = nil
        item.secondsLeft = nil
        if let task = item.task {
            task.cancel()
            item.ending = task
            item.task = nil
        }
        return true
    }

    func resume(_ item: Download) {
        guard item.phase == .paused else { return }
        item.phase = .waiting
        changed()
    }

    func retry(_ item: Download) {
        guard renew(item) else { return }
        changed()
    }

    @discardableResult
    private func renew(_ item: Download) -> Bool {
        guard case .failed = item.phase else { return false }
        item.triedUpdate = false
        item.fraction = 0
        item.phase = .waiting
        return true
    }

    /// Try the same song with a different YouTube result.
    func retry(_ item: Download, with match: SongMatch) {
        guard case .song(let track, _, let format, let bitrate) = item.request.work, !item.phase.isRunning else { return }
        var request = item.request
        request.work = .song(track, match, format, bitrate: bitrate)
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        let fresh = Download(request)
        // What has arrived belongs to the other song.
        fresh.ending = discard(item)
        items[index] = fresh
        changed()
    }

    func cancel(_ item: Download) { cancel([item]) }

    private func cancel(_ unwanted: [Download]) {
        let ids = Set(unwanted.map(\.id))
        unwanted.forEach { halt($0) }
        items.removeAll { ids.contains($0.id) }
        unwanted.forEach { discard($0) }
        for group in Set(unwanted.compactMap(\.request.group)) { settle(group) }
        changed()
    }

    /// Removes the partial files as soon as yt-dlp has let go of them.
    @discardableResult
    private func discard(_ item: Download) -> Task<Void, Never> {
        let ending = item.ending
        let folder = Places.staging(for: item.id, savingTo: item.request.folder)
        return Task.detached {
            await ending?.value
            Places.clear(staging: folder)
        }
    }

    func pauseAll() {
        items.forEach { halt($0) }
        changed()
    }

    func resumeAll() {
        for item in items where item.phase == .paused { item.phase = .waiting }
        changed()
    }

    func retryFailed(in group: UUID? = nil) {
        for item in items where group == nil || item.request.group?.id == group { renew(item) }
        changed()
    }

    func cancelGroup(_ id: UUID) {
        cancel(items.filter { $0.request.group?.id == id && $0.phase != .done })
    }

    /// Stops everything before quitting. Partial files stay, so the downloads carry on next time.
    func stopForQuit() {
        items.forEach { halt($0) }
        for group in Set(items.compactMap(\.request.group)) { settle(group, early: true) }
        save()
    }

    private func changed() {
        save()
        pump()
        objectWillChange.send()
    }

    // MARK: Running

    private func pump() {
        guard !isPretend else { return }
        let limit = max(1, min(8, UserDefaults.standard.integer(forKey: Pref.parallel)))
        var songs = running.filter(\.request.isSong).count
        var media = running.count - songs
        for item in items where item.phase == .waiting {
            if item.request.isSong {
                guard songs < songLimit else { continue }
                songs += 1
            } else {
                guard media < limit else { continue }
                media += 1
            }
            start(item)
        }
        keepAwake(isBusy)
    }

    private func start(_ item: Download) {
        item.run += 1
        item.phase = .starting
        item.started = Date()
        let run = item.run, before = item.ending
        let request = item.request
        let staging = Places.staging(for: request.id, savingTo: request.folder)
        item.task = Task { [weak self, weak item] in
            // Two runs must never write to the same files.
            await before?.value
            guard let self, let item, item.run == run else { return }
            do {
                let engine = DownloadEngine(tools: try await self.tools.ready(), settings: Pref.engineSettings())
                let result = try await engine.perform(request, staging: staging) { report in
                    // The main queue keeps reports in the order they were sent.
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated {
                            guard item.run == run else { return }
                            item.apply(report)
                            self.tick()
                        }
                    }
                }
                self.finish(item, result)
            } catch {
                guard item.run == run else { return }
                await self.stopped(item, Problem.wrap(error).on(request.site))
            }
        }
    }

    private func tick() {
        if beat.isDue() { pulse &+= 1 }
    }

    private func stopped(_ item: Download, _ problem: Problem) async {
        let run = item.run
        if problem.kind == .cancelled {
            item.phase = .paused
        } else if problem.mayNeedUpdate, !item.triedUpdate {
            // Most sudden failures mean the site changed and yt-dlp already has a fix.
            item.triedUpdate = true
            let site = item.request.site
            item.phase = .finishing(site == .other ? "Getting the newest tools" : "\(site.name) changed something. Getting the newest tools", nil)
            let updated = await tools.refreshAfterSiteChange(since: item.started)
            guard item.run == run else { return }
            item.phase = updated ? .waiting : .failed(problem)
        } else {
            item.phase = .failed(problem)
        }
        item.speed = nil
        item.secondsLeft = nil
        if let group = item.request.group { settle(group) }
        item.task = nil
        changed()
        announceIfIdle()
    }

    /// Also counts when the pause button came a moment too late, because the file is already saved.
    private func finish(_ item: Download, _ result: EngineResult) {
        guard items.contains(where: { $0.id == item.id }) else {
            // Cancelled in the last moment.
            result.files.forEach { try? FileManager.default.removeItem(at: $0) }
            return
        }
        item.run += 1
        item.files = result.files
        item.bytes = result.files.reduce(0) { $0 + Places.size(of: $1) }
        item.fraction = 1
        item.speed = nil
        item.secondsLeft = nil
        item.phase = .done
        item.task = nil
        savedSinceIdle += 1
        if let group = item.request.group {
            settle(group)
        } else {
            record(item, cover: result.cover)
            items.removeAll { $0.id == item.id }
        }
        changed()
        announceIfIdle()
    }

    private func announceIfIdle() {
        guard !isBusy else { return }
        let failed = items.filter { if case .failed = $0.phase { return true } else { return false } }.count
        if savedSinceIdle > 0 || failed > 0 { onIdle?(savedSinceIdle, failed) }
        savedSinceIdle = 0
    }

    // MARK: Finished work

    private func record(_ item: Download, cover: Data?) {
        let request = item.request
        let kind: HistoryItem.Kind = request.isVideo ? .video : (request.isSong ? .song : .audio)
        let entry = HistoryItem(id: item.id, kind: kind, title: request.title, subtitle: request.subtitle, summary: request.summary,
                                files: item.files.map { $0.path(percentEncoded: false) },
                                folder: (item.files.first?.deletingLastPathComponent() ?? request.folder).path(percentEncoded: false),
                                bytes: item.bytes, duration: request.duration, date: Date(), page: request.page, artwork: nil)
        keep(entry, cover: cover, or: item.artwork)
    }

    /// When nothing in a playlist is left to do, its finished songs become one history entry.
    /// With `early`, the songs finished so far are recorded before quitting. The rest join them later.
    private func settle(_ group: GroupInfo, early: Bool = false) {
        let members = items.filter { $0.request.group?.id == group.id }
        guard early || !members.contains(where: { $0.phase.isRunning || $0.phase == .waiting || $0.phase == .paused }) else { return }
        let done = members.filter { $0.phase == .done }.sorted { ($0.request.position ?? 0) < ($1.request.position ?? 0) }
        guard !done.isEmpty else { return }
        var files = done.flatMap(\.files)
        let earlier = history.items.first { $0.id == group.id }
        if let earlier { files = earlier.fileURLs.filter { !files.contains($0) && $0.pathExtension != "m3u8" } + files }
        let folder = done[0].request.folder
        if group.writesPlaylist, files.count > 1, let list = writePlaylist(group, songs: files, folder: folder) { files.append(list) }
        let songs = files.filter { $0.pathExtension != "m3u8" }
        let kind = done[0].request.isVideo ? "video" : "song"
        let source = group.isSpotify ? "Spotify" : (done[0].request.site == .instagram ? "Instagram" : "YouTube")
        let entry = HistoryItem(id: group.id, kind: .collection, title: group.name, subtitle: source,
                                summary: Wording.count(songs.count, kind), files: files.map { $0.path(percentEncoded: false) },
                                folder: folder.path(percentEncoded: false),
                                bytes: songs.reduce(0) { $0 + Places.size(of: $1) },
                                duration: done.compactMap(\.request.duration).reduce(0, +) + (earlier?.duration ?? 0),
                                date: Date(), page: nil, artwork: nil)
        items.removeAll { member in done.contains { $0.id == member.id } }
        keep(entry, cover: nil, or: group.artwork ?? done[0].artwork)
    }

    private func writePlaylist(_ group: GroupInfo, songs: [URL], folder: URL) -> URL? {
        let list = folder.appending(path: FileNaming.clean(group.name) + ".m3u8")
        let lines = ["#EXTM3U"] + songs.map { song in
            song.deletingLastPathComponent().path == folder.path ? song.lastPathComponent : song.path(percentEncoded: false)
        }
        do {
            try (lines.joined(separator: "\n") + "\n").write(to: list, atomically: true, encoding: .utf8)
            return list
        } catch {
            return nil
        }
    }

    /// Adds an entry to the history with its picture, fetching the picture afterwards if needed.
    private func keep(_ entry: HistoryItem, cover: Data?, or address: URL?) {
        var saved = entry
        if let cover { saved.artwork = Self.store(cover, id: entry.id) }
        history.add(saved)
        onFinish?(saved)
        guard saved.artwork == nil, let address else { return }
        Task {
            let data = address.isFileURL ? try? Data(contentsOf: address) : try? await Web.get(address)
            guard let data, history.items.contains(where: { $0.id == entry.id }) else { return }
            var late = saved
            late.artwork = Self.store(data, id: entry.id)
            history.replace(late)
        }
    }

    private static func store(_ data: Data, id: UUID) -> String? {
        try? FileManager.default.createDirectory(at: Places.artwork, withIntermediateDirectories: true)
        let name = id.uuidString + ".jpg"
        do {
            try MediaKit.cover(from: data, square: false, side: 640, to: Places.artwork.appending(path: name))
            return name
        } catch {
            return nil
        }
    }

    // MARK: Keeping unfinished downloads

    private func save() {
        guard !isPretend else { return }
        let waiting = items.filter { $0.phase != .done }.map(\.request)
        guard let data = try? JSONEncoder().encode(waiting) else { return }
        try? FileManager.default.createDirectory(at: Places.support, withIntermediateDirectories: true)
        try? data.write(to: Places.queue, options: .atomic)
    }

    private func restore() {
        if let data = try? Data(contentsOf: Places.queue) {
            guard let saved = try? JSONDecoder().decode([Lenient<DownloadRequest>].self, from: data) else { return }
            items = saved.compactMap(\.value).map { Download($0, phase: .paused) }
        }
        Places.sweep(keeping: Set(items.map(\.id)))
    }

    /// A Mac that naps or sleeps mid-download loses the connection.
    private func keepAwake(_ on: Bool) {
        if on, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Downloading")
        } else if !on, let token = activity {
            ProcessInfo.processInfo.endActivity(token)
            activity = nil
        }
    }
}
