import Foundation

/// A playlist or album whose items download together.
struct GroupInfo: Codable, Hashable {
    var id: UUID
    var name: String
    var artwork: URL?
    var isSpotify: Bool
    var count: Int
    /// Write an .m3u8 playlist next to the songs when everything is done.
    var writesPlaylist = false
}

/// Everything needed to run one download, saved to disk so it can carry on after a restart.
struct DownloadRequest: Codable, Identifiable, Hashable {
    enum Work: Codable, Hashable {
        case video(VideoOptions)
        case audio(AudioOptions)
        case song(SpotifyTrack, SongMatch?, AudioFormat, bitrate: Int)
    }

    var id = UUID()
    var page: URL
    var title: String
    var subtitle: String
    var artwork: URL?
    var duration: Double?
    var isYouTube = true
    var work: Work
    var folder: URL
    var chapters: [Chapter] = []
    var album: String?
    var group: GroupInfo?
    var position: Int?
    var numbersFile = false
    var created = Date()

    /// Where the video or sound comes from. Songs from Spotify come from YouTube Music.
    var site: Site { isYouTube || isSong ? .youTube : Site(of: page) }
    var isSong: Bool { if case .song = work { return true } else { return false } }
    var isVideo: Bool { if case .video = work { return true } else { return false } }
    /// Only a part of the video, or several.
    var isPart: Bool {
        switch work {
        case .video(let options): return options.isPart
        case .audio(let options): return options.isPart
        case .song: return false
        }
    }

    var summary: String {
        switch work {
        case .video(let options): return options.summary
        case .audio(let options): return options.splitChapters ? "\(options.format.label), one file per chapter" : options.summary
        case .song(_, _, let format, _): return "\(format.label) song"
        }
    }
}

/// What a running download reports back.
enum EngineReport: Sendable {
    case finding
    case matched(SongMatch)
    case progress(ProgressMeter.Reading)
    case stage(String, fraction: Double?)
    case artwork(URL)
}

struct EngineResult: Sendable {
    var files: [URL]
    /// The embedded cover, kept for the history after the working folder is gone.
    var cover: Data?
}
