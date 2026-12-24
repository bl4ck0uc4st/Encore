import AppKit

/// Removes Encore and everything it made for itself. Saved videos and songs stay unless they're ticked.
@MainActor
enum Uninstaller {
    struct Part: Identifiable, Hashable {
        enum Kind { case app, tools, library, settings, downloads }
        var kind: Kind
        var title: String
        var detail: String
        var bytes: Int64
        var isOptional = false
        var id: Kind { kind }
    }

    private(set) static var isRunning = false

    static func parts(history: [HistoryItem]) async -> [Part] {
        let app = Bundle.main.bundleURL
        let support = Places.support, tools = Places.tools, caches = Places.caches
        let files = history.flatMap(\.fileURLs)
        await DesktopIcon.shared.look()
        let detail = DesktopIcon.shared.isOn ? "Moves to the Trash, together with its icon on the Desktop" : "Moves to the Trash"
        return await Task.detached {
            let toolBytes = Places.size(of: tools)
            let saved = files.filter { FileManager.default.fileExists(atPath: $0.path) }
            return [
                Part(kind: .app, title: "Encore", detail: detail, bytes: Places.size(of: app)),
                Part(kind: .tools, title: "Download tools", detail: "yt-dlp, FFmpeg and Deno", bytes: toolBytes),
                Part(kind: .library, title: "History, covers and unfinished downloads", detail: "Encore's own notes, not your files",
                     bytes: max(0, Places.size(of: support) - toolBytes) + Places.size(of: caches)),
                Part(kind: .settings, title: "Settings", detail: "Folders, formats and shortcuts", bytes: 0),
                Part(kind: .downloads, title: "Videos and songs you saved", detail: saved.isEmpty ? "None found" : Wording.count(saved.count, "file"),
                     bytes: saved.reduce(0) { $0 + Places.size(of: $1) }, isOptional: true),
            ]
        }.value
    }

    /// Runs from the red button only. Downloads go to the Trash, so they can still be rescued.
    static func run(model: AppModel, includingDownloads: Bool) async throws {
        guard !isRunning else { return }
        isRunning = true
        defer { isRunning = false }
        model.queue.stopForQuit()
        GlobalShortcut.shared.turnOff()
        model.phone.turnOff()
        try await Task.sleep(for: .seconds(1))

        let manager = FileManager.default
        if includingDownloads {
            for file in model.history.items.flatMap(\.fileURLs) where manager.fileExists(atPath: file.path) {
                try manager.trashItem(at: file, resultingItemURL: nil)
            }
            for folder in Set(model.history.items.filter { $0.kind == .collection }.map(\.folder)) {
                let url = URL(filePath: folder, directoryHint: .isDirectory)
                let left = (try? manager.contentsOfDirectory(atPath: url.path))?.filter { $0 != ".DS_Store" } ?? ["?"]
                if left.isEmpty { try? manager.trashItem(at: url, resultingItemURL: nil) }
            }
        }

        let app = Bundle.main.bundleURL
        guard app.pathExtension == "app" else {
            throw Problem(.folder, details: "This copy of Encore isn't an installed app.")
        }
        if DesktopIcon.shared.isOn { await DesktopIcon.shared.set(false) }
        do {
            try manager.trashItem(at: app, resultingItemURL: nil)
        } catch {
            throw Problem(.folder, details: "macOS didn't let Encore move itself to the Trash. Drag it there from Applications, then empty the rest from this window again.")
        }

        for folder in [Places.support, Places.caches, URL.cachesDirectory.appending(path: "Encore"),
                       URL.libraryDirectory.appending(path: "HTTPStorages/\(Places.bundleID)"),
                       URL.libraryDirectory.appending(path: "Saved Application State/\(Places.bundleID).savedState")] {
            try? manager.removeItem(at: folder)
        }
        UserDefaults.standard.removePersistentDomain(forName: Places.bundleID)
        UserDefaults.standard.synchronize()

        // Settings can be written back while the app closes, so a small helper clears them right after.
        let sweep = Process()
        sweep.executableURL = URL(filePath: "/bin/sh")
        sweep.arguments = ["-c", "sleep 2; /usr/bin/defaults delete \"$1\" >/dev/null 2>&1; /bin/rm -f \"$2\"", "encore-sweep",
                           Places.bundleID, URL.libraryDirectory.appending(path: "Preferences/\(Places.bundleID).plist").path]
        try? sweep.run()

        model.showUninstall = false
        NSApp.quitForSure()
    }
}
