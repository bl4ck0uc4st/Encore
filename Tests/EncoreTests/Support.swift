import Foundation
import Testing
@testable import Encore

/// Sends everything Encore writes to a temporary folder, so tests never touch a real library.
enum Sandbox {
    static let folder: URL = {
        let place = FileManager.default.temporaryDirectory.appending(path: "encore-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        Places.override = place
        Places.create()
        Pref.registerDefaults()
        return place
    }()

    /// A new, empty folder for one test.
    static func fresh(_ name: String = "work") -> URL {
        let place = folder.appending(path: "\(name)-\(UUID().uuidString.prefix(8))", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        return place
    }
}

enum Fixture {
    static func url(_ name: String, _ ext: String) throws -> URL {
        try #require(Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "Fixtures"))
    }

    static func json(_ name: String) throws -> JSON { try JSON(data: Data(contentsOf: url(name, "json"))) }
}

/// Waits until something becomes true, for things that happen in the background.
@MainActor
func eventually(within seconds: Double = 10, _ condition: () -> Bool) async -> Bool {
    let end = ProcessInfo.processInfo.systemUptime + seconds
    while ProcessInfo.processInfo.systemUptime < end {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(20))
    }
    return condition()
}

/// Collects values from background threads.
final class Collector<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [Value] = []

    func add(_ value: Value) {
        lock.lock()
        stored.append(value)
        lock.unlock()
    }

    var values: [Value] {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }
}

extension ToolPaths {
    /// For checking command lines. None of these files exist.
    static let imaginary = ToolPaths(ytdlp: URL(filePath: "/Users/me/Library/Application Support/Encore/Tools/ytdlp-1/yt-dlp_macos"),
                                     ffmpeg: URL(filePath: "/Users/me/Library/Application Support/Encore/Tools/ffmpeg-1/ffmpeg"),
                                     ffprobe: URL(filePath: "/Users/me/Library/Application Support/Encore/Tools/ffmpeg-1/ffprobe"),
                                     deno: URL(filePath: "/Users/me/Library/Application Support/Encore/Tools/deno-1/deno"),
                                     cache: URL(filePath: "/Users/me/Library/Caches/Encore"))
}
