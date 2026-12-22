import Foundation
import Testing
@testable import Encore

/// Temporary. Prints what YouTube answers from a build machine, and never fails.
struct LiveSearchProbe {
    @Test(.timeLimit(.minutes(3))) func printsAnswers() async {
        for (words, kind) in [("how to tie a bowline", SearchKind.videos), ("lofi beats", .videos), ("paper lanterns", .songs)] {
            let start = Date()
            do {
                let results = try await Searcher().search(words, kind)
                print("LIVE \(kind) '\(words)': \(results.count) results in \(String(format: "%.2f", Date().timeIntervalSince(start))) s")
                for result in results.prefix(5) {
                    print("LIVE   \(result.id) | \(result.title.prefix(34)) | \(result.channel.prefix(20)) | \(result.duration.map(Wording.clock) ?? "no length") | \(result.note) | \(result.thumbnail?.host() ?? "no picture")")
                }
                let missing = results.filter { $0.duration == nil || $0.channel.isEmpty || $0.note.isEmpty }
                print("LIVE   without length, channel or note: \(missing.count)")
            } catch {
                print("LIVE \(kind) '\(words)': \(error)")
            }
        }
        for (client, version) in [("WEB", "2.\(SongFinder.day.string(from: Date())).00.00"), ("WEB", "2.20260708.00.00")] {
            var request = URLRequest(url: URL(string: "https://www.youtube.com/youtubei/v1/search?prettyPrint=false")!)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data(#"{"context":{"client":{"clientName":"\#(client)","clientVersion":"\#(version)","hl":"en"}},"query":"night train live","params":"EgIQAQ=="}"#.utf8)
            do {
                let (data, response) = try await Web.data(request)
                let json = try JSON(data: data)
                let older = json.all("videoRenderer"), newer = json.all("lockupViewModel")
                print("LIVE raw \(version): \(response.statusCode), \(data.count) bytes, videoRenderer \(older.count), lockupViewModel \(newer.count), kept \(VideoResults.videos(in: json).count)")
                print("LIVE   keys \(json.keys) \(json["contents"].keys)")
                print("LIVE   items \(json.all("itemSectionRenderer").flatMap { $0["contents"].array.flatMap(\.keys) }.joined(separator: " "))")
                if let first = older.first { print("LIVE   fields \(first.keys.sorted().joined(separator: " "))") }
                if let first = newer.first?.raw, let text = try? JSONSerialization.data(withJSONObject: first) { print("LIVE   lockup \(String(decoding: text.prefix(3500), as: UTF8.self))") }
            } catch {
                print("LIVE raw \(version): \(error)")
            }
        }
    }
}
