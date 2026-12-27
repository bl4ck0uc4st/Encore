import Foundation

/// What yt-dlp says about a post on Instagram, in the shape Encore knows from other sites.
///
/// Instagram says how large its separate pictures are, but nothing about its finished films, and without a sign-in not
/// even how long anything is. FFmpeg finds that out from the first bytes of a file, and here it's put in its place.
struct InstagramAnswer {
    /// One video of the post, and its place among the pictures and videos if there are several.
    struct Piece {
        var item: Int?
        var raw: [String: Any]
    }

    let page: URL
    let isReel: Bool
    let pieces: [Piece]
    private let raw: [String: Any]

    init(_ json: JSON, post: InstagramPost) {
        page = post.whole.page
        isReel = post.kind == .reel
        raw = json.raw as? [String: Any] ?? [:]
        guard json["entries"].exists else {
            pieces = [Piece(item: nil, raw: raw)].filter(Self.isVideo)
            return
        }
        // Pictures are listed too, without any versions to download. They keep their number.
        pieces = json["entries"].array.enumerated().map { index, entry in
            Piece(item: entry["playlist_index"].int ?? index + 1, raw: entry.raw as? [String: Any] ?? [:])
        }.filter(Self.isVideo)
    }

    private static func isVideo(_ piece: Piece) -> Bool { !JSON(piece.raw)["formats"].array.isEmpty }

    // MARK: The files

    struct File: Hashable, Sendable {
        var address: URL
        var agent: String?
    }

    /// The files worth a look: every finished film, or else the best picture.
    var files: [File] {
        pieces.flatMap { piece -> [File] in
            let formats = JSON(piece.raw)["formats"].array
            // The separate pictures and sounds are numbered dash-…
            let whole = formats.filter { !($0["format_id"].string ?? "").hasPrefix("dash") }
            var seen = Set<String>()
            return (whole.isEmpty ? Array(formats.suffix(1)) : whole).compactMap { format in
                guard let text = format["url"].string, let address = URL(string: text), seen.insert(text).inserted else { return nil }
                return File(address: address, agent: format["http_headers"]["User-Agent"].string)
            }
        }
    }

    // MARK: Filling in

    /// The answer with everything filled in, ready to be saved, shown and downloaded from.
    func completed(with facts: [URL: MediaKit.Facts]) -> [String: Any] {
        let videos = pieces.map { complete($0, facts) }
        if let only = videos.first, videos.count == 1 { return only }
        return ["_type": "playlist", "id": raw["id"] ?? page.lastPathComponent, "title": videos.first?["title"] ?? "", "channel": videos.first?["channel"] ?? "",
                "webpage_url": page.absoluteString, "extractor_key": "Instagram", "entries": videos]
    }

    private func complete(_ piece: Piece, _ facts: [URL: MediaKit.Facts]) -> [String: Any] {
        let json = JSON(piece.raw), account = json["channel"].string
        var video = piece.raw
        for key in ["comments", "requested_formats", "requested_downloads", "playlist", "playlist_index", "playlist_autonumber", "original_url"] { video[key] = nil }
        let address = page.absoluteString + (piece.item.map { "?img_index=\($0)" } ?? "")
        video["_type"] = "video"
        video["webpage_url"] = address
        video["n_entries"] = pieces.count
        video["title"] = Self.title(of: json["description"].string, by: account, isReel: isReel)
        // Whoever saves the sound wants a name there, not a handle.
        video["artist"] = json["uploader"].string.flatMap { $0.isEmpty ? nil : $0 } ?? account
        video["channel"] = account.map { "@" + $0 }

        let known = json["formats"].array.compactMap { $0["url"].string.flatMap(URL.init(string:)) }.compactMap { facts[$0] }
        let length = json["duration"].number.flatMap { $0 > 0 ? $0 : nil } ?? known.compactMap(\.duration).max(), rate = known.compactMap(\.fps).first
        if let length { video["duration"] = length }
        var seen = Set<String>()
        video["formats"] = json["formats"].array.compactMap { item -> [String: Any]? in
            // The same film is often listed three times.
            guard var format = item.raw as? [String: Any], let address = item["url"].string, seen.insert(address).inserted else { return nil }
            if let found = URL(string: address).flatMap({ facts[$0] }) {
                format["vcodec"] = found.pictureCodec ?? "none"
                format["acodec"] = found.soundCodec ?? "none"
                if let width = found.width, let height = found.height { (format["width"], format["height"]) = (width, height) }
                if let bytes = found.bytes { format["filesize"] = bytes }
                if let kbps = found.kbps { format["tbr"] = kbps }
            }
            let now = JSON(format)
            if let rate, !now["fps"].exists, (now["vcodec"].string ?? "none") != "none" { format["fps"] = rate }
            if let length, let speed = now["tbr"].number, !now["filesize"].exists, !now["filesize_approx"].exists { format["filesize_approx"] = (speed * 125 * length).rounded() }
            return format
        }
        return video
    }

    // MARK: A name

    /// The first words of the caption, which is how people remember a post. "Video by nasa" would fit hundreds.
    static func title(of caption: String?, by account: String?, isReel: Bool) -> String {
        for line in lines(of: caption ?? "") {
            var words = line.split(separator: " ")
            while let last = words.last, last.hasPrefix("#") { words.removeLast() }
            // Lines with nothing but names and hashtags say little.
            guard words.contains(where: { word in !"#@".contains(word.first ?? " ") && word.contains { $0.isLetter || $0.isNumber } }) else { continue }
            return shortened(words.joined(separator: " "))
        }
        let kind = isReel ? "Reel" : "Video"
        return account.map { "\(kind) by \($0)" } ?? "\(kind) from Instagram"
    }

    /// What the caption says after its title.
    static func rest(of caption: String, after title: String) -> String {
        let all = lines(of: caption).joined(separator: " "), start = title.hasSuffix("…") ? "" : title
        guard !start.isEmpty, all.hasPrefix(start) else { return all }
        return String(all.dropFirst(start.count).drop { $0 == "." || $0 == " " })
    }

    /// Instagram puts invisible signs into lines that should stay empty. Those that hold emoji together have to stay.
    private static func lines(of caption: String) -> [String] {
        let hidden: Set<Unicode.Scalar> = ["\u{200B}", "\u{2060}", "\u{2063}", "\u{FEFF}"]
        var plain = String.UnicodeScalarView()
        plain.append(contentsOf: caption.unicodeScalars.filter { !hidden.contains($0) })
        return String(plain).components(separatedBy: .newlines).map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }.filter { !$0.isEmpty }
    }

    /// Long enough to know it again, short enough for the name of a file.
    private static let longest = 80

    private static func shortened(_ line: String) -> String {
        var text = line
        if line.count > longest {
            let start = line.prefix(longest)
            if let end = start.range(of: #"[.!?]\s"#, options: [.regularExpression], range: start.index(start.startIndex, offsetBy: 20)..<start.endIndex) {
                text = String(line[..<line.index(after: end.lowerBound)])
            } else {
                let words = start.lastIndex(of: " ").map { start[..<$0] } ?? start
                return words.trimmingCharacters(in: CharacterSet(charactersIn: ",;:-").union(.whitespaces)) + "…"
            }
        }
        // One full stop at the end looks odd in a title. Three are meant.
        return text.hasSuffix(".") && !text.hasSuffix("..") ? String(text.dropLast()) : text
    }
}
