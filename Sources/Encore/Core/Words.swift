import Foundation

/// One line of what's said, and when.
struct SpokenLine: Identifiable, Hashable {
    let id: Int
    var start: Double
    var end: Double
    var text: String
}

/// Where a video's words can be read without fetching the video.
struct WordsSource: Hashable {
    var address: URL
    var language: String
    var isAutomatic: Bool
}

extension WordsSource {
    /// People's own subtitles come first when they're in the language that's spoken. Then the ones YouTube
    /// writes by listening, then whatever there is.
    init?(json: JSON, liking languages: [String] = Locale.preferredLanguages) {
        func base(_ code: String) -> String { String(code.lowercased().prefix { $0 != "-" && $0 != "_" }) }
        func readable(_ tracks: JSON) -> URL? {
            for kind in ["json3", "vtt"] {
                if let hit = tracks.array.first(where: { $0["ext"].string == kind && !($0["protocol"].string ?? "").hasPrefix("m3u8") }),
                   let address = hit["url"].string.flatMap(URL.init(string:)) { return address }
            }
            return nil
        }
        let written = json["subtitles"], heard = json["automatic_captions"]
        let writtenCodes = written.keys.filter { $0 != "live_chat" }.sorted(), heardCodes = heard.keys.sorted()
        let spoken = heardCodes.first { $0.hasSuffix("-orig") }.map(base) ?? json["language"].string.map(base)

        var choices: [(JSON, String, Bool)] = []
        if let spoken { choices += writtenCodes.filter { base($0) == spoken }.map { (written[$0], $0, false) } }
        choices += heardCodes.filter { $0.hasSuffix("-orig") }.map { (heard[$0], $0, true) }
        if let spoken { choices += heardCodes.filter { base($0) == spoken }.map { (heard[$0], $0, true) } }
        for language in languages.map(base) { choices += writtenCodes.filter { base($0) == language }.map { (written[$0], $0, false) } }
        choices += writtenCodes.map { (written[$0], $0, false) }
        // Without knowing what's spoken, a list of machine translations says nothing.
        if spoken == nil, heardCodes.count == 1 { choices.append((heard[heardCodes[0]], heardCodes[0], true)) }

        for (tracks, code, isAutomatic) in choices {
            guard let address = readable(tracks) else { continue }
            self.init(address: address, language: base(code), isAutomatic: isAutomatic)
            return
        }
        return nil
    }
}

enum Words {
    /// Understands YouTube's own form and WebVTT, which other sites use.
    static func read(_ data: Data) -> [SpokenLine] {
        let lines: [SpokenLine]
        if let json = try? JSON(data: data), json["events"].exists { lines = events(json) } else { lines = captions(String(decoding: data, as: UTF8.self)) }
        return lines.enumerated().map { index, line in SpokenLine(id: index, start: line.start, end: line.end, text: line.text) }
    }

    private static func events(_ json: JSON) -> [SpokenLine] {
        var lines: [SpokenLine] = []
        for event in json["events"].array {
            let text = tidy(event["segs"].array.compactMap { $0["utf8"].string }.joined())
            guard !text.isEmpty, let start = event["tStartMs"].number else { continue }
            add(start / 1000, (start + (event["dDurationMs"].number ?? 2000)) / 1000, text, to: &lines)
        }
        return lines
    }

    private static func captions(_ text: String) -> [SpokenLine] {
        var lines: [SpokenLine] = []
        let blocks = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n\n")
        for block in blocks {
            let rows = block.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
            guard let head = rows.firstIndex(where: { $0.contains("-->") }) else { continue }
            let times = rows[head].components(separatedBy: "-->")
            guard times.count == 2, let start = Wording.seconds(from: times[0]),
                  let end = Wording.seconds(from: String(times[1].trimmingCharacters(in: .whitespaces).prefix { $0 != " " })), end > start else { continue }
            let words = rows[(head + 1)...].joined(separator: " ").replacingOccurrences(of: #"<[^>]*>"#, with: "", options: .regularExpression)
            let text = tidy(words)
            if !text.isEmpty { add(start, end, text, to: &lines) }
        }
        return lines
    }

    /// A line ends when the next one begins. Automatic ones overlap, and some repeat the line before.
    private static func add(_ start: Double, _ end: Double, _ text: String, to lines: inout [SpokenLine]) {
        if let last = lines.last {
            if last.text == text {
                lines[lines.count - 1].end = max(last.end, end)
                return
            }
            if last.end > start { lines[lines.count - 1].end = max(last.start + 0.2, start) }
        }
        lines.append(SpokenLine(id: lines.count, start: start, end: max(end, start + 0.2), text: text))
    }

    private static func tidy(_ text: String) -> String {
        let plain = text.replacingOccurrences(of: "&nbsp;", with: " ").replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">").replacingOccurrences(of: "&#39;", with: "'").replacingOccurrences(of: "&quot;", with: "\"")
        return plain.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
