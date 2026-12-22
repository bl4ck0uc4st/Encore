import AppKit
import Carbon.HIToolbox
@preconcurrency import UserNotifications

// MARK: - Dock

/// Draws a progress bar on the Dock icon and a count of what's left.
@MainActor
final class DockProgress {
    static let shared = DockProgress()
    private let view = DockTileView()
    private var isShowing = false

    func update(_ fraction: Double?, waiting: Int) {
        let tile = NSApp.dockTile
        tile.badgeLabel = waiting > 0 ? "\(waiting)" : nil
        if let fraction {
            view.fraction = fraction
            view.frame = NSRect(origin: .zero, size: tile.size)
            tile.contentView = view
            isShowing = true
            tile.display()
        } else if isShowing {
            tile.contentView = nil
            isShowing = false
            tile.display()
        }
    }

    private final class DockTileView: NSView {
        var fraction = 0.0

        override func draw(_ dirtyRect: NSRect) {
            NSApp.applicationIconImage.draw(in: bounds)
            let height = bounds.height * 0.075
            let bar = NSRect(x: bounds.width * 0.14, y: bounds.height * 0.12, width: bounds.width * 0.72, height: height)
            NSColor.black.withAlphaComponent(0.72).setFill()
            NSBezierPath(roundedRect: bar.insetBy(dx: -1.5, dy: -1.5), xRadius: height, yRadius: height).fill()
            var lit = bar
            lit.size.width = max(height, bar.width * min(1, max(0, fraction)))
            NSColor(red: 1, green: 0.79, blue: 0.54, alpha: 1).setFill()
            NSBezierPath(roundedRect: lit, xRadius: height / 2, yRadius: height / 2).fill()
        }
    }
}

// MARK: - Notifications

@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()
    private var isSetUp = false
    /// Off in tests and screenshots, where there's no app bundle to notify from.
    var isEnabled = Bundle.main.bundleIdentifier == Places.bundleID

    private var center: UNUserNotificationCenter { .current() }

    /// One notification per batch, and none while Encore is in front.
    func finished(saved: Int, failed: Int, latest: HistoryItem?) {
        guard isEnabled, UserDefaults.standard.bool(forKey: Pref.notify), !NSApp.isActive, saved > 0 || failed > 0 else { return }
        if !isSetUp {
            center.delegate = self
            isSetUp = true
        }
        let content = UNMutableNotificationContent()
        if saved == 1, failed == 0, let latest {
            content.title = "Saved"
            content.body = latest.title
        } else if saved > 0 {
            content.title = "Downloads finished"
            content.body = Wording.count(saved, "item") + " saved" + (failed > 0 ? ", \(failed) didn't work." : ".")
        } else {
            content.title = "Download didn't work"
            content.body = "Open Encore to see what happened."
        }
        if let file = latest?.firstFile { content.userInfo = ["file": file.path] }
        content.sound = .default
        let center = center
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let path = response.notification.request.content.userInfo["file"] as? String
        DispatchQueue.main.async {
            if let path, FileManager.default.fileExists(atPath: path) {
                NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: path)])
            } else {
                NSApp.activate()
            }
        }
        completionHandler()
    }
}

// MARK: - Shortcut that works in every app

/// ⌥⌘E anywhere sends the copied link to Encore. Uses the classic hot key service, which needs no
/// Accessibility permission.
@MainActor
final class GlobalShortcut {
    static let shared = GlobalShortcut()
    static let label = "⌥⌘E"

    var action: (() -> Void)?
    private var key: EventHotKeyRef?
    private var handler: EventHandlerRef?

    var isOn: Bool { key != nil }

    @discardableResult
    func turnOn() -> Bool {
        guard key == nil else { return true }
        if handler == nil {
            var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetEventDispatcherTarget(), { _, _, _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { GlobalShortcut.shared.action?() } }
                return noErr
            }, 1, &kind, nil, &handler)
        }
        let id = EventHotKeyID(signature: OSType(0x454E_4352), id: 1) // "ENCR"
        return RegisterEventHotKey(UInt32(kVK_ANSI_E), UInt32(optionKey | cmdKey), id, GetEventDispatcherTarget(), 0, &key) == noErr
    }

    func turnOff() {
        if let key { UnregisterEventHotKey(key) }
        key = nil
    }
}

// MARK: - Apple Music

/// Adds finished songs to the Music app, as a playlist when they came from one.
enum AppleMusic {
    private static let accepted: Set<String> = ["m4a", "mp3", "wav", "aif", "aiff", "aac"]

    static func canAdd(_ item: HistoryItem) -> Bool {
        item.kind != .video && item.files.contains { accepted.contains(URL(filePath: $0).pathExtension.lowercased()) }
    }

    /// Names and paths are passed as arguments, so nothing in a title can run as a script.
    private static let script = """
    on run argv
        set playlistName to item 1 of argv
        set songFiles to {}
        repeat with i from 2 to count of argv
            set end of songFiles to (POSIX file (item i of argv)) as alias
        end repeat
        tell application "Music"
            if playlistName is "" then
                add songFiles
            else
                if not (exists user playlist playlistName) then
                    make new user playlist with properties {name:playlistName}
                end if
                add songFiles to user playlist playlistName
            end if
        end tell
        return count of songFiles
    end run
    """

    static func add(_ item: HistoryItem) async throws -> Int {
        let songs = item.files.filter { accepted.contains(URL(filePath: $0).pathExtension.lowercased()) && FileManager.default.fileExists(atPath: $0) }
        guard !songs.isEmpty else { throw Problem(.converting, details: "Apple Music can't open this format. Choose M4A or MP3.") }
        let name = item.kind == .collection ? item.title : ""
        let result = try await HelperProcess.capture(URL(filePath: "/usr/bin/osascript"), ["-e", script, name] + songs,
                                                     environment: ["PATH": "/usr/bin:/bin", "HOME": NSHomeDirectory()])
        guard result.exit.isSuccess else {
            let text = result.errors.joined(separator: " ")
            if text.contains("-1743") {
                throw Problem(.folder, details: "Allow Encore to control Music in System Settings, Privacy & Security, Automation.")
            }
            throw Problem(.converting, details: "Apple Music didn't accept the songs.")
        }
        return songs.count
    }
}
