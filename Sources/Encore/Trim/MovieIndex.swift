import Foundation

/// The table of contents at the start of a film file: which bytes hold which seconds. YouTube writes one into
/// every picture and sound file, and with it any moment can be fetched without the rest.
struct MovieIndex: Equatable {
    struct Piece: Equatable {
        var start: Double
        var length: Double
        var offset: Int64
        var bytes: Int64
    }

    /// Bytes at the start that every piece needs.
    var head: Int64
    var pieces: [Piece]

    enum Trouble: Error, Equatable {
        /// The index goes on. This many bytes from the start hold all of it.
        case needsMore(Int64)
        case unreadable
    }

    init(head: Int64, pieces: [Piece]) {
        self.head = head
        self.pieces = pieces
    }

    /// Reads the index from the first bytes of a file.
    init(_ data: Data) throws {
        let bytes = [UInt8](data)
        func number(_ at: Int, _ size: Int) throws -> Int64 {
            guard at >= 0, at + size <= bytes.count else { throw Trouble.unreadable }
            return bytes[at..<(at + size)].reduce(0) { $0 << 8 | Int64($1) }
        }
        var place = 0, hasMovie = false
        while true {
            guard place + 16 <= bytes.count else { throw hasMovie ? Trouble.needsMore(Int64(place) + 65_536) : Trouble.unreadable }
            var size = try number(place, 4), lead = 8
            if size == 1 {
                size = try number(place + 8, 8)
                lead = 16
            }
            guard size >= Int64(lead), size < 64 << 20 else { throw Trouble.unreadable }
            let kind = String(decoding: bytes[(place + 4)..<(place + 8)], as: UTF8.self), end = place + Int(size)
            if kind == "moov" { hasMovie = true }
            guard kind == "sidx" else {
                // Pictures or sound before any index means there is none.
                guard ["ftyp", "styp", "moov", "free", "skip", "emsg", "prft"].contains(kind) else { throw Trouble.unreadable }
                place = end
                if place + 16 > bytes.count, hasMovie || kind == "ftyp" { throw Trouble.needsMore(Int64(place) + 65_536) }
                continue
            }
            guard hasMovie else { throw Trouble.unreadable }
            guard end <= bytes.count else { throw Trouble.needsMore(Int64(end)) }

            var at = place + lead
            let isLong = try number(at, 1) == 1
            at += 8
            let scale = Double(try number(at, 4))
            at += 4
            var time = try number(at, isLong ? 8 : 4)
            at += isLong ? 8 : 4
            var offset = Int64(end) + (try number(at, isLong ? 8 : 4))
            at += (isLong ? 8 : 4) + 2
            let count = Int(try number(at, 2))
            at += 2
            guard scale > 0, count > 0 else { throw Trouble.unreadable }
            var pieces: [Piece] = []
            for _ in 0..<count {
                let word = try number(at, 4), length = try number(at + 4, 4)
                // An index of indexes. YouTube doesn't use those.
                guard word & 0x8000_0000 == 0, word > 0, length > 0 else { throw Trouble.unreadable }
                pieces.append(Piece(start: Double(time) / scale, length: Double(length) / scale, offset: offset, bytes: word))
                offset += word
                time += length
                at += 12
            }
            self.init(head: Int64(place), pieces: pieces)
            return
        }
    }

    var length: Double { pieces.reduce(0) { $0 + $1.length } }

    /// A playlist that sends Apple's player to the right bytes of the file.
    func playlist(for address: URL) -> String {
        let longest = pieces.map(\.length).max() ?? 1, place = address.absoluteString
        var lines = ["#EXTM3U", "#EXT-X-VERSION:7", "#EXT-X-TARGETDURATION:\(Int(longest.rounded(.up)))", "#EXT-X-MEDIA-SEQUENCE:0", "#EXT-X-PLAYLIST-TYPE:VOD",
                     "#EXT-X-INDEPENDENT-SEGMENTS", "#EXT-X-MAP:URI=\"\(place)\",BYTERANGE=\"\(head)@0\""]
        for piece in pieces {
            lines += [String(format: "#EXTINF:%.5f,", piece.length), "#EXT-X-BYTERANGE:\(piece.bytes)@\(piece.offset)", place]
        }
        return (lines + ["#EXT-X-ENDLIST"]).joined(separator: "\n") + "\n"
    }
}
