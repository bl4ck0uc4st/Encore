import Foundation

/// How often a stretch of a video is watched again, from 0 to 1.
struct HeatSpot: Hashable {
    var start: Double
    var end: Double
    var value: Double
}

enum Highlights {
    /// The stretches people go back to most, best first.
    static func find(in heat: [HeatSpot], count: Int = 3, shortest: Double = 8, longest: Double = 60) -> [ClipRange] {
        guard heat.count >= 10, let last = heat.last else { return [] }
        // Everyone sees the beginning, so nearly every video starts high and falls. That isn't a highlight.
        var first = 0
        while first + 1 < heat.count, heat[first + 1].value <= heat[first].value { first += 1 }
        guard first + 1 < heat.count else { return [] }
        let rest = first..<heat.count
        let usual = rest.reduce(0) { $0 + heat[$1].value } / Double(rest.count)

        var taken = Set<Int>(), found: [ClipRange] = []
        for peak in rest.sorted(by: { heat[$0].value > heat[$1].value }) {
            let top = heat[peak].value
            guard found.count < count, top > usual * 1.15 else { break }
            // The side of a hill isn't a second hill.
            guard !taken.contains(peak), peak == 0 || heat[peak - 1].value <= top, peak + 1 == heat.count || heat[peak + 1].value <= top else { continue }
            // Grows to the better side for as long as it stays nearly as good.
            var low = peak, high = peak
            while heat[high].end - heat[low].start < longest {
                let left = low - 1 > first && !taken.contains(low - 1) ? heat[low - 1].value : -1
                let right = high + 1 < heat.count && !taken.contains(high + 1) ? heat[high + 1].value : -1
                guard max(left, right) >= top * 0.8 else { break }
                if left >= right { low -= 1 } else { high += 1 }
            }
            var range = ClipRange(start: heat[low].start, end: heat[high].end)
            let missing = shortest - range.length
            if missing > 0 {
                range.start = max(0, range.start - missing / 2)
                range.end = min(last.end, range.start + shortest)
            }
            // Two highlights next to each other would be the same one. In a short video, that happens easily.
            for spot in (low - 2)...(high + 2) { taken.insert(spot) }
            guard !found.contains(where: { range.start < $0.end && range.end > $0.start }) else { continue }
            found.append(range)
        }
        return found
    }
}
