import AppKit
import Foundation
import Testing
@testable import Encore

/// The real window with real key presses and clicks, on a Mac without anyone in front of it.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(2)))
struct WindowTests {
    private let model: AppModel
    private let window: NSWindow

    /// If anything ends the program while tests are running, this says what did.
    private static let watch: Void = {
        atexit { FileHandle.standardError.write(Data(("EXIT " + Thread.callStackSymbols.prefix(40).joined(separator: "\nEXIT ") + "\n").utf8)) }
    }()

    init() async throws {
        _ = Self.watch
        _ = Sandbox.folder
        NSApplication.shared.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        let tools = HelperTools()
        tools.pretend(.ready, rows: [:], versions: [:])
        model = AppModel(tools: tools, history: HistoryStore(items: []), pretending: [])
        window = AppDelegate.window(for: RootView().environmentObject(model))
        window.setContentSize(NSSize(width: 1240, height: 820))
        window.makeKeyAndOrderFront(nil)
        try await settle()
    }

    private func settle() async throws { try await Task.sleep(for: .milliseconds(400)) }

    private var media: MediaInfo {
        var info = MediaInfo(id: "dQw4w9WgXcQ", page: URL(string: "https://www.youtube.com/watch?v=dQw4w9WgXcQ")!, title: "A video", channel: "Someone", duration: 212, isYouTube: true)
        var stream = MediaStream(id: "137")
        stream.height = 1080
        stream.width = 1920
        stream.video = .h264
        info.streams = [stream]
        return info
    }

    private func fields(in view: NSView?) -> [NSTextField] {
        guard let view else { return [] }
        return (view as? NSTextField).map { $0.isEditable ? [$0] : [] } ?? [] + view.subviews.flatMap { fields(in: $0) }
    }

    private func key(_ characters: String, code: UInt16, type: NSEvent.EventType = .keyDown) throws -> NSEvent {
        try #require(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                      context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
    }

    /// Sends a key the way macOS does, through the app's own queue.
    private func press(_ characters: String, code: UInt16) throws {
        let down = try key(characters, code: code), up = try key(characters, code: code, type: .keyUp)
        // Posting an event ends the run loop that's turning. That must be the one in the next line, because
        // without the outer one the whole test run would be over, and nobody would notice.
        RunLoop.main.perform(inModes: [.default]) {
            MainActor.assumeIsolated {
                NSApp.postEvent(down, atStart: false)
                NSApp.postEvent(up, atStart: false)
            }
        }
        while let event = NSApp.nextEvent(matching: .any, until: Date(timeIntervalSinceNow: 0.25), inMode: .default, dequeue: true) { NSApp.sendEvent(event) }
    }

    private func type(_ words: String) async throws {
        let field = try #require(fields(in: window.contentView).first, "The field at the top is missing")
        #expect(window.makeFirstResponder(field))
        let editor = try #require(window.firstResponder as? NSTextView)
        editor.selectAll(nil)
        editor.insertText(words, replacementRange: editor.selectedRange())
        try await settle()
    }

    /// The field lies under the title bar, which must not swallow clicks meant for it.
    @Test func theFieldCanBeClicked() throws {
        defer { window.close() }
        let field = try #require(fields(in: window.contentView).first), frame = try #require(window.contentView?.superview)
        let area = field.convert(field.bounds, to: nil)
        for y in [area.minY + 3, area.midY, area.maxY - 3] {
            let hit = frame.hitTest(NSPoint(x: area.midX, y: y))
            #expect(hit?.isDescendant(of: try #require(window.contentView)) == true, "\(String(describing: hit)) is in the way")
        }
    }

    /// Return in the field searches. It must never press the button for what's already on the screen.
    @Test func returnInTheFieldLooksForTheWords() async throws {
        defer { window.close() }
        var asked: [String] = []
        model.desk.find = { words, _ in
            asked.append(words)
            return [SearchResult(id: "abcdefghijk", title: "Found", channel: "Someone")]
        }
        model.section = .video
        model.desk.show(.ready(media), text: "https://youtu.be/dQw4w9WgXcQ", quality: 1080)
        try await settle()
        try await type("night skies")
        #expect(model.desk.text == "night skies")
        try press("\r", code: 36)
        #expect(await eventually(within: 5) { asked == ["night skies"] })
        #expect(model.queue.items.isEmpty, "Return also pressed the download button")
        guard case .search = model.desk.state else {
            Issue.record("\(model.desk.state)")
            return
        }
    }

    /// With nothing being typed, Return is the main button.
    @Test func returnDownloadsWhatIsOpen() async throws {
        defer { window.close() }
        model.section = .video
        model.desk.show(.ready(media), text: "https://youtu.be/dQw4w9WgXcQ", quality: 1080)
        try await settle()
        window.makeFirstResponder(nil)
        try press("\r", code: 36)
        if await !eventually(within: 3, { model.queue.items.count == 1 }) {
            let taken = window.performKeyEquivalent(with: try key("\r", code: 36))
            Issue.record("Nothing happened. Active \(NSApp.isActive), key window \(window.isKeyWindow), taken directly \(taken), now \(model.queue.items.count) downloads")
        }
        #expect(model.queue.items.first?.request.title == "A video")
    }

    /// On the timeline, letters set the part. Return downloads it.
    @Test func keysTrim() async throws {
        defer { window.close() }
        model.desk.show(.ready(media), text: "https://youtu.be/dQw4w9WgXcQ", quality: 1080)
        model.section = .trim
        try await settle()
        #expect(model.trim.media?.title == "A video")
        window.makeFirstResponder(nil)
        model.trim.player.pretend(at: 20)
        try press("i", code: 34)
        model.trim.player.pretend(at: 50)
        try press("o", code: 31)
        #expect(await eventually(within: 3) { model.trim.plan.ranges == [ClipRange(start: 20, end: 50)] }, "\(model.trim.plan)")
        model.trim.player.pretend(at: 30)
        try press("s", code: 1)
        #expect(await eventually(within: 3) { model.trim.plan.parts.count == 2 })
        try press("\u{7f}", code: 51)
        #expect(await eventually(within: 3) { model.trim.plan.ranges == [ClipRange(start: 20, end: 30)] }, "\(model.trim.plan)")
        try press("\r", code: 36)
        #expect(await eventually(within: 3) { model.queue.items.count == 1 })
        #expect(model.queue.items.first?.request.isPart == true)
        // Typed into the field, the same letters are only letters.
        try await type("moss")
        #expect(model.trim.plan.ranges == [ClipRange(start: 20, end: 30)])
    }

    /// Nothing on any screen is too wide or too tall for the smallest window.
    @Test func everyScreenFitsTheSmallestWindow() async throws {
        defer { window.close() }
        window.setFrame(NSRect(origin: window.frame.origin, size: window.minSize), display: true)
        func check(_ what: String) async throws {
            try await settle()
            #expect(window.frame.size == window.minSize, "\(what) needs more room")
        }
        for section in AppSection.allCases {
            model.section = section
            try await check("\(section)")
        }
        for state in [MediaDesk.State.empty, .ready(media), .failed(Problem(.offline)), .search(SearchPage(words: "x", kind: .videos)), .reading(.init(link: .playlist(id: "PL1")))] {
            for section in [AppSection.video, .audio, .trim] {
                model.section = section
                model.desk.show(state, text: "")
                try await check("\(section), \(state)".prefix(60).description)
            }
        }
    }
}
