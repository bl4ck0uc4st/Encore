import AppKit
import Foundation

/// A version such as 1.2 or 1.10.3.
struct AppVersion: Comparable, Hashable, CustomStringConvertible {
    private let parts: [Int]

    init?(_ text: String) {
        let plain = text.trimmingCharacters(in: .whitespaces)
        let numbers = (plain.hasPrefix("v") ? String(plain.dropFirst()) : plain).split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard (1...4).contains(numbers.count), numbers.allSatisfy({ ($0 ?? -1) >= 0 }) else { return nil }
        var parts = numbers.compactMap { $0 }
        // 1.1 and 1.1.0 are the same.
        while parts.count > 2, parts.last == 0 { parts.removeLast() }
        if parts.count == 1 { parts.append(0) }
        self.parts = parts
    }

    var description: String { parts.map(String.init).joined(separator: ".") }

    static func < (left: AppVersion, right: AppVersion) -> Bool { left.parts.lexicographicallyPrecedes(right.parts) }
}

/// One published version of Encore.
struct AppRelease: Equatable, Sendable {
    /// One thing that's new: a few words, and more about it.
    struct Note: Hashable, Sendable {
        var title: String
        var text = ""
    }

    static let repository = "bl4ck0uc4st/Encore"

    /// As GitHub knows it, for example v1.2.0.
    var tag: String
    var notes: [Note] = []
    var bytes: Int64?

    var version: AppVersion? { AppVersion(tag) }
    var name: String { version?.description ?? tag }
    var page: URL { URL(string: "https://github.com/\(Self.repository)/releases/tag/\(tag)") ?? AppInfo.repository }

    /// Only ever from this project's own releases, whatever an answer says.
    func file(_ name: String) -> URL { URL(string: "https://github.com/\(Self.repository)/releases/download/\(tag)/\(name)") ?? AppInfo.repository }

    static func newest() async throws -> AppRelease {
        #if DEBUG
        // A folder that stands in for GitHub, to try a whole update without publishing anything.
        if let folder = pretendGitHub, let release = read(try Data(contentsOf: folder.appending(path: "release.json"))) { return release }
        #endif
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        if let (data, response) = try? await Web.data(request), response.statusCode == 200, let release = read(data) { return release }
        // GitHub answers only so many questions an hour from one address. Where its newest page leads tells the version too.
        let release = AppRelease(tag: try await Web.latestTag(repository))
        guard release.version != nil else { throw Problem(.noAnswer, details: "GitHub's answer has no version in it.") }
        return release
    }

    #if DEBUG
    static let pretendGitHub = ProcessInfo.processInfo.environment["ENCORE_TEST_RELEASE"].map { URL(filePath: $0, directoryHint: .isDirectory) }
    #endif

    static func read(_ data: Data) -> AppRelease? {
        guard let json = try? JSON(data: data), let tag = json["tag_name"].string, AppVersion(tag) != nil,
              json["draft"].bool != true, json["prerelease"].bool != true else { return nil }
        let image = json["assets"].array.first { $0["name"].string == "Encore.dmg" }
        return AppRelease(tag: tag, notes: notes(in: json["body"].string ?? ""), bytes: image?["size"].number.map { Int64($0) })
    }

    /// The list in the release notes, without its formatting. "- **A new look** in light and dark"
    static func notes(in text: String) -> [Note] {
        text.split(whereSeparator: \.isNewline).compactMap { line in
            let line = line.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("- ") || line.hasPrefix("* ") else { return nil }
            let words = line.dropFirst(2).replacingOccurrences(of: #"\[([^\]]+)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
                .replacingOccurrences(of: "`", with: "")
            let pieces = words.components(separatedBy: "**")
            guard pieces.count >= 3, pieces[0].isEmpty else { return Note(title: words.replacingOccurrences(of: "**", with: "")) }
            let ends = CharacterSet(charactersIn: " .,:")
            let rest = pieces.dropFirst(2).joined().trimmingCharacters(in: ends.subtracting(CharacterSet(charactersIn: ".")).union(.whitespaces))
            let text = rest.hasPrefix(".") ? rest.dropFirst().trimmingCharacters(in: .whitespaces) : rest
            return Note(title: pieces[1].trimmingCharacters(in: ends), text: text.prefix(1).uppercased() + text.dropFirst())
        }
    }
}

/// Finds new versions of Encore on GitHub, fetches and checks them, and puts them in place of the running one.
@MainActor
final class Updater: ObservableObject {
    enum Phase: Equatable {
        case resting
        case looking
        /// This is the newest version.
        case newest
        /// There's a newer one, not fetched yet.
        case found
        case fetching(Double)
        /// Fetched, checked and waiting to be installed.
        case ready
        case installing
        case failed(Problem)
    }

    @Published private(set) var phase = Phase.resting
    @Published private(set) var release: AppRelease?

    /// Set while Encore quits only to come back as the new version.
    private(set) var isRestarting = false

    let current: AppVersion
    private let app: URL
    private let find: () async throws -> AppRelease
    private let fetchFile: (URL, URL, @escaping @Sendable (Int64) -> Void) async throws -> Void
    private var watching: Task<Void, Never>?
    private var working: Task<Void, Never>?

    /// Tests bring their own app, version and answers.
    init(app: URL = Bundle.main.bundleURL, current: AppVersion? = nil,
         find: @escaping () async throws -> AppRelease = { try await AppRelease.newest() },
         fetch: @escaping (URL, URL, @escaping @Sendable (Int64) -> Void) async throws -> Void = Updater.download) {
        self.app = app
        self.current = current ?? AppVersion(AppInfo.version) ?? AppVersion("1.0")!
        self.find = find
        fetchFile = fetch
    }

    private nonisolated static func download(_ address: URL, _ place: URL, _ progress: @escaping @Sendable (Int64) -> Void) async throws {
        #if DEBUG
        if let folder = AppRelease.pretendGitHub { return try FileManager.default.copyItem(at: folder.appending(path: address.lastPathComponent), to: place) }
        #endif
        try await FileDownload.fetch(address, to: place, progress: progress)
    }

    var isAutomatic: Bool { UserDefaults.standard.bool(forKey: Pref.autoUpdate) }
    /// Something to install, whether it's here already or not.
    var hasNews: Bool {
        switch phase {
        case .found, .fetching, .ready, .installing: return true
        case .failed: return release != nil
        default: return false
        }
    }
    var lastLook: Date? { UserDefaults.standard.object(forKey: Pref.lastUpdateCheck) as? Date }

    // MARK: Looking

    /// Looks shortly after Encore starts, and every few hours while it's open.
    func watch() {
        guard watching == nil, app.pathExtension == "app" else { return }
        try? FileManager.default.removeItem(at: Self.folder)
        watching = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            // Someone who starts Encore over and over doesn't need a new answer each time.
            var pause = 1800.0
            while !Task.isCancelled {
                guard let self else { return }
                if abs(Date().timeIntervalSince(self.lastLook ?? .distantPast)) > pause, !self.hasNews { await self.look(quietly: true) }
                pause = 6 * 3600
                try? await Task.sleep(for: .seconds(1800))
            }
        }
    }

    /// Asks GitHub for the newest version. Quiet checks keep trouble to themselves.
    func look(quietly: Bool = false) async {
        switch phase {
        case .looking, .fetching, .installing: return
        case .ready where quietly: return
        default: break
        }
        let before = phase
        phase = .looking
        do {
            let newest = try await find()
            UserDefaults.standard.set(Date(), forKey: Pref.lastUpdateCheck)
            guard let version = newest.version, version > current else {
                release = nil
                phase = .newest
                return
            }
            // It may be the one that's here already.
            if before == .ready, release?.tag == newest.tag {
                phase = .ready
                return
            }
            release = newest
            phase = .found
            if isAutomatic, obstacle == nil { fetch() }
        } catch {
            phase = quietly ? before : .failed(Problem.wrap(error))
        }
    }

    // MARK: Fetching

    /// Why Encore can't replace itself where it is, if it can't.
    var obstacle: String? {
        let place = app.deletingLastPathComponent().path
        if app.pathExtension != "app" { return "This copy of Encore isn't an installed app." }
        if app.path.contains("/AppTranslocation/") || (try? app.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly) == true {
            return "Drag Encore to your Applications folder and open it there first."
        }
        guard FileManager.default.isWritableFile(atPath: place), FileManager.default.isWritableFile(atPath: app.path) else {
            return "This account isn't allowed to change \(FileManager.default.displayName(atPath: place)). Download the new version from GitHub instead."
        }
        return nil
    }

    func fetch() {
        guard let release, working == nil, phase != .ready else { return }
        phase = .fetching(0)
        working = Task { [weak self] in
            await self?.bring(release)
            self?.working = nil
        }
    }

    /// Waits until a running fetch is over. For tests, and for the button that does everything at once.
    func finishFetching() async { await working?.value }

    private func bring(_ release: AppRelease) async {
        let manager = FileManager.default, folder = Self.folder
        do {
            try? manager.removeItem(at: folder)
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            let image = folder.appending(path: "Encore.dmg"), sum = folder.appending(path: "Encore.dmg.sha256")
            let meter = Throttle(every: 0.1), whole = Double(max(1, release.bytes ?? 6_500_000))
            try await fetchFile(release.file("Encore.dmg.sha256"), sum) { _ in }
            try await fetchFile(release.file("Encore.dmg"), image) { bytes in
                guard meter.isDue() else { return }
                Task { @MainActor in if case .fetching = self.phase { self.phase = .fetching(min(0.98, Double(bytes) / whole)) } }
            }
            guard let wanted = HelperCatalog.checksum(for: "Encore.dmg", in: try String(contentsOf: sum, encoding: .utf8)),
                  try Web.sha256(of: image) == wanted else {
                throw Problem(.unknown, details: "The new version didn't match its published checksum, so Encore threw it away.")
            }
            try await Self.unpack(image, expecting: release, to: folder)
            try? manager.removeItem(at: image)
            phase = .ready
        } catch {
            try? manager.removeItem(at: folder)
            let problem = Problem.wrap(error)
            phase = problem.kind == .cancelled ? .found : .failed(problem)
        }
    }

    // MARK: Installing

    /// Fetches the new version if that's still to do, puts it in place and opens it.
    func install(before quit: @MainActor () async -> Void) async {
        if phase != .ready {
            fetch()
            await finishFetching()
        }
        guard phase == .ready else { return }
        phase = .installing
        await quit()
        do {
            try replace()
            isRestarting = true
            Self.reopen(app)
            NSApp.quitForSure()
        } catch {
            phase = .failed(Problem.wrap(error))
        }
    }

    /// Called while Encore quits: a version that's ready goes in now, so it's there next time.
    func installWhileQuitting() {
        guard phase == .ready, isAutomatic, !isRestarting else { return }
        try? replace()
    }

    /// Swaps the app for the new one in a single step. The running program isn't disturbed by that.
    func replace() throws {
        if let obstacle { throw Problem(.folder, details: obstacle) }
        let manager = FileManager.default, staged = Self.folder.appending(path: "Encore.app")
        do {
            // The last step has to happen on the disk the app is on.
            let nearby = try manager.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
            defer { try? manager.removeItem(at: nearby) }
            let fresh = nearby.appending(path: app.lastPathComponent)
            try manager.copyItem(at: staged, to: fresh)
            do {
                _ = try manager.replaceItemAt(app, withItemAt: fresh, backupItemName: nil, options: .usingNewMetadataOnly)
            } catch {
                // Some disks can't swap two folders. Then the old one steps aside, and comes back if anything fails.
                let old = nearby.appending(path: "Before.app")
                try manager.moveItem(at: app, to: old)
                do { try manager.moveItem(at: fresh, to: app) } catch {
                    try? manager.moveItem(at: old, to: app)
                    throw error
                }
            }
        } catch {
            throw Problem(.folder, details: "macOS didn't let Encore replace itself. Allow it in System Settings under Privacy & Security, App Management, then try again. Or get the new version from GitHub and drag it to Applications.")
        }
        // Finder and the Dock look at the date before they look at the icon.
        try? manager.setAttributes([.modificationDate: Date()], ofItemAtPath: app.path)
        LSRegisterURL(app as CFURL, true)
        try? manager.removeItem(at: Self.folder)
    }

    private static func reopen(_ app: URL) {
        let helper = Process()
        helper.executableURL = URL(filePath: "/bin/sh")
        helper.arguments = ["-c", "n=0; while /bin/kill -0 \"$1\" 2>/dev/null && [ $n -lt 300 ]; do /bin/sleep 0.2; n=$((n+1)); done; /usr/bin/open \"$2\"",
                            "encore-reopen", String(ProcessInfo.processInfo.processIdentifier), app.path]
        try? helper.run()
    }

    // MARK: Checking

    private static var folder: URL { Places.support.appending(path: "Update", directoryHint: .isDirectory) }
    private nonisolated static let system = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": NSHomeDirectory()]

    /// Opens the disk image out of sight, makes sure it holds this app in that version, and copies it out.
    nonisolated static func unpack(_ image: URL, expecting release: AppRelease, to folder: URL) async throws {
        let manager = FileManager.default
        let mount = folder.appending(path: "image", directoryHint: .isDirectory), copy = folder.appending(path: "Encore.app")
        try manager.createDirectory(at: mount, withIntermediateDirectories: true)
        let opened = try await HelperProcess.capture(URL(filePath: "/usr/bin/hdiutil"),
                                                     ["attach", image.path, "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount.path], environment: system)
        guard opened.exit.isSuccess else { throw Problem(.unknown, details: "The new version's disk image doesn't open.") }
        func close() async {
            for force in [[], ["-force"]] {
                if let closed = try? await HelperProcess.capture(URL(filePath: "/usr/bin/hdiutil"), ["detach", mount.path] + force, environment: system),
                   closed.exit.isSuccess { return }
            }
        }
        do {
            let inside = mount.appending(path: "Encore.app")
            guard let facts = NSDictionary(contentsOf: inside.appending(path: "Contents/Info.plist")),
                  facts["CFBundleIdentifier"] as? String == Places.bundleID, let version = facts["CFBundleShortVersionString"] as? String,
                  AppVersion(version) == release.version else {
                throw Problem(.unknown, details: "The download doesn't hold Encore \(release.name).")
            }
            if let needed = facts["LSMinimumSystemVersion"] as? String {
                let mine = ProcessInfo.processInfo.operatingSystemVersion
                if let needed = AppVersion(needed), let mine = AppVersion("\(mine.majorVersion).\(mine.minorVersion).\(mine.patchVersion)"), mine < needed {
                    throw Problem(.unknown, details: "Encore \(release.name) needs macOS \(needed).")
                }
            }
            for (program, words) in [("/usr/bin/ditto", ["--noqtn", inside.path, copy.path]), ("/usr/bin/codesign", ["--verify", "--deep", "--strict", copy.path])] {
                let done = try await HelperProcess.capture(URL(filePath: program), words, environment: system)
                guard done.exit.isSuccess else { throw Problem(.unknown, details: "The new version is damaged. \(done.errors.suffix(2).joined(separator: " "))") }
            }
        } catch {
            await close()
            throw error
        }
        await close()
    }

    // MARK: Pictures

    /// For previews and screenshots.
    func pretend(_ phase: Phase, _ release: AppRelease? = nil) {
        self.phase = phase
        self.release = release
    }
}
