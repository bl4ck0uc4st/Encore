import Foundation
import Testing
@testable import Encore

@MainActor
struct InstagramTrimTests {
    private func reel(duration: Double? = 30) -> MediaInfo {
        let post = InstagramPost(kind: .reel, id: "DabcdEFG123")
        var media = MediaInfo(id: post.id, page: post.page, title: "A reel", channel: "@harbour", duration: duration, isYouTube: false)
        var stream = MediaStream(id: "1")
        (stream.width, stream.height, stream.video, stream.audio) = (720, 1280, .h264, "aac")
        media.streams = [stream]
        return media
    }

    @Test func silentPostHasPicturesButNoSoundExport() throws {
        let post = InstagramPost(kind: .post, id: "CabcdEFG456", item: 2)
        let address = URL(string: "https://cdn.example.com/two.mp4")!
        let facts = MediaKit.Facts(duration: 12, pictureCodec: "h264", width: 720, height: 900)
        let answer = InstagramAnswer(try Fixture.json("instagram-post"), post: post)
        let json = JSON(answer.completed(with: [address: facts]))
        guard case .media(var media)? = InstagramReader.result(json, post) else { Issue.record("Missing post video"); return }
        #expect(media.isSilent)
        guard case .film(let preview, _)? = media.previews.first else { Issue.record("Missing silent preview"); return }
        #expect(preview == address)

        media.previews = [] // Keep the request checks offline.
        let desk = TrimDesk()
        desk.open(media)
        #expect(desk.saveChoices == [.video, .gif])
        #expect(desk.requests().count == 1)
        desk.saving = .sound
        #expect(desk.requests().isEmpty)
        desk.saving = .gif
        #expect(desk.requests().count == 1)
    }

    @Test func keepsSeparateSoundWithPicture() throws {
        let json = try JSON(text: """
            {"formats":[
                {"format_id":"1","url":"https://cdn.example.com/video.mp4","protocol":"https","ext":"mp4","filesize":80000,"vcodec":"avc1.640028","acodec":"none"},
                {"format_id":"2","url":"https://cdn.example.com/audio.m4a","protocol":"https","ext":"m4a","filesize":12000,"vcodec":"none","acodec":"mp4a.40.2"}
            ]}
            """)
        guard case .pair(_, let audio, _)? = PreviewSource.all(in: json).first else { Issue.record("Expected paired tracks"); return }
        #expect(audio?.address.lastPathComponent == "audio.m4a")
    }

    @Test func refreshSuppliesTheMissingDuration() {
        let desk = TrimDesk()
        desk.open(reel(duration: nil))
        desk.open(reel(duration: 42))
        #expect(desk.duration == 42 && desk.span.duration == 42 && desk.player.duration == 42)
        #expect(desk.plan.ranges == [ClipRange(start: 0, end: 42)])
        #expect(desk.requests().first?.duration == 42)
    }

    @Test func freshPreviewKeepsTheEditsAndPlayhead() {
        let desk = TrimDesk()
        defer { desk.close() }
        var media = reel()
        media.previews = [.film(URL(filePath: "/tmp/encore-expired-preview.mp4"), agent: nil)]
        desk.open(media)
        desk.change { $0.choose(ClipRange(start: 2, end: 5)) }
        desk.player.seek(to: 3)
        desk.shape = .square
        desk.span.zoom(2, around: 3)
        let version = desk.pictures.version, plan = desk.plan, span = desk.span
        desk.open(media)
        #expect(desk.pictures.version == version)
        media.previews = [.film(URL(filePath: "/tmp/encore-refreshed-preview.mp4"), agent: nil)]
        desk.open(media)
        #expect(desk.media?.previews == media.previews)
        #expect(desk.pictures.version > version)
        #expect(desk.plan == plan && desk.span == span && desk.now == 3)
        #expect(desk.shape == .square && desk.player.loop == plan.active.range)
    }

    @Test func correctedDurationClampsExistingPartsAndRechecksSound() {
        let desk = TrimDesk()
        desk.open(reel())
        desk.change {
            $0.choose(ClipRange(start: 2, end: 5))
            $0.add(ClipRange(start: 10, end: 20))
        }
        desk.join(true)
        desk.saving = .sound
        var corrected = reel(duration: 18)
        corrected.isSilent = true
        corrected.streams[0].audio = nil
        desk.open(corrected)
        #expect(desk.plan.ranges == [ClipRange(start: 2, end: 5), ClipRange(start: 10, end: 18)])
        #expect(desk.plan.active.start == 10 && desk.isJoined)
        #expect(desk.saving == .video && desk.player.loop == desk.plan.active.range)
        #expect(desk.requests().first?.duration == 11)
    }

    @Test func matchingLongCaptionsKeepSeparateFolders() throws {
        _ = Sandbox.folder
        func requests(_ code: String) -> [DownloadRequest] {
            let post = InstagramPost(kind: .post, id: code)
            let title = String(repeating: "夜", count: 80)
            let entries = [1, 2].map { index in
                var media = reel()
                media.page = InstagramPost(kind: .post, id: code, item: index).page
                return PlaylistEntry(id: "v\(index)", page: media.page, title: title, channel: media.channel, media: media)
            }
            return UsualChoice.requests(for: PlaylistInfo(id: code, page: post.page, title: title, channel: "@harbour", entries: entries), asAudio: false)
        }
        let first = requests("CabcdEFG456")
        let folder = try #require(first.first?.folder)
        #expect(folder.lastPathComponent.utf8.count <= 180)
        #expect(folder.lastPathComponent.hasSuffix(" [CabcdEFG456]"))
        #expect(first.allSatisfy { $0.folder == folder })
        #expect(requests("CabcdEFG456").first?.folder == folder)
        #expect(requests("CabcdEFG457").first?.folder != folder)
    }
}
