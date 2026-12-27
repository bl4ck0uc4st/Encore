import AppKit
import CoreImage
import Foundation
import Network
import SwiftUI
import Testing
import WebKit
@testable import Encore

struct PhoneRequestTests {
    private func read(_ text: String, pieces size: Int = .max) -> PhoneRequestReader.Progress {
        var reader = PhoneRequestReader(), progress = PhoneRequestReader.Progress.more
        let bytes = Data(text.utf8)
        var start = 0
        while start < bytes.count, progress == .more {
            let end = size == .max ? bytes.count : min(bytes.count, start + size)
            progress = reader.add(bytes.subdata(in: start..<end))
            start = end
        }
        return progress
    }

    @Test(arguments: [1, 2, 3, 7, 50, .max])
    func readsRequestsInAnyPieces(_ size: Int) {
        let body = "{\"text\":\"hé\"}"
        let post = "POST /abc/send?x=1 HTTP/1.1\r\nHost: 192.168.1.20:51515\r\nContent-Type: application/json\r\nX-Encore:1\r\nContent-Length: \(body.utf8.count)\r\n\r\n\(body)"
        let headers = ["host": "192.168.1.20:51515", "content-type": "application/json", "x-encore": "1", "content-length": "14"]
        #expect(read(post, pieces: size) == .ready(PhoneRequest(method: "POST", path: "/abc/send", headers: headers, body: Data(body.utf8))))
        #expect(read("GET / HTTP/1.1\r\n\r\n", pieces: size) == .ready(PhoneRequest(method: "GET", path: "/")))
    }

    @Test func waitsForTheRest() {
        #expect(read("GET /abc/ HTTP/1.1\r\nHost: x") == .more)
        #expect(read("GET /abc/ HTTP/1.1\r\nHost: x\r\n") == .more)
        #expect(read("POST /abc/send HTTP/1.1\r\nContent-Length: 10\r\n\r\n123456789") == .more)
        // Whatever comes after the request is ignored. The connection closes after one answer.
        #expect(read("GET / HTTP/1.1\r\n\r\nGET /two HTTP/1.1\r\n\r\n") == .ready(PhoneRequest(method: "GET", path: "/")))
    }

    @Test(arguments: [
        "GET / HTTP/1.1\nHost: x\n\n\r\n\r\n", "get / HTTP/1.1\r\n\r\n", "GET /\r\n\r\n", "GET  / HTTP/1.1\r\n\r\n", "GET / HTTP/2\r\n\r\n",
        "GET http://example.com/ HTTP/1.1\r\n\r\n", "GET / HTTP/1.1\r\nHost\r\n\r\n", "GET / HTTP/1.1\r\n: x\r\n\r\n", "GET / HTTP/1.1\r\nHost : x\r\n\r\n",
        "GET / HTTP/1.1\r\n folded: x\r\n\r\n", "GET / HTTP/1.1\r\nHost: a\r\nHost: b\r\n\r\n", "GET /\u{0} HTTP/1.1\r\n\r\n",
        "POST / HTTP/1.1\r\nContent-Length: -1\r\n\r\n", "POST / HTTP/1.1\r\nContent-Length: +5\r\n\r\n", "POST / HTTP/1.1\r\nContent-Length: 1, 1\r\n\r\n",
        "POST / HTTP/1.1\r\nContent-Length: 1\r\nContent-Length: 2\r\n\r\n", "POST / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n0\r\n\r\n",
        "\u{16}\u{3}\u{1} a secure hello",
    ])
    func refusesNonsense(_ text: String) { #expect(read(text) == .malformed) }

    @Test func givesUpOnTooMuch() {
        let long = String(repeating: "a", count: PhoneRequestReader.largest)
        #expect(read("GET /\(long) HTTP/1.1\r\n") == .tooLarge)
        #expect(read("GET / HTTP/1.1\r\nCookie: \(long)", pieces: 1000) == .tooLarge)
        #expect(read("POST /abc/send HTTP/1.1\r\nContent-Length: 16384\r\n\r\n") == .tooLarge)
        #expect(read("POST /abc/send HTTP/1.1\r\nContent-Length: 9999999\r\n\r\n") == .tooLarge)
        let headers = (0...PhoneRequestReader.mostHeaders).map { "X-\($0): 1\r\n" }.joined()
        #expect(read("GET / HTTP/1.1\r\n\(headers)\r\n") == .malformed)
        // A long list of links still fits.
        let links = String(repeating: "https://youtu.be/dQw4w9WgXcQ ", count: 400)
        guard case .ready(let request) = read("POST / HTTP/1.1\r\nContent-Length: \(links.utf8.count)\r\n\r\n\(links)", pieces: 1460) else {
            Issue.record("not read")
            return
        }
        #expect(request.body.count == links.utf8.count)
    }

    @Test func writesAnswers() {
        let bare = String(decoding: PhoneResponse.nothing.bytes, as: UTF8.self)
        #expect(bare == "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
        let full = String(decoding: PhoneResponse.text("Sent é").bytes, as: UTF8.self)
        #expect(full.hasPrefix("HTTP/1.1 200 OK\r\n"))
        #expect(full.hasSuffix("\r\n\r\nSent é"))
        for header in ["Content-Length: 7", "Cache-Control: no-store", "X-Content-Type-Options: nosniff", "Content-Security-Policy: default-src 'none'", "Connection: close"] {
            #expect(full.contains("\r\n" + header), "\(header)")
        }
        for header in ["set-cookie", "server:", "access-control", "location:"] { #expect(!full.lowercased().contains(header), "\(header)") }
    }
}

struct PhoneDoorTests {
    private let secret = PhoneSecret.make()
    private var door: PhoneDoor { PhoneDoor(secret: secret, names: ["192.168.1.20", "studio-mac.local"], port: 51515) }

    private func ask(_ path: String, host: String? = "192.168.1.20:51515") -> String? {
        var request = PhoneRequest(method: "GET", path: path)
        if let host { request.headers["host"] = host }
        return door.open(for: request)
    }

    @Test func makesSecretsNobodyGuesses() {
        let many = Set((0..<500).map { _ in PhoneSecret.make() })
        let letters = Set("abcdefghijkmnpqrstuvwxyz23456789")
        #expect(many.count == 500)
        #expect(many.allSatisfy { $0.count == PhoneSecret.length && Set($0).isSubset(of: letters) })
        // 32 different letters are 5 bits each.
        #expect(letters.count == 32)
        #expect(PhoneSecret.length * 5 >= 128)
    }

    @Test func opensOnlyWithTheSecret() {
        #expect(ask("/\(secret)") == "")
        #expect(ask("/\(secret)/") == "")
        #expect(ask("/\(secret)/status") == "status")
        #expect(ask("/\(secret)/art/1/2") == "art/1/2")
        let wrong = ["/", "//", "/status", "/\(secret.dropLast())/", "/\(secret)a/", "/\(secret.uppercased())/", "/x/\(secret)/", "/%6b\(secret.dropFirst())/", "/favicon.ico"]
        for path in wrong { #expect(ask(path) == nil, "\(path)") }
        #expect(!PhoneSecret.matches("", ""))
    }

    /// Someone else's website can lead its own name to this Mac, but it can't hide that name.
    @Test func answersOnlyToThisMacsNames() {
        let path = "/\(secret)/"
        for host in ["192.168.1.20:51515", "Studio-Mac.local:51515", "studio-mac.local.:51515"] { #expect(ask(path, host: host) == "", "\(host)") }
        #expect(ask(path, host: nil) == nil)
        for host in ["", "192.168.1.20", "192.168.1.20:80", "192.168.1.21:51515", "evil.example:51515", "192.168.1.20.evil.example:51515",
                     "192.168.1.20:51515:51515", "192.168.1.20:51515 ", ":51515"] {
            #expect(ask(path, host: host) == nil, "\(host)")
        }
    }

    @Test func slowsDownGuessing() {
        var guesses = PhoneGuesses()
        let first = (0..<PhoneGuesses.free).map { _ in guesses.missed(by: "a", at: 1) }
        #expect(first.allSatisfy { $0 == 0 })
        let delays = (0..<12).map { _ in guesses.missed(by: "a", at: 2) }
        #expect(Array(delays.prefix(3)) == [0.25, 0.5, 1])
        #expect(delays == delays.sorted())
        #expect(delays.last == PhoneGuesses.longest)
        // One guesser doesn't slow down everyone else, and the right code clears the slate.
        let other = guesses.missed(by: "b", at: 3)
        #expect(other == 0)
        guesses.welcomed("a")
        let fresh = guesses.missed(by: "a", at: 4)
        #expect(fresh == 0)
    }

    @Test func knowsNeighboursFromStrangers() throws {
        func isNearby(_ text: String) throws -> Bool {
            if let old = IPv4Address(text) { return PhoneNetwork.isNearby(.ipv4(old)) }
            let new = try #require(IPv6Address(text), "\(text)")
            return PhoneNetwork.isNearby(.ipv6(new))
        }
        for text in ["10.0.0.5", "172.16.0.1", "172.31.255.254", "192.168.1.77", "169.254.10.10", "127.0.0.1", "fe80::1", "fd12:3456::1", "::1", "::ffff:192.168.1.5"] {
            let answer = try isNearby(text)
            #expect(answer, "\(text)")
        }
        for text in ["8.8.8.8", "172.15.0.1", "172.32.0.1", "192.169.1.1", "11.0.0.1", "100.64.0.1", "0.0.0.0", "2607:f8b0::1", "::ffff:8.8.8.8", "ff02::1", "::"] {
            let answer = try isNearby(text)
            #expect(!answer, "\(text)")
        }
        #expect(!PhoneNetwork.isNearby(.name("studio-mac.local", nil)))
    }

    @Test func picksTheAddressAPhoneCanReach() {
        typealias Way = PhoneNetwork.Interface
        let wifi = Way(name: "en0", kind: .wifi, address: "192.168.1.20"), cable = Way(name: "en7", kind: .ethernet, address: "10.0.0.4")
        let shared = Way(name: "bridge100", kind: .other, address: "192.168.2.1"), lost = Way(name: "en0", kind: .wifi, address: "169.254.3.4")
        let open = Way(name: "en0", kind: .wifi, address: "24.65.1.2"), own = Way(name: "lo0", kind: .other, address: "127.0.0.1")
        #expect(PhoneNetwork.best([shared, cable, wifi]) == "192.168.1.20")
        #expect(PhoneNetwork.best([shared, cable]) == "10.0.0.4")
        #expect(PhoneNetwork.best([shared]) == "192.168.2.1")
        #expect(PhoneNetwork.best([lost, cable]) == "10.0.0.4")
        #expect(PhoneNetwork.best([lost]) == "169.254.3.4")
        #expect(PhoneNetwork.best([open, own]) == nil)
        #expect(PhoneNetwork.best([]) == nil)
        #expect(PhoneNetwork.interfaces(on: nil).allSatisfy { $0.address.split(separator: ".").count == 4 && !$0.name.isEmpty })
    }
}

struct PhonePictureTests {
    private func picture(_ data: Data?) throws -> NSBitmapImageRep { try #require(NSBitmapImageRep(data: data ?? Data())) }

    /// Phones round the corners themselves, so the icon has to reach all the way into them.
    @MainActor
    @Test func fillsTheHomeScreenIconToTheEdges() throws {
        let icon = try picture(PhonePage.icon())
        #expect(icon.pixelsWide == 512)
        #expect(icon.pixelsHigh == 512)
        for (x, y) in [(0, 0), (511, 0), (0, 511), (511, 511)] {
            let corner = try #require(icon.colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
            #expect(corner.alphaComponent > 0.99, "\(x) \(y)")
            #expect(corner.redComponent > corner.greenComponent + 0.08, "\(x) \(y)")
        }
        // The middle arm of the E.
        let middle = try #require(icon.colorAt(x: 250, y: 256)?.usingColorSpace(.sRGB))
        #expect(min(middle.redComponent, middle.greenComponent, middle.blueComponent) > 0.9)
    }

    @MainActor
    @Test func shrinksPictures() throws {
        let demo = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Demo/v1.jpg").standardizedFileURL
        let large = try #require(NSImage(contentsOf: demo))
        // Some files claim to be a few centimetres wide.
        large.size = NSSize(width: 128, height: 72)
        let data = PhonePage.thumbnail(large)
        let small = try picture(data)
        #expect(small.pixelsWide == 800)
        #expect(small.pixelsHigh == 450)
        #expect((data?.count ?? 0) < 200_000)
        #expect(PhonePage.thumbnail(NSImage(size: NSSize(width: 10, height: 10))) == nil)
    }
}

struct QRCodeTests {
    /// Draws the code in the sheet's colours and reads it back like a camera would.
    @MainActor
    @Test func isReadable() throws {
        let address = "http://192.168.1.20:51515/k7m2xw9pq4rtd8hvc3ny6bfg5sze/"
        let code = try #require(QRCode(address))
        let last = code.size - 1
        #expect((code.size - 21) % 4 == 0)
        #expect(code.isDark(0, 0) && code.isDark(6, 6) && code.isDark(3, 3))
        #expect(!code.isDark(7, 7) && !code.isDark(1, 1))
        #expect(code.isDark(last, 0) && code.isDark(0, last))
        #expect(code.isEye(last, 6) && code.isEye(6, last) && !code.isEye(last, last))

        let side = 640, square = 14
        let context = try #require(CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(NSColor(Color(hex: 0xFFFAF3)).cgColor)
        context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        context.setFillColor(NSColor(Color(hex: 0x2A1631)).cgColor)
        for y in 0..<code.size {
            for x in 0..<code.size where code.isDark(x, y) {
                context.fill(CGRect(x: 60 + x * square, y: side - 60 - (y + 1) * square, width: square, height: square))
            }
        }
        let picture = try #require(context.makeImage())
        let detector = try #require(CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]))
        let found = detector.features(in: CIImage(cgImage: picture)).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
        #expect(found == [address])
    }
}

@MainActor
struct PhoneDeskTests {
    private let model: AppModel
    private let desk: PhoneDesk
    private let own = ["content-type": "application/json", "x-encore": "1", "host": "192.168.1.20:51515"]
    private let video = "https://youtu.be/dQw4w9WgXcQ"

    /// An Encore whose tools are still arriving, so it takes links but downloads nothing.
    init() {
        _ = Sandbox.folder
        let tools = HelperTools()
        tools.pretend(.installing, rows: [:], versions: [:])
        model = AppModel(tools: tools, history: HistoryStore(items: []), pretending: [])
        desk = model.phone
        desk.pretend(number: "192.168.1.20", name: "Studio-Mac.local", port: 51515, secret: "secretsecretsecretsecretsecr")
    }

    private func get(_ path: String, _ method: String = "GET") async -> PhoneResponse { await desk.answer(PhoneRequest(method: method, path: path)) }

    private func post(_ path: String, _ body: String, _ headers: [String: String]? = nil) async -> (status: Int, answer: JSON, text: String) {
        let response = await desk.answer(PhoneRequest(method: "POST", path: path, headers: headers ?? own, body: Data(body.utf8)))
        return (response.status, (try? JSON(data: response.body)) ?? JSON(nil), String(decoding: response.body, as: UTF8.self))
    }

    /// What the phone sees of the newest link.
    private func newest() async throws -> JSON { try JSON(data: await get("status").body)["items"][0] }

    /// The tools never arrive in these tests, so reading a link always ends like this.
    private func hasFailed() async -> Bool { await eventually { if case .failed? = desk.items.first?.stage { return true } else { return false } } }

    @Test func servesOnePageThatNeedsNothingElse() async {
        let response = await get("")
        let page = String(decoding: response.body, as: UTF8.self)
        #expect(response.status == 200)
        #expect(response.type == "text/html; charset=utf-8")
        #expect(page.hasPrefix("<!doctype html>"))
        #expect(!page.contains("{{"))
        #expect(page.contains("href=\"/secretsecretsecretsecretsecr/app.webmanifest\""))
        #expect(page.contains("data-other=\"http://Studio-Mac.local:51515/secretsecretsecretsecretsecr/\""))
        for stranger in ["https://", "src=\"http", "url(", "@import", "onclick=", " style=\""] { #expect(!page.contains(stranger), "\(stranger)") }
        // Scripts and styles carry a number that's new every time, and nothing without it runs.
        let number = page.components(separatedBy: "<script nonce=\"").last?.components(separatedBy: "\"").first ?? ""
        #expect(number.count == PhoneSecret.length)
        #expect(response.policy.hasPrefix("default-src 'none'"))
        #expect(response.policy.contains("script-src 'nonce-\(number)'"))
        let again = await get("")
        #expect(again.policy != response.policy)
    }

    @Test func checksMethodsAndPaths() async {
        for path in ["", "app.webmanifest", "icon.png", "status", "art/\(UUID())"] {
            let status = await get(path, "POST").status
            #expect(status == 405, "\(path)")
        }
        for path in ["send", "again", "video", "audio"] {
            let status = await get(path).status
            #expect(status == 405, "\(path)")
        }
        for path in ["x", "art", "art/", "art/..", "../status", "status/", "send/x", "art/\(UUID())"] {
            let status = await get(path).status
            #expect(status == 404, "\(path)")
        }
        let preflight = await get("send", "OPTIONS"), manifest = await get("app.webmanifest")
        #expect(preflight.status == 405)
        #expect(manifest.status == 200)
    }

    /// What another website could send from the phone's browser never gets through.
    @Test func takesLinksOnlyFromItsOwnPage() async {
        let body = "{\"text\":\"\(video)\",\"kind\":\"video\"}"
        let strangers: [[String: String]] = [
            ["content-type": "text/plain", "x-encore": "1"], ["content-type": "application/json"], [:],
            own.merging(["origin": "http://evil.example"]) { $1 }, own.merging(["sec-fetch-site": "cross-site"]) { $1 },
        ]
        for headers in strangers {
            let status = await post("send", body, headers).status
            #expect(status == 403, "\(headers)")
        }
        let origin = await post("video", video, ["origin": "http://evil.example"]).status, site = await post("video", video, ["sec-fetch-site": "cross-site"]).status
        #expect(origin == 403)
        #expect(site == 403)
        #expect(desk.items.isEmpty)
        let status = await post("send", body, own.merging(["origin": "http://192.168.1.20:51515", "sec-fetch-site": "same-origin"]) { $1 }).status
        #expect(status == 200)
        #expect(desk.items.count == 1)
    }

    @Test func explainsWhatItCantUse() async {
        let broken = await post("send", "not json"), empty = await post("send", "{\"text\":\"\"}"), words = await post("send", "{\"text\":\"lovely weather\"}")
        #expect(broken.status == 422)
        #expect(empty.status == 422)
        #expect(empty.answer["message"].string == "Paste a link first.")
        #expect(words.status == 422)
        #expect(words.answer["message"].string?.contains("doesn't look like a link") == true)
        let many = (0..<21).map { String(format: "https://youtu.be/aaaaaaaaa%02d", $0) }.joined(separator: " ")
        let crowd = await post("send", "{\"text\":\"\(many)\"}"), shortcut = await post("audio", "hello", [:])
        #expect(crowd.status == 422)
        #expect(shortcut.text.contains("doesn't look like a link"))
        #expect(desk.items.isEmpty)

        let bare = AppModel(tools: HelperTools(), history: HistoryStore(items: []), pretending: [])
        let early = bare.phone.take(video, asAudio: nil)
        #expect(!early.isFine)
        #expect(bare.showSetup)
    }

    @Test func showsHowFarEverythingIs() async throws {
        let sent = await post("send", "{\"text\":\"\(video)\",\"kind\":\"audio\"}")
        #expect(sent.status == 200)
        #expect(sent.answer["message"].string == "Sent to your Mac.")
        #expect(!sent.text.contains("dQw4w9WgXcQ"))
        let item = sent.answer["items"][0]
        #expect(item["state"].string == "reading")
        #expect(item["title"].string == "YouTube link")
        #expect(item["percent"].int == 0)
        #expect(desk.items[0].asAudio == true)

        let didFail = await hasFailed()
        #expect(didFail)
        let failed = try await newest()
        #expect(failed["state"].string == "failed")
        #expect(failed["again"].bool == true)
        #expect(failed["line"].string?.hasSuffix(".") == true)
        let retried = await post("again", "{\"id\":\"\(item["id"].string ?? "")\"}"), nonsense = await post("again", "{\"id\":\"nonsense\"}")
        #expect(retried.answer["items"][0]["state"].string == "reading")
        #expect(nonsense.status == 200)
    }

    @Test func followsADownloadToTheEnd() async throws {
        _ = await post("send", "{\"text\":\"\(video)\"}")
        _ = await hasFailed()
        var media = MediaInfo(id: "dQw4w9WgXcQ", page: URL(string: "https://www.youtube.com/watch?v=dQw4w9WgXcQ")!, title: "A walk", channel: "Someone",
                              duration: 60, artwork: nil, isYouTube: true)
        media.streams = [MediaStream(id: "299", ext: "mp4", width: 1920, height: 1080, video: .h264)]
        let request = UsualChoice.request(for: media, asAudio: false)
        desk.hand(request, desk.items[0])
        #expect(model.queue.items.map(\.id) == [request.id])
        #expect(model.toast?.text == "From your phone: A walk")
        let waiting = try await newest()
        #expect(waiting["state"].string == "waiting")

        let download = model.queue.items[0]
        download.pretend(.downloading, fraction: 0.429, speed: 12_000_000, secondsLeft: 9)
        let half = try await newest()
        #expect(half["state"].string == "working")
        #expect(half["percent"].int == 42)
        #expect(half["line"].string == "42%, 12 MB/s, 9 sec left")
        #expect(half["title"].string == "A walk")
        #expect(half["note"].string == "Someone, 1080p video")

        // Sending the same link again points at the same download.
        _ = await post("send", "{\"text\":\"\(video)\"}")
        _ = await hasFailed()
        desk.hand(UsualChoice.request(for: media, asAudio: false), desk.items[0])
        #expect(model.queue.items.count == 1)
        #expect(desk.items[0].stage == .queued(request.id))

        model.history.add(HistoryItem(id: request.id, kind: .video, title: "A walk", subtitle: "", summary: "1080p video", files: [], folder: "",
                                      bytes: 84_000_000, date: Date()))
        model.queue.cancel(download)
        let saved = try await newest()
        #expect(saved["state"].string == "saved")
        #expect(saved["percent"].int == 100)
        #expect(saved["line"].string == "Saved, 84 MB")
    }

    @Test func opensPlaylistsOnTheMac() async throws {
        // Whatever is playing on the stage goes on. The list waits behind it.
        model.stage = StageModel(HistoryItem(id: UUID(), kind: .video, title: "A film", subtitle: "", summary: "", files: [], folder: "", bytes: 0, date: Date()))
        model.showPhone = true
        let sent = await post("send", "{\"text\":\"https://www.youtube.com/playlist?list=PL1234567890\"}")
        #expect(sent.answer["message"].string == "Opening on your Mac, so you can pick what to save.")
        let isOpen = await eventually { desk.items.first?.stage == .opened }
        #expect(isOpen)
        #expect(model.desk.link == .playlist(id: "PL1234567890"))
        #expect(model.queue.items.isEmpty)
        #expect(model.stage != nil)
        #expect(!model.showPhone)
        let item = try await newest()
        #expect(item["state"].string == "opened")
    }

    /// The iPhone's Shortcuts app sends the link as a field, a form or plain text.
    @Test func readsLinksFromAShortcut() async {
        let link = "https://youtu.be/dQw4w9WgXcQ?si=a"
        func text(_ body: String, _ type: String?) -> String {
            var request = PhoneRequest(method: "POST", path: "video", body: Data(body.utf8))
            if let type { request.headers["content-type"] = type }
            return PhoneDesk.text(in: request)
        }
        #expect(text("{\"link\":\"\(link)\"}", "application/json") == link)
        #expect(text("{\"url\":\"\(link)\"}", "application/json; charset=utf-8") == link)
        #expect(text("link=https%3A%2F%2Fyoutu.be%2FdQw4w9WgXcQ%3Fsi%3Da", "application/x-www-form-urlencoded") == link)
        #expect(text(link, "application/x-www-form-urlencoded") == link)
        #expect(text(link, "text/plain") == link)
        #expect(text(link, nil) == link)
        #expect(text("link=%", "application/x-www-form-urlencoded").isEmpty)
        let plain = await post("audio", link, ["content-type": "text/plain"])
        #expect(plain.text == "Sent to your Mac.")
        #expect(desk.items.first?.asAudio == true)
        let field = await post("video", "{\"link\":\"\(link)\"}", ["content-type": "application/json"])
        #expect(field.status == 200)
        #expect(desk.items.first?.asAudio == false)
    }

    @Test func locksOldPhonesOut() {
        let before = desk.address
        _ = desk.take(video, asAudio: nil)
        desk.makeNewCode()
        #expect(desk.address != before)
        #expect(desk.address?.hasPrefix("http://192.168.1.20:51515/") == true)
        #expect(desk.address(byName: true)?.hasPrefix("http://Studio-Mac.local:51515/") == true)
        #expect(desk.items.isEmpty)
        UserDefaults.standard.removeObject(forKey: Pref.phoneSecret)
    }
}

/// SwiftPM has no application event loop to deliver window occlusion changes.
/// Keep the test page visible to WebKit for as long as its window is on screen.
@MainActor
private final class PhoneTestWindow: NSWindow {
    override var occlusionState: NSWindow.OcclusionState { isVisible ? .visible : [] }
}

/// The real page from the real server, in the engine an iPhone uses.
/// ENCORE_BROWSER=1 swift test --filter PhoneBrowserTests
@MainActor
@Suite(.timeLimit(.minutes(1)), .enabled(if: ProcessInfo.processInfo.environment["ENCORE_BROWSER"] != nil))
struct PhoneBrowserTests {
    @Test func sendsALinkAndWatchesIt() async throws {
        _ = Sandbox.folder
        let tools = HelperTools()
        tools.pretend(.installing, rows: [:], versions: [:])
        let model = AppModel(tools: tools, history: HistoryStore(items: []), pretending: []), desk = model.phone, secret = PhoneSecret.make()
        desk.pretend(number: "127.0.0.1", name: "Studio-Mac.local", port: 1, secret: secret, mac: "Mum & Dad's <Mac>")
        let news = Collector<PhoneServer.News>()
        let server = PhoneServer(secret: secret, names: ["127.0.0.1"], news: { news.add($0) }, answer: { await desk.answer($0) })
        defer { server.stop() }
        server.start(on: nil)
        _ = await eventually { !news.values.isEmpty }
        guard case .listening(let port)? = news.values.first else { throw Problem(.offline, details: "\(news.values)") }

        NSApplication.shared.setActivationPolicy(.regular)
        let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 390, height: 844))
        // WebKit suspends the page's status poll while the document is hidden.
        let window = PhoneTestWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.center()
        window.orderFrontRegardless()
        window.contentView = view
        defer { window.close() }
        view.load(URLRequest(url: try #require(URL(string: "http://127.0.0.1:\(port)/\(secret)/"))))
        func read(_ script: String) async -> String { (try? await view.evaluateJavaScript("String(\(script))")) as? String ?? "" }
        func wait(for wanted: String, _ script: String) async -> String {
            for _ in 0..<100 {
                if await read(script) == wanted { break }
                try? await Task.sleep(for: .milliseconds(100))
            }
            return await read(script)
        }

        let greeting = await wait(for: "to Mum & Dad's <Mac>", "document.getElementById('to')?.textContent")
        #expect(greeting == "to Mum & Dad's <Mac>")
        // The page knows whether the Mac answers, so this also proves that asking for news works.
        try await Task.sleep(for: .milliseconds(400))
        let title = await read("document.getElementById('title').textContent")
        #expect(title == "Send a link")
        #expect(await read("document.visibilityState") == "visible")
        #expect(desk.isVisited)

        _ = await read("(document.getElementById('link').value = 'https://youtu.be/dQw4w9WgXcQ', document.querySelector('[value=audio]').click(), document.getElementById('form').requestSubmit(), 1)")
        let message = await wait(for: "Sent to your Mac.", "document.getElementById('say').textContent")
        #expect(message == "Sent to your Mac.")
        #expect(desk.items.count == 1)
        #expect(desk.items.first?.asAudio == true)
        let state = await wait(for: "item failed big", "document.querySelector('.item')?.className")
        #expect(state == "item failed big")
        let field = await read("document.getElementById('link').value")
        #expect(field.isEmpty)

        // Two posts arrive together. Each phone row must still open its own picker on the Mac.
        tools.pretend(.ready, rows: [:], versions: [:], paths: .imaginary)
        let posts = (1...2).map { _ in InstagramPost(kind: .post, id: UUID().uuidString) }
        let cache = PageStore.instagram
        for post in posts {
            let entries: [[String: Any]] = (1...2).map { index in
                let page = InstagramPost(kind: .post, id: post.id, item: index).page
                return ["id": "\(post.id)-\(index)", "webpage_url": page.absoluteString, "title": "Clip \(index)", "duration": 12]
            }
            let request = try cache.begin(post, browser: .off, session: cache.session)
            try cache.finish(request, with: ["id": post.id, "entries": entries])
        }
        let links = posts.map { $0.page.absoluteString }.joined(separator: " ")
        _ = await read("(document.getElementById('link').value = '\(links)', document.querySelector('[value=audio]').click(), document.getElementById('form').requestSubmit(), 1)")
        let buttons = "document.querySelectorAll('.item.opened .retry')"
        let labels = "Array.from(\(buttons)).filter(b => !b.hidden && b.getClientRects().length).map(b => b.innerText.trim()).join('|')"
        let both = "Open on Mac|Open on Mac"
        let shown = await wait(for: both, labels)
        try #require(shown == both)
        let ids = desk.items.map(\.id)
        #expect(ids.count == 3)
        // The last submitted link is at the top, regardless of which read finished first.
        for (index, post) in posts.reversed().enumerated() {
            model.section = .home
            _ = await read("(\(buttons)[\(index)].click(), 1)")
            #expect(await eventually { model.section == .instagram && model.instagram.list?.page == post.page })
            #expect(model.instagram.wantsSound)
            #expect(model.queue.items.isEmpty)
            #expect(desk.items.map(\.id) == ids)
            #expect(await wait(for: both, labels) == both)
        }

        // With a new code this page is out, and says so.
        server.update(secret: PhoneSecret.make(), names: ["127.0.0.1"])
        let farewell = await wait(for: "New code needed", "document.getElementById('title').textContent")
        #expect(farewell == "New code needed")
    }
}

/// The real server, talked to over this Mac's own address.
@Suite(.timeLimit(.minutes(1)))
struct PhoneServerTests {
    private let secret = PhoneSecret.make()
    private let nothing = "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"

    private func start(patience: Double = 10) async throws -> (PhoneServer, UInt16) {
        let news = Collector<PhoneServer.News>()
        let server = PhoneServer(secret: secret, names: ["127.0.0.1", "localhost"], patience: patience, news: { news.add($0) }, answer: { request in
            PhoneResponse.text("\(request.method) \(request.path) \(String(decoding: request.body, as: UTF8.self))")
        })
        server.start(on: nil)
        _ = await eventually { !news.values.isEmpty }
        guard case .listening(let port)? = news.values.first else { throw Problem(.offline, details: "\(news.values)") }
        return (server, port)
    }

    private func connection(to port: UInt16) -> NWConnection {
        NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!, using: .tcp)
    }

    /// Sends exactly these letters and returns everything that comes back until the server hangs up.
    private func raw(_ text: String, port: UInt16) async -> String {
        let connection = connection(to: port)
        connection.start(queue: .global())
        connection.send(content: Data(text.utf8), completion: .contentProcessed { _ in })
        var answer = Data()
        while true {
            let (piece, isOver) = await withCheckedContinuation { (waiting: CheckedContinuation<(Data?, Bool), Never>) in
                connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, isComplete, error in
                    waiting.resume(returning: (data, isComplete || error != nil))
                }
            }
            if let piece { answer += piece }
            if isOver { break }
        }
        connection.cancel()
        return String(decoding: answer, as: UTF8.self)
    }

    private func ok(_ port: UInt16) -> String { "GET /\(secret)/ok HTTP/1.1\r\nHost: localhost:\(port)\r\n\r\n" }

    @Test func answersThePhoneAndNobodyElse() async throws {
        let (server, port) = try await start()
        defer { server.stop() }
        let session = URLSession(configuration: .ephemeral)
        let base = try #require(URL(string: "http://127.0.0.1:\(port)/\(secret)/"))
        let (page, first) = try await session.data(from: base)
        #expect((first as? HTTPURLResponse)?.statusCode == 200)
        #expect(String(decoding: page, as: UTF8.self) == "GET  ")
        var request = URLRequest(url: base.appending(path: "send"))
        request.httpMethod = "POST"
        request.httpBody = Data("{\"text\":\"hé\"}".utf8)
        let (echo, second) = try await session.data(for: request)
        #expect(String(decoding: echo, as: UTF8.self) == "POST send {\"text\":\"hé\"}")
        #expect((second as? HTTPURLResponse)?.value(forHTTPHeaderField: "Cache-Control") == "no-store")

        let wrong = try #require(URL(string: "http://127.0.0.1:\(port)/\(PhoneSecret.make())/"))
        let (empty, third) = try await session.data(from: wrong)
        let turned = try #require(third as? HTTPURLResponse)
        #expect(turned.statusCode == 404)
        #expect(empty.isEmpty)
        #expect(Set(turned.allHeaderFields.keys.compactMap { $0 as? String }) == ["Content-Length", "Connection"])

        // A new code locks the old one out at once.
        server.update(secret: PhoneSecret.make(), names: ["127.0.0.1"])
        let (_, fourth) = try await session.data(from: base)
        #expect((fourth as? HTTPURLResponse)?.statusCode == 404)
    }

    @Test func turnsAwayOddRequests() async throws {
        let (server, port) = try await start()
        defer { server.stop() }
        let large = "POST /\(secret)/send HTTP/1.1\r\nHost: 127.0.0.1:\(port)\r\nContent-Length: 99999\r\n\r\n"
        for text in ["GET /\(secret)/ HTTP/1.1\r\nHost: evil.example:\(port)\r\n\r\n", "GET /\(secret)/ HTTP/1.1\r\n\r\n", "nonsense\r\n\r\n",
                     large.replacingOccurrences(of: secret, with: "x")] {
            let answer = await raw(text, port: port)
            #expect(answer == nothing, "\(text)")
        }
        let tooMuch = await raw(large, port: port), fine = await raw(ok(port), port: port)
        #expect(tooMuch.hasPrefix("HTTP/1.1 413 "))
        #expect(fine.hasSuffix("GET ok "))
    }

    @Test func hangsUpOnTheSlow() async throws {
        let (server, port) = try await start(patience: 1)
        defer { server.stop() }
        let start = ProcessInfo.processInfo.systemUptime
        let answer = await raw("GET /\(secret)/ HTTP/1.1\r\nHost:", port: port)
        #expect(answer.isEmpty)
        #expect(ProcessInfo.processInfo.systemUptime - start > 0.8)
    }

    /// One device can't use up every place. When its silent connections leave, it's welcome again.
    @Test func keepsRoomForOthers() async throws {
        let (server, port) = try await start()
        defer { server.stop() }
        let crowd = (0..<PhoneServer.mostPerDevice).map { _ in connection(to: port) }
        crowd.forEach { $0.start(queue: .global()) }
        _ = await eventually { crowd.allSatisfy { $0.state == .ready } }
        try await Task.sleep(for: .milliseconds(300))
        let refused = await raw(ok(port), port: port)
        #expect(refused.isEmpty)
        crowd.forEach { $0.cancel() }
        try await Task.sleep(for: .milliseconds(500))
        let welcome = await raw(ok(port), port: port)
        #expect(welcome.hasSuffix("GET ok "))
    }

    @Test func getsTheSamePortBack() async throws {
        let (server, port) = try await start()
        let before = await raw(ok(port), port: port)
        #expect(before.hasSuffix("GET ok "))
        server.stop()
        try await Task.sleep(for: .milliseconds(300))
        // A phone's bookmark keeps working because the next start uses the same port.
        let news = Collector<PhoneServer.News>()
        let next = PhoneServer(secret: secret, names: ["localhost"], news: { news.add($0) }, answer: { _ in PhoneResponse.text("still here") })
        defer { next.stop() }
        next.start(on: port)
        let isBack = await eventually { news.values == [.listening(port: port)] }
        #expect(isBack)
        let after = await raw(ok(port), port: port)
        #expect(after.hasSuffix("still here"))
    }
}
