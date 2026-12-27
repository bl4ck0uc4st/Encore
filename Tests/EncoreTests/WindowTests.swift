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
    private static let launch: Void = NSApplication.shared.finishLaunching()

    init() async throws {
        _ = Sandbox.folder
        NSApplication.shared.setActivationPolicy(.regular)
        _ = Self.launch
        NSApp.activate(ignoringOtherApps: true)
        let tools = HelperTools()
        tools.pretend(.ready, rows: [:], versions: [:])
        model = AppModel(tools: tools, history: HistoryStore(items: []), pretending: [])
        window = AppDelegate.window(for: RootView().environmentObject(model))
        window.setContentSize(NSSize(width: 1240, height: 820))
        window.center()
        window.makeKeyAndOrderFront(nil)
        try await settle()
        // A SwiftPM test process may stay in the background even after activation.
        if !window.isKeyWindow {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKey()
            window.becomeKey()
            try await settle()
        }
    }

    private var focus: String {
        "active \(NSApp.isActive), key window \(window.isKeyWindow), another one has the keys: \(NSApp.keyWindow.map { "\(Swift.type(of: $0)) \($0.title)" } ?? "none"), "
            + "windows \(NSApp.windows.map { "\(Swift.type(of: $0)) \($0.title) visible \($0.isVisible)" })"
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

    private func key(_ characters: String, code: UInt16, type: NSEvent.EventType) -> NSEvent? {
        NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                         context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)
    }

    /// Dispatch to the real app. Posting to the outer run loop can stop Swift's
    /// command-line test runner before it reports results on macOS 27.
    private func send(_ make: @MainActor () -> [NSEvent?]) {
        for event in make().compactMap({ $0 }) {
            switch event.type {
            case .leftMouseDown, .leftMouseDragged, .leftMouseUp: window.sendEvent(event)
            default: NSApp.sendEvent(event)
            }
        }
    }

    private func press(_ characters: String, code: UInt16) { send { [.keyDown, .keyUp].map { key(characters, code: code, type: $0) } } }

    /// Holds the mouse down in one place and lets go in another. From the lower left corner of the window.
    private func drag(from start: NSPoint, to end: NSPoint) {
        let number = window.windowNumber
        var steps: [(NSEvent.EventType, NSPoint)] = [(.leftMouseDown, start)]
        for step in 1...8 where start != end {
            let share = CGFloat(step) / 8
            steps.append((.leftMouseDragged, NSPoint(x: start.x + (end.x - start.x) * share, y: start.y + (end.y - start.y) * share)))
        }
        steps.append((.leftMouseUp, end))
        send {
            steps.enumerated().map { index, step in
                NSEvent.mouseEvent(with: step.0, location: step.1, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime + Double(index) * 0.02, windowNumber: number,
                                   context: nil, eventNumber: index, clickCount: 1, pressure: step.0 == .leftMouseUp ? 0 : 1)
            }
        }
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
        press("\r", code: 36)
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
        // Without its tools, Encore would offer to get them first.
        model.tools.pretend(.installing, rows: [:], versions: [:])
        press("\r", code: 36)
        #expect(await eventually(within: 3) { model.queue.items.count == 1 }, "\(focus)")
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
        press("i", code: 34)
        model.trim.player.pretend(at: 50)
        press("o", code: 31)
        #expect(await eventually(within: 3) { model.trim.plan.ranges == [ClipRange(start: 20, end: 50)] }, "\(model.trim.plan)")
        model.trim.player.pretend(at: 30)
        press("s", code: 1)
        #expect(await eventually(within: 3) { model.trim.plan.parts.count == 2 })
        press("\u{7f}", code: 51)
        #expect(await eventually(within: 3) { model.trim.plan.ranges == [ClipRange(start: 20, end: 30)] }, "\(model.trim.plan)")
        model.tools.pretend(.installing, rows: [:], versions: [:])
        press("\r", code: 36)
        #expect(await eventually(within: 3) { model.queue.items.count == 1 }, "\(focus)")
        #expect(model.queue.items.first?.request.isPart == true)
        // Typed into the field, the same letters are only letters.
        try await type("moss")
        #expect(model.trim.plan.ranges == [ClipRange(start: 20, end: 30)])
    }

    private var reel: MediaInfo {
        var info = MediaInfo(id: "DabcdEFG123", page: InstagramPost(kind: .reel, id: "DabcdEFG123").page, title: "A reel", channel: "@someone", duration: 40, isYouTube: false)
        info.caption = "A reel\nWith a second line, and a third that goes on for longer than one would think it might."
        info.artist = "Someone"
        info.streams = [(1080, 1920, VideoCodec.vp9), (720, 1280, .h264)].map { width, height, codec in
            var stream = MediaStream(id: "\(width)")
            (stream.width, stream.height, stream.video, stream.bytes) = (width, height, codec, 9_000_000)
            return stream
        }
        return info
    }

    private var post: PlaylistInfo {
        let page = InstagramPost(kind: .post, id: "CabcdEFG456")
        return PlaylistInfo(id: page.id, page: page.page, title: "Three evenings by the sea", channel: "@someone", entries: (1...3).map { item in
            var media = reel
            media.page = InstagramPost(kind: .post, id: page.id, item: item).page
            media.siblings = 3
            return PlaylistEntry(id: "v\(item)", page: media.page, title: media.title, channel: media.channel, duration: 40, media: media)
        })
    }

    /// A reel has a screen of its own. Return saves the video, or the sound if that's what's wanted.
    @Test func savesAReelOrItsSound() async throws {
        defer { window.close() }
        model.section = .instagram
        model.instagram.show(.ready(reel), text: reel.page.absoluteString, quality: 1080)
        try await settle()
        window.makeFirstResponder(nil)
        model.tools.pretend(.installing, rows: [:], versions: [:])
        press("\r", code: 36)
        #expect(await eventually(within: 3) { model.queue.items.count == 1 }, "\(focus)")
        guard case .video(let options)? = model.queue.items.first?.request.work else { Issue.record("no video"); return }
        #expect(options.shortSide == 1080 && options.convertForApple)
        model.instagram.wantsSound = true
        try await settle()
        window.makeFirstResponder(nil)
        press("\r", code: 36)
        #expect(await eventually(within: 3) { model.queue.items.count == 2 }, "\(focus)")
        guard case .audio? = model.queue.items.last?.request.work else { Issue.record("no sound"); return }
        #expect(model.queue.items.last?.request.folder == Pref.folder(forMusic: true))
        // The video from YouTube is still where it was.
        #expect(model.desk.state == .empty)
    }

    /// The scissors take whatever was open on the last screen, and the way back leads there again.
    @Test func trimTakesTheReelAlong() async throws {
        defer { window.close() }
        model.desk.show(.ready(media), text: "https://youtu.be/dQw4w9WgXcQ", quality: 1080)
        model.section = .instagram
        model.instagram.show(.ready(reel), text: reel.page.absoluteString, quality: 1080)
        model.openTrim(forSound: true)
        try await settle()
        #expect(model.trim.media?.title == "A reel")
        #expect(model.trim.saving == .sound)
        #expect(model.current === model.instagram)
        model.section = .downloads
        model.section = .trim
        #expect(model.trim.media?.title == "A reel")
        model.section = .video
        #expect(model.desk.media?.title == "A video")
        model.section = .trim
        try await settle()
        #expect(model.trim.media?.title == "A video")
    }

    /// One video of a post opens at once, and Back shows all of them again with the same ones picked.
    @Test func opensOneVideoOfAPost() async throws {
        defer { window.close() }
        model.section = .instagram
        model.instagram.show(.list(post), text: post.page.absoluteString)
        #expect(model.instagram.chosen == ["v1", "v2", "v3"])
        model.instagram.chosen = ["v2"]
        model.instagram.postQuality = 240
        #expect(model.wayBack == nil)
        model.instagram.open(post.entries[1], of: post)
        try await settle()
        #expect(model.instagram.media?.page == post.entries[1].page)
        #expect(model.instagram.text.hasSuffix("?img_index=2"))
        #expect(model.instagram.surroundingList == .instagram(InstagramPost(kind: .post, id: "CabcdEFG456")))
        model.wayBack?()
        try await settle()
        #expect(model.instagram.list == post)
        #expect(model.instagram.chosen == ["v2"])
        #expect(model.instagram.postQuality == 240)
        #expect(model.instagram.canRefreshInstagram)
        #expect(model.section == .instagram)
    }

    /// The mouse takes the ends of the film and puts them down somewhere else.
    @Test func draggingTrims() async throws {
        defer { window.close() }
        model.desk.show(.ready(media), text: "https://youtu.be/dQw4w9WgXcQ", quality: 1080)
        model.section = .trim
        try await settle()
        // Where the film lies: beside the sidebar, above the bar with the download button.
        let width = try #require(window.contentView).bounds.width
        let lane = TimelineLane(span: model.trim.span, width: width - 220 - 64, size: .large), y: CGFloat = 68 + 12 + FilmSize.below + 40
        func place(_ seconds: Double, _ side: CGFloat = 0) -> NSPoint { NSPoint(x: 220 + 32 + lane.x(seconds) + side, y: y) }
        drag(from: place(212, 7), to: place(120, 7))
        #expect(abs(model.trim.plan.active.end - 120) < 0.5, "\(model.trim.plan.ranges), \(focus)")
        drag(from: place(0, -7), to: place(80, -7))
        #expect(abs(model.trim.plan.active.start - 80) < 0.5, "\(model.trim.plan.ranges)")
        // A click on the film moves the playhead and nothing else.
        drag(from: place(100), to: place(100))
        #expect(abs(model.trim.now - 100) < 0.5, "\(model.trim.now)")
        #expect(model.trim.plan.parts.count == 1 && abs(model.trim.plan.active.length - 40) < 1, "\(model.trim.plan.ranges)")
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
        model.section = .instagram
        for state in [MediaDesk.State.empty, .ready(reel), .list(post), .failed(Problem(.age, site: .instagram)), .reading(.init(link: .playlist(id: "PL1")))] {
            for wantsSound in [false, true] {
                model.instagram.show(state, text: "")
                model.instagram.wantsSound = wantsSound
                try await check("Instagram, \(state)".prefix(60).description)
            }
        }
    }
}
