import AppKit
import SwiftUI

#if DEBUG
/// Temporary. Presses real keys in the search screens and prints what they did.
@MainActor
enum KeyCheck {
    private static func say(_ text: String) {
        print("USING keys: \(text)")
        fflush(stdout)
    }

    private static func state(_ model: AppModel) -> String {
        switch model.desk.state {
        case .empty: return "empty"
        case .reading(let preview): return "reading \(preview.title ?? "-")"
        case .ready(let media): return "ready \(media.id)"
        case .list: return "list"
        case .search(let page): return "search '\(page.words)' \(page.phase) \(page.results.count)"
        case .failed(let problem): return "failed \(problem.kind)"
        }
    }

    static func run(_ model: AppModel, _ video: MediaInfo, _ player: StageModel) async {
        model.tools.pretend(.installing, rows: [:], versions: [:])
        model.desk.find = { words, _ in
            try await Task.sleep(for: .milliseconds(200))
            return [SearchResult(id: "abcdefghijk", title: "Found \(words)", channel: "C"), SearchResult(id: "bbcdefghijk", title: "Second", channel: "C"),
                    SearchResult(id: "cbcdefghijk", title: "Third", channel: "C")]
        }
        let window = AppDelegate.window(for: RootView().environmentObject(model))
        window.setContentSize(NSSize(width: 1100, height: 700))
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window.makeFirstResponder(nil)
        try? await Task.sleep(for: .seconds(1.2))

        func wait(_ milliseconds: Int) async { try? await Task.sleep(for: .milliseconds(milliseconds)) }
        func responder() -> String { window.firstResponder.map { String("\(type(of: $0))".prefix(26)) } ?? "none" }
        func press(_ characters: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = []) async {
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                if let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                                windowNumber: window.windowNumber, context: nil, characters: characters, charactersIgnoringModifiers: characters,
                                                isARepeat: false, keyCode: code) { NSApp.sendEvent(event) }
            }
            await wait(350)
        }
        func down() async { await press("\u{F701}", 125, [.numericPad, .function]) }
        func up() async { await press("\u{F700}", 126, [.numericPad, .function]) }
        func enter(_ flags: NSEvent.ModifierFlags = []) async { await press("\r", 36, flags) }
        func escape() async { await press("\u{1B}", 53) }
        func field() async { NotificationCenter.default.post(name: .focusLinkField, object: nil); await wait(400) }
        func report(_ what: String) {
            say("\(what) -> \(state(model)) | picked \(model.desk.picked ?? "-") | queue \(model.queue.items.count) | field '\(model.desk.text)' | \(model.stage == nil ? "" : "player on top | ")\(responder())")
        }
        report("start")
        await down(); await down(); report("down down")
        await up(); report("up")
        await enter(.command); report("command return")
        await enter(.command); report("command return again")
        await enter(); report("return")
        await escape(); report("A escape")
        await down(); report("A down after coming back")
        await down(); await up(); await up(); report("A down up up")
        await field(); await press("w", 13); await press("x", 7); report("typed wx in the field")
        await enter(); await wait(700); report("B return in the field")
        await down(); report("B down")
        await down(); await down(); report("B down down, at the end")
        await enter(); report("B return")
        await escape(); report("B escape")
        await field(); await down(); report("down while the field is being edited")
        await enter(); await wait(700); report("return in the field, same words")
        await down(); report("down")
        model.showUninstall = true; await wait(900); await down(); report("down behind a sheet")
        model.showUninstall = false; await wait(900); await down(); report("down after the sheet")
        model.stage = player; await wait(900); await up(); await enter(); report("up and return behind the player")
        await escape(); await wait(500); report("escape with the player on top")
        if model.stage != nil { model.stage = nil; await wait(500) }
        await up(); report("up after the player")
        await escape(); report("escape from the results")
        await enter(); await wait(700); report("return on the empty stage")
        model.desk.show(.ready(video), text: "youtube.com/watch?v=x", quality: 1080); await wait(500)
        await field(); await press("y", 16); await enter(); await wait(700); report("typed y over a video, return")
        await down(); report("down")
        window.orderOut(nil)
    }
}
#endif
