import Foundation

/// Downloads with the quality, format and folder the person usually picks, for the times when nobody
/// is at the window to choose.
enum UsualChoice {
    static func request(for media: MediaInfo, asAudio: Bool) -> DownloadRequest {
        let defaults = UserDefaults.standard
        let work: DownloadRequest.Work
        if asAudio {
            var options = AudioOptions()
            let saved = AudioFormat(rawValue: defaults.string(forKey: Pref.audioFormat) ?? "") ?? .m4a
            options.format = saved == .ringtone ? .m4a : saved
            options.bitrate = defaults.integer(forKey: Pref.bitrate)
            options.extras = defaults.bool(forKey: Pref.extras)
            work = .audio(options)
        } else {
            var options = VideoOptions()
            options.shortSide = media.quality(upTo: defaults.integer(forKey: Pref.quality))?.shortSide
            options.container = VideoContainer(rawValue: defaults.string(forKey: Pref.container) ?? "") ?? .mp4
            options.extras = defaults.bool(forKey: Pref.extras)
            options.skipSponsors = defaults.bool(forKey: Pref.skipSponsors)
            work = .video(options)
        }
        return DownloadRequest(page: media.page, title: asAudio ? (media.song ?? media.title) : media.title,
                               subtitle: asAudio ? (media.artist ?? media.channel) : media.channel, artwork: media.artwork,
                               duration: media.duration, isYouTube: media.isYouTube, work: work, folder: Pref.folder(forMusic: asAudio), album: media.album)
    }

    /// One song, or a whole album or playlist in a folder of its own.
    static func requests(for collection: SpotifyCollection) -> [DownloadRequest] {
        let defaults = UserDefaults.standard
        let format = AudioFormat(rawValue: defaults.string(forKey: Pref.songFormat) ?? "") ?? .m4a
        let bitrate = defaults.integer(forKey: Pref.bitrate)
        let single = collection.kind == .track
        let base = Pref.folder(forMusic: true)
        let folder = single ? base : base.appending(path: FileNaming.clean(collection.name), directoryHint: .isDirectory)
        let group = single ? nil : GroupInfo(id: UUID(), name: collection.name, artwork: collection.artwork, isSpotify: true, count: collection.tracks.count,
                                             writesPlaylist: collection.kind == .playlist && defaults.bool(forKey: Pref.playlistFile))
        return collection.tracks.enumerated().map { index, track in
            DownloadRequest(page: track.page, title: track.title, subtitle: track.artistLine, artwork: track.artwork, duration: track.duration,
                            work: .song(track, nil, format, bitrate: bitrate), folder: folder, album: track.album, group: group,
                            position: index + 1, numbersFile: collection.kind == .album)
        }
    }

    /// Whether a link would usually be saved as sound: always from YouTube Music, elsewhere like last time.
    static func wantsAudio(_ link: Link) -> Bool {
        if case .video(_, _, true) = link { return true }
        return UserDefaults.standard.string(forKey: Pref.lastSection) == AppSection.audio.rawValue
    }
}
