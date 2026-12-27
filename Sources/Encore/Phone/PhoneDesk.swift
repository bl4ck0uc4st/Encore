import AppKit
import Combine
import Foundation
import Network

/// Takes links from phones on the same Wi-Fi: switches the small server on and off, knows the
/// address a phone has to open, and turns what arrives into downloads.
@MainActor
final class PhoneDesk: ObservableObject {
    /// A link that came from a phone. The phone sees its title and how far it is, never the link itself.
    struct Item: Identifiable {
        enum Stage: Equatable {
            case reading
            /// Waiting in Encore's window for somebody to pick from it.
            case opened
            /// Handed to the queue under this name.
            case queued(UUID)
            case saved(String)
            case failed(Problem)
        }

        let id = UUID()
        var link: Link
        var asAudio: Bool?
        var title: String
        var note = ""
        var stage = Stage.reading
        var picture: Data?
        var canReopen: Bool { stage == .opened && link.isInstagram }
    }

    @Published private(set) var isOn = false
    @Published private(set) var port: UInt16?
    /// This Mac's number on the network, such as 192.168.1.20.
    @Published private(set) var number: String?
    /// Its name on the network, such as Studio-Mac.local.
    @Published private(set) var name: String?
    /// Put the name in the code instead of the number.
    @Published private(set) var usesName = false
    @Published private(set) var isBlocked = false
    /// A phone has the page open right now.
    @Published private(set) var isVisited = false
    /// The title of what just arrived, for a few seconds.
    @Published private(set) var arrival: String?
    private(set) var items: [Item] = []
    /// Keep the order sent, regardless of which post finishes loading first.
    private var instagramNumber = 0

    private weak var model: AppModel?
    private var secret = ""
    private var mac: String?
    private var server: PhoneServer?
    private var monitor: NWPathMonitor?
    private var path: NWPath?
    private var tries = 0
    private var retrying: Task<Void, Never>?
    private var leaving: Task<Void, Never>?
    private var fading: Task<Void, Never>?
    private var activity: NSObjectProtocol?
    private var watching: AnyCancellable?
    private var icon: Data?

    /// How many links one phone sees, and how many one message may hold.
    private static let shown = 8
    private static let most = 20

    /// Called once by the app model. Saved downloads are noted here, because they leave the queue.
    func attach(_ model: AppModel) {
        self.model = model
        watching = model.history.$items.sink { [weak self] saved in self?.settle(saved) }
    }

    // MARK: On and off

    /// What a phone has to open, by number or by name.
    func address(byName: Bool) -> String? {
        guard let port, let host = byName ? name : number else { return nil }
        return "http://\(host):\(port)/\(secret)/"
    }

    var address: String? { address(byName: usesName) ?? address(byName: !usesName) }

    func startIfWanted() { if UserDefaults.standard.bool(forKey: Pref.phone) { start() } }

    func turnOn() {
        UserDefaults.standard.set(true, forKey: Pref.phone)
        start()
    }

    func turnOff() {
        UserDefaults.standard.set(false, forKey: Pref.phone)
        isOn = false
        isBlocked = false
        isVisited = false
        port = nil
        retrying?.cancel()
        leaving?.cancel()
        server?.stop()
        server = nil
        monitor?.cancel()
        monitor = nil
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
    }

    private func start() {
        guard !isOn else { return }
        isOn = true
        isBlocked = false
        tries = 0
        usesName = UserDefaults.standard.bool(forKey: Pref.phoneByName)
        secret = UserDefaults.standard.string(forKey: Pref.phoneSecret) ?? ""
        if secret.count < PhoneSecret.length { keep(PhoneSecret.make()) }

        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor [weak self] in self?.moved(to: path) }
        }
        monitor.start(queue: DispatchQueue(label: "Encore.PhoneNetwork"))
        self.monitor = monitor
        look()
        // A napping app would answer the phone late or not at all. The Mac itself may still sleep.
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Listening for links from your phone")
        let last = UserDefaults.standard.integer(forKey: Pref.phonePort)
        listen(on: (1024...65_535).contains(last) ? UInt16(last) : nil)
    }

    private func listen(on port: UInt16?) {
        server?.stop()
        let server = PhoneServer(secret: secret, names: names) { [weak self] news in
            Task { @MainActor [weak self] in self?.heard(news, wanting: port) }
        } answer: { [weak self] request in
            await self?.answer(request) ?? .nothing
        }
        self.server = server
        server.start(on: port)
    }

    private func heard(_ news: PhoneServer.News, wanting wanted: UInt16?) {
        guard isOn else { return }
        switch news {
        case .listening(let port):
            self.port = port
            isBlocked = false
            tries = 0
            UserDefaults.standard.set(Int(port), forKey: Pref.phonePort)
        case .waiting:
            port = nil
        case .failed(let isTaken):
            port = nil
            tries += 1
            guard tries <= 6 else {
                isBlocked = true
                return
            }
            // The usual port may only be busy because the last Encore is still closing. After a few
            // tries any other one will do, and phones need the new code.
            let next = isTaken && tries > 3 ? nil : wanted
            retrying = Task { [weak self] in
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self, self.isOn else { return }
                self.listen(on: next)
            }
        }
    }

    func tryAgain() {
        guard isOn else { return turnOn() }
        isBlocked = false
        tries = 0
        look()
        listen(on: nil)
    }

    // MARK: The address

    private var numbers: [String] = []
    /// Everything a phone may call this Mac.
    private var names: Set<String> { Set((numbers + [name, "localhost", "127.0.0.1"].compactMap { $0 }).map { $0.lowercased() }) }

    private func moved(to path: NWPath) {
        guard isOn else { return }
        self.path = path
        look()
    }

    /// Reads this Mac's addresses again. They change with the network.
    func look() {
        guard monitor != nil else { return }
        let interfaces = PhoneNetwork.interfaces(on: path)
        numbers = interfaces.map(\.address)
        let best = PhoneNetwork.best(interfaces), local = PhoneNetwork.localName
        if number != best { number = best }
        if name != local { name = local }
        server?.update(secret: secret, names: names)
    }

    func use(name wanted: Bool) {
        usesName = wanted
        UserDefaults.standard.set(wanted, forKey: Pref.phoneByName)
    }

    /// Locks out every phone that used the old code.
    func makeNewCode() {
        keep(PhoneSecret.make())
        items = []
        instagramNumber = 0
        isVisited = false
        server?.update(secret: secret, names: names)
    }

    private func keep(_ secret: String) {
        objectWillChange.send()
        self.secret = secret
        UserDefaults.standard.set(secret, forKey: Pref.phoneSecret)
    }

    /// For previews, pictures and tests.
    func pretend(number: String, name: String, port: UInt16, secret: String, mac: String? = nil, items: [Item] = []) {
        isOn = true
        self.mac = mac
        self.items = items
        self.number = number
        self.name = name
        self.port = port
        self.secret = secret
    }

    // MARK: Answering

    /// The path has already lost the secret here, so the page itself is "".
    func answer(_ request: PhoneRequest) async -> PhoneResponse {
        let base = "/\(secret)/", path = request.path
        switch path {
        case "", "app.webmanifest", "icon.png", "status":
            guard request.method == "GET" else { return Self.notAllowed }
        case "send", "again", "video", "audio":
            guard request.method == "POST" else { return Self.notAllowed }
        default:
            guard path.hasPrefix("art/") else { return .nothing }
            guard request.method == "GET" else { return Self.notAllowed }
            guard let id = UUID(uuidString: String(path.dropFirst(4))), let picture = items.first(where: { $0.id == id })?.picture else { return .nothing }
            return PhoneResponse(status: 200, type: "image/jpeg", body: picture)
        }
        visited()
        switch path {
        case "":
            let nonce = PhoneSecret.make()
            let page = PhonePage.html(base: base, mac: mac ?? PhoneNetwork.computerName ?? "your Mac", other: address(byName: true), nonce: nonce)
            return PhoneResponse(status: 200, type: "text/html; charset=utf-8", body: Data(page.utf8), policy: PhonePage.policy(nonce: nonce))
        case "app.webmanifest":
            var response = PhoneResponse.json(PhonePage.manifest(base: base))
            response.type = "application/manifest+json"
            return response
        case "icon.png":
            if icon == nil { icon = PhonePage.icon() }
            return icon.map { PhoneResponse(status: 200, type: "image/png", body: $0) } ?? .nothing
        case "status":
            return .json(status)
        case "send", "again":
            guard Self.isFromPage(request) else { return .json(["message": "This has to come from Encore's own page."], status: 403) }
            guard let question = try? JSON(data: request.body) else { return .json(["message": "Encore couldn't read that."], status: 422) }
            if path == "again" { return again(question["id"].string.flatMap(UUID.init(uuidString:))) }
            let kind = question["kind"].string
            let result = take(question["text"].string ?? "", asAudio: kind == "audio" ? true : (kind == "video" ? false : nil))
            var reply = result.isFine ? status : [:]
            reply["message"] = result.message
            return .json(reply, status: result.isFine ? 200 : 422)
        default:
            // Shortcuts on an iPhone sends the link as it is. A web page can't pass for it, because
            // browsers always say which page a request like this comes from.
            guard request.headers["origin"] == nil, request.headers["sec-fetch-site"] == nil else {
                return .text("This address is for the Shortcuts app.", status: 403)
            }
            let result = take(Self.text(in: request), asAudio: path == "audio")
            return .text(result.message, status: result.isFine ? 200 : 422)
        }
    }

    private static let notAllowed = PhoneResponse.text("", status: 405)

    /// Another website can't add its own header or send JSON here without asking first, and nobody
    /// answers when it asks.
    static func isFromPage(_ request: PhoneRequest) -> Bool {
        guard request.headers["x-encore"] == "1", request.headers["content-type"]?.lowercased().hasPrefix("application/json") == true else { return false }
        if let site = request.headers["sec-fetch-site"], site != "same-origin" { return false }
        // Some browsers leave the page's own address out, or call it null.
        guard let origin = request.headers["origin"]?.lowercased(), origin != "null" else { return true }
        return origin == "http://\(request.headers["host"]?.lowercased() ?? "")"
    }

    /// The link from a shortcut, sent as a JSON field, as a form or as plain text.
    static func text(in request: PhoneRequest) -> String {
        let type = request.headers["content-type"]?.lowercased() ?? "", plain = String(decoding: request.body, as: UTF8.self)
        if type.hasPrefix("application/json"), let json = try? JSON(data: request.body) {
            return ["link", "url", "text"].compactMap { json[$0].string }.first ?? json.string ?? ""
        }
        if type.hasPrefix("application/x-www-form-urlencoded"), let field = plain.components(separatedBy: "&").first(where: { $0.hasPrefix("link=") }) {
            return field.dropFirst(5).replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? ""
        }
        return plain
    }

    private func visited() {
        if !isVisited { isVisited = true }
        leaving?.cancel()
        // An open page asks for news every few seconds.
        leaving = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled else { return }
            self?.isVisited = false
        }
    }

    // MARK: Status

    var status: [String: Any] {
        // A single message can contain more pickers than the usual eight recent links.
        let recent = items.prefix(Self.most).enumerated().compactMap { index, item in
            index < Self.shown || item.canReopen ? describe(item) : nil
        }
        return ["items": recent]
    }

    private func describe(_ item: Item) -> [String: Any] {
        var state = "reading", line = "Reading the link", percent = 0.0, again = false
        switch item.stage {
        case .reading: break
        case .opened:
            (state, line, percent) = ("opened", "Open on your Mac. Pick what to save there.", 1)
            if item.canReopen {
                line = "Pick what to save on your Mac."
                again = true
            }
        case .saved(let text): (state, line, percent) = ("saved", text, 1)
        case .failed(let problem): (state, line, again) = ("failed", problem.message, problem.canRetry)
        case .queued(let id):
            guard let download = model?.queue.items.first(where: { $0.id == id }) else {
                (state, line) = ("removed", "Taken off the list on your Mac")
                break
            }
            (line, percent) = (download.status, download.fraction)
            switch download.phase {
            case .waiting: state = "waiting"
            case .finding, .starting: state = "reading"
            case .downloading: state = "working"
            case .finishing: state = "finishing"
            case .paused: state = "paused"
            case .done: state = "saved"
            case .failed(let problem): (state, again) = ("failed", problem.canRetry)
            }
        }
        var result: [String: Any] = ["id": item.id.uuidString, "title": item.title, "note": item.note, "state": state, "line": line,
                                     "percent": Int((min(1, max(0, percent)) * 100).rounded(.down)), "again": again]
        if item.picture != nil { result["art"] = "art/\(item.id.uuidString)" }
        return result
    }

    /// Finished downloads move from the queue to the history. The phone keeps showing them as saved.
    private func settle(_ saved: [HistoryItem]) {
        for index in items.indices {
            guard case .queued(let id) = items[index].stage, let entry = saved.first(where: { $0.id == id }) else { continue }
            items[index].stage = .saved("Saved, \(Wording.bytes(entry.bytes))")
        }
    }

    // MARK: Taking links

    func take(_ text: String, asAudio: Bool?) -> (isFine: Bool, message: String) {
        let links = LinkParser.all(in: text, forDownload: true)
        guard !links.isEmpty else {
            return (false, text.isEmpty ? "Paste a link first." : "That doesn't look like a link. Copy the address from YouTube, Instagram or Spotify and try again.")
        }
        guard links.count <= Self.most else { return (false, "That's a lot at once. Send up to \(Self.most) links.") }
        guard let model, model.tools.isReady || model.tools.phase == .installing else {
            self.model?.showSetup = true
            return (false, "Encore isn't set up yet. Open it on your Mac and finish there.")
        }
        guard items.filter({ $0.stage == .reading }).count + links.count <= Self.most * 2 else {
            return (false, "Your Mac is still reading the last ones. Try again in a minute.")
        }
        for link in links {
            var item = Item(link: link, asAudio: asAudio, title: link.shortName)
            if link.isInstagram {
                instagramNumber += 1
                item.title += " \(instagramNumber)"
            }
            items.insert(item, at: 0)
            begin(item)
        }
        if items.count > 60 { items.removeLast(items.count - 60) }
        if links.count == 1, Self.isList(links[0]) { return (true, "Opening on your Mac, so you can pick what to save.") }
        return (true, links.count == 1 ? "Sent to your Mac." : "Sent \(links.count) links to your Mac.")
    }

    private func again(_ id: UUID?) -> PhoneResponse {
        guard let id, let index = items.firstIndex(where: { $0.id == id }) else { return .json(status) }
        switch items[index].stage {
        case .opened where items[index].canReopen:
            // Reopening must never auto-save, even if the post now contains only one video.
            let item = items[index]
            openOnMac(item.link, item)
        case .failed:
            items[index].stage = .reading
            begin(items[index])
        case .queued(let id):
            if let download = model?.queue.items.first(where: { $0.id == id }) { model?.queue.retry(download) }
        default: break
        }
        return .json(status)
    }

    /// Albums, playlists and channels hold too much to save without asking.
    private static func isList(_ link: Link) -> Bool {
        switch link {
        case .playlist, .channel, .spotify(.album, _), .spotify(.playlist, _), .spotify(.artist, _): return true
        default: return false
        }
    }

    private func begin(_ item: Item) {
        Task { [weak self] in await self?.fetch(item) }
    }

    private func change(_ id: UUID, _ edit: (inout Item) -> Void) {
        if let index = items.firstIndex(where: { $0.id == id }) { edit(&items[index]) }
    }

    private func fetch(_ item: Item) async {
        guard let model else { return }
        let link = item.link
        do {
            if Self.isList(link) {
                openOnMac(link, item)
            } else if link.isSpotify {
                let collection = try await SpotifyClient().collection(link)
                guard collection.kind == .track, let request = UsualChoice.requests(for: collection).first else {
                    return openOnMac(.spotify(collection.kind, collection.id), item)
                }
                hand(request, item)
            } else {
                peek(link, item)
                let reader = Reader(tools: try await model.tools.ready(), settings: Pref.engineSettings())
                let result = try await Self.patiently { try await reader.readForDownload(link) }
                guard !link.isInstagram || reader.settings.instagramCookies == Pref.engineSettings().instagramCookies else {
                    throw Problem(.signInChanged, site: .instagram)
                }
                switch result {
                case .media(let media):
                    let asAudio = item.asAudio ?? UsualChoice.wantsAudio(link)
                    guard !asAudio || !media.isSilent else { throw Problem(.silent) }
                    hand(UsualChoice.request(for: media, asAudio: asAudio), item)
                case .playlist(let post) where link.isInstagram: openOnMac(link, item, post: post)
                case .playlist: openOnMac(link, item)
                }
            }
        } catch {
            let problem = Problem.wrap(error)
            change(item.id) { $0.stage = .failed(problem) }
        }
    }

    private static func patiently(_ work: @escaping @Sendable () async throws -> ProbeResult) async throws -> ProbeResult {
        try await withThrowingTaskGroup(of: ProbeResult.self) { group in
            group.addTask { try await work() }
            group.addTask {
                try await Task.sleep(for: .seconds(90))
                throw Problem(.noAnswer, details: "No answer after 90 seconds.")
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else { throw CancellationError() }
            return first
        }
    }

    /// Picture and title come back in a moment, long before yt-dlp has read everything.
    private func peek(_ link: Link, _ item: Item) {
        guard case .video(let id, _, _) = link else { return }
        paint(item.id, from: YouTubeArtwork.standard(id))
        Task { [weak self] in
            guard let quick = await Reader.quickLook(link) else { return }
            self?.change(item.id) { found in
                guard found.stage == .reading else { return }
                found.title = quick.title
                found.note = quick.channel
            }
        }
    }

    private func paint(_ id: UUID, from address: URL?) {
        guard let address else { return }
        Task { [weak self] in
            guard let image = await ArtworkCache.shared.image(address), let small = PhonePage.thumbnail(image) else { return }
            self?.change(id) { $0.picture = small }
        }
    }

    /// Gives a download to the queue, unless this Mac has the same one already.
    func hand(_ request: DownloadRequest, _ item: Item) {
        guard let model, items.contains(where: { $0.id == item.id }) else { return }
        change(item.id) { found in
            found.title = request.title
            found.note = [request.subtitle, request.summary].filter { !$0.isEmpty }.joined(separator: ", ")
        }
        paint(item.id, from: request.artwork)
        if let earlier = model.earlierDownload(of: request) {
            change(item.id) { $0.stage = .saved("Already on your Mac, \(Wording.bytes(earlier.bytes))") }
            return
        }
        if let same = model.queue.items.first(where: { $0.request.page == request.page && $0.request.summary == request.summary && $0.phase != .done }) {
            change(item.id) { $0.stage = .queued(same.id) }
            return
        }
        change(item.id) { $0.stage = .queued(request.id) }
        model.queue.add([request])
        model.show(Toast(text: "From your phone: \(request.title)", symbol: "iphone"))
        announce(request.title)
    }

    private func announce(_ title: String) {
        arrival = title
        fading?.cancel()
        fading = Task { [weak self] in
            try? await Task.sleep(for: .seconds(7))
            guard !Task.isCancelled else { return }
            self?.arrival = nil
        }
    }

    private func openOnMac(_ link: Link, _ item: Item, post: PlaylistInfo? = nil) {
        guard let model, items.contains(where: { $0.id == item.id }) else { return }
        let asAudio = item.asAudio ?? UsualChoice.wantsAudio(link)
        change(item.id) { found in
            if let post {
                // Keep the canonical link and mode, never the signed media URLs or private caption.
                found.link = Link(page: post.page)
                found.asAudio = asAudio
                found.note = asAudio ? "Only the sound" : "Video"
            } else if !link.isInstagram {
                found.title = link.shortName
            }
            found.stage = .opened
        }
        // The sheet with the code would hide what there is to pick from.
        model.showPhone = false
        AppDelegate.shared?.showMain()
        // Someone may be watching a film on the stage. The list waits behind it.
        if link.isInstagram {
            model.section = .instagram
            if let post {
                model.instagram.open(post, forSound: asAudio)
            } else if model.instagram.list?.page == link.url {
                model.instagram.wantsSound = asAudio
            } else {
                model.instagram.open(link, forSound: asAudio)
            }
        } else {
            model.open(text: link.url.absoluteString, interrupting: false)
        }
        let title = link.isInstagram ? item.title : link.shortName
        model.show(Toast(text: "From your phone: \(title)", symbol: "iphone"))
    }
}
