import Foundation

/// Names and starting values of every setting.
enum Pref {
    static let videoFolder = "videoFolder"
    static let musicFolder = "musicFolder"
    static let quality = "preferredQuality"
    static let container = "videoContainer"
    static let audioFormat = "audioFormat"
    static let songFormat = "songFormat"
    static let bitrate = "mp3Bitrate"
    static let extras = "embedExtras"
    static let subtitles = "embedSubtitles"
    static let subtitleLanguage = "subtitleLanguage"
    static let skipSponsors = "skipSponsors"
    static let convertForApple = "convertForApple"
    static let showVersions = "showEveryVersion"
    static let parallel = "parallelDownloads"
    static let speedLimit = "speedLimit"
    static let cookies = "browserCookies"
    static let instagramCookies = "browserCookiesForInstagram"
    static let nightly = "nightlyTools"
    static let notify = "notifyWhenDone"
    static let clipboard = "offerCopiedLinks"
    static let playlistFile = "writePlaylistFile"
    static let menuBar = "showInMenuBar"
    static let shortcut = "downloadShortcut"
    static let addToMusic = "addSongsToAppleMusic"
    static let lastSection = "lastSection"
    static let lastToolCheck = "lastToolCheck"
    static let phone = "sendFromPhone"
    static let phoneSecret = "phoneSecret"
    static let phonePort = "phonePort"
    static let phoneByName = "phoneAddressByName"
    static let look = "look"
    static let autoUpdate = "installUpdatesAutomatically"
    static let lastUpdateCheck = "lastUpdateCheck"
    /// The version that ran last, to say when a new one has taken over.
    static let lastVersion = "lastVersion"
    /// Set when downloads were stopped only for an update.
    static let carryOn = "carryOnAfterUpdate"
    static let downloadsAsList = "downloadsAsList"
    /// Where Encore's icon lies on the Desktop, or nothing.
    static let desktopIcon = "desktopIcon"
    /// Parts are copied as they are, which takes seconds.
    static let quickCut = "quickCut"
    /// Set when Encore moved itself to Applications, to say so once.
    static let hasMoved = "hasMoved"

    static func registerDefaults(_ defaults: UserDefaults = .standard) {
        defaults.register(defaults: [
            quality: 1080, container: VideoContainer.mp4.rawValue, audioFormat: AudioFormat.m4a.rawValue,
            songFormat: AudioFormat.m4a.rawValue, bitrate: 320, extras: true, subtitles: false, subtitleLanguage: "en",
            skipSponsors: false, convertForApple: false, showVersions: false, parallel: 3, speedLimit: 0.0,
            cookies: BrowserCookies.off.rawValue, instagramCookies: BrowserCookies.off.rawValue, nightly: false, notify: true, clipboard: true, playlistFile: true,
            menuBar: true, shortcut: true, addToMusic: false, lastSection: "video", look: Look.system.rawValue, autoUpdate: true,
        ])
    }

    static func folder(forMusic music: Bool, _ defaults: UserDefaults = .standard) -> URL {
        if let path = defaults.string(forKey: music ? musicFolder : videoFolder), !path.isEmpty {
            return URL(filePath: path, directoryHint: .isDirectory)
        }
        let base = music ? URL.musicDirectory : URL.moviesDirectory
        return base.appending(path: "Encore", directoryHint: .isDirectory)
    }

    static func engineSettings(_ defaults: UserDefaults = .standard) -> EngineSettings {
        EngineSettings(cookies: BrowserCookies(rawValue: defaults.string(forKey: cookies) ?? "") ?? .off,
                       instagramCookies: BrowserCookies(rawValue: defaults.string(forKey: instagramCookies) ?? "") ?? .off,
                       speedLimit: defaults.double(forKey: speedLimit))
    }

    /// "Movies / Encore" for people, instead of a full path.
    static func display(_ folder: URL) -> String {
        let home = URL.homeDirectory.path(percentEncoded: false)
        var path = folder.path(percentEncoded: false)
        if path.hasPrefix(home) { path = String(path.dropFirst(home.count)) }
        let parts = path.split(separator: "/").map(String.init)
        return parts.isEmpty ? "Home" : parts.suffix(3).joined(separator: " / ")
    }
}
