import Foundation

/// The parts someone wants out of a video. They stay in order and never overlap.
struct TrimPlan: Equatable {
    struct Part: Identifiable, Hashable {
        let id: Int
        var start: Double
        var end: Double
        /// The chapter it was made from, until someone changes it.
        var name: String?

        var length: Double { end - start }
        var range: ClipRange { ClipRange(start: start, end: end) }
    }

    /// What one press does at a certain moment.
    enum Cut: Equatable {
        case split(Part.ID)
        case add(ClipRange)
        case nothing
    }

    static let shortest = 0.2

    let duration: Double
    private(set) var parts: [Part]
    private(set) var activeID: Int
    private var lastID = 1

    /// Starts with the whole video, the way every trimmer does.
    init(duration: Double, start: Double? = nil, end: Double? = nil) {
        self.duration = max(Self.shortest, duration)
        let from = min(max(0, start ?? 0), self.duration - Self.shortest)
        let to = min(self.duration, max(from + Self.shortest, end ?? self.duration))
        parts = [Part(id: 1, start: from, end: to)]
        activeID = 1
    }

    var active: Part { parts.first { $0.id == activeID } ?? parts[0] }
    var ranges: [ClipRange] { parts.map(\.range) }
    var total: Double { parts.reduce(0) { $0 + $1.length } }
    // Ignore only floating-point noise. Even a single frame at either end is a real cut.
    var isWhole: Bool { parts.count == 1 && parts[0].start < 0.000001 && parts[0].end > duration - 0.000001 }

    func part(at seconds: Double) -> Part? { parts.first { seconds >= $0.start && seconds <= $0.end } }

    mutating func select(_ id: Part.ID) { if parts.contains(where: { $0.id == id }) { activeID = id } }

    // MARK: Changing one part

    /// Where a part can go without touching its neighbours.
    func room(for id: Part.ID) -> ClosedRange<Double> {
        guard let index = parts.firstIndex(where: { $0.id == id }) else { return 0...duration }
        return (index > 0 ? parts[index - 1].end : 0)...(index + 1 < parts.count ? parts[index + 1].start : duration)
    }

    /// With `carrying`, a start behind the end takes the whole part along. That's what the "Start here"
    /// button does. A dragged handle stops at the other one instead.
    mutating func setStart(_ seconds: Double, of id: Part.ID, carrying: Bool = false) {
        change(id) { part, room in
            let start = min(room.upperBound - Self.shortest, max(room.lowerBound, seconds))
            if carrying, start > part.end - Self.shortest {
                part.end = min(room.upperBound, start + part.length)
                part.start = start
            } else {
                part.start = min(start, part.end - Self.shortest)
            }
        }
    }

    mutating func setEnd(_ seconds: Double, of id: Part.ID, carrying: Bool = false) {
        change(id) { part, room in
            let end = max(room.lowerBound + Self.shortest, min(room.upperBound, seconds))
            if carrying, end < part.start + Self.shortest {
                part.start = max(room.lowerBound, end - part.length)
                part.end = end
            } else {
                part.end = max(end, part.start + Self.shortest)
            }
        }
    }

    /// Moves a part without changing its length.
    mutating func move(_ id: Part.ID, to start: Double) {
        change(id) { part, room in
            let length = part.length
            part.start = max(room.lowerBound, min(room.upperBound - length, start))
            part.end = part.start + length
        }
    }

    private mutating func change(_ id: Part.ID, _ work: (inout Part, ClosedRange<Double>) -> Void) {
        guard let index = parts.firstIndex(where: { $0.id == id }) else { return }
        var part = parts[index]
        work(&part, room(for: id))
        if part.range != parts[index].range { part.name = nil }
        parts[index] = part
        activeID = id
    }

    // MARK: More and fewer parts

    /// Inside a part it can be split. Between parts there may be room for another one.
    func cut(at seconds: Double) -> Cut {
        if let part = part(at: seconds) {
            return seconds - part.start >= Self.shortest && part.end - seconds >= Self.shortest ? .split(part.id) : .nothing
        }
        let low = parts.last { $0.end <= seconds }?.end ?? 0, high = parts.first { $0.start >= seconds }?.start ?? duration
        let wish = min(30, max(5, duration / 10))
        guard high - low >= 1 else { return .nothing }
        let start = max(low, min(seconds, high - min(wish, high - low)))
        return .add(ClipRange(start: start, end: min(high, start + wish)))
    }

    /// Splits or adds, whichever fits there. The later piece is the one to go on with.
    @discardableResult
    mutating func makeCut(at seconds: Double) -> Cut {
        let cut = cut(at: seconds)
        switch cut {
        case .split(let id):
            guard let index = parts.firstIndex(where: { $0.id == id }) else { return .nothing }
            let end = parts[index].end
            parts[index].end = seconds
            parts[index].name = nil
            insert(ClipRange(start: seconds, end: end), nil)
        case .add(let range): insert(range, nil)
        case .nothing: break
        }
        return cut
    }

    mutating func remove(_ id: Part.ID) {
        guard parts.count > 1, let index = parts.firstIndex(where: { $0.id == id }) else { return }
        parts.remove(at: index)
        if activeID == id { activeID = parts[min(index, parts.count - 1)].id }
    }

    /// Turns the part being worked on into this stretch. The others give way.
    mutating func choose(_ range: ClipRange, name: String? = nil) {
        guard let range = fitting(range) else { return }
        parts.removeAll { $0.id == activeID }
        clear(range)
        insert(range, name)
    }

    /// Adds this stretch as another part. The whole video, untouched, counts as no part at all.
    mutating func add(_ range: ClipRange, name: String? = nil) {
        guard !isWhole else { return choose(range, name: name) }
        guard let range = fitting(range) else { return }
        clear(range)
        insert(range, name)
    }

    /// One part per stretch, such as all chapters.
    mutating func replace(with list: [(range: ClipRange, name: String?)]) {
        let list = list.compactMap { item in fitting(item.range).map { (range: $0, name: item.name) } }
        guard !list.isEmpty else { return }
        parts = []
        for item in list {
            clear(item.range)
            insert(item.range, item.name)
        }
        activeID = parts[0].id
    }

    mutating func reset() {
        parts = []
        insert(ClipRange(start: 0, end: duration), nil)
    }

    private func fitting(_ range: ClipRange) -> ClipRange? {
        let start = max(0, min(duration, range.start)), end = max(0, min(duration, range.end))
        return end - start >= Self.shortest ? ClipRange(start: start, end: end) : nil
    }

    /// Makes room. A part that's in the way gets shorter, or goes when nothing is left of it.
    private mutating func clear(_ range: ClipRange) {
        parts = parts.compactMap { part in
            guard part.start < range.end, part.end > range.start else { return part }
            var part = part
            if range.start - part.start >= part.end - range.end { part.end = range.start } else { part.start = range.end }
            part.name = nil
            return part.length >= Self.shortest ? part : nil
        }
    }

    private mutating func insert(_ range: ClipRange, _ name: String?) {
        lastID += 1
        parts.append(Part(id: lastID, start: range.start, end: range.end, name: name))
        parts.sort { $0.start < $1.start }
        activeID = lastID
    }
}

/// The stretch of time that fills the timeline, and where a moment lies on it.
struct TimelineSpan: Equatable {
    let duration: Double
    private(set) var start = 0.0
    private(set) var end: Double

    /// As close as it gets. Three seconds across the window is a frame every few points.
    static let closest = 3.0

    init(duration: Double) {
        self.duration = max(0.1, duration)
        end = self.duration
    }

    var length: Double { end - start }
    var isWhole: Bool { length >= duration - 0.001 }
    var isClosest: Bool { length <= min(duration, Self.closest) + 0.001 }

    /// From 0 at the left end to 1 at the right. Moments out of view lie beyond that.
    func place(of seconds: Double) -> Double { (seconds - start) / length }
    func seconds(at place: Double) -> Double { start + place * length }

    /// Closer with a factor above 1. The moment stays where it is on the screen.
    mutating func zoom(_ factor: Double, around seconds: Double) {
        guard factor > 0, factor.isFinite else { return }
        let place = min(1, max(0, place(of: seconds)))
        let wanted = min(duration, max(min(duration, Self.closest), length / factor))
        set(seconds - place * wanted, wanted)
    }

    mutating func pan(_ seconds: Double) { set(start + seconds, length) }
    mutating func showAll() { set(0, duration) }

    /// Brings a part into view, and closer when its handles would lie on top of each other.
    mutating func reveal(_ range: ClipRange) {
        let share = range.length / length
        if share < 0.12 || share > 1 {
            let wanted = min(duration, max(Self.closest, range.length / 0.4))
            set(range.start + range.length / 2 - wanted / 2, wanted)
        } else if range.start < start || range.end > end {
            set(range.start + range.length / 2 - length / 2, length)
        }
    }

    /// Turns the page when the playing moment runs out of view.
    mutating func follow(_ seconds: Double) {
        guard !isWhole, seconds < start || seconds > end else { return }
        set(seconds - length * 0.08, length)
    }

    private mutating func set(_ from: Double, _ length: Double) {
        start = max(0, min(duration - length, from))
        end = start + length
    }

    /// Round times to write under the film, with at least `room` points for each.
    func marks(width: Double, room: Double = 74) -> [Double] {
        guard width > room else { return [] }
        let steps: [Double] = [0.5, 1, 2, 5, 10, 15, 30, 60, 120, 300, 600, 900, 1800, 3600, 7200]
        let step = steps.first { $0 / length * width >= room } ?? 14_400
        return Array(stride(from: (start / step).rounded(.up) * step, through: end, by: step))
    }
}
