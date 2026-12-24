import AVFoundation
import UniformTypeIdentifiers

/// YouTube keeps picture and sound in two files, and Apple's player opens only one address. This hands it
/// playlists that lead to both, made from the index at the start of each file.
final class PairStream: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    private static let scheme = "encore-preview"
    private static let queue = DispatchQueue(label: "Encore.PairStream")

    private let lists: [String: Data]

    private init(lists: [String: Data]) { self.lists = lists }

    /// The film, and what keeps handing out its playlists for as long as it's in use.
    static func open(picture: PreviewSource.Track, sound: PreviewSource.Track?, agent: String?) async throws -> (AVURLAsset, PairStream) {
        async let pictureIndex = index(of: picture, agent: agent)
        async let soundIndex = index(of: sound, agent: agent)
        let (first, heard) = try await (pictureIndex, soundIndex)
        guard let seen = first else { throw MovieIndex.Trouble.unreadable }

        let length = max(1, seen.length), bits = Int(Double(picture.bytes + (sound?.bytes ?? 0)) * 8 / length)
        var line = "#EXT-X-STREAM-INF:BANDWIDTH=\(bits * 3 / 2),AVERAGE-BANDWIDTH=\(bits),CODECS=\"\([picture.codec, sound?.codec].compactMap { $0 }.joined(separator: ","))\""
        if picture.width > 0, picture.height > 0 { line += ",RESOLUTION=\(picture.width)x\(picture.height)" }
        if let fps = picture.fps { line += String(format: ",FRAME-RATE=%.3f", fps) }
        var main = ["#EXTM3U", "#EXT-X-VERSION:7", "#EXT-X-INDEPENDENT-SEGMENTS"]
        var lists = ["picture.m3u8": Data(seen.playlist(for: picture.address).utf8)]
        if let sound, let heard {
            lists["sound.m3u8"] = Data(heard.playlist(for: sound.address).utf8)
            main.append("#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"sound\",NAME=\"Sound\",DEFAULT=YES,AUTOSELECT=YES,URI=\"\(scheme)://film/sound.m3u8\"")
            line += ",AUDIO=\"sound\""
        }
        main += [line, "\(scheme)://film/picture.m3u8"]
        lists["main.m3u8"] = Data((main.joined(separator: "\n") + "\n").utf8)

        let stream = PairStream(lists: lists)
        let asset = AVURLAsset(url: URL(string: "\(scheme)://film/main.m3u8")!, options: agent.map { [AVURLAssetHTTPUserAgentKey: $0] })
        asset.resourceLoader.setDelegate(stream, queue: queue)
        return (asset, stream)
    }

    private static func index(of track: PreviewSource.Track?, agent: String?) async throws -> MovieIndex? {
        guard let address = track?.address else { return nil }
        var wanted: Int64 = 131_072
        for _ in 0..<4 {
            var request = URLRequest(url: address)
            request.setValue("bytes=0-\(wanted - 1)", forHTTPHeaderField: "Range")
            if let agent { request.setValue(agent, forHTTPHeaderField: "User-Agent") }
            let (data, response) = try await Web.data(request)
            guard response.statusCode == 206 || response.statusCode == 200 else { throw Problem(.refused, details: "The preview answered \(response.statusCode).") }
            do {
                return try MovieIndex(data)
            } catch MovieIndex.Trouble.needsMore(let bytes) where bytes > wanted && bytes < 32 << 20 {
                wanted = bytes
            }
        }
        throw MovieIndex.Trouble.unreadable
    }

    func resourceLoader(_ loader: AVAssetResourceLoader, shouldWaitForLoadingOfRequestedResource request: AVAssetResourceLoadingRequest) -> Bool {
        guard let name = request.request.url?.lastPathComponent, let list = lists[name] else { return false }
        if let facts = request.contentInformationRequest {
            facts.contentType = UTType.m3uPlaylist.identifier
            facts.contentLength = Int64(list.count)
            facts.isByteRangeAccessSupported = false
        }
        if let wanted = request.dataRequest {
            let from = min(list.count, Int(wanted.requestedOffset))
            let to = wanted.requestsAllDataToEndOfResource ? list.count : min(list.count, from + wanted.requestedLength)
            wanted.respond(with: list.subdata(in: from..<max(from, to)))
        }
        request.finishLoading()
        return true
    }
}
