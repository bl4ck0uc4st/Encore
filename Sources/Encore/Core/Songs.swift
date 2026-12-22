import Foundation

struct SpotifyTrack: Codable, Hashable, Identifiable {
    let id: String
    var title: String
    var artists: [String]
    /// Seconds.
    var duration: Double
    var isExplicit = false
    var album: String?
    var albumArtist: String?
    var number: Int?
    var total: Int?
    var date: String?
    var artwork: URL?

    var artistLine: String { artists.joined(separator: ", ") }
    var page: URL { Link.spotify(.track, id).url }
}

struct SpotifyCollection: Hashable, Identifiable {
    var kind: SpotifyKind
    let id: String
    var name: String
    var owner: String
    var artwork: URL?
    var tracks: [SpotifyTrack]
    /// Spotify's public page lists 100 songs at most, without saying how many there are.
    var mayBeCut = false

    var length: Double { tracks.reduce(0) { $0 + $1.duration } }
}

/// A song or video on YouTube that might be the one we're looking for.
struct SongCandidate: Codable, Hashable, Identifiable {
    let id: String
    var title: String
    var channel: String
    var album: String?
    var duration: Double?
    var views: Double?
    var isVerified = false
    /// Listed by YouTube Music as a song, not a video.
    var isSong = false
    var artwork: URL?

    var page: URL { Link.video(id: id, list: nil, music: false).url }
}

struct SongMatch: Codable, Hashable {
    enum Verdict: String, Codable { case accept, check, reject }
    var candidate: SongCandidate
    var verdict: Verdict
    var score: Double
}

/// Scores how likely a YouTube result is the same recording as a Spotify track.
///
/// Title counts 45%, artist 35% and length 20%. A version nobody asked for (live, cover, remix)
/// costs points, and karaoke, sped-up or hour-long uploads are never picked.
enum SongMatcher {
    static func best(for track: SpotifyTrack, in candidates: [SongCandidate]) -> SongMatch? {
        let scored = candidates.map { score($0, for: track) }.filter { $0.verdict != .reject }
        return scored.max { a, b in
            if (a.verdict == .accept) != (b.verdict == .accept) { return b.verdict == .accept }
            return a.score < b.score
        }
    }

    static func ranked(for track: SpotifyTrack, in candidates: [SongCandidate]) -> [SongMatch] {
        candidates.map { score($0, for: track) }.sorted { $0.score > $1.score }
    }

    static func score(_ candidate: SongCandidate, for track: SpotifyTrack) -> SongMatch {
        let artists = track.artists.map(normalise).filter { !$0.isEmpty }
        let title = titleScore(track.title, candidate.title, artists)
        let artist = artistScore(artists, channel: candidate.channel, title: candidate.title)
        let off = candidate.duration.map { abs($0 - track.duration) }
        let length: Double
        switch off {
        case nil: length = 0.5
        case .some(...2): length = 1
        case .some(...5): length = 0.9
        case .some(...10): length = 0.7
        case .some(...20): length = 0.35
        case .some(...30): length = 0.1
        default: length = 0
        }

        let wanted = versions(in: track.title)
        let channelIsKaraoke = normalise(candidate.channel).contains("karaoke") ? " karaoke" : ""
        let found = versions(in: candidate.title + channelIsKaraoke)
        let suffix = Pattern.suffixes.matches(in: track.title).joined(separator: " ")
        let wantedExplicitly = versions(in: suffix)
        let extra = Version.allCases.filter { (found[$0] ?? 0) > (wanted[$0] ?? 0) }
        let missing = Version.allCases.filter { (wantedExplicitly[$0] ?? 0) > 0 && (found[$0] ?? 0) == 0 }
        let penalty = 0.35 * Double(extra.count + missing.count)

        let plainTitle = normalise(candidate.title)
        var bonus = 0.0
        if candidate.channel.lowercased().hasSuffix(" - topic") { bonus += 0.08 }
        if candidate.isSong { bonus += 0.08 }
        if contains("official audio", in: plainTitle) { bonus += 0.05 }
        if candidate.isVerified, artist >= 0.8 { bonus += 0.05 }
        if Pattern.officialVideo.isFound(in: plainTitle) { bonus -= 0.03 }
        bonus += 0.03 * min(log10((candidate.views ?? 0) + 1) / 9, 1)

        let total = 0.45 * title + 0.35 * artist + 0.20 * length + bonus - penalty
        let never = title < 0.55 || artist == 0 || (off ?? 0) > 30 || extra.contains(where: \.isNeverWanted)
        let verdict: SongMatch.Verdict
        if never {
            verdict = .reject
        } else if total >= 0.85, title >= 0.85, artist >= 0.8, let off, off <= 10, penalty == 0 {
            verdict = .accept
        } else {
            verdict = total >= 0.65 ? .check : .reject
        }
        return SongMatch(candidate: candidate, verdict: verdict, score: total)
    }

    // MARK: Versions

    enum Version: String, CaseIterable {
        case live, cover, karaoke, spedUp, slowed, reverb, nightcore, remix, instrumental, eightD, loop, hours, acoustic, acapella, mashup, other

        var pattern: String {
            switch self {
            case .live: return "live"
            case .cover: return "cover"
            case .karaoke: return "karaoke"
            case .spedUp: return "sped up|speed up"
            case .slowed: return "slowed"
            case .reverb: return "reverb"
            case .nightcore: return "nightcore"
            case .remix: return "remix"
            case .instrumental: return "instrumental"
            case .eightD: return "8d"
            case .loop: return "loop|looped"
            case .hours: return "\\d+ hours?"
            case .acoustic: return "acoustic"
            case .acapella: return "acapella|a cappella"
            case .mashup: return "mashup"
            case .other: return "reaction|tutorial"
            }
        }

        var isNeverWanted: Bool { [.karaoke, .spedUp, .slowed, .nightcore, .eightD, .loop, .hours].contains(self) }

        static let expressions: [Version: Pattern] = Dictionary(uniqueKeysWithValues: allCases.map { ($0, Pattern("\\b(?:\($0.pattern))\\b")) })
    }

    private static func versions(in text: String) -> [Version: Int] {
        let plain = normalise(text)
        guard !plain.isEmpty else { return [:] }
        return Version.expressions.mapValues { $0.matches(in: plain).count }
    }

    // MARK: Titles

    /// Lower case, no accents on Latin, Greek and Cyrillic letters, no punctuation.
    /// Marks on other scripts stay, because in Japanese they change the letter.
    static func normalise(_ text: String) -> String {
        let folded = text.precomposedStringWithCompatibilityMapping.lowercased().replacingOccurrences(of: "&", with: " and ")
        var kept = String.UnicodeScalarView()
        var base: Unicode.Scalar?
        for scalar in folded.decomposedStringWithCanonicalMapping.unicodeScalars {
            if scalar.properties.canonicalCombiningClass != .notReordered {
                if let base, foldsAccents(base) { continue }
            } else {
                base = scalar
            }
            kept.append(scalar)
        }
        let composed = String(kept).precomposedStringWithCanonicalMapping
        var output = String.UnicodeScalarView()
        for scalar in composed.unicodeScalars where !"'\u{2019}`".unicodeScalars.contains(scalar) {
            switch scalar.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
                 .decimalNumber, .letterNumber, .otherNumber, .nonspacingMark, .spacingMark, .enclosingMark:
                output.append(scalar)
            default:
                output.append(" ")
            }
        }
        return String(output).split(separator: " ").joined(separator: " ")
    }

    private static func foldsAccents(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x41...0x24F, 0x1E00...0x1EFF, 0x370...0x3FF, 0x1F00...0x1FFF, 0x400...0x52F: return true
        default: return false
        }
    }

    /// Removes "(Official Video)", "- Remastered 2009", "feat. …" and similar from a title.
    static func core(_ title: String) -> String {
        var text = Pattern.brackets.replace(in: title) { isNoise($0) ? " " : $0 }
        let parts = Pattern.dash.split(text)
        text = ([parts[0]] + parts.dropFirst().filter { !isNoise($0) }).joined(separator: " - ")
        return Pattern.featuring.split(text)[0]
    }

    private static func isNoise(_ text: String) -> Bool { Pattern.noise.isFound(in: normalise(text)) }

    static func titleScore(_ wanted: String, _ found: String, _ artists: [String]) -> Double {
        let target = normalise(core(wanted))
        let base = core(found)
        let options = [base] + Pattern.divider.split(base) + Pattern.quoted.groups(in: base)
        var best = 0.0
        for option in options {
            let plain = normalise(option)
            for text in [plain, without(artists, in: plain)] { best = max(best, similarity(target, text)) }
        }
        return best
    }

    private static func without(_ artists: [String], in text: String) -> String {
        var padded = " \(text) "
        for artist in artists.sorted(by: { $0.count > $1.count }) { padded = padded.replacingOccurrences(of: " \(artist) ", with: " ") }
        let joined = padded.split(separator: " ").joined(separator: " ")
        return Pattern.leftover.replace(in: joined) { _ in "" }
    }

    static func artistScore(_ artists: [String], channel: String, title: String) -> Double {
        guard let first = artists.first else { return 0 }
        let name = normalise(Pattern.channelSuffix.replace(in: channel) { _ in "" })
        let plainTitle = normalise(title)
        func squeezed(_ text: String) -> String { text.replacingOccurrences(of: " ", with: "") }
        let hits = artists.map { contains($0, in: name) || contains($0, in: plainTitle) || squeezed($0) == squeezed(name) }
        if hits[0] {
            let others = hits.dropFirst()
            return 0.8 + 0.2 * (others.isEmpty ? 1 : Double(others.filter { $0 }.count) / Double(others.count))
        }
        if hits.dropFirst().contains(true) { return 0.5 }
        let close = similarity(first, name)
        return close >= 0.85 ? 0.8 * close : 0
    }

    private static func contains(_ words: String, in text: String) -> Bool {
        !words.isEmpty && " \(text) ".contains(" \(words) ")
    }

    /// Twice the longest common subsequence over the combined length, ignoring spaces.
    static func similarity(_ a: String, _ b: String) -> Double {
        let x = Array(a.unicodeScalars.filter { $0 != " " }), y = Array(b.unicodeScalars.filter { $0 != " " })
        guard !x.isEmpty, !y.isEmpty else { return 0 }
        var row = [Int](repeating: 0, count: y.count + 1)
        for left in x {
            var diagonal = 0
            for (index, right) in y.enumerated() {
                let above = row[index + 1]
                row[index + 1] = left == right ? diagonal + 1 : max(above, row[index])
                diagonal = above
            }
        }
        return 2 * Double(row[y.count]) / Double(x.count + y.count)
    }
}

/// A small wrapper that keeps regular expressions compiled.
struct Pattern: @unchecked Sendable {
    private let expression: NSRegularExpression

    init(_ pattern: String, ignoringCase: Bool = false) {
        // Patterns are constants covered by tests, so a bad one can't reach users.
        expression = try! NSRegularExpression(pattern: pattern, options: ignoringCase ? [.caseInsensitive] : [])
    }

    private func results(_ text: String) -> [NSTextCheckingResult] {
        expression.matches(in: text, range: NSRange(text.startIndex..., in: text))
    }

    func isFound(in text: String) -> Bool {
        expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    func matches(in text: String) -> [String] {
        results(text).compactMap { Range($0.range, in: text).map { String(text[$0]) } }
    }

    func groups(in text: String) -> [String] {
        results(text).compactMap { result in
            (1..<max(1, result.numberOfRanges)).lazy.compactMap { Range(result.range(at: $0), in: text).map { String(text[$0]) } }.first
        }
    }

    func replace(in text: String, with replacement: (String) -> String) -> String {
        var output = "", position = text.startIndex
        for result in results(text) {
            guard let range = Range(result.range, in: text) else { continue }
            output += text[position..<range.lowerBound]
            output += replacement(String(text[range]))
            position = range.upperBound
        }
        return output + text[position...]
    }

    func split(_ text: String) -> [String] {
        var parts: [String] = [], position = text.startIndex
        for result in results(text) {
            guard let range = Range(result.range, in: text) else { continue }
            parts.append(String(text[position..<range.lowerBound]))
            position = range.upperBound
        }
        return parts + [String(text[position...])]
    }

    static let noise = Pattern("\\b(feat|ft|featuring|with|remaster(ed)?|radio edit|single version|album version|original mix|mono|stereo|from|bonus track|explicit|clean|official|video|audio|lyrics?|visuali[sz]er|mv|hd|4k)\\b")
    static let brackets = Pattern("\\([^()]*\\)|\\[[^\\[\\]]*\\]|【[^】]*】|（[^）]*）")
    static let dash = Pattern("\\s[-–—]\\s")
    static let divider = Pattern("\\s[-–—|/]\\s")
    static let quoted = Pattern("[「『\"“]([^」』\"”]+)[」』\"”]")
    static let featuring = Pattern("\\s(?:feat\\.?|ft\\.|featuring)\\s", ignoringCase: true)
    static let suffixes = Pattern("[\\(\\[][^\\)\\]]*[\\)\\]]|\\s[-–—]\\s.*$")
    static let leftover = Pattern("^(?:and|x|vs) | (?:and|x|vs)$")
    static let channelSuffix = Pattern("\\s*-\\s*topic$|vevo$|\\bofficial\\b", ignoringCase: true)
    static let officialVideo = Pattern("\\b(?:official (?:music )?video|mv)\\b")
}
