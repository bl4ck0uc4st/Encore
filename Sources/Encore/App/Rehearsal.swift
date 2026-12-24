import AppKit
import SwiftUI

#if DEBUG
/// Debug builds can play a song and a film in the real window and say what happened, to try the player on a
/// machine nobody sits at: Encore --rehearse <song> <film> <output folder>
@MainActor
enum Rehearsal {
    static func runIfAsked() -> Bool {
        let words = CommandLine.arguments
        guard let flag = words.firstIndex(of: "--rehearse"), words.indices.contains(flag + 3) else { return false }
        let song = URL(filePath: words[flag + 1]), film = URL(filePath: words[flag + 2]), output = URL(filePath: words[flag + 3], directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        Places.override = URL.temporaryDirectory.appending(path: "EncoreRehearsal", directoryHint: .isDirectory)
        Places.create()
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        Task { @MainActor in
            await perform(song, film, output)
            exit(0)
        }
        app.run()
        return true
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
        let window = AppDelegate.window(for: RootView().environmentObject(model))
        window.setContentSize(NSSize(width: 1240, height: 820))
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        func photograph(_ name: String) async {
            say("SHOT \(name) \(window.windowNumber)")
            for _ in 0..<60 where !FileManager.default.fileExists(atPath: output.appending(path: "\(name).done").path) { try? await Task.sleep(for: .milliseconds(100)) }
        }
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
