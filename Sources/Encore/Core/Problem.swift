import Foundation

/// Something that went wrong, in words that say what to do next.
struct Problem: Error, Hashable, Codable {
    enum Kind: String, Codable, CaseIterable {
        case offline, noAnswer, privateVideo, removed, region, age, signIn, members, live, upcoming, slowDown, refused, siteChanged
        case toolMissing, versionGone, protected, unsupported, diskFull, folder, converting, noMatch, spotify, cookies
        case nothingFound, search, noLength
        case notAPost, noVideo, notVideoItem, silent, signInChanged
        case cancelled, unknown
    }

    var kind: Kind
    var details = ""
    /// Where it happened. Nothing means YouTube, because most things happen there.
    var site: Site?

    init(_ kind: Kind, details: String = "", site: Site? = nil) {
        self.kind = kind
        self.details = details
        self.site = site
    }

    /// The same problem, knowing where it happened.
    func on(_ site: Site) -> Problem {
        var copy = self
        copy.site = copy.site ?? site
        return copy
    }

    var message: String {
        let name = (site ?? .youTube).name
        if site == .instagram, let words = onInstagram { return words }
        switch kind {
        case .offline: return "You're offline. Check your connection, then try again."
        case .noAnswer: return "The site didn't answer. Check your connection, or try again in a moment."
        case .privateVideo: return "This video is private. Ask the owner for access, or try another link."
        case .removed: return "This video isn't available anymore."
        case .region: return "This video is blocked in your country."
        case .age: return "This one only plays when you're signed in. Turn on your browser's sign-in in Settings, then try again."
        case .signIn: return "\(name) wants proof you're a person. Wait a while, or turn on your browser's sign-in in Settings."
        case .members: return "This video is for channel members. Turn on your browser's sign-in in Settings if you're a member."
        case .live: return "This is still live. Try again after it ends."
        case .upcoming: return "This hasn't started yet. Try again after it has been shown."
        case .slowDown: return "\(name) is asking Encore to slow down. Wait a few minutes, then try again."
        case .refused: return "\(name) refused this download. Try again in a moment."
        case .siteChanged: return "\(name) changed something. Update the download tools, then try again."
        case .toolMissing: return "A download tool is missing or damaged. Reinstall the tools in Settings."
        case .versionGone: return "That version isn't offered anymore. Pick another quality."
        case .protected: return "This is copy-protected and can't be downloaded."
        case .unsupported: return "Encore can't download from this link."
        case .diskFull: return "There isn't enough space on this disk. Free some up, then try again."
        case .folder: return "Encore can't save to that folder. Pick another one in Settings."
        case .converting: return "The download worked, but converting it failed. Try another format."
        case .noMatch: return "No good match on YouTube Music. Paste a YouTube link for this song."
        case .spotify: return "Couldn't read this from Spotify. Check that the link is public, then try again."
        case .cookies: return "Encore couldn't read your browser's sign-in. For Safari, allow Full Disk Access in System Settings."
        case .nothingFound: return "Nothing came up for these words. Check the spelling, or try fewer words."
        case .search: return "YouTube didn't answer this search. Try again in a moment, or paste a link."
        case .noLength: return "This video doesn't say how long it is, so there's no timeline for it. You can still save all of it under Video."
        case .notAPost: return "This link leads to a profile, a story or another page. Encore takes reels and posts with videos. Open one on Instagram and copy its link."
        case .noVideo: return "There's no video in this post, only pictures."
        case .notVideoItem: return "That item is a photo or is unavailable. Open the post in Encore to pick a video."
        case .signInChanged: return "Your Instagram sign-in changed. Refresh this link to load it with your current settings."
        case .silent: return "This video has no sound."
        case .cancelled: return "Stopped."
        case .unknown: return "Something went wrong with this download."
        }
    }

    /// Instagram says little about why it keeps something back, so the words have to cover every reason.
    private var onInstagram: String? {
        switch kind {
        case .noLength: return "Encore couldn't read the length of this video. Refresh the link to try again, or save the whole video under Instagram."
        case .signIn: return "Check that you can open this post in your browser, then choose that browser for Instagram."
        case .age: return "Instagram only shows this one to people who are signed in, or it's gone. If it opens in your browser, turn on your sign-in for Instagram in Settings."
        case .privateVideo: return "Your account can't see this one, or it's gone. Check that it opens in your browser, then try again."
        case .slowDown: return "Instagram wants a pause. Wait a while, or turn on your sign-in for Instagram in Settings."
        default: return nil
        }
    }

    /// The message where the button that uses a browser's sign-in is right below it, so nobody has to look for it in Settings.
    var advice: String {
        guard wantsSignIn else { return message }
        switch kind {
        case .age: return "Instagram only shows this one to people who are signed in, or it's gone. If it opens in your browser, Encore can use your sign-in from there."
        case .slowDown: return "Instagram wants a pause. Wait a while, or let Encore use your sign-in from a browser."
        default: return message
        }
    }

    /// A sign-in from the browser would probably get past this.
    var wantsSignIn: Bool { site == .instagram && [.age, .privateVideo, .slowDown, .cookies, .signIn].contains(kind) }

    var offersRefresh: Bool { site == .instagram && [.noLength, .refused, .versionGone, .siteChanged, .signInChanged].contains(kind) }

    /// Worth one more go without the parallel parts or the saved page data.
    var mayWorkPlainly: Bool { [.refused, .versionGone, .unknown, .siteChanged].contains(kind) }
    /// yt-dlp gives up on the whole video when it can't fetch or add the picture a site names for it.
    var mayComeFromCover: Bool { kind == .converting || details.lowercased().contains("unsupported url scheme") }
    /// Newer download tools often fix these.
    var mayNeedUpdate: Bool { kind == .siteChanged || kind == .refused }
    var canRetry: Bool {
        if site == .instagram, kind == .privateVideo || kind == .noLength { return true }
        return ![.privateVideo, .removed, .region, .protected, .unsupported, .nothingFound, .noLength, .notAPost, .noVideo, .notVideoItem, .silent].contains(kind)
    }

    /// The big words above the message.
    var headline: String {
        if site == .instagram, kind == .noLength { return "The timeline needs a duration" }
        if kind == .signInChanged { return "Instagram sign-in changed" }
        if site == .instagram, kind == .age || kind == .privateVideo { return "Instagram won't show this one" }
        return kind == .nothingFound ? "Nothing found" : "That didn't work"
    }

    /// Checked in order, so specific wording comes before general wording.
    private static let patterns: [(String, Kind)] = [
        ("not a bot", .signIn), ("captcha challenge", .signIn),
        // Instagram's reasons for keeping a post back.
        ("exceeded the rate-limit", .slowDown), ("please wait a few minutes", .slowDown), ("empty media response", .age), ("restricted video", .age),
        ("confirm your age", .age), ("age-restricted", .age), ("inappropriate for some users", .age),
        ("private video", .privateVideo), ("video is private", .privateVideo),
        ("members-only", .members), ("join this channel", .members), ("available to this channel's members", .members),
        ("available in your country", .region), ("available from your location", .region), ("geo restriction", .region),
        ("geo-restricted", .region), ("blocked it in your country", .region),
        ("live event will begin", .upcoming), ("premieres in", .upcoming), ("premiere will begin", .upcoming),
        ("rate-limited by youtube", .slowDown), ("ip is likely being blocked", .slowDown), ("http error 429", .slowDown),
        ("too many requests", .slowDown),
        ("no space left on device", .diskFull), ("errno 28", .diskFull),
        ("cookies.binarycookies", .cookies), ("cookies database", .cookies), ("could not find safari cookies", .cookies),
        ("failed to load cookies", .cookies), ("find-generic-password failed", .cookies), ("could not find firefox cookies", .cookies),
        ("could not find chrome cookies", .cookies), ("cannot decrypt", .cookies),
        ("ffmpeg not found", .toolMissing), ("ffprobe and ffmpeg not found", .toolMissing), ("ffmpeg is not installed", .toolMissing),
        ("no supported javascript runtime", .toolMissing),
        ("drm protected", .protected), ("drm protection", .protected),
        ("requested format is not available", .versionGone),
        ("http error 403", .refused), ("page needs to be reloaded", .refused),
        // A part that's gone, not the whole video.
        ("got error: http error 404", .refused), ("got error: http error 410", .refused),
        ("challenge solving failed", .siteChanged), ("unable to extract", .siteChanged), ("no video formats found", .siteChanged),
        ("signature extraction failed", .siteChanged), ("only images are available", .siteChanged), ("not available on this app", .siteChanged),
        ("video unavailable", .removed), ("video is unavailable", .removed), ("video is not available", .removed),
        ("has been removed", .removed), ("no longer available", .removed), ("recording is not available", .removed),
        ("account associated with this video has been terminated", .removed), ("playlist does not exist", .removed),
        ("http error 404", .removed), ("http error 410", .removed),
        ("unsupported url", .unsupported), ("is not a valid url", .unsupported), ("no video could be found", .unsupported),
        ("there is no video in this post", .noVideo),
        ("login required", .age), ("login details are needed", .age), ("log in to", .age), ("please sign in", .age), ("registered users", .age),
        // The Mac is online here. It's the other side that doesn't answer.
        ("connection reset", .noAnswer), ("connection refused", .noAnswer), ("timed out", .noAnswer), ("without response", .noAnswer),
        ("incompleteread", .noAnswer), ("content too short", .noAnswer), ("certificate_verify_failed", .noAnswer), ("http error 50", .noAnswer),
        ("failed to resolve", .offline), ("failed to establish a new connection", .offline), ("nodename nor servname", .offline),
        ("network is unreachable", .offline), ("no route to host", .offline), ("internet connection appears to be offline", .offline),
        ("permission denied", .folder), ("operation not permitted", .folder), ("read-only file system", .folder),
        ("postprocessing:", .converting), ("conversion failed", .converting),
    ]

    /// Works out what happened from yt-dlp's error lines.
    static func classify(_ lines: [String]) -> Problem {
        // For a part that didn't arrive, yt-dlp ends the line right after "ERROR:" and explains on the next one.
        let errors = lines.indices.filter { lines[$0].hasPrefix("ERROR:") }.map { index in
            let isBare = lines[index].trimmingCharacters(in: .whitespaces) == "ERROR:"
            return isBare && index + 1 < lines.count ? "ERROR: " + lines[index + 1] : lines[index]
        }
        let details = (errors.isEmpty ? Array(lines.suffix(6)) : errors).joined(separator: "\n")
        for source in [errors, lines] {
            let text = source.joined(separator: "\n").lowercased()
            guard !text.isEmpty else { continue }
            // YouTube writes both kinds of apostrophe.
            let plain = text.replacingOccurrences(of: "\u{2019}", with: "'")
            if let hit = patterns.first(where: { plain.contains($0.0) }) { return Problem(hit.1, details: details) }
        }
        return Problem(.unknown, details: details)
    }

    static func wrap(_ error: Error) -> Problem {
        if let problem = error as? Problem { return problem }
        if error is CancellationError { return Problem(.cancelled) }
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain {
            if ns.code == NSURLErrorCancelled { return Problem(.cancelled) }
            let isOffline = [NSURLErrorNotConnectedToInternet, NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed, NSURLErrorDataNotAllowed, NSURLErrorInternationalRoamingOff].contains(ns.code)
            return Problem(isOffline ? .offline : .noAnswer, details: ns.localizedDescription)
        }
        if ns.domain == NSCocoaErrorDomain {
            if ns.code == NSFileWriteOutOfSpaceError { return Problem(.diskFull, details: ns.localizedDescription) }
            if [NSFileWriteNoPermissionError, NSFileReadNoPermissionError, NSFileWriteVolumeReadOnlyError].contains(ns.code) {
                return Problem(.folder, details: ns.localizedDescription)
            }
        }
        return Problem(.unknown, details: ns.localizedDescription)
    }
}
