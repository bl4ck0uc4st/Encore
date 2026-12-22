import Foundation

/// One request from a phone.
struct PhoneRequest: Equatable {
    var method: String
    /// Without the query. It stays exactly as it was sent, because every address Encore hands out is plain letters.
    var path: String
    /// Names are in lower case.
    var headers: [String: String] = [:]
    var body = Data()
}

/// Puts a request together from pieces of any size, and gives up as soon as something is wrong or too big.
struct PhoneRequestReader {
    enum Progress: Equatable {
        case more
        case ready(PhoneRequest)
        case malformed
        case tooLarge
    }

    static let largest = 16 * 1024
    static let mostHeaders = 48

    /// Set once everything before the body has arrived.
    private(set) var head: PhoneRequest?
    private var bytes: [UInt8] = []
    private var searched = 0
    private var bodyStart = 0
    private var bodyLength = 0

    mutating func add(_ piece: Data) -> Progress {
        bytes.append(contentsOf: piece)
        // Browsers sometimes try a secure connection first. Its opening bytes are no request, and a
        // quick no sends them straight back to the plain address.
        if let first = bytes.first, !(65...90).contains(first) { return .malformed }
        if head == nil {
            guard let end = endOfHead() else { return bytes.count >= Self.largest ? .tooLarge : .more }
            guard end <= Self.largest else { return .tooLarge }
            guard let parsed = Self.parse(bytes[..<end]) else { return .malformed }
            bodyStart = end + 4
            head = parsed.request
            bodyLength = parsed.length
        }
        guard var request = head else { return .malformed }
        guard bodyStart + bodyLength <= Self.largest else { return .tooLarge }
        guard bytes.count >= bodyStart + bodyLength else { return .more }
        request.body = Data(bytes[bodyStart..<bodyStart + bodyLength])
        return .ready(request)
    }

    /// Where the empty line after the headers begins.
    private mutating func endOfHead() -> Int? {
        let last = bytes.count - 4
        guard last >= searched else { return nil }
        for start in searched...last where bytes[start] == 13 && bytes[start + 1] == 10 && bytes[start + 2] == 13 && bytes[start + 3] == 10 { return start }
        searched = last + 1
        return nil
    }

    private static func parse(_ head: ArraySlice<UInt8>) -> (request: PhoneRequest, length: Int)? {
        guard !head.contains(where: { ($0 < 32 && $0 != 9 && $0 != 10 && $0 != 13) || $0 == 127 }) else { return nil }
        var lines = String(decoding: head, as: UTF8.self).components(separatedBy: "\r\n")
        // Half a line end is never part of an honest request.
        guard !lines.contains(where: { line in line.utf8.contains(10) || line.utf8.contains(13) }) else { return nil }

        let first = lines.removeFirst().split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        guard first.count == 3, (1...10).contains(first[0].utf8.count), first[0].utf8.allSatisfy({ (65...90).contains($0) }),
              first[1].hasPrefix("/"), first[1].utf8.count <= 1024, ["HTTP/1.1", "HTTP/1.0"].contains(first[2]) else { return nil }
        let path = first[1].firstIndex(of: "?").map { String(first[1][..<$0]) } ?? first[1]
        var request = PhoneRequest(method: first[0], path: path)

        guard lines.count <= mostHeaders else { return nil }
        for line in lines {
            guard let colon = line.utf8.firstIndex(of: 58) else { return nil }
            let name = line[..<colon].lowercased()
            guard !name.isEmpty, name.utf8.allSatisfy(isNameLetter) else { return nil }
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            // Two different answers to the same question are a trick, not a request.
            if request.headers[name] != nil, ["host", "content-length", "content-type", "origin"].contains(name) { return nil }
            request.headers[name] = value
        }
        // A body in chunks has no length up front, and nothing Encore talks to sends one.
        guard request.headers["transfer-encoding"] == nil else { return nil }
        var length = 0
        if let text = request.headers["content-length"] {
            guard (1...7).contains(text.utf8.count), text.utf8.allSatisfy({ (48...57).contains($0) }), let number = Int(text) else { return nil }
            length = number
        }
        return (request, length)
    }

    private static func isNameLetter(_ byte: UInt8) -> Bool {
        (97...122).contains(byte) || (48...57).contains(byte) || "!#$%&'*+-.^_`|~".utf8.contains(byte)
    }
}

/// What goes back to the phone.
struct PhoneResponse: Equatable {
    var status: Int
    var type = ""
    var body = Data()
    /// What the browser may load and run. The page brings its own list.
    var policy = "default-src 'none'; frame-ancestors 'none'"

    /// Everything a stranger ever gets to see.
    static let nothing = PhoneResponse(status: 404)

    static func json(_ value: [String: Any], status: Int = 200) -> PhoneResponse {
        let data = (try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])) ?? Data("{}".utf8)
        return PhoneResponse(status: status, type: "application/json; charset=utf-8", body: data)
    }

    static func text(_ text: String, status: Int = 200) -> PhoneResponse {
        PhoneResponse(status: status, type: "text/plain; charset=utf-8", body: Data(text.utf8))
    }

    private var reason: String {
        switch status {
        case 200: return "OK"
        case 403: return "Forbidden"
        case 404: return "Not Found"
        case 405: return "Method Not Allowed"
        case 413: return "Content Too Large"
        case 415: return "Unsupported Media Type"
        case 422: return "Unprocessable Content"
        case 429: return "Too Many Requests"
        case 503: return "Service Unavailable"
        default: return "Answer"
        }
    }

    /// The whole answer as it goes over the wire. Every connection carries one answer and closes.
    var bytes: Data {
        var lines = ["HTTP/1.1 \(status) \(reason)"]
        if !type.isEmpty {
            lines += ["Content-Type: \(type)", "Cache-Control: no-store", "X-Content-Type-Options: nosniff", "X-Frame-Options: DENY",
                      "Referrer-Policy: same-origin", "Cross-Origin-Resource-Policy: same-origin", "Content-Security-Policy: \(policy)"]
        }
        lines += ["Content-Length: \(body.count)", "Connection: close", "", ""]
        return Data(lines.joined(separator: "\r\n").utf8) + body
    }
}
