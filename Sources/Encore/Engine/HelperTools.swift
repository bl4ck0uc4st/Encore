import Darwin
import Foundation

/// The free programs that do the heavy lifting. Encore downloads them into its own folder.
enum HelperKind: String, CaseIterable, Identifiable, Codable {
    case ytdlp, ffmpeg, deno

    var id: String { rawValue }

    var name: String {
        switch self {
        case .ytdlp: return "yt-dlp"
        case .ffmpeg: return "FFmpeg"
        case .deno: return "Deno"
        }
    }

    var purpose: String {
        switch self {
        case .ytdlp: return "Reads links and downloads"
        case .ffmpeg: return "Joins picture and sound"
        case .deno: return "Runs YouTube's checks"
        }
    }
}

struct HelperRelease: Sendable {
    enum Archive: Sendable { case zip, tarXZ }

    var kind: HelperKind
    var version: String
    var url: URL
    var sha256: String
    var bytes: Int64
    var archive: Archive

    var folder: String { "\(kind.rawValue)-\(version)" }
}

/// Where each program comes from. FFmpeg and Deno are pinned to versions checked with this app.
/// yt-dlp always follows its newest release, because YouTube changes often.
enum HelperCatalog {
    static let isAppleSilicon: Bool = {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname("hw.optional.arm64", &value, &size, nil, 0) == 0 && value == 1
    }()

    static var ffmpeg: HelperRelease {
        let base = "https://github.com/jellyfin/jellyfin-ffmpeg/releases/download/v8.1.3-2/jellyfin-ffmpeg_8.1.3-2_portable_"
        return isAppleSilicon
            ? HelperRelease(kind: .ffmpeg, version: "8.1.3-2", url: URL(string: base + "macarm64-gpl.tar.xz")!,
                            sha256: "d898cc819e7c4e9219d6410ddbdaada0838f14bec6ff89e283639915394cb43f", bytes: 32_904_768, archive: .tarXZ)
            : HelperRelease(kind: .ffmpeg, version: "8.1.3-2", url: URL(string: base + "mac64-gpl.tar.xz")!,
                            sha256: "d394180f1155f84857544a48a99869f5741ccc50c5a1f73d2797429a2b326448", bytes: 38_099_916, archive: .tarXZ)
    }

    static var deno: HelperRelease {
        let base = "https://github.com/denoland/deno/releases/download/v2.9.9/deno-"
        return isAppleSilicon
            ? HelperRelease(kind: .deno, version: "2.9.9", url: URL(string: base + "aarch64-apple-darwin.zip")!,
                            sha256: "09a92f9c78ae8f6215631156dd5585f038aa81f9e20d185d6f8a7dcfe925e17f", bytes: 39_730_351, archive: .zip)
            : HelperRelease(kind: .deno, version: "2.9.9", url: URL(string: base + "x86_64-apple-darwin.zip")!,
                            sha256: "a9b39ef1fb1839eb3a5c37573f3967ce43be4ea0cc0592cacec7a924b2f9e6cb", bytes: 44_261_942, archive: .zip)
    }

    static let ytdlpBytes: Int64 = 55_660_414

    static func newestYTDLP(nightly: Bool) async throws -> HelperRelease {
        let repository = nightly ? "yt-dlp/yt-dlp-nightly-builds" : "yt-dlp/yt-dlp"
        let tag = try await Web.latestTag(repository)
        let base = "https://github.com/\(repository)/releases/download/\(tag)/"
        let sums = String(decoding: try await Web.get(URL(string: base + "SHA2-256SUMS")!), as: UTF8.self)
        guard let sum = checksum(for: "yt-dlp_macos.zip", in: sums) else {
            throw Problem(.toolMissing, details: "The newest yt-dlp has no checksum for macOS.")
        }
        return HelperRelease(kind: .ytdlp, version: tag, url: URL(string: base + "yt-dlp_macos.zip")!,
                             sha256: sum, bytes: ytdlpBytes, archive: .zip)
    }

    /// yt-dlp's versions are dates, such as 2026.12.12 or 2026.12.18.232715 for a nightly build.
    static func isNewer(_ version: String, than other: String?) -> Bool {
        guard let other else { return true }
        return version.compare(other, options: .numeric) == .orderedDescending
    }

    static func checksum(for file: String, in list: String) -> String? {
        for line in list.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: " ", omittingEmptySubsequences: true)
            if parts.count == 2, parts[1] == file, parts[0].count == 64 { return parts[0].lowercased() }
        }
        return nil
    }
}

@MainActor
final class HelperTools: ObservableObject {
    enum Phase: Equatable {
        case checking, missing, installing, ready
        case failed(Problem)
    }

    struct Row: Equatable {
        var received: Int64 = 0
        var total: Int64
        var isDone = false
        var status = ""
    }

    @Published private(set) var phase = Phase.checking
    @Published private(set) var rows: [HelperKind: Row] = [:]
    @Published private(set) var versions: [HelperKind: String] = [:]
    @Published private(set) var isUpdating = false
    @Published private(set) var updateNote: String?

    private(set) var paths: ToolPaths?
    private var changedAt: Date?
    private var installing: Task<ToolPaths, Error>?
    private var updating: Task<Bool, Error>?

    var isReady: Bool { paths != nil }

    var received: Int64 { rows.values.reduce(0) { $0 + min($1.received, $1.total) } }
    var total: Int64 { max(1, rows.values.reduce(0) { $0 + $1.total }) }

    static var expectedBytes: Int64 { HelperCatalog.ffmpeg.bytes + HelperCatalog.deno.bytes + HelperCatalog.ytdlpBytes }
    var bytesToInstall: Int64 {
        rows.isEmpty ? Self.expectedBytes : rows.values.filter { !$0.isDone }.reduce(0) { $0 + $1.total }
    }

    private func prepareRows(_ record: [String: String]) {
        let sizes: [HelperKind: Int64] = [.ytdlp: HelperCatalog.ytdlpBytes, .ffmpeg: HelperCatalog.ffmpeg.bytes, .deno: HelperCatalog.deno.bytes]
        rows = sizes.reduce(into: [:]) { result, item in
            let present = record[item.key.rawValue].map { Self.isComplete(item.key, folder: $0) } ?? false
            // A tool that already works doesn't count toward the next download.
            result[item.key] = Row(total: present ? 0 : item.value, isDone: present)
        }
    }

    /// Looks for tools from an earlier run.
    func check() {
        guard installing == nil else { return }
        let record = Self.record()
        versions = record.reduce(into: [:]) { result, item in
            if let kind = HelperKind(rawValue: item.key) { result[kind] = String(item.value.dropFirst(kind.rawValue.count + 1)) }
        }
        if let found = Self.locate(record) {
            paths = found
            phase = .ready
        } else {
            paths = nil
            prepareRows(record)
            phase = .missing
        }
    }

    /// For previews and isolated tests.
    func pretend(_ phase: Phase, rows: [HelperKind: Row], versions: [HelperKind: String], paths: ToolPaths? = nil) {
        self.phase = phase
        self.rows = rows
        self.versions = versions
        self.paths = paths
    }

    /// The tools, waiting for a running installation if there is one.
    func ready() async throws -> ToolPaths {
        if let paths { return paths }
        if let installing { return try await installing.value }
        throw Problem(.toolMissing)
    }

    func install(replacing: Bool = false) {
        guard installing == nil else { return }
        if replacing { paths = nil }
        prepareRows(replacing ? [:] : Self.record())
        let present = Set(rows.filter { $0.value.isDone }.keys)
        phase = .installing
        let nightly = UserDefaults.standard.bool(forKey: Pref.nightly)
        let task = Task { () throws -> ToolPaths in
            try await withThrowingTaskGroup(of: Void.self) { group in
                for kind in HelperKind.allCases where !present.contains(kind) {
                    group.addTask {
                        let release: HelperRelease
                        switch kind {
                        case .ytdlp: release = try await HelperCatalog.newestYTDLP(nightly: nightly)
                        case .ffmpeg: release = HelperCatalog.ffmpeg
                        case .deno: release = HelperCatalog.deno
                        }
                        try await self.install(release)
                    }
                }
                try await group.waitForAll()
            }
            guard let found = Self.locate(Self.record()) else { throw Problem(.toolMissing) }
            return found
        }
        installing = task
        Task {
            do {
                paths = try await task.value
                phase = .ready
            } catch {
                let problem = Problem.wrap(error)
                // A reinstall that didn't work out leaves the earlier tools in place.
                let record = Self.record()
                paths = Self.locate(record)
                prepareRows(record)
                phase = problem.kind == .cancelled ? (paths == nil ? .missing : .ready) : .failed(problem)
            }
            installing = nil
        }
    }

    func cancelInstall() { installing?.cancel() }

    private func install(_ release: HelperRelease) async throws {
        let kind = release.kind
        let meter = Throttle(every: 0.1)
        try await Self.fetch(release) { bytes in
            guard meter.isDue(finished: bytes >= release.bytes) else { return }
            Task { @MainActor in
                // These arrive in any order, and some after the tool is ready.
                guard let row = self.rows[kind], !row.isDone, bytes > row.received else { return }
                self.rows[kind]?.received = bytes
            }
        } unpacking: {
            Task { @MainActor in
                guard self.rows[kind]?.isDone == false else { return }
                self.rows[kind]?.received = release.bytes
                self.rows[kind]?.status = "Checking"
            }
        }
        Self.remember(release)
        versions[kind] = release.version
        rows[kind]?.received = rows[kind]?.total ?? 0
        rows[kind]?.isDone = true
        rows[kind]?.status = ""
    }

    // MARK: Updates

    /// Installs the newest yt-dlp if it's newer than the one in use. Returns whether anything changed.
    @discardableResult
    func update(nightly: Bool? = nil) async throws -> Bool {
        if let updating { return try await updating.value }
        let wantsNightly = nightly ?? UserDefaults.standard.bool(forKey: Pref.nightly)
        isUpdating = true
        updateNote = nil
        let current = versions[.ytdlp]
        let task = Task { () throws -> Bool in
            let release = try await HelperCatalog.newestYTDLP(nightly: wantsNightly)
            // A nightly build can be newer than the latest regular one. Going back would bring old problems back.
            guard HelperCatalog.isNewer(release.version, than: current) else { return false }
            try await Self.fetch(release, progress: { _ in }, unpacking: {})
            Self.remember(release)
            return true
        }
        updating = task
        defer {
            updating = nil
            isUpdating = false
        }
        let changed = try await task.value
        UserDefaults.standard.set(Date(), forKey: Pref.lastToolCheck)
        if changed {
            changedAt = Date()
            check()
        }
        updateNote = changed ? "Updated to \(versions[.ytdlp] ?? "the newest version")." : "You have the newest version."
        return changed
    }

    /// YouTube broke something: take the newest release, or the nightly build if that's already installed.
    /// When another download already brought newer tools since `start`, trying again is enough.
    func refreshAfterSiteChange(since start: Date) async -> Bool {
        if let changedAt, changedAt > start { return true }
        if (try? await update(nightly: false)) == true { return true }
        return (try? await update(nightly: true)) == true
    }

    func updateIfDue() {
        guard isReady, !isUpdating else { return }
        let last = UserDefaults.standard.object(forKey: Pref.lastToolCheck) as? Date ?? .distantPast
        guard Date().timeIntervalSince(last) > 20 * 3600 else { return }
        Task { try? await update() }
    }

    // MARK: Files

    private nonisolated static var recordFile: URL { Places.tools.appending(path: "installed.json") }
    private nonisolated static let recordLock = NSLock()

    nonisolated static func record() -> [String: String] {
        guard let data = try? Data(contentsOf: recordFile) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }

    private nonisolated static func remember(_ release: HelperRelease) {
        recordLock.lock()
        defer { recordLock.unlock() }
        var record = record()
        let previous = record[release.kind.rawValue]
        record[release.kind.rawValue] = release.folder
        if let data = try? JSONEncoder().encode(record) { try? data.write(to: recordFile, options: .atomic) }
        // A running download may still be using the previous version, so only older ones go.
        let keep = Set([release.folder, previous].compactMap { $0 })
        let items = (try? FileManager.default.contentsOfDirectory(at: Places.tools, includingPropertiesForKeys: nil)) ?? []
        for item in items where item.lastPathComponent.hasPrefix(release.kind.rawValue + "-") && !keep.contains(item.lastPathComponent) {
            try? FileManager.default.removeItem(at: item)
        }
    }

    private nonisolated static func programs(_ kind: HelperKind) -> [String] {
        switch kind {
        case .ytdlp: return ["yt-dlp_macos"]
        case .ffmpeg: return ["ffmpeg", "ffprobe"]
        case .deno: return ["deno"]
        }
    }

    private nonisolated static func isComplete(_ kind: HelperKind, folder: String) -> Bool {
        let base = Places.tools.appending(path: folder)
        return programs(kind).allSatisfy { FileManager.default.isExecutableFile(atPath: base.appending(path: $0).path) }
    }

    nonisolated static func locate(_ record: [String: String]) -> ToolPaths? {
        var folders: [HelperKind: URL] = [:]
        for kind in HelperKind.allCases {
            guard let folder = record[kind.rawValue], isComplete(kind, folder: folder) else { return nil }
            folders[kind] = Places.tools.appending(path: folder)
        }
        return ToolPaths(ytdlp: folders[.ytdlp]!.appending(path: "yt-dlp_macos"),
                         ffmpeg: folders[.ffmpeg]!.appending(path: "ffmpeg"),
                         ffprobe: folders[.ffmpeg]!.appending(path: "ffprobe"),
                         deno: folders[.deno]!.appending(path: "deno"),
                         cache: Places.caches)
    }

    /// Downloads, checks the fingerprint, unpacks, and makes sure the program starts.
    nonisolated static func fetch(_ release: HelperRelease, progress: @escaping @Sendable (Int64) -> Void,
                                  unpacking: @escaping @Sendable () -> Void) async throws {
        let manager = FileManager.default
        let work = Places.tools.appending(path: ".new-\(UUID().uuidString)", directoryHint: .isDirectory)
        let unpacked = work.appending(path: "files", directoryHint: .isDirectory)
        try manager.createDirectory(at: unpacked, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: work) }

        let archive = work.appending(path: "download")
        try await FileDownload.fetch(release.url, to: archive, progress: progress)
        unpacking()
        guard try Web.sha256(of: archive) == release.sha256 else {
            throw Problem(.toolMissing, details: "\(release.kind.name) didn't match its published checksum, so Encore threw it away.")
        }

        let system = ["PATH": "/usr/bin:/bin"]
        let result: (exit: HelperProcess.Exit, output: String, errors: [String])
        switch release.archive {
        case .zip:
            result = try await HelperProcess.capture(URL(filePath: "/usr/bin/ditto"), ["-x", "-k", archive.path, unpacked.path], environment: system)
        case .tarXZ:
            result = try await HelperProcess.capture(URL(filePath: "/usr/bin/tar"), ["-xf", archive.path, "-C", unpacked.path], environment: system)
        }
        guard result.exit.isSuccess else {
            throw Problem(.toolMissing, details: "\(release.kind.name) couldn't be unpacked. \(result.errors.joined(separator: " "))")
        }

        for name in programs(release.kind) {
            let program = unpacked.appending(path: name)
            guard manager.fileExists(atPath: program.path) else {
                throw Problem(.toolMissing, details: "\(release.kind.name) is missing \(name).")
            }
            try manager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
        }

        // Test the staged copy first. A failed reinstall must leave working tools untouched.
        let environment = ["PATH": "/usr/bin:/bin", "HOME": NSHomeDirectory(), "TMPDIR": NSTemporaryDirectory(), "DENO_NO_UPDATE_CHECK": "1"]
        let flag = release.kind == .ffmpeg ? "-version" : "--version"
        for name in programs(release.kind) {
            let test = try await HelperProcess.capture(unpacked.appending(path: name), [flag], environment: environment)
            guard test.exit.isSuccess else {
                throw Problem(.toolMissing, details: "\(name) doesn't start on this Mac. \(test.errors.suffix(3).joined(separator: " "))")
            }
        }
        try Task.checkCancellation()
        let home = Places.tools.appending(path: release.folder, directoryHint: .isDirectory)
        if manager.fileExists(atPath: home.path) {
            _ = try manager.replaceItemAt(home, withItemAt: unpacked, options: .usingNewMetadataOnly)
        } else {
            try manager.moveItem(at: unpacked, to: home)
        }
    }
}

/// Lets frequent progress updates through only a few times a second.
final class Throttle: @unchecked Sendable {
    private let lock = NSLock()
    private let interval: Double
    private var last = 0.0

    init(every interval: Double) { self.interval = interval }

    func isDue(finished: Bool = false) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let now = ProcessInfo.processInfo.systemUptime
        guard finished || now - last >= interval else { return false }
        last = now
        return true
    }
}
