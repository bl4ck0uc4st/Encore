import Foundation

/// Downloads with the quality, format and folder the person usually picks, for the times when nobody
/// is at the window to choose.
enum UsualChoice {
    static func request(for media: MediaInfo, asAudio: Bool, upTo lines: Int? = nil) -> DownloadRequest {
        let defaults = UserDefaults.standard
        let work: DownloadRequest.Work
        if asAudio {
            var options = AudioOptions()
            options.format = .forSongs(defaults.string(forKey: Pref.audioFormat))
            options.bitrate = defaults.integer(forKey: Pref.bitrate)
            options.extras = defaults.bool(forKey: Pref.extras)
            work = .audio(options)
        } else {
            var options = VideoOptions()
            options.shortSide = media.quality(upTo: lines ?? defaults.integer(forKey: Pref.quality))?.shortSide
            options.container = VideoContainer(rawValue: defaults.string(forKey: Pref.container) ?? "") ?? .mp4
            options.extras = defaults.bool(forKey: Pref.extras)
            options.skipSponsors = defaults.bool(forKey: Pref.skipSponsors)
            work = .video(media.suited(options))
        }
        return DownloadRequest(page: media.page, title: asAudio ? (media.song ?? media.title) : media.title,
                               subtitle: asAudio ? (media.artist ?? media.channel) : media.channel, artwork: media.artwork,
                               duration: media.duration, isYouTube: media.isYouTube, work: work, folder: Pref.folder(forMusic: asAudio), album: media.album)
    }

    /// The videos of a post on Instagram, or only their sound. Several get a folder of their own.
    static func requests(for post: PlaylistInfo, picked: Set<String>? = nil, asAudio: Bool, upTo lines: Int? = nil) -> [DownloadRequest] {
        let videos = post.entries.filter { picked?.contains($0.id) ?? true }.compactMap(\.media).filter { !asAudio || !$0.isSilent }
        guard videos.count > 1 else { return videos.map { request(for: $0, asAudio: asAudio, upTo: lines) } }
        let group = GroupInfo(id: UUID(), name: post.title, artwork: videos[0].artwork, isSpotify: false, count: videos.count)
        // Many posts share a caption. Reserve room for the shortcode even when the title is long.
        let suffix = InstagramPost(post.page).map { " [\($0.id)]" } ?? ""
        let folderName = FileNaming.clean(post.title, limit: 180 - suffix.utf8.count) + suffix
        return videos.enumerated().map { index, media in
            var one = request(for: media, asAudio: asAudio, upTo: lines)
            one.folder = one.folder.appending(path: folderName, directoryHint: .isDirectory)
            one.group = group
            one.position = index + 1
            one.numbersFile = true
            if asAudio { one.album = post.title }
            return one
        }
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

    /// Whether a link would usually be saved as sound: always from YouTube Music, never from Instagram, elsewhere
    /// like last time.
    static func wantsAudio(_ link: Link) -> Bool {
        if case .video(_, _, true) = link { return true }
        if link.isInstagram { return false }
        return UserDefaults.standard.string(forKey: Pref.lastSection) == AppSection.audio.rawValue
    }
}
