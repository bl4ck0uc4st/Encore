import Foundation

/// Finding something without a link.
extension AppModel {
    /// What Return does in the field at the top. Links open, words are searched for.
    func submit(_ text: String) {
        switch Typed(text) {
        case .nothing: break
        case .link: open(text: text)
        case .words(let words):
            // Spotify has no open search. The same songs are on YouTube Music, and Audio looks there.
            if section == .spotify {
                spotify.text = ""
                section = .audio
            } else if section != .audio, section != .trim {
                section = .video
            }
            // Instagram can't be searched without an account, so words always go to YouTube.
            if current !== desk { current.forgetTyping() }
            if section == .trim { source = desk }
            hidePlayer()
            desk.search(words, section == .audio ? .songs : .videos)
        }
    }

    /// Opens a result like a pasted link, with every quality and format to choose from.
    func open(_ result: SearchResult) {
        whenToolsAreReady { [self] in current.open(result) }
    }

    /// Saves a result with the usual quality or format, without opening it first.
    func download(_ result: SearchResult, asAudio: Bool) {
        guard !isComing(result, asAudio: asAudio) else {
            show(Toast(text: "This one is already in Downloads.", symbol: "arrow.down.circle.fill"))
            return
        }
        download([UsualChoice.request(for: result, asAudio: asAudio)])
    }

    func isComing(_ result: SearchResult, asAudio: Bool) -> Bool {
        queue.items.contains { $0.request.page == result.page && $0.request.isVideo != asAudio }
    }

    /// Set while something opened from search results is showing.
    var wayBack: (() -> Void)? { current.page == nil && current.post == nil ? nil : { [weak self] in self?.goBack() } }

    /// The results belong to the section they were found in, so going back can change the section too.
    func goBack() {
        current.back()
        if section != .trim, section != .instagram, case .search(let page) = desk.state { section = page.kind == .songs ? .audio : .video }
    }
}

extension SearchResult {
    /// The address yt-dlp gives this video, which is how the history recognises it.
    var page: URL { address ?? Link.video(id: id, list: nil, music: false).url }
}

extension UsualChoice {
    /// Nobody has read this page yet, so which sizes it has isn't known. yt-dlp takes the usual one or
    /// the closest below it.
    static func request(for result: SearchResult, asAudio: Bool) -> DownloadRequest {
        var media = MediaInfo(id: result.id, page: result.page, title: result.title, channel: result.channel, duration: result.duration,
                              artwork: result.artwork, isYouTube: result.address == nil)
        media.album = result.album
        var request = request(for: media, asAudio: asAudio)
        if case .video(var options) = request.work {
            let lines = UserDefaults.standard.integer(forKey: Pref.quality)
            options.shortSide = lines > 0 ? lines : nil
            request.work = .video(options)
        }
        return request
    }

    /// "1080p" or "M4A"
    static func name(asAudio: Bool) -> String {
        let defaults = UserDefaults.standard
        if asAudio {
            let format = AudioFormat(rawValue: defaults.string(forKey: Pref.audioFormat) ?? "") ?? .m4a
            return (format == .ringtone ? .m4a : format).label
        }
        let lines = defaults.integer(forKey: Pref.quality)
        return lines > 0 ? VideoQuality.name(for: lines) : "the best quality"
    }
}
