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

    static func run(_ model: AppModel, _ results: SearchPage, _ video: MediaInfo) async {
        model.tools.pretend(.installing, rows: [:], versions: [:])
        model.desk.find = { words, _ in
            try await Task.sleep(for: .milliseconds(200))
            return [SearchResult(id: "abcdefghijk", title: "Found \(words)", channel: "C"), SearchResult(id: "bbcdefghijk", title: "Second", channel: "C")]
        }
        let window = AppDelegate.window(for: RootView().environmentObject(model))
        window.setContentSize(NSSize(width: 1100, height: 700))
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window.makeFirstResponder(nil)
        try? await Task.sleep(for: .seconds(1.2))

        func responder() -> String { window.firstResponder.map { "\(type(of: $0))" } ?? "none" }
        func press(_ characters: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = []) async {
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                if let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                                windowNumber: window.windowNumber, context: nil, characters: characters, charactersIgnoringModifiers: characters,
                                                isARepeat: false, keyCode: code) { NSApp.sendEvent(event) }
            }
            try? await Task.sleep(for: .milliseconds(350))
        }
        func report(_ what: String) {
            say("\(what) -> \(state(model)) | picked \(model.desk.picked ?? "-") | queue \(model.queue.items.count) | field '\(model.desk.text)' | \(responder())")
        }
        let arrow: NSEvent.ModifierFlags = [.numericPad, .function]
        say("window is key \(window.isKeyWindow), app active \(NSApp.isActive), focus \(responder())")
        report("start")
        await press("\u{F701}", 125, arrow); report("down")
        await press("\u{F701}", 125, arrow); report("down")
        await press("\u{F700}", 126, arrow); report("up")
        await press("\r", 36, .command); report("command return")
        await press("\r", 36, .command); report("command return again")
        await press("\r", 36); report("return")
        await press("\u{1B}", 53); report("escape")
        await press("\u{F701}", 125, arrow); report("down after coming back")
        model.desk.show(.ready(video), text: "youtube.com/watch?v=x", quality: 1080)
        try? await Task.sleep(for: .milliseconds(500)); report("a video opened")
        NotificationCenter.default.post(name: .focusLinkField, object: nil)
        try? await Task.sleep(for: .milliseconds(400)); report("field focused")
        await press("w", 13); await press("x", 7); report("typed wx")
        await press("\r", 36)
        try? await Task.sleep(for: .milliseconds(700)); report("return in the field")
        await press("\u{F701}", 125, arrow); report("down")
        NotificationCenter.default.post(name: .focusLinkField, object: nil)
        try? await Task.sleep(for: .milliseconds(400)); report("field focused on results")
        await press("\u{1B}", 53); report("escape in the field")
        await press("\u{1B}", 53); report("escape")
        await press("\u{1B}", 53); report("escape again")
        model.desk.show(.ready(video), text: "youtube.com/watch?v=x", quality: 1080)
        try? await Task.sleep(for: .milliseconds(500))
        window.makeFirstResponder(nil)
        await press("\r", 36); report("return on a video")
        window.orderOut(nil)
    }
}
#endif
