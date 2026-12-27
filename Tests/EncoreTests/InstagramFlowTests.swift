import Foundation
import Testing
@testable import Encore

@MainActor
struct InstagramFlowTests {
    private let post = InstagramPost(kind: .post, id: UUID().uuidString)

    private func model(paths: ToolPaths = .imaginary) -> AppModel {
        _ = Sandbox.folder
        let tools = HelperTools()
        tools.pretend(.ready, rows: [:], versions: [:], paths: paths)
        return AppModel(tools: tools, history: HistoryStore(items: []), pretending: [])
    }

    private func item(_ number: Int) -> InstagramPost {
        InstagramPost(kind: .post, id: post.id, item: number)
    }

    /// A post containing photos in slots 1 and 3.
    private func prime(_ numbers: [Int] = [2, 4], for target: InstagramPost? = nil) throws {
        let post = target ?? self.post
        let videos: [[String: Any]] = numbers.map { n in
            let page = InstagramPost(kind: .post, id: post.id, item: n).page
            return ["id": "video-\(n)", "webpage_url": page.absoluteString, "title": "Clip \(n)", "duration": 12]
        }
        let cache = PageStore.instagram
        let request = try cache.begin(post, browser: .off, session: cache.session)
        let result: [String: Any] = videos.count == 1 ? videos[0] : ["entries": videos, "id": post.id]
        try cache.finish(request, with: result)
    }

    @Test func automaticDownloadOnlyAcceptsTheRequestedVideo() async throws {
        let reader = Reader(tools: .imaginary, settings: EngineSettings())
        for numbers in [[2, 4], [2]] {
            try prime(numbers)
            for n in [1, 3, 99] {
                let link = try #require(LinkParser.all(in: item(n).page.absoluteString, forDownload: true).first)
                #expect(link == .instagram(item(n)))
                await #expect(throws: Problem(.notVideoItem, site: .instagram)) {
                    _ = try await reader.readForDownload(link)
                }
            }
            for n in numbers {
                guard case .media(let one) = try await reader.readForDownload(.instagram(item(n))) else {
                    Issue.record("Expected just one video")
                    return
                }
                #expect(one.page == item(n).page)
            }
        }
        for bad in ["", "0", "-1", "999", "x"] {
            let link = try #require(LinkParser.all(in: post.page.absoluteString + "?img_index=" + bad, forDownload: true).first)
            await #expect(throws: Problem.self) { _ = try await reader.readForDownload(link) }
        }
        try prime()
        guard case .playlist(let all) = try await reader.readForDownload(.instagram(post)) else {
            Issue.record("An unindexed post still supports a batch")
            return
        }
        #expect(all.entries.count == 2)
    }

    @Test func phonePickerHonorsExplicitFormatFromEveryTab() async throws {
        try prime()
        for tab in [AppSection.home, .audio, .trim, .instagram] {
            for audio in [true, false] {
                let app = model()
                app.section = tab
                app.showPhone = true
                #expect(app.phone.take(post.page.absoluteString, asAudio: audio).isFine)
                #expect(await eventually { app.instagram.list != nil })
                #expect(app.section == .instagram)
                #expect(app.instagram.wantsSound == audio)
                #expect(app.instagram.chosen == ["video-2", "video-4"])
                #expect(!app.showPhone && app.queue.items.isEmpty)
            }
        }
    }

    @Test func everyPhonePostCanReopenWithoutStartingADownload() async throws {
        let app = model()
        let posts = [post] + (1...9).map { _ in InstagramPost(kind: .post, id: UUID().uuidString) }
        for entry in posts { try prime(for: entry) }
        let links = posts.map { $0.page.absoluteString }.joined(separator: " ")
        #expect(app.phone.take(links, asAudio: false).isFine)
        #expect(await eventually { app.phone.items.count == 10 && app.phone.items.allSatisfy(\.canReopen) })
        let visible = JSON(app.phone.status)["items"].array
        #expect(visible.count == 10)
        #expect(visible.allSatisfy { $0["again"].bool == true && $0["note"].string == "Video" })
        #expect(Set(visible.compactMap { $0["title"].string }).count == 10)
        let first = try #require(app.phone.items.last)
        let request = PhoneRequest(method: "POST", path: "again",
                                   headers: ["x-encore": "1", "content-type": "application/json"],
                                   body: Data("{\"id\":\"\(first.id)\"}".utf8))

        // The original carousel now has only one video. Open is still not a download action.
        app.instagram.reset()
        app.instagram.wantsSound = true
        try prime([4])
        let response = await app.phone.answer(request)
        #expect(response.status == 200)
        #expect(await eventually { app.instagram.media?.page == self.item(4).page })
        #expect(!app.instagram.wantsSound)
        #expect(app.phone.items.count == 10 && app.queue.items.isEmpty)
    }

    @Test func trimFollowsAnIncomingPostAndItsListInsteadOfAnOldVideo() async throws {
        try prime()
        let app = model()
        let old = MediaInfo(id: "old", page: URL(string: "https://example.org/old")!, title: "Previous", channel: "", duration: 12, isYouTube: false)
        app.desk.show(.ready(old), text: old.page.absoluteString)
        app.section = .video
        app.section = .trim
        #expect(app.trim.media?.id == old.id)
        app.section = .instagram
        app.open(text: post.page.absoluteString)
        #expect(app.instagram.isReading)
        app.section = .trim
        #expect(app.current === app.instagram)
        #expect(await eventually { app.current.list != nil })
        let list = try #require(app.current.list)
        app.section = .video
        app.section = .trim
        #expect(app.current === app.desk)
        app.section = .instagram
        app.section = .trim
        #expect(app.current === app.instagram)
        app.current.open(list.entries[1], of: list)
        #expect(app.trim.media?.id == "video-4")
        app.trim.close()
    }

    @Test func signInChangeRemovesPreviousSelectionAndBackDestination() async throws {
        try prime()
        let app = model()
        app.open(text: post.page.absoluteString)
        #expect(await eventually { app.instagram.list != nil })
        let list = try #require(app.instagram.list)
        app.instagram.open(list.entries[0], of: list)
        #expect(app.instagram.canRefreshInstagram && app.wayBack != nil)
        app.instagram.instagramSignInChanged()
        #expect(app.instagram.state == .failed(Problem(.signInChanged, site: .instagram)))
        #expect(app.instagram.media == nil && app.instagram.chosen.isEmpty)
        #expect(app.wayBack == nil)
        #expect(!app.instagram.canRefreshInstagram)
        #expect(app.instagram.link == .instagram(item(2)))
    }

    @Test func instagramProblemsHaveRelevantActions() {
        #expect(Problem(.noLength, site: .instagram).canRetry)
        #expect(Problem(.noLength, site: .instagram).offersRefresh)
        #expect(!Problem(.noLength).canRetry)
        #expect(Problem(.signIn, site: .instagram).wantsSignIn)
        #expect(!Problem(.notVideoItem, site: .instagram).canRetry)
        #expect(!Problem(.offline, site: .instagram).offersRefresh)
    }

    @Test func refreshUpdatesTheWholePostAndKeepsTheSelection() async throws {
        try prime()
        let folder = Sandbox.fresh("refresh")
        var tools = ToolPaths.imaginary
        tools.ytdlp = folder.appending(path: "probe")
        // No media URLs are needed to test the new duration, so this stays entirely offline.
        let response = """
        #!/bin/sh
        echo '{"id":"\(post.id)","entries":[{"id":"video-2","playlist_index":2,"duration":24,"formats":[{}]},{"id":"video-4","playlist_index":4,"duration":42,"formats":[{}]}]}'
        """
        func answer(_ script: String) throws {
            try script.write(to: tools.ytdlp, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tools.ytdlp.path)
        }
        try answer("#!/bin/sh\nexit 1\n")
        let app = model(paths: tools)
        let desk = app.instagram
        app.open(text: post.page.absoluteString)
        #expect(await eventually { desk.list != nil })
        let list = try #require(desk.list)
        #expect(list.entries.map(\.duration) == [12, 12])
        desk.chosen = ["video-4"]
        desk.postQuality = 240
        desk.open(list.entries[1], of: list)
        app.section = .trim
        #expect(app.trim.duration == 12)
        #expect(desk.canRefreshInstagram)
        desk.retry()
        #expect(await eventually { if case .failed = desk.state { return true }; return false })
        try answer(response)
        desk.retry()
        #expect(await eventually { desk.media?.duration == 42 })
        #expect(app.trim.duration == 42)
        app.goBack()
        #expect(desk.list?.entries.map(\.duration) == [24, 42])
        #expect(desk.chosen == ["video-4"])
        #expect(desk.postQuality == 240)
        let updated = try #require(desk.list)
        desk.open(updated.entries[1], of: updated)
        try answer("""
        #!/bin/sh
        echo '{"id":"\(post.id)","entries":[{"id":"video-2","playlist_index":2,"duration":24,"formats":[{}]}]}'
        """)
        desk.retry()
        #expect(await eventually { desk.list?.entries.count == 1 })
        #expect(desk.list?.entries.first?.id == "video-2")
        #expect(desk.chosen.isEmpty)
        #expect(desk.media == nil)
        app.trim.close()
    }
}
