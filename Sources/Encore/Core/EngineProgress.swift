import Foundation

/// One line of yt-dlp's output that Encore cares about.
enum EngineLine: Equatable {
    struct Planned: Equatable {
        var id: String
        var bytes: Double?
        var hasPicture: Bool
        var codec: String?
        var height: Int?
    }

    struct Sample: Equatable {
        var stream: String
        var finished: Bool
        var received: Double
        var total: Double?
        var speed: Double?
        var partIndex: Double?
        var partCount: Double?
    }

    case plan([Planned])
    case progress(Sample)
    case stage(String, started: Bool)
    case file(String)

    static func parse(_ line: String) -> EngineLine? {
        guard line.hasPrefix("@@") else { return nil }
        if let body = line.after(EngineArguments.Mark.progress) {
            // Subtitles arrive before the video and carry no version. Counting them would fill the bar at once.
            guard let json = try? JSON(text: body), let stream = json["i"]["format_id"].string, !stream.isEmpty else { return nil }
            let p = json["p"]
            let finished = p["status"].string == "finished"
            let total = p["total_bytes"].number ?? (p["fragment_count"].exists ? nil : p["total_bytes_estimate"].number)
            return .progress(Sample(stream: stream,
                                    finished: finished,
                                    received: p["downloaded_bytes"].number ?? (finished ? total ?? 0 : 0),
                                    total: total,
                                    speed: p["speed"].number,
                                    partIndex: p["fragment_index"].number,
                                    partCount: p["fragment_count"].number))
        }
        if let body = line.after(EngineArguments.Mark.stage) {
            guard let json = try? JSON(text: body), let name = json["p"]["postprocessor"].string else { return nil }
            return .stage(name, started: json["p"]["status"].string != "finished")
        }
        if let body = line.after(EngineArguments.Mark.file) {
            guard let json = try? JSON(text: body), let path = json.string else { return nil }
            return .file(path)
        }
        if let body = line.after(EngineArguments.Mark.plan) {
            guard let json = try? JSON(text: body) else { return nil }
            let parts = json["f"].array.isEmpty ? [json["i"]] : json["f"].array
            return .plan(parts.map { part in
                let codec = part["vcodec"].string
                return Planned(id: part["format_id"].string ?? "",
                               bytes: part["filesize"].number ?? part["filesize_approx"].number,
                               hasPicture: codec != nil && codec != "none",
                               codec: codec,
                               height: part["height"].int)
            })
        }
        return nil
    }

    /// What a finishing step means to the person waiting for it.
    static func stageName(_ step: String) -> String? {
        switch step {
        case "Merger": return "Joining picture and sound"
        case "VideoRemuxer", "VideoConvertor": return "Packing the file"
        case "ModifyChapters": return "Cutting out sponsors"
        case "Metadata", "EmbedThumbnail", "EmbedSubtitle", "FFmpegMetadata": return "Adding details"
        case "ExtractAudio": return "Converting the sound"
        default: return nil
        }
    }

    /// How far FFmpeg is, in seconds, from the status lines it prints while it cuts a clip.
    static func clock(inStatus line: String) -> Double? {
        guard line.hasPrefix("frame=") || line.hasPrefix("size="), let mark = line.range(of: "time=") else { return nil }
        return Wording.seconds(from: String(line[mark.upperBound...].prefix { $0 != " " }))
    }
}

private extension String {
    func after(_ prefix: String) -> String? {
        hasPrefix(prefix) ? String(dropFirst(prefix.count)) : nil
    }
}

/// Turns separate picture and sound downloads into one figure that only ever goes up.
struct ProgressMeter {
    struct Reading: Equatable, Sendable {
        var fraction: Double
        var received: Int64
        var total: Int64?
        var speed: Double?
        var secondsLeft: Double?
    }

    private var expected: [String: Double] = [:]
    private var order: [String] = []
    private var received: [String: Double] = [:]
    private var share: [String: Double] = [:]
    private var smoothSpeed: Double?
    private var highest = 0.0

    mutating func plan(_ streams: [EngineLine.Planned]) {
        order = streams.map(\.id)
        expected = [:]
        received = [:]
        share = [:]
        for stream in streams { if let bytes = stream.bytes, bytes > 0 { expected[stream.id] = bytes } }
    }

    mutating func add(_ sample: EngineLine.Sample) -> Reading {
        let id = sample.stream
        if !order.contains(id) { order.append(id) }
        received[id] = max(received[id] ?? 0, sample.received)
        if let total = sample.total, total > 0, expected[id] == nil || sample.finished { expected[id] = total }
        if sample.finished {
            share[id] = 1
        } else if let total = expected[id], total > 0 {
            share[id] = min(1, sample.received / total)
        } else if let index = sample.partIndex, let count = sample.partCount, count > 0 {
            share[id] = min(1, index / count)
        }
        if let speed = sample.speed, speed > 0 {
            smoothSpeed = smoothSpeed.map { $0 * 0.7 + speed * 0.3 } ?? speed
        }

        let known = order.compactMap { expected[$0] }
        let gotten = order.reduce(0) { $0 + (received[$1] ?? 0) }
        var fraction: Double
        var total: Double?
        if known.count == order.count, let sum = Optional(known.reduce(0, +)), sum > 0 {
            total = sum
            fraction = order.reduce(0) { $0 + (share[$1] ?? 0) * (expected[$1] ?? 0) } / sum
        } else {
            // Without sizes, assume the picture is most of the work.
            let weights = order.enumerated().map { $0.offset == 0 && order.count > 1 ? 0.88 : (order.count > 1 ? 0.12 / Double(order.count - 1) : 1) }
            fraction = zip(order, weights).reduce(0) { $0 + (share[$1.0] ?? 0) * $1.1 }
        }
        highest = max(highest, min(1, fraction))
        var left: Double?
        if let total, let smoothSpeed, smoothSpeed > 0 { left = max(0, total * (1 - highest)) / smoothSpeed }
        return Reading(fraction: highest, received: Int64(gotten), total: total.map { Int64($0) }, speed: smoothSpeed, secondsLeft: left)
    }
}
