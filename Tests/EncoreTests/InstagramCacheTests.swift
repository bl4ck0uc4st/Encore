import Foundation
import Testing
@testable import Encore

struct InstagramCacheTests {
    private let post = InstagramPost(kind: .post, id: UUID().uuidString)

    private func item(_ number: Int) -> InstagramPost {
        InstagramPost(kind: post.kind, id: post.id, item: number)
    }

    private func video(_ part: InstagramPost, id: String) -> [String: Any] {
        ["id": id, "webpage_url": part.page.absoluteString, "duration": 12, "title": "A video"]
    }

    @Test func changingBrowserForgetsTheOldAccountAndPendingReads() throws {
        let cache = InstagramCache()
        let request = try cache.begin(post, browser: .firefox, session: cache.session)
        try cache.finish(request, with: video(post, id: "private"))
        #expect(cache.video(at: post.page, browser: .firefox)?["id"].string == "private")
        #expect(cache.answer(for: post, browser: .off) == nil)
        #expect(cache.answer(for: post, browser: .chrome) == nil)
        cache.invalidate()
        #expect(cache.answer(for: post, browser: .firefox) == nil)
        #expect(throws: Problem(.signInChanged, site: .instagram)) {
            try cache.finish(request, with: video(post, id: "late"))
        }
        #expect(cache.answer(for: post, browser: .firefox) == nil)
    }

    @Test func refreshingOneItemReplacesItsSiblingsAndIgnoresLateReplies() throws {
        let cache = InstagramCache()
        let first = try cache.begin(post, browser: .off, session: cache.session)
        let old = ["entries": [video(item(2), id: "two"), video(item(4), id: "four")]]
        try cache.finish(first, with: old)
        #expect(cache.video(at: item(4).page, browser: .off)?["id"].string == "four")
        #expect(cache.video(at: item(3).page, browser: .off) == nil)
        let refresh = try cache.begin(item(2), browser: .off, session: cache.session)
        #expect(cache.answer(for: post, browser: .off) == nil)
        try cache.finish(refresh, with: video(item(2), id: "new"))
        try cache.finish(first, with: old)
        #expect(cache.video(at: item(2).page, browser: .off)?["id"].string == "new")
        #expect(cache.video(at: item(4).page, browser: .off) == nil)
        let latest = try #require(cache.answer(for: post, browser: .off))
        guard case .playlist(let list)? = InstagramReader.result(latest, item(4)) else {
            Issue.record("A photo or missing video must not select a different video")
            return
        }
        #expect(list.entries.map(\.id) == ["new"])
    }

    @Test func refreshAndMissingDurationBothAskForNewMetadata() async throws {
        let cache = PageStore.instagram
        let reader = Reader(tools: .imaginary, settings: EngineSettings())
        for refresh in [true, false] {
            let request = try cache.begin(post, browser: .off, session: cache.session)
            var answer = video(post, id: "test")
            if !refresh { answer["duration"] = nil }
            try cache.finish(request, with: answer)
            if refresh {
                guard case .media(let known) = try await reader.read(.instagram(post)) else {
                    Issue.record("Expected the cached post")
                    return
                }
                #expect(known.id == "test")
            }
            // The nonexistent helper makes it clear a new probe was attempted, without using the network.
            do {
                _ = try await reader.read(.instagram(post), refresh: refresh)
                Issue.record("Reused a stale Instagram result")
            } catch {
                #expect(Problem.wrap(error).kind == .toolMissing)
            }
            #expect(cache.answer(for: post, browser: .off) == nil)
        }
    }

    @Test func resumedDownloadCannotUseAnOldSignInOrLegacyPageFile() throws {
        let folder = Sandbox.fresh(), saved = folder.appending(path: "page.json")
        let page = item(2).page, cache = PageStore.instagram
        let request = try cache.begin(post, browser: .safari, session: cache.session)
        try cache.finish(request, with: video(item(2), id: "signed-in"))
        let signedIn = DownloadEngine(tools: .imaginary, settings: EngineSettings(instagramCookies: .safari))
        let off = DownloadEngine(tools: .imaginary, settings: EngineSettings())
        let info = try #require(signedIn.savedPage(for: page, in: folder))
        #expect(try JSON(data: Data(contentsOf: info))["id"].string == "signed-in")
        #expect(off.savedPage(for: page, in: folder) == nil)
        #expect(!FileManager.default.fileExists(atPath: saved.path))

        let key = Data(page.absoluteString.utf8).base64EncodedString()
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "+", with: "-")
        let legacy = Places.pages.appending(path: String(key.suffix(120)) + ".json")
        try Data("old page".utf8).write(to: legacy)
        PageStore.copy(for: page, to: saved)
        #expect(!FileManager.default.fileExists(atPath: saved.path))

        let other = URL(string: "https://example.com/\(post.id)")!
        PageStore.save("unchanged", for: other)
        #expect(off.savedPage(for: other, in: folder) == saved)
        #expect(try String(contentsOf: saved, encoding: .utf8) == "unchanged")
    }
}
