import Foundation
import Testing
@testable import Encore

struct InstagramChoicesTests {
    private func video(_ lines: Int, _ codec: VideoCodec, _ bytes: Int64?) -> MediaStream {
        MediaStream(id: "\(lines)", width: lines, height: lines * 2, video: codec, audio: "mp4a", bytes: bytes)
    }

    private func entry(_ number: Int, _ streams: [MediaStream], duration: Double? = nil) -> PlaylistEntry {
        let page = InstagramPost(kind: .post, id: "CabcdEFG456", item: number).page
        let media = MediaInfo(id: String(number), page: page, title: "Day trip", channel: "@artist", duration: duration, isYouTube: false, streams: streams)
        return PlaylistEntry(id: media.id, page: page, title: media.title, channel: media.channel, duration: duration, media: media)
    }

    @Test func keepsEverySavedQualityLimit() {
        for (lines, _) in VideoQuality.usual {
            #expect(InstagramChoices.qualityLimit(lines) == lines)
        }
        let item = entry(1, [video(1080, .av1, 5_000_000), video(360, .h264, 700_000)])
        for limit in [144, 240] {
            #expect(item.media?.quality(upTo: InstagramChoices.qualityLimit(limit))?.shortSide == 360)
        }
    }

    @Test func marksOnlyTheBestAlternativeThatSkipsConversion() throws {
        let media = try #require(entry(1, [video(480, .h264, nil), video(1080, .av1, nil), video(720, .hevc, nil)]).media)
        let rows = media.qualities
        #expect(rows.map { InstagramChoices.badge(for: $0, in: rows) } == ["Best picture", "Saves faster", nil])
        let compatible = rows.filter(\.hasMacCodec)
        #expect(compatible.map { InstagramChoices.badge(for: $0, in: compatible) } == ["Best picture", nil])
        let single = Array(rows.prefix(1))
        #expect(InstagramChoices.badge(for: rows[0], in: single) == nil)
    }

    @Test func totalsSelectedSizesAtTheChosenQualityIncludingConversion() {
        let picked = [entry(1, [video(1080, .av1, 10_000_000), video(720, .h264, 4_000_000)]), entry(2, [video(480, .h264, 6_000_000)])]
        #expect(InstagramChoices.size(of: picked, upTo: 1080, audio: nil, bitrate: 320) == "About 25 MB")
        #expect(InstagramChoices.size(of: picked, upTo: 720, audio: nil, bitrate: 320) == "About 10 MB")
    }

    @Test func audioUsesTheChosenBitrateOrTheOriginalSoundSize() {
        let one = entry(1, [MediaStream(id: "audio", audio: "mp4a.40.2", bytes: 90_000)], duration: 10)
        #expect(InstagramChoices.size(of: [one], upTo: 0, audio: .mp3, bitrate: 128) == "About 160 KB")
        #expect(InstagramChoices.size(of: [one], upTo: 0, audio: .mp3, bitrate: 320) == "About 400 KB")
        #expect(InstagramChoices.size(of: [one], upTo: 0, audio: .m4a, bitrate: 320) == "About 90 KB")
    }

    @Test func neverPresentsAPartialSizeAsTheTotal() {
        let known = entry(1, [video(720, .h264, 14_000_000)], duration: 10)
        let missing = entry(2, [video(720, .h264, nil)])
        #expect(InstagramChoices.size(of: [known, missing], upTo: 0, audio: nil, bitrate: 320) == "About 14 MB for 1 of 2")
        #expect(InstagramChoices.size(of: [known, missing], upTo: 0, audio: .mp3, bitrate: 320) == "About 400 KB for 1 of 2")
        #expect(InstagramChoices.size(of: [missing], upTo: 0, audio: .m4a, bitrate: 320) == "Size unknown")
        #expect(InstagramChoices.size(of: [], upTo: 0, audio: nil, bitrate: 320) == nil)
    }
}
