import Foundation

enum VideoContainer: String, Codable, Hashable, CaseIterable, Identifiable {
    case mp4, mkv, webm

    var id: String { rawValue }
    var label: String { self == .webm ? "WebM" : rawValue.uppercased() }
    var note: String {
        switch self {
        case .mp4: return "Opens in every Mac app"
        case .mkv: return "Keeps the best picture and sound as they are"
        case .webm: return "For browsers and web pages"
        }
    }
}

enum AudioFormat: String, Codable, Hashable, CaseIterable, Identifiable {
    case m4a, mp3, opus, flac, alac, wav, ogg, ringtone

    var id: String { rawValue }

    var label: String {
        switch self {
        case .m4a: return "M4A"
        case .mp3: return "MP3"
        case .opus: return "Opus"
        case .flac: return "FLAC"
        case .alac: return "ALAC"
        case .wav: return "WAV"
        case .ogg: return "OGG"
        case .ringtone: return "Ringtone"
        }
    }

    var note: String {
        switch self {
        case .m4a: return "Original sound, works in Apple Music"
        case .mp3: return "Plays on anything, converted"
        case .opus: return "Original sound, not for Apple Music"
        case .flac: return "Bigger file, same sound"
        case .alac: return "Apple Lossless, same sound"
        case .wav: return "For editing, same sound"
        case .ogg: return "For games and Linux, converted"
        case .ringtone: return "Up to 40 seconds, for your iPhone"
        }
    }

    /// For the small cards, next to the size.
    func shortNote(on site: Site) -> String {
        switch self {
        case .m4a: return site == .other ? "Straight from the site" : "Straight from \(site.name)"
        case .mp3: return "Plays on anything"
        case .opus: return site == .youTube ? "Original too, for browsers" : "For browsers"
        case .flac: return "For hi-fi players"
        case .alac: return "For Apple Music"
        case .wav: return "For editing"
        case .ogg: return "For games and Linux"
        case .ringtone: return "Up to 40 seconds"
        }
    }

    var fileExtension: String {
        switch self {
        case .alac: return "m4a"
        case .ringtone: return "m4r"
        default: return rawValue
        }
    }

    var holdsArtwork: Bool { self != .wav && self != .ringtone }

    /// Formats that make sense for a whole song or playlist.
    static let songFormats: [AudioFormat] = [.m4a, .mp3, .opus, .flac, .alac, .wav, .ogg]

    /// The saved choice, where whole songs are saved. Whoever made a ringtone last doesn't want a list full of them.
    static func forSongs(_ saved: String?) -> AudioFormat {
        saved.flatMap(AudioFormat.init(rawValue:)).flatMap { songFormats.contains($0) ? $0 : nil } ?? .m4a
    }
    static let bitrates = [128, 192, 256, 320]
    static let ringtoneLimit = 40.0

    /// Typical bytes per second, used only for the size estimate in the list.
    func bytesPerSecond(mp3Bitrate: Int) -> Double {
        switch self {
        case .m4a: return 16_200
        case .mp3: return Double(mp3Bitrate) * 125
        case .opus: return 16_800
        case .flac, .alac: return 98_000
        case .wav: return 192_000
        case .ogg: return 20_000
        case .ringtone: return 32_000
        }
    }
}

/// A part of a video or song, in seconds.
struct ClipRange: Codable, Hashable {
    var start: Double
    var end: Double
    var length: Double { max(0, end - start) }

    /// The same rules for typing, dragging and VoiceOver. Keep the handle that moved.
    mutating func moveRingtoneEdge(starting: Bool, to value: Double, duration: Double) {
        let minimum = min(0.5, duration)
        if starting {
            start = max(0, min(value, end - minimum))
            end = min(end, start + AudioFormat.ringtoneLimit)
        } else {
            end = min(duration, max(value, start + minimum))
            start = max(start, end - AudioFormat.ringtoneLimit)
        }
    }
}

struct VideoOptions: Codable, Hashable {
    /// The largest short side to download. Nil means the best there is.
    var shortSide: Int?
    /// One exact version from the full list.
    var streamID: String?
    var streamCodec: VideoCodec?
    var container = VideoContainer.mp4
    var extras = true
    var subtitles = false
    var subtitleLanguage = "en"
    /// True when the video has no written subtitles in that language, so YouTube's automatic ones are used.
    var automaticSubtitles = true
    var skipSponsors = false
    var convertForApple = false
    /// Only this part.
    var clip: ClipRange?
    var gif = false

    // Newer choices are optional, so downloads that were saved before them can still be read.

    /// Several parts that become one film.
    var parts: [ClipRange]?
    /// Copies the part instead of making it anew. That takes seconds and keeps the original picture, but
    /// the file holds a few seconds before the start, which some apps show.
    var isQuick: Bool?
    var shape: FrameShape?
    /// Where the slice for another shape sits, from 0 to 1.
    var framing: Double?
    /// Width over height of the picture on the site.
    var ratio: Double?

    /// True when only a part is wanted, or several.
    var isPart: Bool { clip != nil || parts != nil }
    var copiesPart: Bool { clip != nil && isQuick == true && !gif && (shape ?? .original) == .original }

    var summary: String {
        if gif { return "GIF" }
        let size: String
        switch shape ?? .original {
        case .original: size = shortSide.map { VideoQuality.name(for: $0) } ?? "Best quality"
        case .tall: size = "Tall"
        case .square: size = "Square"
        }
        if let parts { return "\(size) video of \(parts.count) parts" }
        return "\(size) video" + (clip == nil ? "" : " clip")
    }
}

struct AudioOptions: Codable, Hashable {
    var format = AudioFormat.m4a
    var bitrate = 320
    var extras = true
    var skipSponsors = false
    var clip: ClipRange?
    /// Saves each chapter as its own song.
    var splitChapters = false
    /// Several parts that become one file.
    var parts: [ClipRange]?

    var isPart: Bool { clip != nil || parts != nil }

    var summary: String {
        if format == .ringtone { return "Ringtone" }
        if let parts { return "\(format.label) audio of \(parts.count) parts" }
        return format.label + " audio" + (clip == nil ? "" : " clip")
    }
}

/// Which browser's sign-in to use for age-restricted or members-only videos. Off by default.
enum BrowserCookies: String, CaseIterable, Identifiable, Codable {
    case off, safari, chrome, firefox, edge, brave

    var id: String { rawValue }
    var label: String { self == .off ? "Don't use" : rawValue.capitalized }
}
