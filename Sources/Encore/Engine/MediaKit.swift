import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct SoundTags: Sendable, Hashable {
    var title = ""
    var artist = ""
    var albumArtist: String?
    var album: String?
    var number: Int?
    var total: Int?
    var date: String?
    var source: String?

    var arguments: [String] {
        var pairs: [(String, String)] = [("title", title), ("artist", artist)]
        if let albumArtist { pairs.append(("album_artist", albumArtist)) }
        if let album { pairs.append(("album", album)) }
        if let number { pairs.append(("track", total.map { "\(number)/\($0)" } ?? "\(number)")) }
        if let date { pairs.append(("date", date)) }
        if let source { pairs.append(("comment", source)) }
        return pairs.filter { !$0.1.isEmpty }.flatMap { ["-metadata", "\($0.0)=\($0.1)"] }
    }
}

/// Everything Encore does with FFmpeg after a download: converting, tagging, cutting and GIFs.
struct MediaKit: Sendable {
    let tools: ToolPaths

    struct Facts: Sendable {
        var duration: Double?
        var soundCodec: String?
        var pictureCodec: String?
        var width: Int?
        var height: Int?
        var fps: Double?
        /// The size of the whole file, and how much of it one second takes.
        var bytes: Int64?
        var kbps: Double?
        var isHDR = false
        /// Where an embedded cover sits among the pictures.
        var coverIndex: Int?
    }

    // MARK: Running FFmpeg

    func run(_ arguments: [String], length: Double? = nil, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        let log = LineLog(limit: 40)
        let exit = try await HelperProcess().run(
            tools.ffmpeg,
            ["-hide_banner", "-nostdin", "-loglevel", "error", "-nostats", "-progress", "pipe:1", "-y"] + arguments,
            environment: tools.environment,
            output: { line in
                guard let length, length > 0, line.hasPrefix("out_time_us="), let micro = Double(line.dropFirst(12)) else { return }
                progress(min(1, max(0, micro / 1_000_000 / length)))
            },
            errors: { log.add($0) })
        try Task.checkCancellation()
        guard exit.isSuccess else {
            let text = log.lines.joined(separator: "\n")
            if text.contains("No space left") { throw Problem(.diskFull, details: text) }
            throw Problem(.converting, details: text)
        }
    }

    /// Files on the web work too. FFmpeg only fetches their first bytes.
    func facts(_ file: URL, agent: String? = nil) async throws -> Facts {
        let place = file.isFileURL ? [file.path] : ["-rw_timeout", "8000000"] + (agent.map { ["-user_agent", $0] } ?? []) + [file.absoluteString]
        let result = try await HelperProcess.capture(
            tools.ffprobe,
            ["-v", "error", "-show_entries", "stream=codec_type,codec_name,width,height,avg_frame_rate,color_transfer:stream_disposition=attached_pic:format=duration,size,bit_rate",
             "-of", "json"] + place,
            environment: tools.environment)
        guard result.exit.isSuccess, let json = try? JSON(text: result.output) else {
            throw Problem(.converting, details: result.errors.joined(separator: "\n"))
        }
        var facts = Facts()
        facts.duration = json["format"]["duration"].string.flatMap(Double.init)
        facts.bytes = json["format"]["size"].string.flatMap(Int64.init)
        facts.kbps = json["format"]["bit_rate"].string.flatMap(Double.init).map { $0 / 1000 }
        var pictures = 0
        for stream in json["streams"].array {
            defer { if stream["codec_type"].string == "video" { pictures += 1 } }
            switch stream["codec_type"].string {
            case "audio" where facts.soundCodec == nil:
                facts.soundCodec = stream["codec_name"].string
            case "video" where stream["disposition"]["attached_pic"].int == 1:
                facts.coverIndex = facts.coverIndex ?? pictures
            case "video" where facts.pictureCodec == nil:
                facts.pictureCodec = stream["codec_name"].string
                facts.width = stream["width"].int
                facts.height = stream["height"].int
                let rate = (stream["avg_frame_rate"].string ?? "").split(separator: "/").compactMap { Double($0) }
                if rate.count == 2, rate[1] > 0 { facts.fps = rate[0] / rate[1] }
                facts.isHDR = ["smpte2084", "arib-std-b67"].contains(stream["color_transfer"].string ?? "")
            default: break
            }
        }
        return facts
    }

    // MARK: Sound

    /// Writes a finished sound file. The original is copied untouched whenever the format allows it.
    func sound(_ input: URL, codec: String?, to output: URL, format: AudioFormat, bitrate: Int, tags: SoundTags,
               cover: URL?, range: ClipRange? = nil, length: Double?, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        var pictureNote: URL?
        if let cover, [.opus, .ogg].contains(format) {
            pictureNote = output.deletingLastPathComponent().appending(path: "cover-\(UUID().uuidString).txt")
            try Self.pictureNote(for: cover).write(to: pictureNote!, atomically: true, encoding: .utf8)
        }
        defer { if let pictureNote { try? FileManager.default.removeItem(at: pictureNote) } }
        let arguments = Self.soundArguments(input: input, codec: codec, output: output, format: format, bitrate: bitrate,
                                            tags: tags, cover: cover, pictureNote: pictureNote, range: range)
        try await run(arguments, length: range?.length ?? length, progress: progress)
    }

    static func soundArguments(input: URL, codec: String?, output: URL, format: AudioFormat, bitrate: Int, tags: SoundTags,
                               cover: URL?, pictureNote: URL?, range: ClipRange?) -> [String] {
        var list: [String] = []
        var range = range
        if format == .ringtone {
            let start = range?.start ?? 0
            range = ClipRange(start: start, end: min(range?.end ?? start + 30, start + AudioFormat.ringtoneLimit))
        }
        let cut = range.map { ["-ss", seconds($0.start), "-to", seconds($0.end)] } ?? []
        // Opus that's only copied has to be cut on its way out. Cut on its way in, it begins before zero,
        // and most players can't open that.
        let cutsLast = format == .opus && codec == "opus"
        if !cutsLast { list += cut }
        list += ["-i", input.path]

        let picture = cover != nil && pictureNote == nil && format.holdsArtwork
        if picture, let cover { list += ["-i", cover.path] }
        if let pictureNote { list += ["-f", "ffmetadata", "-i", pictureNote.path] }
        list += ["-map", "0:a:0"]
        if picture { list += ["-map", "1:v:0"] }
        list += ["-map_metadata", pictureNote == nil ? "-1" : "1", "-map_chapters", "-1"]

        switch format {
        case .m4a:
            list += codec == "aac" ? ["-c:a", "copy"] : ["-c:a", "aac", "-b:a", "256k"]
        case .mp3:
            list += ["-c:a", "libmp3lame", "-b:a", "\(bitrate)k", "-id3v2_version", "3", "-write_id3v1", "0"]
        case .opus:
            list += codec == "opus" ? ["-c:a", "copy"] : ["-c:a", "libopus", "-b:a", "160k"]
        case .flac:
            list += ["-c:a", "flac", "-sample_fmt", "s16"]
        case .alac:
            list += ["-c:a", "alac", "-sample_fmt", "s16p"]
        case .wav:
            list += ["-c:a", "pcm_s16le"]
        case .ogg:
            list += ["-c:a", "libvorbis", "-q:a", "6"]
        case .ringtone:
            let length = range?.length ?? 30
            list += ["-af", "afade=t=in:d=0.3,afade=t=out:st=\(seconds(max(0, length - 1.5))):d=1.5", "-c:a", "aac", "-b:a", "256k", "-f", "ipod"]
        }
        if picture {
            list += ["-c:v", "copy", "-disposition:v:0", "attached_pic"]
            if format == .mp3 || format == .flac {
                list += ["-metadata:s:v:0", "title=Album cover", "-metadata:s:v:0", "comment=Cover (front)"]
            }
        }
        if format == .m4a || format == .alac { list += ["-movflags", "+faststart"] }
        if cutsLast { list += cut }
        list += tags.arguments
        return list + [output.path]
    }

    /// Ogg files carry their cover as a text field in the FLAC picture layout.
    static func pictureNote(for cover: URL) throws -> String {
        let image = try Data(contentsOf: cover)
        func word(_ value: Int) -> Data { withUnsafeBytes(of: UInt32(value).bigEndian) { Data($0) } }
        let type = Data("image/jpeg".utf8)
        var block = word(3) + word(type.count) + type + word(0)
        block += word(0) + word(0) + word(0) + word(0) + word(image.count) + image
        let escaped = block.base64EncodedString().replacingOccurrences(of: "=", with: "\\=")
        return ";FFMETADATA1\nMETADATA_BLOCK_PICTURE=\(escaped)\n"
    }

    // MARK: Pictures

    /// A square or full-frame JPEG that every player accepts, from whatever the site sent.
    static func cover(from data: Data, square: Bool, side: Int = 1000, to output: URL) throws {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw Problem(.converting, details: "The cover couldn't be read.") }
        let short = min(image.width, image.height)
        let area = square ? CGRect(x: (image.width - short) / 2, y: (image.height - short) / 2, width: short, height: short)
                          : CGRect(x: 0, y: 0, width: image.width, height: image.height)
        guard let cropped = image.cropping(to: area) else { throw Problem(.converting, details: "The cover couldn't be cropped.") }
        let scale = min(1, Double(side) / Double(max(cropped.width, cropped.height)))
        let size = CGSize(width: max(1, (Double(cropped.width) * scale).rounded()), height: max(1, (Double(cropped.height) * scale).rounded()))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw Problem(.converting, details: "The cover couldn't be drawn.")
        }
        context.interpolationQuality = .high
        context.draw(cropped, in: CGRect(origin: .zero, size: size))
        guard let final = context.makeImage(),
              let target = CGImageDestinationCreateWithURL(output as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw Problem(.converting, details: "The cover couldn't be saved.")
        }
        CGImageDestinationAddImage(target, final, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
        guard CGImageDestinationFinalize(target) else { throw Problem(.converting, details: "The cover couldn't be saved.") }
    }

    /// One frame of a film, to tell it from others in a list.
    func still(_ input: URL, at seconds: Double, to output: URL) async throws {
        try await run(["-ss", Self.seconds(seconds), "-i", input.path, "-map", "0:V:0", "-frames:v", "1", "-vf", "scale='min(960,iw)':-2", "-q:v", "3", output.path])
    }

    /// Puts films that were made in the same way behind each other. The picture is copied. The sound is made
    /// anew, because copied pieces of it would drift away from the picture a little with every part.
    func join(_ films: [URL], to output: URL, title: String?, source: String) async throws {
        let list = output.deletingLastPathComponent().appending(path: "list.txt")
        defer { try? FileManager.default.removeItem(at: list) }
        try films.map { "file '\($0.lastPathComponent)'\n" }.joined().write(to: list, atomically: true, encoding: .utf8)
        var arguments = ["-f", "concat", "-safe", "0", "-i", list.path, "-map", "0:V:0", "-map", "0:a:0?", "-c:v", "copy", "-c:a", "aac", "-b:a", "192k", "-map_metadata", "-1"]
        if let title { arguments += ["-metadata", "title=\(title)", "-metadata", "comment=\(source)"] }
        try await run(arguments + ["-movflags", "+faststart", output.path])
    }

    /// Several parts of one sound file in one, without losing anything.
    func join(_ parts: [ClipRange], of input: URL, to output: URL) async throws {
        try await run(["-i", input.path, "-filter_complex", Self.joining(parts), "-map", "[all]", "-c:a", "flac", "-sample_fmt", "s16", output.path])
    }

    static func joining(_ parts: [ClipRange]) -> String {
        let cuts = parts.enumerated().map { index, part in
            "[0:a:0]atrim=start=\(seconds(part.start)):end=\(seconds(part.end)),asetpts=PTS-STARTPTS[p\(index)]"
        }
        return (cuts + [parts.indices.map { "[p\($0)]" }.joined() + "concat=n=\(parts.count):v=0:a=1[all]"]).joined(separator: ";")
    }

    /// A looping GIF with its own colour palette, small enough to send in a chat.
    func gif(_ input: URL, to output: URL, length: Double?, progress: @escaping @Sendable (Double) -> Void) async throws {
        let filter = "fps=15,scale=w='min(540,iw)':h='min(540,ih)':force_original_aspect_ratio=decrease:force_divisible_by=2:flags=lanczos,split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle"
        try await run(["-i", input.path, "-filter_complex", filter, "-an", "-loop", "0", output.path], length: length, progress: progress)
    }

    /// Converts the picture so QuickTime and Photos can open it. The Mac's own video chip does this
    /// quickly. Where there is none, as on a virtual Mac, the processor does the same more slowly.
    /// A short one `forSharing` becomes H.264, which every phone, chat and website takes.
    func convertForApple(_ input: URL, to output: URL, facts: Facts, forSharing: Bool = false, progress: @escaping @Sendable (Double) -> Void) async throws {
        if forSharing, !facts.isHDR, (facts.duration ?? .infinity) <= 600 {
            return try await run(Self.sharingArguments(input, output, facts), length: facts.duration, progress: progress)
        }
        do {
            try await run(Self.appleArguments(input, output, facts, onChip: true), length: facts.duration, progress: progress)
        } catch let problem as Problem where problem.kind == .converting {
            try await run(Self.appleArguments(input, output, facts, onChip: false), length: facts.duration, progress: progress)
        }
    }

    private static func picks(_ input: URL, _ facts: Facts) -> [String] {
        ["-i", input.path, "-map", "0:V:0", "-map", "0:a?", "-map", "0:s?"]
            + (facts.coverIndex.map { ["-map", "0:v:\($0)", "-c:v:1", "copy", "-disposition:v:1", "attached_pic"] } ?? [])
    }

    /// The picture came with little data, so a small file already keeps all of it.
    static func sharingArguments(_ input: URL, _ output: URL, _ facts: Facts) -> [String] {
        var list = picks(input, facts) + ["-c:v:0", "libx264", "-preset", "veryfast", "-crf", "20", "-pix_fmt:v:0", "yuv420p"]
        if let kbps = facts.kbps, kbps > 0 {
            let most = Int(max(2500, kbps * 3))
            list += ["-maxrate:v:0", "\(most)k", "-bufsize:v:0", "\(most * 2)k"]
        }
        return list + ["-c:a", "copy", "-c:s", "copy", "-map_metadata", "0", "-movflags", "+faststart", output.path]
    }

    static func appleArguments(_ input: URL, _ output: URL, _ facts: Facts, onChip: Bool) -> [String] {
        var list = picks(input, facts)
        if onChip {
            let lines = min(facts.width ?? 3840, facts.height ?? 2160)
            let base: Double
            switch lines {
            case 2160...: base = 26
            case 1440...: base = 14
            case 1080...: base = 8
            default: base = 4
            }
            let rate = Int(base * ((facts.fps ?? 30) > 40 ? 1.5 : 1) * 1000)
            list += ["-c:v:0", "hevc_videotoolbox", "-b:v:0", "\(rate)k", "-maxrate:v:0", "\(rate * 3 / 2)k", "-bufsize:v:0", "\(rate * 3)k",
                     "-allow_sw", "1", "-tag:v:0", "hvc1"]
            list += facts.isHDR ? ["-profile:v:0", "main10", "-pix_fmt:v:0", "p010le"] : ["-pix_fmt:v:0", "nv12"]
        } else if facts.isHDR {
            list += ["-c:v:0", "libx265", "-preset", "veryfast", "-crf", "20", "-pix_fmt:v:0", "yuv420p10le", "-tag:v:0", "hvc1", "-x265-params", "log-level=error"]
        } else {
            list += ["-c:v:0", "libx264", "-preset", "veryfast", "-crf", "19", "-pix_fmt:v:0", "yuv420p"]
        }
        list += facts.soundCodec == "aac" ? ["-c:a", "copy"] : ["-c:a", "aac", "-b:a", "256k"]
        return list + ["-c:s", "copy", "-map_metadata", "0", "-movflags", "+faststart", output.path]
    }

    static func seconds(_ value: Double) -> String { String(format: "%.3f", max(0, value)) }
}
