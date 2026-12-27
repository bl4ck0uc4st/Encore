import AppKit
import SwiftUI

#if DEBUG
import WebKit

/// Debug builds can lay out every screen with made-up content for the pictures in the README:
/// Encore --snapshots <output folder> --artwork <demo pictures>
/// Each window is announced on standard output so a script can photograph it.
@MainActor
enum Snapshots {
    static func runIfAsked() -> Bool {
        if Rehearsal.runIfAsked() { return true }
        let arguments = CommandLine.arguments
        guard let flag = arguments.firstIndex(of: "--snapshots"), arguments.indices.contains(flag + 1) else { return false }
        let output = URL(filePath: arguments[flag + 1], directoryHint: .isDirectory)
        var artwork = output
        if let art = arguments.firstIndex(of: "--artwork"), arguments.indices.contains(art + 1) { artwork = URL(filePath: arguments[art + 1], directoryHint: .isDirectory) }
        try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        Places.override = URL.temporaryDirectory.appending(path: "EncoreSnapshots", directoryHint: .isDirectory)
        Places.create()
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        if let icon = NSImage(contentsOf: artwork.appending(path: "AppIcon-1024.png")) { app.applicationIconImage = icon }
        if ProcessInfo.processInfo.environment["CI"] == "true" { Display.useLargestMode() }
        Task { @MainActor in
            await Studio(output: output, demo: Demo(artwork: artwork)).shootAll()
            exit(0)
        }
        app.run()
        return true
    }
}

/// Build machines start with a tiny screen. A larger, sharper mode gives better pictures.
private enum Display {
    static func useLargestMode() {
        let main = CGMainDisplayID()
        let options = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
        let modes = (CGDisplayCopyAllDisplayModes(main, options) as? [CGDisplayMode]) ?? []
        for mode in modes { print("MODE \(mode.width)x\(mode.height) pixels \(mode.pixelWidth)x\(mode.pixelHeight)") }
        let roomy = modes.filter { $0.width >= 1280 && $0.height >= 860 }
        let best = roomy.max { ($0.pixelWidth / $0.width, -$0.width) < ($1.pixelWidth / $1.width, -$1.width) } ?? modes.max { $0.width < $1.width }
        guard let best else { return }
        var configuration: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&configuration) == .success else { return }
        CGConfigureDisplayWithDisplayMode(configuration, main, best, nil)
        let result = CGCompleteDisplayConfiguration(configuration, .forSession)
        print("USING \(best.width)x\(best.height) pixels \(best.pixelWidth)x\(best.pixelHeight) \(result == .success ? "ok" : "failed")")
        for screen in NSScreen.screens { print("USING screen \(Int(screen.frame.width))x\(Int(screen.frame.height)) at \(screen.backingScaleFactor)x") }
        fflush(stdout)
    }
}

@MainActor
private struct Studio {
    let output: URL
    let demo: Demo
    /// ENCORE_SHOTS=trim,home takes only the pictures that begin like this, and trim= only that one. Macs without a
    /// graphics chip can't do all of them.
    private let wanted = ProcessInfo.processInfo.environment["ENCORE_SHOTS"]?.split(separator: ",").map(String.init)

    private func isWanted(_ name: String) -> Bool { wanted?.contains { $0.hasSuffix("=") ? $0.dropLast() == name : name.hasPrefix($0) } ?? true }

    func shootAll() async {
        let dark = NSAppearance(named: .darkAqua), light = NSAppearance(named: .aqua)
        func watching(_ model: AppModel, _ quality: Int = 1080) { model.desk.show(.ready(demo.aurora), text: "youtube.com/watch?v=jasper-aurora", quality: quality) }
        await shoot("home", light, demo.model(.home) { _ in })
        await shoot("home-dark", dark, demo.model(.home) {
            $0.updater.pretend(.ready, demo.news)
            $0.pretend(playing: demo.single(.show), open: false)
        })
        await shoot("video", light, demo.model(.video) { watching($0) })
        await shoot("trim", light, demo.model(.trim) { demo.lay(demo.aurora, on: $0, picture: 1, at: 341) { trim in trim.change { $0.choose(ClipRange(start: 316.4, end: 392)) } } })
        await shoot("trim-parts", dark, demo.model(.trim) {
            demo.lay(demo.aurora, on: $0, picture: 1, at: 512) { trim in
                trim.change { $0.replace(with: [(ClipRange(start: 96, end: 152.5), nil), (ClipRange(start: 301.2, end: 398), nil), (ClipRange(start: 474, end: 551.8), nil)]) }
                trim.join(true)
            }
        })
        await shoot("trim-words", dark, demo.model(.trim) {
            demo.lay(demo.lighthouse, on: $0, picture: 3, at: 201) { trim in
                trim.change { $0.choose(ClipRange(start: 187.3, end: 222.9)) }
                trim.side = .words
                trim.shape = .tall
                trim.framing = 0.965
            }
        })
        await shoot("trim-small", light, demo.model(.trim) {
            demo.lay(demo.lighthouse, on: $0, picture: 3, at: 201) { trim in
                trim.change { $0.choose(ClipRange(start: 187.3, end: 222.9)) }
                trim.span.reveal(ClipRange(start: 187.3, end: 222.9))
                trim.span.zoom(2.2, around: 195)
                trim.saving = .gif
            }
        }, size: NSSize(width: 960, height: 660))
        await shoot("trim-start", light, demo.model(.trim) { _ in })
        await shoot("trim-reading", light, demo.model(.trim) { $0.desk.show(.reading(demo.arriving), text: "youtube.com/watch?v=aurora") })
        await shoot("trim-whole", light, demo.model(.trim) { demo.lay(demo.aurora, on: $0, picture: 1, at: 0) { _ in } })
        await shoot("trim-chapters", light, demo.model(.trim) {
            demo.lay(demo.aurora, on: $0, picture: 1, at: 380) { trim in
                trim.take(ClipRange(start: 330, end: 471), name: "All over the sky")
                trim.side = .chapters
                trim.saving = .sound
            }
        })
        await shoot("trim-upright", dark, demo.model(.trim) {
            demo.lay(demo.upright, on: $0, picture: 3, at: 21) { trim in trim.change { $0.choose(ClipRange(start: 12, end: 38.5)) } }
        })
        await shoot("trim-large", light, demo.model(.trim) {
            demo.lay(demo.aurora, on: $0, picture: 1, at: 341) { trim in trim.change { $0.choose(ClipRange(start: 316.4, end: 392)) } }
        }, size: NSSize(width: 1440, height: 870))
        await shoot("video-dark", dark, demo.model(.video) { watching($0, 2160) })
        await shoot("audio", light, demo.model(.audio) { $0.desk.show(.ready(demo.lanterns), text: "youtube.com/watch?v=paper-lanterns", quality: 1080) })
        await shoot("audio-small", light, demo.model(.audio) { $0.desk.show(.ready(demo.lanterns), text: "youtube.com/watch?v=paper-lanterns", quality: 1080) },
                    size: NSSize(width: 960, height: 660))
        await shoot("spotify", light, demo.model(.spotify) { $0.spotify.show(demo.drive, matches: demo.matches, chosen: demo.chosen, text: "open.spotify.com/playlist/late-drive-home") })
        await shoot("spotify-dark", dark, demo.model(.spotify) { $0.spotify.show(demo.drive, matches: demo.matches, chosen: demo.chosen, text: "open.spotify.com/playlist/late-drive-home") })
        func reel(_ model: AppModel, wantsSound: Bool = false) {
            model.instagram.show(.ready(demo.balloon), text: "instagram.com/reel/DtinKettle01", quality: 1080)
            model.instagram.wantsSound = wantsSound
        }
        await shoot("instagram", light, demo.model(.instagram) { reel($0) })
        await shoot("instagram-dark", dark, demo.model(.instagram) { reel($0) })
        await shoot("instagram-sound", dark, demo.model(.instagram) { reel($0, wantsSound: true) })
        await shoot("instagram-post", light, demo.model(.instagram) {
            $0.instagram.show(.list(demo.evenings), text: "instagram.com/p/CtinKettle02")
            $0.instagram.chosen.remove("evening2")
        })
        await shoot("instagram-small-post", dark, demo.model(.instagram) {
            $0.instagram.show(.list(demo.evenings), text: "instagram.com/p/CtinKettle02")
            $0.instagram.wantsSound = true
        }, size: NSSize(width: 960, height: 660))
        await shoot("instagram-start", light, demo.model(.instagram) { _ in })
        await shoot("instagram-reading", light, demo.model(.instagram) {
            $0.instagram.show(.reading(.init(link: .instagram(InstagramPost(kind: .reel, id: "DtinKettle01")))), text: "instagram.com/reel/DtinKettle01")
        })
        await shoot("instagram-hidden", light, demo.model(.instagram) { $0.instagram.show(.failed(Problem(.age, details: "ERROR: [Instagram]", site: .instagram)), text: "instagram.com/reel/hidden") })
        await shoot("instagram-small", light, demo.model(.instagram) { reel($0) }, size: NSSize(width: 960, height: 660))
        await shoot("instagram-small-sound", light, demo.model(.instagram) { reel($0, wantsSound: true) }, size: NSSize(width: 960, height: 660))
        await shoot("downloads", light, demo.model(.downloads) { _ in })
        UserDefaults.standard.set(true, forKey: Pref.downloadsAsList)
        await shoot("downloads-list", dark, demo.model(.downloads) { _ in })
        UserDefaults.standard.removeObject(forKey: Pref.downloadsAsList)
        await shoot("player", light, demo.model(.home) { $0.pretend(playing: demo.single(.show), open: true) })
        await shoot("player-list", light, demo.model(.home) { $0.pretend(playing: demo.concert(.show), open: true) })
        await shoot("player-end", dark, demo.model(.home) { $0.pretend(playing: demo.single(.after), open: true) })
        await shoot("film", dark, demo.model(.home) { $0.pretend(playing: demo.cinema, open: true) })
        await shoot("player-small", dark, demo.model(.home) { $0.pretend(playing: demo.single(.show), open: true) }, size: NSSize(width: 960, height: 660))
        await shoot("home-small", light, demo.model(.home) { _ in }, size: NSSize(width: 960, height: 660))
        await shoot("home-crowded", dark, demo.model(.home) {
            $0.updater.pretend(.ready, demo.news)
            $0.pretend(playing: demo.single(.show), open: false)
        }, size: NSSize(width: 960, height: 660))
        await shoot("start", light, demo.model(.video) { _ in })
        await shoot("start-dark", dark, demo.model(.spotify) { _ in })
        await shoot("versions", dark, demo.model(.video) {
            UserDefaults.standard.set(true, forKey: Pref.showVersions)
            watching($0)
            $0.desk.version = demo.aurora.versions.first { $0.video == .av1 }
        })
        UserDefaults.standard.removeObject(forKey: Pref.showVersions)
        await shoot("playlist", light, demo.model(.video) { $0.desk.show(.list(demo.videos), text: "youtube.com/playlist?list=weekend-builds") })
        await shoot("search", light, demo.model(.video) { $0.desk.show(.search(demo.nightSkies), text: demo.nightSkies.words) })
        await shoot("search-songs", dark, demo.model(.audio) { $0.desk.show(.search(demo.lanternSongs), text: demo.lanternSongs.words) })
        await shoot("problem", light, demo.model(.video) { $0.desk.show(.failed(Problem(.privateVideo, details: "ERROR: Private video")), text: "youtube.com/watch?v=private") })
        let setup = demo.model(.video) { _ in }
        setup.tools.pretend(.installing, rows: demo.toolRows, versions: [:])
        await shootSheet("setup", light, SetupSheet().environmentObject(setup).environmentObject(setup.tools))
        let ready = demo.model(.video) { _ in }
        ready.tools.pretend(.ready, rows: [:], versions: demo.versions)
        ready.updater.pretend(.newest)
        for page in SettingsWindow.Page.allCases {
            let window = SettingsWindow.make(ready)
            (window.contentViewController as? SettingsWindow.Tabs)?.show(page)
            await photograph(window, "settings-\(page.rawValue)", page == .tools ? dark : light)
        }
        await shootSheet("uninstall", light, UninstallSheet(example: demo.leaving).environmentObject(ready))
        await shootSheet("phone", light, PhoneSheet().environmentObject(ready).environmentObject(demo.phone))
        await shootSheet("phone-shortcut", dark, PhoneSheet(page: .shortcut).environmentObject(ready).environmentObject(demo.phone))
        await shootSheet("phone-off", light, PhoneSheet().environmentObject(ready).environmentObject(PhoneDesk()))
        ready.updater.pretend(.ready, demo.news, from: "1.2.2")
        await shootSheet("update", light, UpdateSheet().environmentObject(ready).environmentObject(ready.updater).environmentObject(ready.queue))
        await shootSheet("move", light, MoveSheet().environmentObject(ready))
        await shootSheet("update-dark", dark, UpdateSheet().environmentObject(ready).environmentObject(ready.updater).environmentObject(ready.queue))
        await shootPage("phone-page", dark)
        await shootPage("phone-page-light", light)
    }

    /// The page on a phone, served by the real server and drawn by the engine an iPhone uses.
    private func shootPage(_ name: String, _ appearance: NSAppearance?) async {
        guard isWanted(name) else { return }
        let model = demo.model(.downloads) { _ in }
        demo.fill(model.phone, from: model.queue)
        let desk = model.phone, ports = AsyncStream<UInt16>.makeStream()
        let server = PhoneServer(secret: demo.secret, names: ["127.0.0.1"], news: { if case .listening(let port) = $0 { ports.continuation.yield(port) } },
                                 answer: { await desk.answer($0) })
        server.start(on: nil)
        defer { server.stop() }
        var waiting = ports.stream.makeAsyncIterator()
        guard let port = await waiting.next(), let page = URL(string: "http://127.0.0.1:\(port)/\(demo.secret)/") else { return }
        // Twice as large, so the picture is as sharp as a phone's screen.
        let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 780, height: 1688))
        view.appearance = appearance
        view.pageZoom = 2
        view.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 26_2 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.2 Mobile/15E148 Safari/604.1"
        // Pages that nobody can see don't ask for news.
        let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        view.load(URLRequest(url: page))
        try? await Task.sleep(for: .seconds(4))
        guard let picture = try? await view.takeSnapshot(configuration: nil), let data = picture.tiffRepresentation else { return print("PAGE \(name) has no picture") }
        try? NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:])?.write(to: output.appending(path: "\(name).png"))
    }

    private func shoot(_ name: String, _ appearance: NSAppearance?, _ model: AppModel, size: NSSize = NSSize(width: 1240, height: 820)) async {
        let window = AppDelegate.window(for: RootView().environmentObject(model))
        window.setContentSize(size)
        await photograph(window, name, appearance)
    }

    private func shootSheet(_ name: String, _ appearance: NSAppearance?, _ view: some View) async {
        let hosting = NSHostingController(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        let window = NSWindow(contentViewController: hosting)
        window.styleMask = [.titled, .closable]
        window.title = "Encore"
        await photograph(window, name, appearance)
    }

    private func photograph(_ window: NSWindow, _ name: String, _ appearance: NSAppearance?) async {
        guard isWanted(name) else { return }
        window.appearance = appearance
        window.isReleasedWhenClosed = false
        // On a Retina screen if there is one, because its pictures are twice as sharp.
        if let screen = NSScreen.screens.max(by: { $0.backingScaleFactor < $1.backingScaleFactor }) {
            let room = screen.visibleFrame
            window.setFrameOrigin(NSPoint(x: room.midX - window.frame.width / 2, y: max(room.minY, room.midY - window.frame.height / 2)))
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window.makeFirstResponder(nil)
        try? await Task.sleep(for: .seconds(1.6))
        let done = output.appending(path: "\(name).done")
        print("SHOT \(name) \(window.windowNumber)")
        fflush(stdout)
        for _ in 0..<60 where !FileManager.default.fileExists(atPath: done.path) { try? await Task.sleep(for: .milliseconds(100)) }
        window.orderOut(nil)
    }
}

/// Invented videos, songs and artists.
@MainActor
private struct Demo {
    let artwork: URL
    private func video(_ number: Int) -> URL { artwork.appending(path: "v\(number).jpg") }
    private func cover(_ number: Int) -> URL { artwork.appending(path: String(format: "c%02d.jpg", number)) }

    private func stream(_ id: String, _ height: Int, _ codec: VideoCodec, fps: Double = 60, mb: Double, hdr: Bool = false, seconds: Double = 768) -> MediaStream {
        var stream = MediaStream(id: id)
        stream.height = height
        stream.width = height * 16 / 9
        stream.fps = fps
        stream.video = codec
        stream.isHDR = hdr
        stream.bytes = Int64(mb * 1_000_000)
        stream.kbps = mb * 8000 / seconds
        stream.note = "\(height)p"
        return stream
    }

    var aurora: MediaInfo {
        var info = MediaInfo(id: "aurora", page: URL(string: "https://www.youtube.com/watch?v=aurora")!, title: "Northern lights over Jasper, filmed in one night",
                             channel: "Slow Light Films", duration: 768, artwork: video(1), isYouTube: true)
        info.streams = [
            stream("701", 2160, .av1, mb: 1840, hdr: true), stream("401", 2160, .av1, mb: 1510), stream("315", 2160, .vp9, mb: 2050),
            stream("400", 1440, .av1, mb: 820), stream("308", 1440, .vp9, mb: 990),
            stream("299", 1080, .h264, mb: 398), stream("399", 1080, .av1, mb: 331), stream("303", 1080, .vp9, mb: 362),
            stream("298", 720, .h264, mb: 222), stream("135", 480, .h264, fps: 30, mb: 74), stream("134", 360, .h264, fps: 30, mb: 38),
            stream("133", 240, .h264, fps: 30, mb: 21), stream("160", 144, .h264, fps: 30, mb: 11),
        ]
        var sound = MediaStream(id: "140")
        sound.audio = "mp4a.40.2"
        sound.kbps = 129
        sound.bytes = 12_400_000
        info.streams.append(sound)
        info.storyboards = [reel(1, 768)]
        info.chapters = [("Blue hour", 0.0, 118.0), ("First stars", 118, 236), ("The lights begin", 236, 330), ("All over the sky", 330, 471), ("On the lake", 471, 640), ("Dawn", 640, 768)]
            .map { Chapter(title: $0.0, start: $0.1, end: $0.2) }
        info.heat = heat(768, [(0.48, 0.035, 1), (0.62, 0.03, 0.72), (0.33, 0.04, 0.42), (0.86, 0.05, 0.3)])
        return info
    }

    var lighthouse: MediaInfo {
        var info = MediaInfo(id: "lighthouse", page: URL(string: "https://www.youtube.com/watch?v=lighthouse")!, title: "The lighthouse keeper's morning",
                             channel: "Slow Light Films", duration: 540, artwork: video(3), isYouTube: true)
        info.streams = [stream("400", 1440, .av1, mb: 510, seconds: 540), stream("299", 1080, .h264, mb: 280, seconds: 540), stream("298", 720, .h264, mb: 150, seconds: 540)]
        info.storyboards = [reel(3, 540)]
        info.heat = heat(540, [(0.38, 0.03, 1), (0.71, 0.04, 0.6)])
        info.words = WordsSource(address: URL(string: "https://www.youtube.com/words")!, language: "en", isAutomatic: true)
        return info
    }

    /// A film made for phones.
    var upright: MediaInfo {
        var info = MediaInfo(id: "upright", page: URL(string: "https://www.youtube.com/shorts/upright")!, title: "One minute with the light on",
                             channel: "Slow Light Films", duration: 58, artwork: video(3), isYouTube: true)
        info.streams = [(1920, 1080), (1280, 720)].map { height, width in
            var stream = MediaStream(id: "\(height)")
            (stream.height, stream.width, stream.video, stream.fps) = (height, width, .h264, 60)
            return stream
        }
        info.storyboards = [reel(3, 58)]
        return info
    }

    private func upright(_ number: Int) -> URL { artwork.appending(path: "u\(number).jpg") }

    /// The sizes Instagram has these days. Only the middle one plays everywhere as it is.
    private func reelStreams(_ seconds: Double) -> [MediaStream] {
        let pictures = [(1080, 1920, VideoCodec.vp9, 2300.0), (720, 1280, .h264, 1950), (540, 960, .vp9, 430)].map { width, height, codec, kbps in
            var stream = MediaStream(id: "\(width)")
            (stream.width, stream.height, stream.video, stream.kbps, stream.fps) = (width, height, codec, kbps, 30)
            stream.bytes = Int64(kbps * 125 * seconds)
            return stream
        }
        var sound = MediaStream(id: "sound")
        (sound.audio, sound.kbps, sound.bytes) = ("mp4a.40.5", 96, Int64(96 * 125 * seconds))
        return pictures + [sound]
    }

    /// A reel, the way Instagram has them.
    var balloon: MediaInfo {
        var info = MediaInfo(id: "balloon", page: InstagramPost(kind: .reel, id: "DtinKettle01").page, title: "Floating home before dark 🎈", channel: "@tinkettle.travel", duration: 42,
                             artwork: upright(4), isYouTube: false)
        info.artist = "Tin Kettle Travel"
        info.caption = "Floating home before dark 🎈\nWe left at six and landed next to a very surprised sheep. Margaret, thank you for the tea.\n\nMusic: Low Tide by The Night Ferry #balloon #slowtravel"
        info.streams = reelStreams(42)
        return info
    }

    /// A post with several videos.
    var evenings: PlaylistInfo {
        let post = InstagramPost(kind: .post, id: "CtinKettle02")
        let entries = [(4, 18.0), (6, 27), (3, 31), (1, 22)].enumerated().map { index, evening in
            var media = balloon
            media.title = "Four evenings, four places to sit down"
            media.page = InstagramPost(kind: .post, id: post.id, item: index + 1).page
            media.artwork = upright(evening.0)
            media.duration = evening.1
            media.siblings = 4
            return PlaylistEntry(id: "evening\(index + 1)", page: media.page, title: media.title, channel: media.channel, duration: evening.1, artwork: media.artwork, media: media)
        }
        return PlaylistInfo(id: post.id, page: post.page, title: "Four evenings, four places to sit down", channel: "@tinkettle.travel", entries: entries)
    }

    /// The video as it looks before YouTube has told all about it.
    var arriving: MediaDesk.Preview { .init(link: .video(id: "aurora", list: nil, music: false), title: aurora.title, channel: aurora.channel, artwork: video(1)) }

    /// Twenty-five frames of a film on one sheet, the way YouTube keeps them.
    private func reel(_ number: Int, _ seconds: Double) -> Storyboard {
        Storyboard(width: 320, height: 180, columns: 5, rows: 5, count: 25, interval: seconds / 25, sheets: [artwork.appending(path: "reel\(number).jpg")])
    }

    /// Everyone sees the start, and then a few moments stand out.
    private func heat(_ seconds: Double, _ peaks: [(place: Double, width: Double, height: Double)]) -> [HeatSpot] {
        (0..<100).map { index in
            let place = Double(index) / 100
            let hills = peaks.map { $0.height * exp(-pow((place - $0.place) / $0.width, 2)) }.max() ?? 0
            let value = max(hills, exp(-place * 38), 0.13 + 0.05 * sin(Double(index) * 0.9) + 0.03 * sin(Double(index) * 2.3))
            return HeatSpot(start: place * seconds, end: (place + 0.01) * seconds, value: min(1, value))
        }
    }

    private var said: [SpokenLine] {
        [(171.0, "Every morning I climb a hundred and forty steps."), (177.4, "You stop counting after the first winter."), (182.0, "Then you start again after the second."),
         (187.3, "And right before the sun is up,"), (191.8, "there is this one minute"), (195.2, "when the lamp and the sky have the same colour."), (201.0, "Nobody on the ships can tell them apart."),
         (207.5, "I wait for that minute every single day."), (214.6, "Then I switch off the light"), (218.3, "and put the kettle on."), (223.0, "People ask if it gets lonely."), (228.7, "I tell them to come up and see.")]
            .enumerated().map { index, line in SpokenLine(id: index, start: line.0, end: line.0 + 4.4, text: line.1) }
    }

    /// Puts a video on the cutting table, as if its preview had stopped at this moment.
    func lay(_ media: MediaInfo, on model: AppModel, picture: Int, at now: Double, _ work: (TrimDesk) -> Void) {
        model.desk.show(.ready(media), text: media.page.absoluteString.replacingOccurrences(of: "https://www.", with: ""), quality: 1080)
        model.trim.open(media)
        model.trim.pretend(still: NSImage(contentsOf: video(picture)), words: media.words == nil ? [] : said, at: now)
        work(model.trim)
    }

    var lanterns: MediaInfo {
        var info = MediaInfo(id: "lanterns", page: URL(string: "https://www.youtube.com/watch?v=lanterns")!, title: "Paper Lanterns, live in the garden",
                             channel: "Mara Quill", duration: 2712, artwork: cover(2), isYouTube: true)
        info.chapters = ["Opening", "Paper Lanterns", "Low Tide", "Copper Wire", "Garden Song", "Last Bus", "Encore"].enumerated().map {
            Chapter(title: $0.element, start: Double($0.offset) * 380, end: Double($0.offset + 1) * 380)
        }
        var aac = MediaStream(id: "140")
        aac.audio = "mp4a.40.2"
        aac.kbps = 129
        aac.bytes = 43_900_000
        var opus = MediaStream(id: "251")
        opus.audio = "opus"
        opus.kbps = 134
        opus.bytes = 45_600_000
        info.streams = [aac, opus]
        return info
    }

    private let songs: [(String, String, Double, Int)] = [
        ("Glass Harbour", "The Night Ferry", 224, 3), ("Copper Wire", "Mara Quill", 198, 5), ("Tail Lights", "Owen & the Atlas", 241, 9),
        ("Slow Weather", "June Harrow", 263, 6), ("Paper Lanterns", "Mara Quill", 272, 2), ("Northbound", "Static Meadow", 211, 4),
        ("Second Sunrise", "Polar Radio", 236, 11), ("Low Tide", "The Night Ferry", 189, 7), ("Windows Down", "Kit Marlowe Trio", 205, 8),
        ("Violet Hour", "June Harrow", 254, 10), ("Parking Lot Stars", "Static Meadow", 218, 12), ("Last Bus", "Mara Quill", 231, 5),
    ]

    var drive: SpotifyCollection {
        let tracks = songs.enumerated().map { index, song in
            SpotifyTrack(id: "demo\(index)", title: song.0, artists: [song.1], duration: song.2, artwork: cover(song.3))
        }
        return SpotifyCollection(kind: .playlist, id: "demo", name: "Late Drive Home", owner: "Vraj", artwork: cover(1), tracks: tracks)
    }

    var chosen: Set<String> { Set(drive.tracks.map(\.id)) }

    var matches: [String: SpotifyDesk.Match] {
        var result: [String: SpotifyDesk.Match] = [:]
        for (index, track) in drive.tracks.enumerated() {
            let match = SongMatch(candidate: SongCandidate(id: "abcdefghij\(index % 10)", title: track.title, channel: track.artistLine), verdict: .accept, score: 1)
            result[track.id] = index == 3 ? .unsure(match) : (index == 6 ? .missing : .found(match))
        }
        return result
    }

    // MARK: The player

    private func item(_ kind: HistoryItem.Kind, _ title: String, _ subtitle: String, _ summary: String) -> HistoryItem {
        HistoryItem(id: UUID(), kind: kind, title: title, subtitle: subtitle, summary: summary, files: [], folder: "", bytes: 0, date: Date())
    }

    /// One moment of a song, as the skyline would show it.
    private var beat: LightBoard {
        let bars: [Double] = [0.58, 0.76, 0.52, 0.66, 0.90, 0.60, 0.42, 0.72, 0.55, 0.82, 0.47, 0.64, 0.38, 0.70, 0.52, 0.34, 0.60, 0.44, 0.28, 0.52, 0.36, 0.46, 0.24, 0.40, 0.30, 0.18, 0.34, 0.22, 0.14, 0.20]
        return LightBoard(frozen: LightCue(low: 0.7, mid: 0.6, high: 0.7, bars: bars, time: 3.42, power: 1))
    }

    var news: AppRelease {
        AppRelease(tag: "v1.3.0", notes: [.init(title: "Reels from Instagram", text: "Paste a link to a reel and save the video in full 1080p, or only its sound."),
                                          .init(title: "Posts with several videos", text: "Tick the ones you want, or take them all at once."),
                                          .init(title: "Trim a reel, too", text: "Put it on the timeline for a shorter part, a square one or a GIF.")], bytes: 8_100_000)
    }

    func concert(_ scene: StageModel.Scene) -> StageModel {
        let pieces = songs.enumerated().map { index, song in
            StagePiece(id: index, file: URL(filePath: "/demo/\(index).m4a"), title: song.0, artist: song.1, duration: song.2)
        }
        let stage = StageModel(item(.collection, "Late Drive Home", "Spotify", "12 songs"), list: SetList(pieces, startingAt: 2), board: beat)
        let covers = Dictionary(uniqueKeysWithValues: songs.enumerated().compactMap { index, song in NSImage(contentsOf: cover(song.3)).map { (index, $0) } })
        stage.pretend(scene, covers: covers, position: 97)
        return stage
    }

    func single(_ scene: StageModel.Scene) -> StageModel {
        let piece = StagePiece(id: 0, file: URL(filePath: "/demo/lanterns.m4a"), title: "Paper Lanterns", artist: "Mara Quill", duration: 272)
        let stage = StageModel(item(.audio, "Paper Lanterns", "Mara Quill", "M4A audio"), list: SetList([piece]), board: beat)
        stage.pretend(scene, covers: NSImage(contentsOf: cover(2)).map { [0: $0] } ?? [:], position: 141)
        return stage
    }

    var cinema: StageModel {
        let piece = StagePiece(id: 0, file: URL(filePath: "/demo/aurora.mp4"), title: "Northern lights over Jasper, filmed in one night", artist: "Slow Light Films", duration: 768)
        let stage = StageModel(item(.video, piece.title, piece.artist, "4K video"), list: SetList([piece]))
        stage.pretend(.show, covers: NSImage(contentsOf: video(1)).map { [0: $0] } ?? [:], position: 304)
        return stage
    }

    var videos: PlaylistInfo {
        let titles = [("How a film projector works", 5, 612.0), ("Building a balloon from tissue paper", 4, 845), ("A night walk in the rain", 2, 1920),
                      ("The lighthouse keeper's morning", 3, 540), ("Camping under the Milky Way", 6, 1284), ("Northern lights over Jasper", 1, 768)]
        return PlaylistInfo(id: "demo", page: URL(string: "https://www.youtube.com/playlist?list=demo")!, title: "Weekend watching", channel: "Slow Light Films",
                            entries: titles.enumerated().map { PlaylistEntry(id: "v\($0.offset)", page: URL(string: "https://www.youtube.com/watch?v=v\($0.offset)")!, title: $0.element.0,
                                                                             channel: "Slow Light Films", duration: $0.element.2, artwork: video($0.element.1)) })
    }

    var nightSkies: SearchPage {
        let finds: [(String, String, Double, Double, String, Int)] = [
            ("Camping under the Milky Way, four nights in the dunes", "Slow Light Films", 1284, 1_240_000, "3 years ago", 6),
            ("Northern lights over Jasper, filmed in one night", "Slow Light Films", 768, 846_000, "8 months ago", 1),
            ("Last light at the lighthouse, first stars over the sea", "Harbour Club", 3723, 97_400, "2 years ago", 3),
            ("Floating home before dark, a balloon diary", "Tin Kettle Travel", 845, 34_100, "5 months ago", 4),
            ("Night walk in the rain, one hour, no talking", "Owl Hour Walks", 3612, 2_430_000, "4 years ago", 2),
            ("Showing the night sky with a hand-cranked projector", "Bench Notes", 612, 8_150, "3 weeks ago", 5),
        ]
        let results = finds.enumerated().map { index, find in
            SearchResult(id: "night\(index)", title: find.0, channel: find.1, duration: find.2, views: find.3, age: find.4, artwork: video(find.5))
        }
        return SearchPage(words: "night skies", kind: .videos, results: results, phase: .found)
    }

    var lanternSongs: SearchPage {
        let finds: [(String, String, String, Double, Int)] = [
            ("Paper Lanterns", "Mara Quill", "Garden Tapes", 272, 2), ("Lanterns over the Harbour", "The Night Ferry", "Last Boat Home", 224, 4),
            ("A Lantern on the Fourth Floor", "Polar Radio", "Small Windows", 236, 11), ("Count the Lanterns", "Owen & the Atlas", "Ring Road Songs", 241, 1),
            ("Lantern Moon", "June Harrow", "Slow Weather", 263, 6), ("Neon Lantern Stairs", "Static Meadow", "Stairwell Tapes", 218, 8),
            ("Lanterns at Low Water", "The Night Ferry", "Last Boat Home", 189, 9), ("Put Out the Lantern", "Polar Radio", "Small Windows", 205, 3),
            ("Leaf and Lantern", "Mara Quill", "Garden Tapes", 198, 5), ("Lantern Feathers", "June Harrow", "Slow Weather", 254, 10),
        ]
        let results = finds.enumerated().map { index, find in
            SearchResult(id: "song\(index)", title: find.0, channel: find.1, duration: find.3, album: find.2, isSong: true, artwork: cover(find.4))
        }
        return SearchPage(words: "lanterns", kind: .songs, results: results, phase: .found)
    }

    var toolRows: [HelperKind: HelperTools.Row] {
        [.ytdlp: .init(received: 55_660_414, total: 55_660_414, isDone: true), .ffmpeg: .init(received: 20_400_000, total: 32_904_768),
         .deno: .init(received: 9_100_000, total: 39_730_351)]
    }
    var leaving: [Uninstaller.Part] {
        [.init(kind: .app, title: "Encore", detail: "Moves to the Trash", bytes: 8_400_000),
         .init(kind: .tools, title: "Download tools", detail: "yt-dlp, FFmpeg and Deno", bytes: 334_000_000),
         .init(kind: .library, title: "History, covers and unfinished downloads", detail: "Encore's own notes, not your files", bytes: 6_100_000),
         .init(kind: .settings, title: "Settings", detail: "Folders, formats and shortcuts", bytes: 0),
         .init(kind: .downloads, title: "Videos and songs you saved", detail: "58 files", bytes: 4_720_000_000, isOptional: true)]
    }
    var versions: [HelperKind: String] { [.ytdlp: "2026.12.12", .ffmpeg: "8.1.3-2", .deno: "2.9.9"] }

    var phone: PhoneDesk {
        let desk = PhoneDesk()
        connect(desk)
        return desk
    }

    let secret = "k7m2xw9pq4rtd8hvc3ny6bfg5sze"

    /// An address from no real network, with a made-up secret.
    private func connect(_ desk: PhoneDesk, _ items: [PhoneDesk.Item] = []) {
        desk.pretend(number: "192.168.1.20", name: "Studio-Mac.local", port: 51515, secret: secret, mac: "Studio Mac", items: items)
    }

    /// Links that came from a phone: the first one is still on its way.
    func fill(_ desk: PhoneDesk, from queue: DownloadQueue) {
        func item(_ title: String, _ note: String, _ stage: PhoneDesk.Item.Stage, _ picture: URL) -> PhoneDesk.Item {
            PhoneDesk.Item(link: .playlist(id: "demo"), title: title, note: note, stage: stage, picture: try? Data(contentsOf: picture))
        }
        connect(desk, [
            item("Northern lights over Jasper, filmed in one night", "Slow Light Films, 4K video", queue.items.first.map { .queued($0.id) } ?? .opened, video(1)),
            item("The lighthouse keeper's morning", "Slow Light Films, 1080p video", .saved("Saved, 688 MB"), video(3)),
            item("Copper Wire", "Mara Quill, M4A song", .saved("Saved, 3.2 MB"), cover(5)),
        ])
    }

    // MARK: Downloads

    private func request(_ title: String, _ subtitle: String, _ picture: URL, _ work: DownloadRequest.Work, group: GroupInfo? = nil, position: Int? = nil) -> DownloadRequest {
        DownloadRequest(page: URL(string: "https://www.youtube.com/watch?v=demo")!, title: title, subtitle: subtitle, artwork: picture, duration: 240,
                        work: work, folder: Pref.folder(forMusic: false), group: group, position: position)
    }

    var items: [Download] {
        var film = VideoOptions()
        film.shortSide = 2160
        var hd = VideoOptions()
        hd.shortSide = 1080
        let first = Download(request("Northern lights over Jasper, filmed in one night", "Slow Light Films", video(1), .video(film)))
        first.pretend(.downloading, fraction: 0.78, speed: 38_400_000, secondsLeft: 11, received: 1_435_000_000, total: 1_840_000_000)
        let second = Download(request("The lighthouse keeper's morning", "Slow Light Films", video(3), .video(hd)))
        second.pretend(.downloading, fraction: 0.64, speed: 21_700_000, secondsLeft: 11, received: 264_000_000, total: 412_000_000)
        let joining = Download(request("How a film projector works", "Bench Notes", video(5), .video(hd)))
        joining.pretend(.finishing("Joining picture and sound", nil), fraction: 1)
        let info = GroupInfo(id: UUID(), name: "Late Drive Home", artwork: cover(1), isSpotify: true, count: 24)
        let group = (0..<24).map { index -> Download in
            let song = songs[index % songs.count]
            let item = Download(request(song.0, song.1, cover(song.3), .song(SpotifyTrack(id: "x\(index)", title: song.0, artists: [song.1], duration: song.2), nil, .m4a, bitrate: 320), group: info, position: index + 1))
            if index < 7 { item.pretend(.done, fraction: 1) } else if index < 12 { item.pretend(.downloading, fraction: 0.3, speed: 2_900_000, secondsLeft: 2) }
            return item
        }
        let failed = Download(request("Members meeting, December", "Harbour Club", video(4), .video(hd)))
        failed.pretend(.failed(Problem(.privateVideo, details: "ERROR: Private video")), fraction: 0)
        return [first, second] + group + [joining, failed]
    }

    var saved: [HistoryItem] {
        func entry(_ kind: HistoryItem.Kind, _ title: String, _ subtitle: String, _ summary: String, _ mb: Double, _ picture: URL, hours: Double) -> HistoryItem {
            let id = UUID()
            try? FileManager.default.copyItem(at: picture, to: Places.artwork.appending(path: "\(id).jpg"))
            // The entry points at its own picture so it counts as a file that's still there.
            return HistoryItem(id: id, kind: kind, title: title, subtitle: subtitle, summary: summary, files: [Places.artwork.appending(path: "\(id).jpg").path],
                               folder: Places.artwork.path, bytes: Int64(mb * 1_000_000), date: Date().addingTimeInterval(-hours * 3600), artwork: "\(id).jpg")
        }
        return [entry(.audio, "Paper Lanterns", "Mara Quill", "M4A audio", 4.4, cover(2), hours: 0.1),
                entry(.video, "Camping under the Milky Way", "Slow Light Films", "4K video", 1420, video(6), hours: 0.4),
                entry(.video, "Floating home before dark", "Tin Kettle Travel", "GIF", 18, video(4), hours: 0.8),
                entry(.collection, "Sunday Records", "Spotify", "31 songs", 142, cover(7), hours: 1.2),
                entry(.audio, "Copper Wire", "Mara Quill", "FLAC audio", 21, cover(5), hours: 30),
                entry(.video, "A night walk in the rain", "Slow Light Films", "1080p video", 688, video(2), hours: 31),
                entry(.song, "Glass Harbour", "The Night Ferry", "M4A song", 3.6, cover(3), hours: 32),
                entry(.video, "Showing the night sky", "Bench Notes", "720p video", 236, video(5), hours: 33),
                entry(.collection, "Garden Tapes", "Spotify", "12 songs", 51, cover(9), hours: 76)]
    }

    func model(_ section: AppSection, _ prepare: (AppModel) -> Void) -> AppModel {
        let isDownloads = section == .downloads || section == .home
        let tools = HelperTools()
        tools.pretend(.ready, rows: [:], versions: versions)
        let model = AppModel(tools: tools, history: HistoryStore(items: isDownloads ? saved : []), pretending: section == .home ? Array(items[1...1]) : (section == .downloads ? items : []))
        model.section = section
        if section == .downloads { connect(model.phone) }
        prepare(model)
        return model
    }
}
#else
enum Snapshots {
    static func runIfAsked() -> Bool { false }
}
#endif
