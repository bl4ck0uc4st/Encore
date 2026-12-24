import Foundation

/// The small pictures a site keeps of a whole video, many to a sheet. YouTube shows the same ones above
/// its own progress bar.
struct Storyboard: Hashable {
    /// One picture, in pixels.
    var width: Int
    var height: Int
    var columns: Int
    var rows: Int
    /// How many pictures there are on all sheets together.
    var count: Int
    /// Seconds from one picture to the next.
    var interval: Double
    var sheets: [URL]

    struct Place: Hashable {
        var sheet: Int
        var column: Int
        var row: Int
    }

    func number(at seconds: Double) -> Int { min(count - 1, max(0, Int(seconds / interval))) }

    func place(of number: Int) -> Place {
        let each = columns * rows, onSheet = number % each
        return Place(sheet: number / each, column: onSheet % columns, row: onSheet / columns)
    }
}

extension Storyboard {
    /// yt-dlp lists these among the versions of a video, as pages of pictures.
    init?(json: JSON) {
        guard json["protocol"].string == "mhtml", let width = json["width"].int, let height = json["height"].int, width > 8, height > 8,
              let columns = json["columns"].int, let rows = json["rows"].int, columns > 0, rows > 0,
              let rate = json["fps"].number, rate > 0 else { return nil }
        let pages = json["fragments"].array
        let sheets = pages.compactMap { $0["url"].string.flatMap(URL.init(string:)) }
        let length = pages.compactMap { $0["duration"].number }.reduce(0, +)
        guard !sheets.isEmpty, sheets.count == pages.count, length > 0 else { return nil }
        let count = min(sheets.count * columns * rows, max(1, Int((length * rate).rounded())))
        self.init(width: width, height: height, columns: columns, rows: rows, count: count, interval: length / Double(count), sheets: sheets)
    }

    /// The one that's here first, because it has the fewest sheets.
    static func quickest(of boards: [Storyboard]) -> Storyboard? { boards.min { ($0.sheets.count, -$0.width) < ($1.sheets.count, -$1.width) } }

    /// Sharp enough for a strip of film without fetching more than needed.
    static func fitting(_ boards: [Storyboard], width: Int = 150) -> Storyboard? {
        boards.filter { $0.width >= width }.min { $0.width < $1.width } ?? boards.max { $0.width < $1.width }
    }
}
