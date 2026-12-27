import AppKit
import SwiftUI

/// The settings window, with one toolbar button per page like Apple's own apps.
@MainActor
final class SettingsWindow {
    static let shared = SettingsWindow()

    enum Page: String, CaseIterable {
        case general, downloads, tools, about

        var title: String { rawValue.capitalized }
        var symbol: String {
            switch self {
            case .general: return "gearshape"
            case .downloads: return "arrow.down.circle"
            case .tools: return "wrench.and.screwdriver"
            case .about: return "info.circle"
            }
        }
        var size: NSSize {
            switch self {
            case .general: return NSSize(width: 600, height: 640)
            case .downloads: return NSSize(width: 600, height: 622)
            case .tools: return NSSize(width: 600, height: 450)
            case .about: return NSSize(width: 600, height: 500)
            }
        }
    }

    private var window: NSWindow?

    func show(_ page: Page? = nil) {
        let window = window ?? Self.make(.shared)
        self.window = window
        if let page, let tabs = window.contentViewController as? Tabs { tabs.show(page) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    static func make(_ model: AppModel) -> NSWindow {
        let tabs = Tabs()
        tabs.tabStyle = .toolbar
        for page in Page.allCases {
            let view = SettingsPage(page: page).environmentObject(model).environmentObject(model.tools).environmentObject(model.updater)
            let controller = NSHostingController(rootView: view)
            controller.sizingOptions = []
            controller.preferredContentSize = page.size
            controller.title = page.title
            let item = NSTabViewItem(viewController: controller)
            item.label = page.title
            item.image = NSImage(systemSymbolName: page.symbol, accessibilityDescription: page.title)
            tabs.addTabViewItem(item)
        }
        let window = NSWindow(contentViewController: tabs)
        window.title = Page.general.title
        window.styleMask = [.titled, .closable]
        window.toolbarStyle = .preference
        // One colour from top to bottom, in the light and in the dark.
        window.titlebarAppearsTransparent = true
        window.backgroundColor = NSColor(Theme.desk)
        window.isReleasedWhenClosed = false
        tabs.fit()
        window.center()
        return window
    }

    /// The window takes the size of the page it shows and keeps its top edge in place.
    final class Tabs: NSTabViewController {
        func show(_ page: Page) {
            if let index = Page.allCases.firstIndex(of: page) { selectedTabViewItemIndex = index }
            fit()
        }

        override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
            super.tabView(tabView, didSelect: tabViewItem)
            fit()
        }

        func fit() {
            guard let window = view.window, tabViewItems.indices.contains(selectedTabViewItemIndex),
                  let size = tabViewItems[selectedTabViewItemIndex].viewController?.preferredContentSize, size.width > 0 else { return }
            var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
            frame.origin = NSPoint(x: window.frame.minX, y: window.frame.maxY - frame.height)
            window.setFrame(frame, display: true, animate: window.isVisible)
        }
    }
}

private struct SettingsPage: View {
    let page: SettingsWindow.Page

    var body: some View {
        Group {
            switch page {
            case .general: GeneralSettings()
            case .downloads: DownloadSettings()
            case .tools: ToolSettings()
            case .about: AboutSettings()
            }
        }
        .font(.app(13.5))
        .tint(Theme.main)
        .frame(width: page.size.width, height: page.size.height)
        .background(Theme.desk)
    }
}

private struct Note: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.app(12.5)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true) }
}

private struct FolderSetting: View {
    let title: String
    let isMusic: Bool
    @AppStorage(Pref.videoFolder) private var videoFolder = ""
    @AppStorage(Pref.musicFolder) private var musicFolder = ""

    var body: some View {
        let _ = (videoFolder, musicFolder)
        let folder = Pref.folder(forMusic: isMusic)
        LabeledContent(title) {
            HStack(spacing: 8) {
                Text(Pref.display(folder)).lineLimit(1).truncationMode(.head)
                Button("Choose…") {
                    guard let picked = FolderPicker.pick(startingAt: folder) else { return }
                    if isMusic { musicFolder = picked.path(percentEncoded: false) } else { videoFolder = picked.path(percentEncoded: false) }
                }
            }
        }
    }
}

private struct GeneralSettings: View {
    @AppStorage(Pref.clipboard) private var clipboard = true
    @AppStorage(Pref.notify) private var notify = true
    @AppStorage(Pref.menuBar) private var menuBar = true
    @AppStorage(Pref.shortcut) private var shortcut = true
    @AppStorage(Pref.addToMusic) private var addToMusic = false
    @AppStorage(Pref.look) private var look = Look.system.rawValue

    var body: some View {
        Form {
            UpdateSettings()
            SwiftUI.Section("Look") {
                Picker("Appearance", selection: $look) { ForEach(Look.allCases) { Text($0.label).tag($0.rawValue) } }
            }
            SwiftUI.Section("Folders") {
                FolderSetting(title: "Videos", isMusic: false)
                FolderSetting(title: "Music", isMusic: true)
            }
            SwiftUI.Section("Everywhere on your Mac") {
                Toggle("Show Encore in the menu bar", isOn: $menuBar)
                DesktopIconSetting()
                VStack(alignment: .leading, spacing: 3) {
                    Toggle("Download the copied link with \(GlobalShortcut.label)", isOn: $shortcut)
                    Note("Copy a link in any app and press \(GlobalShortcut.label). Encore saves it with your usual quality and format.")
                }
                Toggle("Offer links I've copied", isOn: $clipboard)
                VStack(alignment: .leading, spacing: 3) {
                    LabeledContent("Buttons for your browser") {
                        Button("Set up…") { if let page = Assets.browserPage { NSWorkspace.shared.open(page) } }.disabled(Assets.browserPage == nil)
                    }
                    Note("Save or trim the video you're watching with one click in Safari, Chrome or any other browser.")
                }
                Toggle("Tell me when downloads finish", isOn: $notify)
            }
            SwiftUI.Section("Apple Music") {
                VStack(alignment: .leading, spacing: 3) {
                    Toggle("Add finished songs to Apple Music", isOn: $addToMusic)
                    Note("Playlists arrive as playlists. Works with M4A, MP3, ALAC and WAV.")
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .onChange(of: look) { Look.apply() }
        .onChange(of: menuBar) { StatusItem.shared.update() }
        .onChange(of: shortcut) { if shortcut { GlobalShortcut.shared.turnOn() } else { GlobalShortcut.shared.turnOff() } }
    }
}

private struct DesktopIconSetting: View {
    @ObservedObject private var icon = DesktopIcon.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Toggle("Keep an icon on the Desktop", isOn: icon.choice).disabled(icon.isWorking)
            if let problem = icon.problem {
                Text(problem).font(.app(12.5)).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true)
            } else {
                Note("If you drag it to the Trash, only the icon goes. Encore stays in Applications until you uninstall it.")
            }
        }
        .task { await icon.look() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in Task { await icon.look() } }
    }
}

extension DesktopIcon {
    /// For a switch.
    var choice: Binding<Bool> { Binding { self.isOn } set: { isWanted in Task { await self.set(isWanted) } } }
}

private struct UpdateSettings: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var updater: Updater
    @AppStorage(Pref.autoUpdate) private var isAutomatic = true

    var body: some View {
        SwiftUI.Section("Updates") {
            LabeledContent {
                if case .looking = updater.phase { ProgressView().controlSize(.small) }
                if updater.hasNews {
                    Button("See what's new") {
                        AppDelegate.shared?.showMain()
                        model.showUpdate = true
                    }
                } else {
                    Button("Check for updates") { Task { await updater.look() } }.disabled(updater.phase == .looking)
                }
            } label: {
                Text("Encore \(updater.current.description)")
                Text(status)
            }
            VStack(alignment: .leading, spacing: 3) {
                Toggle("Install updates automatically", isOn: $isAutomatic)
                Note("Encore looks when it starts and every few hours, gets a new version in the background, and puts it in place when you quit or when you say so.")
            }
        }
    }

    private var status: String {
        switch updater.phase {
        case .looking: return "Checking"
        case .found, .ready: return "Encore \(updater.release?.name ?? "") is ready"
        case .fetching(let part): return "Getting Encore \(updater.release?.name ?? ""), \(Int(part * 100))%"
        case .installing: return "Installing"
        case .failed(let problem): return problem.details.isEmpty ? problem.message : problem.details
        case .newest: return "You have the newest version"
        case .resting:
            guard let last = updater.lastLook else { return "Not checked yet" }
            return "Last checked \(last.formatted(.relative(presentation: .named)))"
        }
    }
}

private struct DownloadSettings: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage(Pref.quality) private var quality = 1080
    @AppStorage(Pref.audioFormat) private var audioFormat = AudioFormat.m4a.rawValue
    @AppStorage(Pref.bitrate) private var bitrate = 320
    @AppStorage(Pref.subtitleLanguage) private var language = "en"
    @AppStorage(Pref.parallel) private var parallel = 3
    @AppStorage(Pref.speedLimit) private var speedLimit = 0.0
    @AppStorage(Pref.cookies) private var cookies = BrowserCookies.off.rawValue
    @AppStorage(Pref.instagramCookies) private var instagramCookies = BrowserCookies.off.rawValue

    private static let languages: [(String, String)] = {
        let common = ["en", "hi", "gu", "pa", "ur", "bn", "ta", "te", "mr", "es", "fr", "de", "it", "pt", "nl", "pl", "ru", "uk", "tr", "ar", "fa", "he", "id", "vi", "th", "ja", "ko", "zh-Hans", "zh-Hant"]
        return common.map { ($0, Locale.current.localizedString(forIdentifier: $0) ?? $0) }.sorted { $0.1 < $1.1 }
    }()

    var body: some View {
        Form {
            SwiftUI.Section("Usual choices") {
                Picker("Video quality", selection: $quality) {
                    Text("Best there is").tag(0)
                    ForEach([4320, 2160, 1440, 1080, 720, 480, 360, 240, 144], id: \.self) { Text(VideoQuality.name(for: $0)).tag($0) }
                }
                Picker("Audio format", selection: Binding(get: { AudioFormat.forSongs(audioFormat).rawValue }, set: { audioFormat = $0 })) {
                    ForEach(AudioFormat.songFormats) { Text($0.label).tag($0.rawValue) }
                }
                Picker("MP3 quality", selection: $bitrate) {
                    ForEach(AudioFormat.bitrates, id: \.self) { Text("\($0) kbit/s").tag($0) }
                }
                Picker("Subtitle language", selection: $language) {
                    ForEach(Self.languages, id: \.0) { Text($0.1).tag($0.0) }
                }
            }
            SwiftUI.Section("Speed") {
                Stepper("Videos at once: \(parallel)", value: $parallel, in: 1...8)
                Picker("Speed limit", selection: $speedLimit) {
                    Text("As fast as possible").tag(0.0)
                    ForEach([1.0, 2, 5, 10, 25], id: \.self) { Text("\(Int($0)) MB/s").tag($0) }
                }
                Note("Encore already fetches several parts of each file at once, and up to six songs at a time.")
            }
            SwiftUI.Section("Sign-in") {
                Picker("For YouTube and other sites", selection: $cookies) {
                    ForEach(BrowserCookies.allCases) { Text($0.label).tag($0.rawValue) }
                }
                Picker("For Instagram", selection: Binding(get: { BrowserCookies(rawValue: instagramCookies) ?? .off }, set: model.setInstagramBrowser)) {
                    ForEach(BrowserCookies.allCases) { Text($0.label).tag($0) }
                }
                Note("Encore can use the sign-in from your browser for videos that need an account, such as age-restricted ones and some reels. YouTube and Instagram may limit accounts that download a lot, so leave this off when you don't need it. Safari also needs Full Disk Access for Encore in System Settings.")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }
}

private struct ToolSettings: View {
    @EnvironmentObject private var tools: HelperTools
    @AppStorage(Pref.nightly) private var nightly = false
    @LocalState private var problem: Problem? = nil

    var body: some View {
        Form {
            SwiftUI.Section("Download tools") {
                ForEach(HelperKind.allCases) { kind in
                    LabeledContent {
                        Text(tools.versions[kind] ?? "Not installed").foregroundStyle(Theme.quiet).monospacedDigit()
                    } label: {
                        Text(kind.name)
                        Text(kind.purpose)
                    }
                }
                HStack {
                    Button("Check for updates") {
                        problem = nil
                        Task { do { try await tools.update() } catch { problem = Problem.wrap(error) } }
                    }
                    .disabled(tools.isUpdating || !tools.isReady)
                    Button("Reinstall") { tools.install(replacing: true) }.disabled(tools.phase == .installing)
                    if tools.isUpdating || tools.phase == .installing { ProgressView().controlSize(.small) }
                    Spacer()
                    if let problem { Text(problem.message).foregroundStyle(Theme.warning) } else if let note = tools.updateNote { Text(note).foregroundStyle(Theme.quiet) }
                }
            }
            SwiftUI.Section {
                VStack(alignment: .leading, spacing: 3) {
                    Toggle("Use nightly builds of yt-dlp", isOn: $nightly)
                    Note("They get fixes first when a site changes. Encore checks for updates once a day, and also tries the newest build by itself when downloads stop working.")
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }
}

private struct AboutSettings: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage).resizable().interpolation(.high).frame(width: 118, height: 118).accessibilityHidden(true)
            Text("Encore").headline(34).padding(.top, 4)
            Text("Version \(AppInfo.version), made by Vraj Patel").foregroundStyle(Theme.quiet).padding(.top, 2)
            HStack(spacing: 10) {
                Button("GitHub page") { NSWorkspace.shared.open(AppInfo.repository) }.buttonStyle(LineButton(isSmall: true))
                Button("Report a problem") { NSWorkspace.shared.open(AppInfo.repository.appending(path: "issues")) }.buttonStyle(LineButton(isSmall: true))
            }
            .padding(.top, 20)
            Text("Encore uses yt-dlp, FFmpeg and Deno, which are free software with their own licences, and the typeface DM Sans. It isn't connected with YouTube, Google, Instagram, Meta, Spotify or Apple. Only download what you have the right to keep.")
                .font(.app(12.5)).foregroundStyle(Theme.quiet).multilineTextAlignment(.center).lineSpacing(1).frame(maxWidth: 420)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 22)
            Button("Uninstall Encore…", role: .destructive) {
                NSApp.keyWindow?.close()
                AppDelegate.shared?.showMain()
                model.showUninstall = true
            }
            .buttonStyle(WordButton())
            .padding(.top, 24)
        }
        .foregroundStyle(Theme.text)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
