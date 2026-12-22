import AppKit
import Foundation
import Testing
@testable import Encore

/// Temporary. Prints what YouTube answers from a build machine, and never fails.
struct LiveSearchProbe {
    private func show(_ name: String, _ results: [SearchResult], _ start: Date) {
        print("LIVE \(name): \(results.count) results in \(String(format: "%.2f", Date().timeIntervalSince(start))) s")
        for result in results.prefix(4) {
            print("LIVE   \(result.id) | \(result.title.prefix(34)) | \(result.channel.prefix(20)) | \(result.duration.map(Wording.clock) ?? "no length") | \(result.note)")
        }
        print("LIVE   without length \(results.filter { $0.duration == nil }.count), channel \(results.filter(\.channel.isEmpty).count), note \(results.filter(\.note.isEmpty).count)")
    }

    @Test(.timeLimit(.minutes(5))) func printsAnswers() async {
        _ = Sandbox.folder
        for (words, kind) in [("how to tie a bowline", SearchKind.videos), ("calm piano", .songs), ("qzxvw kjhgfd qwrtpl zzkkjj", .videos), ("qzxvw kjhgfd qwrtpl zzkkjj", .songs)] {
            let start = Date()
            do {
                let results = try await Searcher().search(words, kind)
                show("\(kind) '\(words)'", results, start)
                if let picture = results.first?.thumbnail {
                    let data = try await Web.get(picture)
                    print("LIVE   picture \(picture.host() ?? "-") …\(picture.absoluteString.suffix(34)) \(data.count) bytes, \(NSImage(data: data)?.size.debugDescription ?? "not a picture")")
                }
            } catch {
                print("LIVE \(kind) '\(words)': \(error)")
            }
        }
        // The second way, through yt-dlp.
        do {
            let release = try await HelperCatalog.newestYTDLP(nightly: false)
            try await HelperTools.fetch(release, progress: { _ in }, unpacking: {})
            var tools = ToolPaths.imaginary
            tools.ytdlp = Places.tools.appending(path: release.folder).appending(path: "yt-dlp_macos")
            tools.cache = Places.caches
            for words in ["how to tie a bowline", "qzxvw kjhgfd qwrtpl zzkkjj"] {
                let start = Date()
                let answer = try await HelperProcess.capture(tools.ytdlp, EngineArguments.search(words, count: 20, tools: tools, settings: EngineSettings()), environment: tools.environment)
                show("yt-dlp \(release.version) '\(words)' exit \(answer.exit.code)", VideoResults.videos(fromTool: try JSON(text: answer.output)), start)
                print("LIVE   errors \(answer.errors.suffix(3))")
            }
        } catch {
            print("LIVE yt-dlp: \(error)")
        }
    }
}
