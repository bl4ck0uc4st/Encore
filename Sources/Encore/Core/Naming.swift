import Foundation

enum FileNaming {
    /// A name Finder, other systems and cloud drives all accept.
    static func clean(_ text: String, fallback: String = "Untitled", limit: Int = 180) -> String {
        var name = text
            .replacingOccurrences(of: ": ", with: " - ")
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: "\\", with: "-")
        name = String(name.unicodeScalars.map { scalar -> Character in
            // Older systems also count the invisible joiners in family emoji, Hindi and Persian as control characters.
            if scalar.properties.generalCategory == .control || "\"*<>?|".unicodeScalars.contains(scalar) { return " " }
            return Character(scalar)
        })
        name = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        while name.hasPrefix(".") { name.removeFirst() }
        while name.utf8.count > limit { name.removeLast() }
        name = name.trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        return name.isEmpty ? fallback : name
    }

    /// Adds " 2", " 3" and so on instead of replacing a file that's already there.
    static func free(_ name: String, ext: String, in folder: URL, exists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }) -> URL {
        var candidate = folder.appendingPathComponent("\(name).\(ext)")
        var number = 2
        while exists(candidate), number < 10_000 {
            candidate = folder.appendingPathComponent("\(name) \(number).\(ext)")
            number += 1
        }
        return candidate
    }

    static func song(title: String, artists: [String], number: Int? = nil) -> String {
        let artist = artists.first ?? ""
        let base = artist.isEmpty ? title : "\(artist) - \(title)"
        guard let number else { return clean(base) }
        return clean(String(format: "%02d %@", number, title))
    }
}

enum Wording {
    static func bytes(_ count: Int64) -> String {
        let value = Double(count)
        switch value {
        case ..<1_000: return "\(count) bytes"
        case ..<1_000_000: return String(format: "%.0f KB", value / 1_000)
        case ..<10_000_000: return String(format: "%.1f MB", value / 1_000_000)
        case ..<1_000_000_000: return String(format: "%.0f MB", value / 1_000_000)
        default: return String(format: "%.1f GB", value / 1_000_000_000)
        }
    }

    static func speed(_ bytesPerSecond: Double) -> String { bytes(Int64(max(0, bytesPerSecond))) + "/s" }

    /// 4:32 or 1:02:09
    static func clock(_ seconds: Double) -> String {
        let total = Int(max(0, seconds).rounded())
        let (h, m, s) = (total / 3600, total / 60 % 60, total % 60)
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// 4:32.6, for places where a tenth of a second matters.
    static func moment(_ seconds: Double) -> String {
        let tenths = Int((max(0, seconds) * 10).rounded())
        let (h, m, s) = (tenths / 36_000, tenths / 600 % 60, tenths / 10 % 60)
        return (h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)) + ".\(tenths % 10)"
    }

    /// Keep the familiar tenths for round times, but make adjacent frames distinguishable.
    static func cutTime(_ seconds: Double) -> String {
        let ms = Int((max(0, seconds) * 1000).rounded())
        if ms % 100 == 0 { return moment(Double(ms) / 1000) }
        return clock(Double(ms / 1000)) + String(format: ".%03d", ms % 1000)
    }

    /// 28.4 sec, 2:05 min or 1:02:09 hr
    static func stretch(_ seconds: Double) -> String {
        switch seconds {
        case ..<9.95: return String(format: "%.1f sec", max(0, seconds))
        case ..<59.5: return "\(Int(seconds.rounded())) sec"
        case ..<3599.5: return clock(seconds) + " min"
        default: return clock(seconds) + " hr"
        }
    }

    /// 1 hr 32 min
    static func length(_ seconds: Double) -> String {
        let minutes = Int((max(0, seconds) / 60).rounded())
        if minutes < 1 { return "\(Int(max(0, seconds))) sec" }
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60) hr" : "\(minutes / 60) hr \(minutes % 60) min"
    }

    static func timeLeft(_ seconds: Double) -> String {
        switch seconds {
        case ..<3: return "almost done"
        case ..<60: return "\(Int(seconds)) sec left"
        default: return length(seconds) + " left"
        }
    }

    static func count(_ number: Int, _ one: String, _ many: String? = nil) -> String {
        "\(number) \(number == 1 ? one : many ?? one + "s")"
    }

    /// Reads 1:23, 1:02:03 or 95 as seconds.
    static func seconds(from text: String) -> Double? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        var total = 0.0
        for part in parts {
            guard let value = Double(part.replacingOccurrences(of: ",", with: ".")), value >= 0 else { return nil }
            total = total * 60 + value
            guard total.isFinite else { return nil }
        }
        return total
    }
}
