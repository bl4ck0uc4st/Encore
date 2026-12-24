import CryptoKit
import Foundation
import Testing
@testable import Encore

struct VersionTests {
    @Test(arguments: [("1.0.0", "1.0.1"), ("1.9", "1.10"), ("v1.2.3", "2.0"), ("1.1", "1.1.1"), ("0.9.9", "1.0")])
    func knowsWhatIsNewer(_ older: String, _ newer: String) throws {
        let old = try #require(AppVersion(older)), new = try #require(AppVersion(newer))
        #expect(old < new)
        #expect(!(new < old))
    }

    @Test func readsVersions() {
        #expect(AppVersion("v1.1.0") == AppVersion("1.1"))
        #expect(AppVersion("1.1.0")?.description == "1.1")
        #expect(AppVersion("2")?.description == "2.0")
        #expect(AppVersion("1.1.2")?.description == "1.1.2")
        for odd in ["", "v", "1.x", "1..2", "1.2.3.4.5", "nightly", "-1.0"] { #expect(AppVersion(odd) == nil, "\(odd)") }
    }
}

struct ReleaseTests {
    @Test func readsGitHubsAnswer() throws {
        let answer = """
        {"tag_name":"v1.2.0","draft":false,"prerelease":false,"body":"The second one.\\n\\n- **A new look.** Light and dark\\n- **Faster** downloads, with `yt-dlp`\\n* Fixes a [crash](https://example.com/1)\\n\\nNeeds macOS 14.",
         "assets":[{"name":"Encore.dmg","size":7000000,"browser_download_url":"https://evil.example/Encore.dmg"},{"name":"Encore.dmg.sha256","size":77}]}
        """
        let release = try #require(AppRelease.read(Data(answer.utf8)))
        #expect(release.name == "1.2")
        #expect(release.bytes == 7_000_000)
        #expect(release.notes.map(\.title) == ["A new look", "Faster", "Fixes a crash"])
        #expect(release.notes.map(\.text) == ["Light and dark", "Downloads, with yt-dlp", ""])
        // Whatever the answer says, files come from this project's own releases.
        #expect(release.file("Encore.dmg").absoluteString == "https://github.com/bl4ck0uc4st/Encore/releases/download/v1.2.0/Encore.dmg")
    }

    @Test func ignoresUnfinishedReleases() {
        #expect(AppRelease.read(Data(#"{"tag_name":"v9.0","draft":true}"#.utf8)) == nil)
        #expect(AppRelease.read(Data(#"{"tag_name":"v9.0","prerelease":true}"#.utf8)) == nil)
        #expect(AppRelease.read(Data(#"{"message":"API rate limit exceeded"}"#.utf8)) == nil)
        #expect(AppRelease.read(Data("<html>".utf8)) == nil)
    }
}

/// Real disk images with a make-believe Encore inside, replaced on a real disk.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(3)))
struct UpdaterTests {
    private let home = Sandbox.fresh("update")

    private func run(_ program: String, _ words: String...) async throws {
        let done = try await HelperProcess.capture(URL(filePath: program), words, environment: ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": NSHomeDirectory()])
        try #require(done.exit.isSuccess, "\(program): \(done.errors.joined(separator: " "))")
    }

    private func makeApp(_ version: String, in folder: URL, id: String = Places.bundleID, needs system: String = "14.0") async throws -> URL {
        let app = folder.appending(path: "Encore.app"), inside = app.appending(path: "Contents/MacOS")
        try FileManager.default.createDirectory(at: inside, withIntermediateDirectories: true)
        let facts: [String: Any] = ["CFBundleIdentifier": id, "CFBundleShortVersionString": version, "CFBundleExecutable": "Encore", "CFBundlePackageType": "APPL", "LSMinimumSystemVersion": system]
        try PropertyListSerialization.data(fromPropertyList: facts, format: .xml, options: 0).write(to: app.appending(path: "Contents/Info.plist"))
        try FileManager.default.copyItem(at: URL(filePath: "/usr/bin/true"), to: inside.appending(path: "Encore"))
        try await run("/usr/bin/codesign", "--force", "--sign", "-", app.path)
        return app
    }

    private func version(of app: URL) -> String? { NSDictionary(contentsOf: app.appending(path: "Contents/Info.plist"))?["CFBundleShortVersionString"] as? String }

    private func image(_ version: String, id: String = Places.bundleID, needs system: String = "14.0") async throws -> URL {
        let box = home.appending(path: "box-\(UUID().uuidString)"), image = home.appending(path: "\(UUID().uuidString).dmg")
        _ = try await makeApp(version, in: box, id: id, needs: system)
        try await run("/usr/bin/hdiutil", "create", "-quiet", "-volname", "Encore", "-srcfolder", box.path, "-fs", "HFS+", "-format", "UDZO", image.path)
        return image
    }

    /// An updater for a make-believe app, whose downloads come from this disk.
    private func updater(_ app: URL, _ image: URL, tag: String = "v1.2.0", sum: String? = nil) throws -> Updater {
        let right = SHA256.hash(data: try Data(contentsOf: image)).map { String(format: "%02x", $0) }.joined()
        return Updater(app: app, current: AppVersion("1.1"), find: { AppRelease(tag: tag) }, fetch: { address, place, progress in
            if address.lastPathComponent == "Encore.dmg" {
                try FileManager.default.copyItem(at: image, to: place)
                progress(100)
            } else {
                try "\(sum ?? right)  Encore.dmg\n".write(to: place, atomically: true, encoding: .utf8)
            }
        })
    }

    @Test func putsTheNewVersionInPlace() async throws {
        UserDefaults.standard.set(true, forKey: Pref.autoUpdate)
        let app = try await makeApp("1.1.0", in: home.appending(path: "Applications"))
        let updater = try updater(app, try await image("1.2.0"))
        await updater.look()
        await updater.finishFetching()
        #expect(updater.phase == .ready)
        #expect(updater.hasNews)
        #expect(version(of: app) == "1.1.0")
        try updater.replace()
        #expect(version(of: app) == "1.2.0")
        try await run("/usr/bin/codesign", "--verify", "--strict", app.path)
        #expect(!FileManager.default.fileExists(atPath: Places.support.appending(path: "Update").path))
        #expect(try FileManager.default.contentsOfDirectory(atPath: app.deletingLastPathComponent().path) == ["Encore.app"])
    }

    @Test func waitsToBeAskedWhenThatIsWanted() async throws {
        UserDefaults.standard.set(false, forKey: Pref.autoUpdate)
        defer { UserDefaults.standard.set(true, forKey: Pref.autoUpdate) }
        let app = try await makeApp("1.1.0", in: home.appending(path: "Applications"))
        let updater = try updater(app, try await image("1.2.0"))
        await updater.look()
        #expect(updater.phase == .found)
        updater.installWhileQuitting()
        #expect(version(of: app) == "1.1.0")
        updater.fetch()
        await updater.finishFetching()
        #expect(updater.phase == .ready)
    }

    @Test func staysWhenThereIsNothingNewer() async throws {
        let app = try await makeApp("1.1.0", in: home.appending(path: "Applications"))
        let same = Updater(app: app, current: AppVersion("1.1"), find: { AppRelease(tag: "v1.1.0") })
        await same.look()
        #expect(same.phase == .newest)
        #expect(!same.hasNews)
        let offline = Updater(app: app, current: AppVersion("1.1"), find: { throw Problem(.offline) })
        await offline.look(quietly: true)
        #expect(offline.phase == .resting)
        await offline.look()
        #expect(offline.phase == .failed(Problem(.offline)))
        #expect(!offline.hasNews)
    }

    @Test func throwsAwayWhatDoesNotFit() async throws {
        UserDefaults.standard.set(true, forKey: Pref.autoUpdate)
        let app = try await makeApp("1.1.0", in: home.appending(path: "Applications"))
        let good = try await image("1.2.0")
        let cases = [try updater(app, good, sum: String(repeating: "0", count: 64)), try updater(app, good, tag: "v1.3.0"),
                     try updater(app, try await image("1.2.0", id: "com.example.other")), try updater(app, try await image("1.2.0", needs: "99.0"))]
        for updater in cases {
            await updater.look()
            await updater.finishFetching()
            guard case .failed(let problem) = updater.phase else {
                Issue.record("\(updater.phase)")
                continue
            }
            #expect(!problem.details.isEmpty)
            #expect(updater.hasNews)
            #expect(!FileManager.default.fileExists(atPath: Places.support.appending(path: "Update").path))
        }
        #expect(version(of: app) == "1.1.0")
    }

    @Test func explainsWhyItCannotUpdate() async throws {
        #expect(Updater(app: URL(filePath: "/tmp/Encore")).obstacle != nil)
        // From a disk image, the new version goes to Applications.
        let passing = Updater(app: URL(filePath: "/private/var/folders/x/AppTranslocation/1/d/Encore.app"))
        #expect(passing.isPassing && passing.obstacle == nil)
        #expect(Places.home.path.hasSuffix("Applications/Encore.app"))
        #expect(Updater(app: URL(filePath: "/System/Applications/Encore.app")).obstacle != nil)
        let app = try await makeApp("1.1.0", in: home.appending(path: "Applications"))
        #expect(Updater(app: app).obstacle == nil)
    }
}
