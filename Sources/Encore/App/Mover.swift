import AppKit

/// Puts Encore into Applications. In the disk image it came on, nothing can be changed, so it couldn't update
/// itself there. It would also be gone as soon as the disk is ejected.
@MainActor
final class Mover: ObservableObject {
    static let shared = Mover()

    @Published private(set) var isWorking = false
    /// What went wrong, in words for people.
    @Published private(set) var problem: String?

    private let app: URL

    init(app: URL = Bundle.main.bundleURL) { self.app = app }

    var isNeeded: Bool { app.pathExtension == "app" && Places.isPassing(app) }

    /// Copies this Encore to Applications and goes on there.
    func move(before quit: @MainActor () async -> Void) async {
        guard !isWorking, isNeeded else { return }
        isWorking = true
        problem = nil
        let app = app, home = Places.home
        do {
            // One that's already there and newer stays.
            if !Self.isNewer(home, than: app) { try await Task.detached { try Mover.put(app, at: home) }.value }
            await quit()
            Self.reopen(home, ejecting: Self.disk(of: app))
            NSApp.quitForSure()
        } catch {
            isWorking = false
            problem = "macOS didn't let Encore into Applications. Drag it there from the disk image's window instead."
        }
    }

    private static func isNewer(_ other: URL, than app: URL) -> Bool {
        func version(_ app: URL) -> AppVersion? {
            (NSDictionary(contentsOf: app.appending(path: "Contents/Info.plist"))?["CFBundleShortVersionString"] as? String).flatMap(AppVersion.init)
        }
        guard let there = version(other), let mine = version(app) else { return false }
        return there > mine
    }

    /// Puts an app in its place in a single step, and swaps it for the one that's there. A running program isn't
    /// disturbed by that.
    nonisolated static func put(_ fresh: URL, at home: URL) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: home.deletingLastPathComponent(), withIntermediateDirectories: true)
        // The last step has to happen on the disk the app goes to.
        let nearby = try manager.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: home, create: true)
        defer { try? manager.removeItem(at: nearby) }
        let copy = nearby.appending(path: home.lastPathComponent)
        // Whoever got this far has allowed Encore already, so macOS needn't ask about the copy again.
        let copying = Process()
        copying.executableURL = URL(filePath: "/usr/bin/ditto")
        copying.arguments = ["--noqtn", fresh.path, copy.path]
        try copying.run()
        copying.waitUntilExit()
        guard copying.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
        if !manager.fileExists(atPath: home.path) {
            try manager.moveItem(at: copy, to: home)
        } else {
            do {
                _ = try manager.replaceItemAt(home, withItemAt: copy, backupItemName: nil, options: .usingNewMetadataOnly)
            } catch {
                // Some disks can't swap two folders. Then the old one steps aside, and comes back if anything fails.
                let old = nearby.appending(path: "Before.app")
                try manager.moveItem(at: home, to: old)
                do { try manager.moveItem(at: copy, to: home) } catch {
                    try? manager.moveItem(at: old, to: home)
                    throw error
                }
            }
        }
        // Finder and the Dock look at the date before they look at the icon.
        try? manager.setAttributes([.modificationDate: Date()], ofItemAtPath: home.path)
        LSRegisterURL(home as CFURL, true)
    }

    /// The disk image Encore was started from. macOS may show a different place for the app itself.
    static func disk(of app: URL) -> URL? {
        guard Places.isPassing(app) else { return nil }
        let disks = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: [.volumeIsReadOnlyKey], options: []) ?? []
        return disks.first { disk in
            guard disk.path.hasPrefix("/Volumes/"), (try? disk.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly) == true else { return false }
            let facts = NSDictionary(contentsOf: disk.appending(path: "Encore.app/Contents/Info.plist"))
            return facts?["CFBundleIdentifier"] as? String == Places.bundleID
        }
    }

    /// Waits until this Encore is gone, then ejects the disk it came on and opens the one in its place.
    static func reopen(_ app: URL, ejecting disk: URL? = nil) {
        let helper = Process()
        helper.executableURL = URL(filePath: "/bin/sh")
        helper.arguments = ["-c", """
            n=0; while /bin/kill -0 "$1" 2>/dev/null && [ $n -lt 300 ]; do /bin/sleep 0.2; n=$((n+1)); done
            if [ -n "$3" ]; then for t in 1 2 3; do /usr/bin/hdiutil detach "$3" >/dev/null 2>&1 && break; /bin/sleep 1; done; fi
            /usr/bin/open "$2"
            """, "encore-reopen", String(ProcessInfo.processInfo.processIdentifier), app.path, disk?.path ?? ""]
        try? helper.run()
    }
}
