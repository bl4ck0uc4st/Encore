import CryptoKit
import Foundation

/// The random part of the address. Whoever knows it may send links, and nobody else gets an answer.
enum PhoneSecret {
    /// 32 letters and digits that can't be mistaken for one another, in case someone types the address.
    private static let letters = Array("abcdefghijkmnpqrstuvwxyz23456789")
    static let length = 28

    /// 28 picks out of 32 are 140 random bits, far more than anyone could try.
    static func make() -> String {
        var random = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in letters[Int.random(in: 0..<letters.count, using: &random)] })
    }

    /// Compares fingerprints from the first byte to the last, so the time it takes gives nothing away.
    static func matches(_ given: String, _ secret: String) -> Bool {
        guard !secret.isEmpty else { return false }
        let a = SHA256.hash(data: Data(given.utf8)), b = SHA256.hash(data: Data(secret.utf8))
        return zip(a, b).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }
}

/// Checks a request before anything else looks at it.
struct PhoneDoor {
    var secret: String
    /// Every name and number this Mac goes by on the network, in lower case.
    var names: Set<String>
    var port: UInt16

    /// What the request asks for behind the secret, or nil when it must not learn that anything is here.
    func open(for request: PhoneRequest) -> String? {
        let parts = request.path.dropFirst().split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
        let isKnown = PhoneSecret.matches(String(parts.first ?? ""), secret)
        guard isOurs(request.headers["host"]), isKnown else { return nil }
        return parts.count > 1 ? String(parts[1]) : ""
    }

    /// Another website can point its own name at this Mac and try to talk to Encore through the
    /// phone's browser. Its name gives it away.
    func isOurs(_ host: String?) -> Bool {
        guard let host = host?.lowercased(), let colon = host.lastIndex(of: ":"), host[host.index(after: colon)...] == "\(port)" else { return false }
        var name = String(host[..<colon])
        if name.hasSuffix(".") { name.removeLast() }
        return names.contains(name)
    }
}

/// Makes guessing slow. The first wrong tries cost nothing, because browsers ask for odd things by
/// themselves. After that every answer takes twice as long as the one before.
struct PhoneGuesses {
    static let free = 5
    static let longest = 8.0
    private static let memory = 600.0
    private var wrong: [String: (count: Int, last: Double)] = [:]

    /// How many seconds to hold back the answer to a wrong try.
    mutating func missed(by device: String, at time: Double) -> Double {
        wrong = wrong.filter { time - $0.value.last < Self.memory }
        let count = (wrong[device]?.count ?? 0) + 1
        wrong[device] = (count, time)
        guard count > Self.free else { return 0 }
        return min(Self.longest, 0.25 * pow(2, Double(count - Self.free - 1)))
    }

    mutating func welcomed(_ device: String) { wrong[device] = nil }
}
