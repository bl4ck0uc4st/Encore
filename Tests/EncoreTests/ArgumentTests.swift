import Foundation
import Testing
@testable import Encore

struct ArgumentTests {
    private let page = URL(string: "https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=10")!
    private let staging = URL(filePath: "/Users/me/Library/Application Support/Encore/Partial/1 2")

    private func value(after flag: String, in list: [String]) -> String? {
        list.firstIndex(of: flag).flatMap { list.indices.contains($0 + 1) ? list[$0 + 1] : nil }
    }

    private func download(_ selection: [String] = [], info: URL? = nil, settings: EngineSettings = EngineSettings(), fast: Bool = true) -> [String] {
        EngineArguments.download(page, info: info, selection: selection, staging: staging, tools: .imaginary, settings: settings, fast: fast)
    }

    private func video(_ change: (inout VideoOptions) -> Void = { _ in }, exact: MediaStream? = nil, isYouTube: Bool = true) -> [String] {
        var options = VideoOptions()
        change(&options)
        return EngineArguments.video(options, isYouTube: isYouTube, exact: exact)
    }

    /// After a ringtone, the next playlist still comes as songs.
    @Test func savesWholeSongsInAFormatForSongs() {
        #expect(AudioFormat.forSongs("mp3") == .mp3)
        #expect(AudioFormat.forSongs("ringtone") == .m4a && AudioFormat.forSongs(nil) == .m4a && AudioFormat.forSongs("tape") == .m4a)
    }

    @Test func passesEveryValueAsItIs() {
        let list = download(video { $0.shortSide = 1080 })
        // Nothing goes through a shell, so nothing is quoted or escaped.
        #expect(list.suffix(2) == ["--", page.absoluteString])
        #expect(value(after: "-P", in: list) == "/Users/me/Library/Application Support/Encore/Partial/1 2")
        #expect(value(after: "--js-runtimes", in: list) == "deno:/Users/me/Library/Application Support/Encore/Tools/deno-1/deno")
        #expect(value(after: "--ffmpeg-location", in: list) == "/Users/me/Library/Application Support/Encore/Tools/ffmpeg-1")
        #expect(!list.contains { $0.hasPrefix("\"") || $0.hasSuffix("\"") || $0.contains("\\ ") })
        #expect(list.first == "--ignore-config")
    }

    @Test func fetchesPartsTogetherUnlessLimited() {
        #expect(value(after: "--concurrent-fragments", in: download()) == "8")
        #expect(download().contains("youtube:formats=dashy"))
        #expect(download().contains("--abort-on-unavailable-fragments"))
        // Each part would get the whole limit for itself, so a limited download uses one.
        let limited = download(settings: EngineSettings(speedLimit: 2.5))
        #expect(value(after: "--concurrent-fragments", in: limited) == "1")
        #expect(value(after: "--limit-rate", in: limited) == "2500000")
        #expect(!download().contains("--limit-rate"))
    }

    @Test func fallsBackToPlainRequests() {
        let list = download(fast: false)
        #expect(!list.contains("youtube:formats=dashy"))
        #expect(!list.contains("--abort-on-unavailable-fragments"))
        #expect(value(after: "--concurrent-fragments", in: list) == "1")
    }

    @Test func isPatientOnlyOnThePlainWay() {
        #expect(value(after: "--fragment-retries", in: download()) == "2")
        #expect(download().contains("fragment:0.3"))
        #expect(value(after: "--fragment-retries", in: download(fast: false)) == "3")
    }

    @Test func reusesASavedPage() {
        let list = download(info: URL(filePath: "/tmp/a b/page.json"))
        #expect(list.suffix(2) == ["--load-info-json", "/tmp/a b/page.json"])
        #expect(!list.contains(page.absoluteString))
    }

    @Test func usesTheBrowserOnlyWhenAsked() {
        #expect(!download().contains("--cookies-from-browser"))
        #expect(value(after: "--cookies-from-browser", in: download(settings: EngineSettings(cookies: .firefox))) == "firefox")
    }

    @Test func asksForProgressAsJSON() {
        let list = download()
        #expect(list.contains { $0.hasPrefix("download:@@DL@@{\"p\":%(progress.") })
        #expect(list.contains("after_move:@@FILE@@%(filepath)j"))
        #expect(list.contains("--no-simulate"))
    }

    // MARK: Versions

    @Test func prefersH264UpTo1080() {
        let list = video { $0.shortSide = 1080 }
        #expect(value(after: "-f", in: list) == "bv*[vcodec~='^(avc|h264|hvc|hev)']+ba[acodec~='^(mp4a|aac)']/b[vcodec~='^(avc|h264|hvc|hev)']/bv*+ba/b")
        #expect(value(after: "-S", in: list) == "res:1080,fps,vcodec:h264,acodec:aac")
        #expect(value(after: "--merge-output-format", in: list) == "mp4")
        #expect(value(after: "--remux-video", in: list) == "mp4")
    }

    @Test func takesAV1Above1080() {
        let list = video { $0.shortSide = 1440 }
        let choice = value(after: "-f", in: list) ?? ""
        #expect(choice.hasPrefix("bv*[width>1920][height<=1440]+ba[acodec~='^(mp4a|aac)']/"))
        #expect(choice.contains("/bv*[height>1920][width<=1440]+ba/"))
        #expect(choice.hasSuffix("/bv*+ba/b"))
        #expect(value(after: "-S", in: list) == "res:1440,fps,vcodec:av01,acodec:aac")
        let best = video()
        #expect(value(after: "-f", in: best)?.hasPrefix("bv*[width>1920]+ba") == true)
        #expect(value(after: "-S", in: best) == "res,fps,vcodec:av01,acodec:aac")
    }

    @Test func startsWithTheVersionShownInTheList() {
        var stream = MediaStream(id: "299")
        stream.video = .h264
        let list = video({ $0.shortSide = 1080 }, exact: stream)
        #expect(value(after: "-f", in: list)?.hasPrefix("299+ba[acodec~='^(mp4a|aac)']/299+ba/299/bv*") == true)
    }

    @Test func namesOneExactVersion() {
        let list = video {
            $0.shortSide = 2160
            $0.streamID = "315"
            $0.streamCodec = .vp9
            $0.container = .mkv
        }
        #expect(value(after: "-f", in: list) == "315+ba/315/bv*[vcodec~='^vp0?9']+ba/bv*+ba/b")
        #expect(value(after: "-S", in: list) == "res:2160,fps")
        #expect(value(after: "--merge-output-format", in: list) == "mkv")
        let odd = video {
            $0.streamID = "hd (best)/it's"
            $0.streamCodec = .other
        }
        #expect(value(after: "-f", in: odd)?.hasPrefix(#"b*[format_id='hd (best)/it\'s']+ba"#) == true)
    }

    @Test func keepsEverythingForMKVAndWebCodecsForWebM() {
        let mkv = video { $0.container = .mkv; $0.shortSide = 1080 }
        #expect(value(after: "-f", in: mkv) == "bv*+ba/b")
        #expect(mkv.contains("--embed-thumbnail"))
        let webm = video { $0.container = .webm }
        #expect(value(after: "-f", in: webm)?.hasPrefix("bv*[vcodec~='^(vp0?9|vp8|av0?1)']+ba[acodec~='^(opus|vorbis)']/") == true)
        #expect(value(after: "--merge-output-format", in: webm) == "webm/mkv")
        // WebM has no place for a cover.
        #expect(!webm.contains("--embed-thumbnail"))
        #expect(!webm.contains("--remux-video"))
    }

    @Test func cutsClips() {
        let list = video {
            $0.clip = ClipRange(start: 5.5, end: 12.25)
            $0.subtitles = true
            $0.skipSponsors = true
            $0.shortSide = 1072
        }
        #expect(value(after: "--download-sections", in: list) == "*5.500000-12.250000")
        let frames = video { $0.clip = ClipRange(start: 1.0 / 30, end: 2 - 1.0 / 30) }
        #expect(value(after: "--download-sections", in: frames) == "*0.033333-1.966667")
        #expect(list.contains("--force-keyframes-at-cuts"))
        #expect(value(after: "-S", in: list) == "res:1072,hdr:sdr,fps,vcodec:h264")
        #expect(list.contains { $0.hasPrefix("ffmpeg_o:-preset veryfast") })
        #expect(list.contains { $0.hasPrefix("ffmpeg_i:-request_size") })
        // These belong to the whole video.
        #expect(!list.contains("--embed-subs"))
        #expect(!list.contains("--sponsorblock-remove"))
        #expect(!list.contains("--embed-chapters"))
        let gif = video { $0.clip = ClipRange(start: 0, end: 3); $0.gif = true; $0.container = .webm }
        #expect(value(after: "--merge-output-format", in: gif) == "mp4")
        #expect(!gif.contains("--embed-metadata"))
    }

    @Test func copiesPartsQuickly() {
        let quick = video { $0.clip = ClipRange(start: 5, end: 12); $0.isQuick = true; $0.shortSide = 1080 }
        #expect(value(after: "--download-sections", in: quick) == "*5.000000-12.000000")
        #expect(!quick.contains("--force-keyframes-at-cuts") && !quick.contains { $0.hasPrefix("ffmpeg_o:") })
        #expect(value(after: "-S", in: quick) == "res:1080,fps,vcodec:h264,acodec:aac")
        #expect(quick.contains("--no-embed-chapters"))
        // Another shape can't be copied, and neither can a GIF.
        let tall = video { $0.clip = ClipRange(start: 5, end: 12); $0.isQuick = true; $0.shape = .tall; $0.ratio = 16.0 / 9; $0.framing = 1 }
        #expect(tall.contains("--force-keyframes-at-cuts"))
        #expect(tall.contains { $0.hasPrefix("ffmpeg_o:-vf crop=2*trunc(ih*1080/1920/2):ih:(iw-ow)*1.0000:0,scale=1080:1920") && $0.contains(" -preset veryfast") })
        #expect(video { $0.clip = ClipRange(start: 5, end: 12); $0.isQuick = true; $0.gif = true }.contains("--force-keyframes-at-cuts"))
    }

    @Test func addsSubtitles() {
        let automatic = video { $0.subtitles = true; $0.subtitleLanguage = "hi" }
        #expect(automatic.contains("--write-auto-subs"))
        #expect(value(after: "--sub-langs", in: automatic) == "hi")
        let written = video { $0.subtitles = true; $0.automaticSubtitles = false }
        #expect(written.contains("--write-subs"))
        #expect(value(after: "--sub-langs", in: written) == "en,en-.*")
        let without = EngineArguments.withoutSubtitles(written)
        #expect(without == video())
    }

    @Test func leavesExtrasOut() {
        let list = video { $0.extras = false }
        #expect(!list.contains { $0.hasPrefix("--embed") })
        #expect(video { $0.skipSponsors = true }.contains("--sponsorblock-remove"))
        #expect(!video({ $0.skipSponsors = true }, isYouTube: false).contains("--sponsorblock-remove"))
    }

    @Test func leavesOnlyTheCoverOut() {
        let list = video()
        #expect(list.contains("--embed-thumbnail") && list.contains("--convert-thumbnails"))
        #expect(EngineArguments.withoutCover(list) == list.filter { !["--embed-thumbnail", "--convert-thumbnails", "jpg"].contains($0) })
    }

    @Test func picksSound() {
        #expect(EngineArguments.audio(.m4a, skipSponsors: false, isYouTube: true) == ["-f", "ba[ext=m4a]/ba[acodec~='^(mp4a|aac)']/ba/b"])
        #expect(EngineArguments.audio(.opus, skipSponsors: false, isYouTube: true) == ["-f", "ba[acodec=opus]/ba/b"])
        #expect(EngineArguments.audio(.mp3, skipSponsors: true, isYouTube: true) == ["-f", "ba/b", "--sponsorblock-remove", "default"])
        let part = EngineArguments.audio(.mp3, skipSponsors: true, isYouTube: false, clip: ClipRange(start: 1, end: 2))
        #expect(part == ["-f", "ba[ext=m4a]/ba[acodec~='^(mp4a|aac)']", "--download-sections", "*1.000000-2.000000"])
    }

    @Test func asksAboutLinks() {
        let one = EngineArguments.probe(page, tools: .imaginary, settings: EngineSettings(), wholePlaylist: false)
        #expect(one.contains("--no-playlist"))
        #expect(one.contains("youtube:formats=dashy"))
        let list = EngineArguments.probe(page, tools: .imaginary, settings: EngineSettings(), wholePlaylist: true, fast: false)
        #expect(list.contains("--yes-playlist"))
        #expect(!list.contains("youtube:formats=dashy"))
        #expect(EngineArguments.search("a \"b\" -- c", count: 8, tools: .imaginary, settings: EngineSettings()).last == "ytsearch8:a \"b\" -- c")
    }
}

struct MediaKitArgumentTests {
    private let input = URL(filePath: "/tmp/in put.m4a"), output = URL(filePath: "/tmp/out put.m4a"), cover = URL(filePath: "/tmp/cover.jpg")

    private func sound(_ format: AudioFormat, codec: String? = "aac", tags: SoundTags = SoundTags(title: "T", artist: "A"), cover: URL? = nil, range: ClipRange? = nil) -> [String] {
        MediaKit.soundArguments(input: input, codec: codec, output: output, format: format, bitrate: 256, tags: tags, cover: cover, pictureNote: nil, range: range)
    }

    @Test func copiesSoundWheneverPossible() {
        #expect(sound(.m4a).joined(separator: " ").contains("-c:a copy"))
        #expect(sound(.opus, codec: "opus").joined(separator: " ").contains("-c:a copy"))
        #expect(!sound(.m4a, codec: "opus").contains("copy"))
        #expect(sound(.mp3).joined(separator: " ").contains("-c:a libmp3lame -b:a 256k"))
        #expect(sound(.m4a).last == "/tmp/out put.m4a")
    }

    @Test func writesTags() {
        let tags = SoundTags(title: "A = \"B\"; #1", artist: "Øst", albumArtist: "Mara", album: "Tapes", number: 3, total: 10, date: "2024-05-02")
        let list = sound(.m4a, tags: tags)
        for expected in ["title=A = \"B\"; #1", "artist=Øst", "album_artist=Mara", "album=Tapes", "track=3/10", "date=2024-05-02"] { #expect(list.contains(expected)) }
        #expect(!sound(.m4a, tags: SoundTags(title: "T")).contains("artist="))
    }

    @Test func leavesCoversOutWhereTheyDontFit() {
        #expect(sound(.mp3, cover: cover).contains("attached_pic"))
        #expect(!sound(.wav, cover: cover).contains("attached_pic"))
        #expect(!sound(.ringtone, cover: cover).contains("attached_pic"))
    }

    /// Copied Opus that's cut while it's read starts before zero, and VLC and others then refuse the file.
    @Test func cutsCopiedOpusOnItsWayOut() {
        let range = ClipRange(start: 7, end: 10)
        let copied = sound(.opus, codec: "opus", range: range), converted = sound(.opus, codec: "aac", range: range), song = sound(.m4a, range: range)
        func cutsFirst(_ list: [String]) -> Bool { (list.firstIndex(of: "-ss") ?? .max) < (list.firstIndex(of: "-i") ?? 0) }
        #expect(copied.contains("-ss") && !cutsFirst(copied))
        #expect(cutsFirst(converted))
        #expect(cutsFirst(song))
    }

    @Test func joinsParts() {
        #expect(MediaKit.joining([ClipRange(start: 1, end: 2.5), ClipRange(start: 10, end: 11)])
            == "[0:a:0]atrim=start=1.000:end=2.500,asetpts=PTS-STARTPTS[p0];[0:a:0]atrim=start=10.000:end=11.000,asetpts=PTS-STARTPTS[p1];[p0][p1]concat=n=2:v=0:a=1[all]")
    }

    @Test func keepsRingtonesShort() {
        let long = sound(.ringtone, range: ClipRange(start: 10, end: 90))
        #expect(long.starts(with: ["-ss", "10.000", "-to", "50.000"]))
        #expect(sound(.ringtone).starts(with: ["-ss", "0.000", "-to", "30.000"]))
        #expect(long.contains("ipod"))
    }

    @Test func convertsForAppleOnTheChipAndWithoutIt() {
        var facts = MediaKit.Facts()
        facts.width = 3840
        facts.height = 2160
        facts.fps = 60
        facts.soundCodec = "opus"
        facts.coverIndex = 1
        let chip = MediaKit.appleArguments(input, output, facts, onChip: true)
        #expect(chip.contains("hevc_videotoolbox"))
        #expect(chip.contains("39000k"))
        #expect(chip.contains("0:v:1"))
        #expect(!MediaKit.appleArguments(input, output, facts, onChip: false).contains("hevc_videotoolbox"))
        facts.isHDR = true
        #expect(MediaKit.appleArguments(input, output, facts, onChip: true).contains("main10"))
    }
}
