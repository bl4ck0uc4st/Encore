import AppKit

/// An icon for Encore on the Desktop, for people who like to start it there. It's an alias, so throwing it
/// away leaves Encore itself where it is.
@MainActor
final class DesktopIcon: ObservableObject {
    static let shared = DesktopIcon()

    @Published private(set) var isOn = false
    @Published private(set) var isWorking = false
    /// What went wrong the last time, in words for people.
    @Published private(set) var problem: String?

    private let app: URL
    private let desktop: URL
    private let defaults: UserDefaults

    init(app: URL = Bundle.main.bundleURL, desktop: URL = .desktopDirectory, defaults: UserDefaults = .standard) {
        self.app = app
        self.desktop = desktop
        self.defaults = defaults
        // It was there last time. Whether it still is takes a moment to find out.
        isOn = place != nil
    }

    /// Where Encore put it.
    private var place: URL? {
        defaults.string(forKey: Pref.desktopIcon).flatMap { $0.isEmpty ? nil : URL(filePath: $0) }
    }

    /// Someone may have thrown it away in the meantime.
    func look() async {
        guard !isWorking else { return }
        let place = place
        let isThere = await Task.detached { place.map(DesktopIcon.isThere) ?? false }.value
        if !isWorking { isOn = isThere }
    }

    func set(_ isWanted: Bool) async {
        guard !isWorking else { return }
        problem = nil
        if isWanted {
            guard app.pathExtension == "app" else { return problem = "This copy of Encore isn't an installed app." }
            guard !Places.isPassing(app) else { return problem = "Drag Encore to your Applications folder and open it there first." }
        }
        isWorking = true
        isOn = isWanted
        let app = app, desktop = desktop, before = place
        do {
            // The first time, macOS asks whether Encore may use the Desktop, and everything here waits for the answer.
            let place = try await Task.detached { () -> URL? in
                if isWanted { return try DesktopIcon.put(app, on: desktop) }
                if let before { try DesktopIcon.remove(before) }
                return nil
            }.value
            defaults.set(place?.path(percentEncoded: false) ?? "", forKey: Pref.desktopIcon)
        } catch {
            problem = "macOS didn't let Encore use the Desktop. Allow it in System Settings under Privacy & Security, Files & Folders, then try again."
        }
        isWorking = false
        await look()
    }

    // MARK: The alias

    nonisolated static func isThere(_ place: URL) -> Bool {
        var info = stat()
        return lstat(place.path(percentEncoded: false), &info) == 0 || errno == EPERM
    }

    /// True for an alias that leads to this app.
    nonisolated static func leads(_ place: URL, to app: URL) -> Bool {
        guard (try? place.resourceValues(forKeys: [.isAliasFileKey]).isAliasFile) == true,
              let target = try? URL(resolvingAliasFileAt: place, options: [.withoutUI, .withoutMounting]) else { return false }
        return target.resolvingSymlinksInPath().path == app.resolvingSymlinksInPath().path
    }

    nonisolated static func put(_ app: URL, on desktop: URL) throws -> URL {
        // Looking inside is what makes macOS ask, and nothing goes on until there's an answer.
        let taken = Set(try FileManager.default.contentsOfDirectory(atPath: desktop.path(percentEncoded: false)))
        // Something else called Encore may lie there already, such as a folder full of songs.
        let name = app.deletingPathExtension().lastPathComponent
        for free in [name] + (2...50).map({ "\(name) \($0)" }) {
            let place = desktop.appending(path: free)
            if taken.contains(free) {
                if leads(place, to: app) { return place }
                continue
            }
            let alias = try app.bookmarkData(options: .suitableForBookmarkFile, includingResourceValuesForKeys: nil, relativeTo: nil)
            try URL.writeBookmarkData(alias, to: place)
            return place
        }
        throw CocoaError(.fileWriteFileExists)
    }

    /// Removes it, unless it's been swapped for something that isn't an alias.
    nonisolated static func remove(_ place: URL) throws {
        guard isThere(place) else { return }
        guard try place.resourceValues(forKeys: [.isAliasFileKey]).isAliasFile == true else { return }
        try FileManager.default.removeItem(at: place)
    }
}
