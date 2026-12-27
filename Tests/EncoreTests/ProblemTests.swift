import Foundation
import Testing
@testable import Encore

struct ProblemTests {
    /// Messages as yt-dlp 2026.12.12 prints them.
    @Test(arguments: [
        ("ERROR: [youtube] aaaaaaaaaaa: Sign in to confirm you\u{2019}re not a bot. Use --cookies-from-browser or --cookies for the authentication. See  https://github.com/yt-dlp/yt-dlp/wiki/FAQ#how-do-i-pass-cookies-to-yt-dlp  for how to manually pass cookies", Problem.Kind.signIn),
        ("ERROR: [youtube] aaaaaaaaaaa: Sign in to confirm your age. This video may be inappropriate for some users. Use --cookies-from-browser or --cookies for the authentication.", .age),
        ("ERROR: [youtube] aaaaaaaaaaa: Private video. Sign in if you've been granted access to this video. Use --cookies-from-browser", .privateVideo),
        ("ERROR: [youtube] aaaaaaaaaaa: Video unavailable. This video is private", .privateVideo),
        ("ERROR: [youtube] aaaaaaaaaaa: Join this channel to get access to members-only content like this video, and other exclusive perks.", .members),
        ("ERROR: [youtube] aaaaaaaaaaa: This video is available to this channel's members on level: Fan (or any higher level). Join this channel to get access.", .members),
        ("ERROR: [youtube] aaaaaaaaaaa: Video unavailable. This video has been removed by the uploader", .removed),
        ("ERROR: [youtube] aaaaaaaaaaa: Video unavailable. This video is no longer available because the YouTube account associated with this video has been terminated.", .removed),
        ("ERROR: [youtube] aaaaaaaaaaa: Video unavailable", .removed),
        ("ERROR: [youtube:tab] PL1: YouTube said: The playlist does not exist.", .removed),
        ("ERROR: [youtube] aaaaaaaaaaa: The uploader has not made this video available in your country\nYou might want to use a VPN or a proxy server (with --proxy) to workaround.", .region),
        ("ERROR: [youtube] aaaaaaaaaaa: Video unavailable. This video contains content from Someone, who has blocked it in your country on copyright grounds", .region),
        ("ERROR: [vimeo] 1: This video is not available from your location due to geo restriction", .region),
        ("ERROR: [youtube] aaaaaaaaaaa: This live event will begin in 3 hours.", .upcoming),
        ("ERROR: [youtube] aaaaaaaaaaa: Premieres in 2 hours", .upcoming),
        ("ERROR: [youtube] aaaaaaaaaaa: Video unavailable. This content isn't available, try again later. The current session has been rate-limited by YouTube for up to an hour.", .slowDown),
        ("ERROR: [youtube] aaaaaaaaaaa: Unable to download API page: HTTP Error 429: Too Many Requests (caused by <HTTPError 429: Too Many Requests>)", .slowDown),
        ("ERROR: unable to download video data: HTTP Error 403: Forbidden", .refused),
        ("ERROR: [youtube] aaaaaaaaaaa: Requested format is not available. Use --list-formats for a list of available formats", .versionGone),
        ("ERROR: [youtube] aaaaaaaaaaa: No video formats found!; please report this issue on  https://github.com/yt-dlp/yt-dlp/issues", .siteChanged),
        ("ERROR: [youtube] aaaaaaaaaaa: This video is DRM protected", .protected),
        ("ERROR: [DRM] The requested site is known to use DRM protection. It will NOT be supported.", .protected),
        ("ERROR: Unsupported URL: https://example.com/", .unsupported),
        ("ERROR: [generic] 'hello' is not a valid URL. Set --default-search \"ytsearch\" (or run  yt-dlp \"ytsearch:hello\" ) to search YouTube", .unsupported),
        ("ERROR: [generic] x: Unable to download webpage: HTTPSConnection(host='www.youtube.com', port=443): Failed to resolve 'www.youtube.com' ([Errno 8] nodename nor servname provided, or not known) (caused by TransportError(...))", .offline),
        ("ERROR: unable to download video data: The read operation timed out", .noAnswer),
        ("ERROR: [generic] Unable to download webpage: ('Connection aborted.', ConnectionResetError(54, 'Connection reset by peer'))", .noAnswer),
        ("ERROR: [generic] Unable to download webpage: HTTP Error 503: Service Unavailable (caused by <HTTPError 503: Service Unavailable>)", .noAnswer),
        ("ERROR: unable to write data: [Errno 28] No space left on device", .diskFull),
        ("ERROR: unable to open for writing: [Errno 13] Permission denied: '/Volumes/Disk/media.mp4.part'", .folder),
        ("ERROR: Postprocessing: ffprobe and ffmpeg not found. Please install or provide the path using --ffmpeg-location", .toolMissing),
        ("ERROR: Postprocessing: Conversion failed!", .converting),
        ("ERROR: could not find safari cookies database", .cookies),
        ("ERROR: [Errno 1] Operation not permitted: '/Users/me/Library/Containers/com.apple.Safari/Data/Library/Cookies/Cookies.binarycookies'", .cookies),
        ("ERROR: could not find brave cookies database in \"/Users/me/Library/Application Support/BraveSoftware/Brave-Browser\"", .cookies),
        ("ERROR: [instagram] x: Requested content is not available, rate-limit reached or login required. Use --cookies", .age),
        ("ERROR: [Instagram] x: Instagram sent an empty media response. Check if this post is accessible in your browser without being logged-in. If it is not, then use --cookies-from-browser", .age),
        ("ERROR: [Instagram] x: The webpage request was redirected to the login page. You have exceeded the rate-limit for accessing posts anonymously. Use --cookies-from-browser", .slowDown),
        ("ERROR: [Instagram] x: This content is only available for registered users who follow this account. Use --cookies-from-browser", .age),
        ("ERROR: [Instagram] x: Restricted Video: You must be 18 years old or over to see this video. Use --cookies-from-browser", .age),
        ("WARNING: [Instagram] x: There is no video in this post", .noVideo),
        ("ERROR: something nobody has seen before", .unknown),
    ])
    func recognises(_ line: String, _ kind: Problem.Kind) {
        let problem = Problem.classify([line])
        #expect(problem.kind == kind)
        #expect(problem.details == line)
    }

    @Test func putsErrorsBeforeWarnings() {
        let problem = Problem.classify(["WARNING: [youtube] Falling back to generic n function search", "WARNING: HTTP Error 429: Too Many Requests. Retrying (1/3)...",
                                        "ERROR: unable to download video data: HTTP Error 403: Forbidden"])
        #expect(problem.kind == .refused)
        #expect(problem.details == "ERROR: unable to download video data: HTTP Error 403: Forbidden")
    }

    @Test func readsReasonsHiddenInWarnings() {
        // Asked to describe a video it can't get, yt-dlp only warns.
        let problem = Problem.classify(["WARNING: [youtube] aaaaaaaaaaa: Sign in to confirm you\u{2019}re not a bot. Use --cookies-from-browser"])
        #expect(problem.kind == .signIn)
        #expect(problem.details.contains("not a bot"))
    }

    @Test func joinsAnErrorThatContinuesOnTheNextLine() {
        let problem = Problem.classify(["ERROR: ", "[download] Got error: HTTP Error 403: Forbidden. Giving up after 3 retries", "Traceback (most recent call last):",
                                        "ValueError: write to closed file"])
        #expect(problem.kind == .refused)
        #expect(problem.details == "ERROR: [download] Got error: HTTP Error 403: Forbidden. Giving up after 3 retries")
    }

    /// The page is fine, so the plain way is worth a try.
    @Test func doesntCallAVideoGoneWhenOnePartIs() {
        let problem = Problem.classify(["ERROR: ", "[download] Got error: HTTP Error 404: Not Found. Giving up after 2 retries"])
        #expect(problem.kind == .refused)
        #expect(problem.mayWorkPlainly)
        #expect(Problem.classify(["ERROR: [generic] x: Unable to download webpage: HTTP Error 404: Not Found (caused by <HTTPError 404: Not Found>)"]).kind == .removed)
    }

    /// yt-dlp's words for a cover without a full address, one that isn't a picture and one it can't convert.
    @Test(arguments: [
        "ERROR: Unable to handle request: Unsupported url scheme: \"\" (requests, urllib, websockets)",
        "ERROR: Postprocessing: Unable to embed using ffprobe & ffmpeg; Error opening output files: Invalid argument",
        "ERROR: Preprocessing: Conversion failed!",
    ])
    func suspectsTheCover(_ line: String) { #expect(Problem.classify([line]).mayComeFromCover) }

    @Test func doesntBlameTheCoverForEverything() {
        #expect(!Problem.classify(["ERROR: Unsupported URL: https://example.com/"]).mayComeFromCover)
        #expect(!Problem(.refused).mayComeFromCover)
        #expect(!Problem(.diskFull).mayComeFromCover)
    }

    @Test func survivesSilence() {
        #expect(Problem.classify([]) == Problem(.unknown))
        #expect(Problem.classify(["ERROR:"]).kind == .unknown)
    }

    @Test func wrapsSystemErrors() {
        #expect(Problem.wrap(CancellationError()).kind == .cancelled)
        #expect(Problem.wrap(URLError(.cancelled)).kind == .cancelled)
        #expect(Problem.wrap(URLError(.notConnectedToInternet)).kind == .offline)
        #expect(Problem.wrap(URLError(.cannotFindHost)).kind == .offline)
        #expect(Problem.wrap(URLError(.timedOut)).kind == .noAnswer)
        #expect(Problem.wrap(CocoaError(.fileWriteOutOfSpace)).kind == .diskFull)
        #expect(Problem.wrap(CocoaError(.fileWriteNoPermission)).kind == .folder)
        #expect(Problem.wrap(Problem(.live)).kind == .live)
    }

    @Test(arguments: Problem.Kind.allCases)
    func speaksPlainly(_ kind: Problem.Kind) {
        for site in [Site.youTube, .instagram, .other] {
            let message = Problem(kind, site: site).message
            #expect(message.hasSuffix("."))
            #expect(!message.contains("\u{2014}"))
            #expect(message.first?.isUppercase == true)
        }
    }

    @Test func namesTheRightSite() {
        #expect(Problem(.refused).message.hasPrefix("YouTube refused"))
        #expect(Problem(.refused).on(.instagram).message.hasPrefix("Instagram refused"))
        #expect(Problem(.refused).on(.other).message.hasPrefix("The site refused"))
        // The first one to know is right.
        #expect(Problem(.refused, site: .instagram).on(.other).site == .instagram)
        #expect(Problem(.age).on(.instagram).message.contains("Instagram"))
        #expect(Problem(.age).on(.instagram).wantsSignIn && !Problem(.age).wantsSignIn)
        // Next to the button for it, nobody has to be sent to Settings.
        for kind in [Problem.Kind.age, .slowDown] {
            let problem = Problem(kind, site: .instagram)
            #expect(problem.message.contains("in Settings") && !problem.advice.contains("Settings"))
        }
        #expect(Problem(.age).advice == Problem(.age).message)
        #expect(Problem(.privateVideo).on(.instagram).canRetry && !Problem(.privateVideo).canRetry)
    }

    /// Unfinished downloads from before Instagram was known still open.
    @Test func readsOlderNotes() throws {
        let old = try JSONDecoder().decode(Problem.self, from: Data(#"{"kind":"refused","details":"x"}"#.utf8))
        #expect(old == Problem(.refused, details: "x"))
    }
}
