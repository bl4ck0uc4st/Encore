import AppKit
import SwiftUI

#if DEBUG
/// Debug builds can play a song and a film in the real window and say what happened, to try the player on a
/// machine nobody sits at: Encore --rehearse <song> <film> <output folder>
/// The timeline has its own: Encore --trim <an answer from yt-dlp> <folder with the tools> <output folder>
@MainActor
enum Rehearsal {
    static func runIfAsked() -> Bool {
        let words = CommandLine.arguments
        if let flag = words.firstIndex(of: "--trim"), words.indices.contains(flag + 3) {
            begin(in: words[flag + 3]) { await trim(URL(filePath: words[flag + 1]), URL(filePath: words[flag + 2], directoryHint: .isDirectory), $0) }
            return true
        }
        guard let flag = words.firstIndex(of: "--rehearse"), words.indices.contains(flag + 3) else { return false }
        begin(in: words[flag + 3]) { await perform(URL(filePath: words[flag + 1]), URL(filePath: words[flag + 2]), $0) }
        return true
    }

    private static func begin(in folder: String, _ work: @escaping @MainActor (URL) async -> Void) {
        let output = URL(filePath: folder, directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        Places.override = URL.temporaryDirectory.appending(path: "EncoreRehearsal", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: Places.support)
        Places.create()
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        Task { @MainActor in
            await work(output)
            exit(0)
        }
        app.run()
    }

    private static func open(_ model: AppModel) -> NSWindow {
        let window = AppDelegate.window(for: RootView().environmentObject(model))
        window.setContentSize(NSSize(width: 1240, height: 820))
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        return window
    }

    /// A script outside takes the picture, because only that sees what's really on the screen.
    private static func photograph(_ window: NSWindow, _ name: String, _ output: URL) async {
        say("SHOT \(name) \(window.windowNumber)")
        for _ in 0..<60 where !FileManager.default.fileExists(atPath: output.appending(path: "\(name).done").path) { try? await Task.sleep(for: .milliseconds(100)) }
    }

    /// Opens a video on the timeline, plays the preview, picks a part with the buttons and downloads it.
    private static func trim(_ answer: URL, _ tools: URL, _ output: URL) async {
        guard let data = try? Data(contentsOf: answer), let json = try? JSON(data: data), let page = json["webpage_url"].string.flatMap(URL.init(string:)),
              let info = MediaInfo(json: json, asked: page) else { return say("HEARD no video") }
        try? FileManager.default.removeItem(at: Places.tools)
        try? FileManager.default.createSymbolicLink(at: Places.tools, withDestinationURL: tools)
        PageStore.save(String(decoding: data, as: UTF8.self), for: page)
        let folder = output.appending(path: "Parts", directoryHint: .isDirectory)
        UserDefaults.standard.set(folder.path(percentEncoded: false), forKey: Pref.videoFolder)
        defer { UserDefaults.standard.removeObject(forKey: Pref.videoFolder) }

        let model = AppModel(history: HistoryStore(items: [])), window = open(model), desk = model.trim
        model.tools.check()
        model.desk.show(.ready(info), text: page.absoluteString, quality: info.qualities.first?.shortSide)
        model.section = .trim
        func wait(_ seconds: Double, for something: () -> Bool) async {
            for _ in 0..<Int(seconds * 10) where !something() { try? await Task.sleep(for: .milliseconds(100)) }
        }
        await wait(45) { desk.player.state != .opening && !desk.pictures.isEmpty }
        say("HEARD trim preview=\(desk.player.state) pictures=\(!desk.pictures.isEmpty) tools=\(model.tools.isReady)")
        try? await Task.sleep(for: .seconds(1))
        await photograph(window, "trim-open", output)
        desk.player.play()
        await wait(20) { desk.now > 3 }
        say(String(format: "HEARD trim plays at %.2f", desk.now))
        await photograph(window, "trim-playing", output)
        desk.player.halt()
        desk.player.seek(to: 12.4)
        desk.startHere()
        desk.player.seek(to: 21.9)
        desk.endHere()
        desk.player.seek(to: 15)
        try? await Task.sleep(for: .seconds(1.5))
        say("HEARD trim picked \(desk.plan.ranges.map { "\($0.start) to \($0.end)" })")
        await photograph(window, "trim-picked", output)
        // Return presses the button, as it does for everyone at a keyboard.
        window.makeFirstResponder(nil)
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            if let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
                                           isARepeat: false, keyCode: 36) {
                NSApp.postEvent(event, atStart: false)
            }
        }
        await wait(4) { !model.queue.items.isEmpty }
        say("HEARD trim return: \(model.queue.items.count) downloads, key window \(window.isKeyWindow)")
        if model.queue.items.isEmpty { model.download(desk.requests()) }
        desk.shape = .tall
        desk.framing = 0.3
        model.download(desk.requests())
        await wait(120) { !model.queue.isBusy }
        for item in model.history.items { say("HEARD trim saved \(item.files.first ?? "nothing")") }
        for item in model.queue.items { say("HEARD trim left \(item.status)") }
        await photograph(window, "trim-saved", output)
        model.section = .downloads
        try? await Task.sleep(for: .seconds(1))
        await photograph(window, "trim-downloads", output)
    }

    private static func item(_ file: URL, _ kind: HistoryItem.Kind) -> HistoryItem {
        HistoryItem(id: UUID(), kind: kind, title: file.deletingPathExtension().lastPathComponent, subtitle: "Rehearsal", summary: "", files: [file.path], folder: "", bytes: 0, date: Date())
    }

    private static func say(_ words: String) {
        print(words)
        fflush(stdout)
    }

    private static func perform(_ song: URL, _ film: URL, _ output: URL) async {
        let model = AppModel(history: HistoryStore(items: []), pretending: [])
        let window = open(model)
        func photograph(_ name: String) async { await Self.photograph(window, name, output) }
        for (name, file, kind) in [("song", song, HistoryItem.Kind.audio), ("film", film, .video)] {
            model.play(item(file, kind))
            guard let stage = model.stage else { return say("HEARD \(name) isn't playable") }
            for moment in 1...4 {
                try? await Task.sleep(for: .seconds(2))
                let cue = stage.board.cue(at: Date(), calm: false)
                say(String(format: "HEARD %@ %d scene=%@ playing=%@ at %.2f of %.2f, bass %.2f, bars %@", name, moment, "\(stage.scene)", "\(stage.isPlaying)", stage.position, stage.duration, cue.low,
                           cue.bars.prefix(12).map { String(format: "%.2f", $0) }.joined(separator: " ")))
                await photograph("\(name)-\(moment)")
            }
            window.toggleFullScreen(nil)
            try? await Task.sleep(for: .seconds(3))
            say("HEARD \(name) in full screen: \(window.styleMask.contains(.fullScreen))")
            await photograph("\(name)-full")
            window.toggleFullScreen(nil)
            try? await Task.sleep(for: .seconds(3))
            // Away with the player: the song goes on, the film waits.
            let before = stage.position
            model.hidePlayer()
            try? await Task.sleep(for: .seconds(2))
            say(String(format: "HEARD %@ hidden playing=%@ moved %.2f", name, "\(stage.isPlaying)", stage.position - before))
            await photograph("\(name)-hidden")
            model.showPlayer()
            stage.seek(to: max(0, stage.duration - 1.5))
            if !stage.isPlaying { stage.toggle() }
            try? await Task.sleep(for: .seconds(4))
            say("HEARD \(name) at the end: \(stage.scene)")
            await photograph("\(name)-end")
            stage.toggle()
            try? await Task.sleep(for: .seconds(2.5))
            say(String(format: "HEARD %@ encore: scene=%@ playing=%@ at %.2f", name, "\(stage.scene)", "\(stage.isPlaying)", stage.position))
            model.closePlayer()
            say("HEARD \(name) closed: \(model.stage == nil)")
            try? await Task.sleep(for: .seconds(0.6))
        }
    }
}
#endif
