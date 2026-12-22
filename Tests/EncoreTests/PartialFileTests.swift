import Foundation
import Testing
@testable import Encore

/// Carrying on with a half-finished video only works when its note tells the truth.
struct PartialFileTests {
    private let folder = Sandbox.fresh("partial")
    private let part = 10 << 20

    private func file(_ name: String, _ bytes: Int) throws {
        let place = folder.appending(path: name)
        FileManager.default.createFile(atPath: place.path, contents: nil)
        let handle = try FileHandle(forWritingTo: place)
        try handle.truncate(atOffset: UInt64(bytes))
        try handle.close()
    }

    private func note(_ name: String, _ text: String) throws {
        try text.write(to: folder.appending(path: name), atomically: true, encoding: .utf8)
    }

    private func note(_ name: String, parts: Int) throws {
        try note(name, #"{"downloader": {"current_fragment": {"index": \#(parts)}, "fragment_count": 9}}"#)
    }

    /// What's left after checking.
    private func mended(isYouTube: Bool) -> [String] {
        DownloadEngine.mend(folder, isYouTube: isYouTube)
        return ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
    }

    @Test func keepsWhatAddsUp() throws {
        try note("media.f137.mp4.ytdl", parts: 3)
        try file("media.f137.mp4.part", 3 * part)
        try file("media.f137.mp4.part-Frag4.part", 1000)
        try file("media.f137.mp4.part-Frag5", part)
        let all = ["media.f137.mp4.part", "media.f137.mp4.part-Frag4.part", "media.f137.mp4.part-Frag5", "media.f137.mp4.ytdl"]
        #expect(mended(isYouTube: true) == all)
        #expect(mended(isYouTube: false) == all)
    }

    @Test func startsAgainWhenAPartIsHalfIn() throws {
        try note("media.f137.mp4.ytdl", parts: 3)
        try file("media.f137.mp4.part", 3 * part + 4096)
        try file("media.f137.mp4.part-Frag4", part)
        try file("media.f137.mp4.part-Frag5.part", 1000)
        try file("media.f140.m4a", 5000)
        #expect(mended(isYouTube: true) == ["media.f137.mp4.part-Frag4", "media.f137.mp4.part-Frag5.part", "media.f140.m4a"])
    }

    /// Without known sizes, the part that was being added is still in the folder as a whole file.
    @Test func noticesAHalfAddedPartOnOtherSites() throws {
        try note("media.mp4.ytdl", parts: 12)
        try file("media.mp4.part", 7_654_321)
        try file("media.mp4.part-Frag13", 600_000)
        #expect(mended(isYouTube: false) == ["media.mp4.part-Frag13"])
    }

    /// yt-dlp can count parts that arrived out of order, although they aren't in the file yet.
    @Test func noticesANoteThatIsAhead() throws {
        try note("media.mp4.ytdl", parts: 5)
        try file("media.mp4.part", 600_000)
        try file("media.mp4.part-Frag2.part", 1000)
        try file("media.mp4.part-Frag4", 600_000)
        #expect(mended(isYouTube: false) == ["media.mp4.part-Frag2.part", "media.mp4.part-Frag4"])
        try note("media.mp4.ytdl", parts: 5)
        try file("media.mp4.part", part)
        #expect(mended(isYouTube: true) == ["media.mp4.part-Frag2.part", "media.mp4.part-Frag4"])
    }

    @Test func dropsADamagedNote() throws {
        try note("media.mp4.ytdl", "")
        try file("media.mp4.part", 2 * part)
        #expect(mended(isYouTube: true).isEmpty)
        try note("media.mp4.ytdl", "{\"downloader\":")
        try file("media.mp4.part", 2 * part)
        #expect(mended(isYouTube: false).isEmpty)
    }

    @Test func knowsWhenAPartIsLost() {
        #expect(DownloadEngine.meansPartIsLost("[download] Got error: HTTP Error 403: Forbidden. Giving up after 2 retries"))
        #expect(!DownloadEngine.meansPartIsLost("[download] Got error: HTTP Error 403: Forbidden. Retrying fragment 2 (1/2)..."))
        // The page can still be read in another way.
        #expect(!DownloadEngine.meansPartIsLost("WARNING: [youtube] HTTP Error 400: Bad Request. Giving up after 2 retries"))
    }

    /// A file that comes in one piece has no note. Its length says where to carry on.
    @Test func leavesSinglePiecesAlone() throws {
        try file("media.mp4.part", 123_456)
        #expect(mended(isYouTube: true) == ["media.mp4.part"])
    }
}
