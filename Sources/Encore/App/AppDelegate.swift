import AppKit
import Combine
import SwiftUI

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    static private(set) var shared: AppDelegate?

    private var window: NSWindow?
    private var watching: Set<AnyCancellable> = []
    private var model: AppModel { .shared }

    static func main() {
        Pref.registerDefaults()
        Assets.registerFonts()
        if Snapshots.runIfAsked() { return }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        shared = delegate
        app.delegate = delegate
        app.run()
    }

    // MARK: Starting and quitting

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = MainMenu.build(target: self)
        Look.apply()
        model.start()
        showMain()
        StatusItem.shared.update()
        GlobalShortcut.shared.action = { [weak self] in self?.quickDownload() }
        if UserDefaults.standard.bool(forKey: Pref.shortcut) { GlobalShortcut.shared.turnOn() }

        model.queue.$pulse.merge(with: model.queue.objectWillChange.map { 0 })
            .throttle(for: .milliseconds(300), scheduler: RunLoop.main, latest: true)
            .sink { [weak self] _ in
                guard let queue = self?.model.queue else { return }
                DockProgress.shared.update(queue.overall, waiting: queue.unfinished.count)
                StatusItem.shared.refresh()
            }
            .store(in: &watching)
    }

    func applicationDidBecomeActive(_ notification: Notification) { model.checkClipboard() }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMain()
        return true
    }

    /// Closing the window keeps downloads and the menu bar item going.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !model.queue.isBusy && !model.phone.isOn && !UserDefaults.standard.bool(forKey: Pref.menuBar)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // After uninstalling, saving anything would bring Encore's folder back.
        if Uninstaller.isRunning { return .terminateNow }
        guard model.queue.isBusy, !model.updater.isRestarting else {
            model.queue.stopForQuit()
            return .terminateNow
        }
        let alert = NSAlert()
        alert.messageText = "Quit while \(Wording.count(model.queue.unfinished.count, "download")) \(model.queue.unfinished.count == 1 ? "is" : "are") unfinished?"
        alert.informativeText = "Encore keeps what has arrived. You can resume next time."
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Keep Downloading")
        guard alert.runModal() == .alertFirstButtonReturn else { return .terminateCancel }
        model.queue.stopForQuit()
        // Give yt-dlp a moment to close its files so they can resume.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { NSApp.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        HelperProcess.endAll()
        if !Uninstaller.isRunning { model.updater.installWhileQuitting() }
    }

    /// encore://add?url=… from a bookmark or Shortcuts. It only opens the link, never downloads by itself.
    func application(_ application: NSApplication, open urls: [URL]) {
        showMain()
        for url in urls {
            if url.scheme?.lowercased() == "encore" {
                let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
                // encore://trim?url=… opens it on the timeline.
                if let link = items?.first(where: { $0.name == "url" })?.value { model.open(text: link, toTrim: url.host()?.lowercased() == "trim") }
            } else if !url.isFileURL {
                model.open(text: url.absoluteString)
            }
        }
    }

    // MARK: The window

    func showMain(_ section: AppSection? = nil) {
        if let section {
            model.hidePlayer()
            model.section = section
        }
        let window = window ?? makeWindow()
        let isNew = self.window == nil
        self.window = window
        window.makeKeyAndOrderFront(nil)
        // With nothing focused, Command V opens the copied link right away.
        if isNew { DispatchQueue.main.async { window.makeFirstResponder(nil) } }
        NSApp.activate()
    }

    private func makeWindow() -> NSWindow {
        let window = Self.window(for: RootView().environmentObject(model))
        window.delegate = self
        if !window.setFrameUsingName("EncoreMain") { window.center() }
        window.setFrameAutosaveName("EncoreMain")
        return window
    }

    static func window(for view: some View) -> NSWindow {
        let hosting = NSHostingView(rootView: view)
        hosting.sizingOptions = [.minSize]
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1240, height: 820),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = "Encore"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.contentView = hosting
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.minSize = NSSize(width: 960, height: 660)
        window.backgroundColor = NSColor(Theme.desk)
        return window
    }

    /// Music from a window that's gone would be a riddle.
    func windowWillClose(_ notification: Notification) {
        model.closePlayer()
        model.trim.player.halt()
    }

    // MARK: Menu commands

    @objc func menuSettings(_ sender: Any?) { SettingsWindow.shared.show() }
    @objc func menuUninstall(_ sender: Any?) {
        showMain()
        model.showUninstall = true
    }
    @objc func menuPasteLink(_ sender: Any?) {
        showMain()
        model.openClipboard()
    }
    @objc func menuFocusLink(_ sender: Any?) {
        model.hidePlayer()
        showMain()
        NotificationCenter.default.post(name: .focusLinkField, object: nil)
    }
    @objc func menuPhone(_ sender: Any?) {
        model.hidePlayer()
        showMain()
        model.showPhone = true
    }
    @objc func menuUpdates(_ sender: Any?) {
        showMain()
        model.checkForUpdates()
    }
    @objc func menuHome(_ sender: Any?) { showMain(.home) }
    @objc func menuVideo(_ sender: Any?) { showMain(.video) }
    @objc func menuAudio(_ sender: Any?) { showMain(.audio) }
    @objc func menuTrim(_ sender: Any?) { showMain(.trim) }
    @objc func menuSpotify(_ sender: Any?) { showMain(.spotify) }
    @objc func menuInstagram(_ sender: Any?) { showMain(.instagram) }
    @objc func menuDownloads(_ sender: Any?) { showMain(.downloads) }
    @objc func menuPauseAll(_ sender: Any?) { model.queue.isBusy ? model.queue.pauseAll() : model.queue.resumeAll() }
    @objc func menuRetryAll(_ sender: Any?) { model.queue.retryFailed() }
    @objc func menuVideoFolder(_ sender: Any?) { openFolder(music: false) }
    @objc func menuMusicFolder(_ sender: Any?) { openFolder(music: true) }
    @objc func menuHelp(_ sender: Any?) { NSWorkspace.shared.open(AppInfo.repository.appending(path: "blob/main/docs/USER_GUIDE.md")) }

    private func openFolder(music: Bool) {
        let folder = Pref.folder(forMusic: music)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }

    /// Paste goes to the text field being edited, or opens the copied link when nothing is.
    @objc func paste(_ sender: Any?) { model.openClipboard() }

    // MARK: One-key downloads

    /// Saves the copied link with the usual quality, without opening the window.
    func quickDownload() {
        let text = NSPasteboard.general.string(forType: .string) ?? NSPasteboard.general.string(forType: .URL) ?? ""
        QuickDownload.shared.start(text, model: model)
    }
}

extension NSApplication {
    /// Quits even while a sheet is open, which macOS would refuse. None of Encore's hold anything that could get lost.
    func quitForSure() {
        for window in windows { window.preventsApplicationTerminationWhenModal = false }
        terminate(nil)
        // Something else held it back. Everything is saved by now.
        HelperProcess.endAll()
        exit(0)
    }
}
