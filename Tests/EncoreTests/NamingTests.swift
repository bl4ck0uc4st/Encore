import Foundation
import Testing
@testable import Encore

struct NamingTests {
    @Test(arguments: [
        ("AC/DC: Live at 9:30", "AC-DC - Live at 9-30"),
        ("What? \"This\" <is> a|b*c", "What This is a b c"),
        ("back\\slash", "back-slash"),
        ("  two\n lines\t ", "two lines"),
        ("...hidden", "hidden"),
        ("ends with dots...", "ends with dots"),
        ("🎵 Emoji 👨‍👩‍👧‍👦 stay", "🎵 Emoji 👨‍👩‍👧‍👦 stay"),
        ("夜に駆ける / YOASOBI", "夜に駆ける - YOASOBI"),
        // These words hold invisible joiners that belong to the spelling.
        ("می\u{200C}خواهم", "می\u{200C}خواهم"), ("क्\u{200D}ष", "क्\u{200D}ष"),
        ("", "Untitled"), ("///", "---"), ("???", "Untitled"), (" . ", "Untitled"),
        ("a\u{0000}b\u{007F}c", "a b c"),
    ])
    func cleans(_ title: String, _ name: String) { #expect(FileNaming.clean(title) == name) }

    @Test func keepsNamesShortWithoutCuttingALetterInHalf() {
        let long = FileNaming.clean(String(repeating: "ガ", count: 200))
        #expect(long.utf8.count <= 180)
        #expect(long.allSatisfy { $0 == "ガ" })
        let families = FileNaming.clean(String(repeating: "👨‍👩‍👧‍👦", count: 40))
        #expect(families.utf8.count <= 180)
        #expect(families.allSatisfy { $0 == "👨‍👩‍👧‍👦" })
        #expect(FileNaming.clean(String(repeating: "word ", count: 80)).hasSuffix("word"))
    }

    @Test func numbersDuplicates() {
        let folder = URL(filePath: "/tmp/x", directoryHint: .isDirectory)
        #expect(FileNaming.free("Song", ext: "m4a", in: folder, exists: { _ in false }).lastPathComponent == "Song.m4a")
        let taken: Set = ["Song.m4a", "Song 2.m4a"]
        #expect(FileNaming.free("Song", ext: "m4a", in: folder, exists: { taken.contains($0.lastPathComponent) }).lastPathComponent == "Song 3.m4a")
    }

    @Test func namesSongs() {
        #expect(FileNaming.song(title: "Hello", artists: ["Adele", "Other"]) == "Adele - Hello")
        #expect(FileNaming.song(title: "Hello", artists: []) == "Hello")
        #expect(FileNaming.song(title: "Hello / Goodbye", artists: ["Adele"], number: 7) == "07 Hello - Goodbye")
        #expect(FileNaming.song(title: "100%", artists: [], number: 12) == "12 100%")
    }

    @Test func speaksInUnitsPeopleKnow() {
        #expect(Wording.bytes(532) == "532 bytes")
        #expect(Wording.bytes(1_250_000) == "1.2 MB" || Wording.bytes(1_250_000) == "1.3 MB")
        #expect(Wording.bytes(84_000_000) == "84 MB")
        #expect(Wording.bytes(3_400_000_000) == "3.4 GB")
        #expect(Wording.clock(272) == "4:32")
        #expect(Wording.clock(3729) == "1:02:09")
        #expect(Wording.length(5520) == "1 hr 32 min")
        #expect(Wording.timeLeft(1) == "almost done")
        #expect(Wording.count(1, "song") == "1 song")
        #expect(Wording.count(3, "song") == "3 songs")
    }

    @Test func readsTimes() {
        #expect(Wording.seconds(from: "1:23") == 83)
        #expect(Wording.seconds(from: "1:02:03") == 3723)
        #expect(Wording.seconds(from: " 95 ") == 95)
        #expect(Wording.seconds(from: "0:04.5") == 4.5)
        #expect(Wording.seconds(from: "0:04,5") == 4.5)
        for wrong in ["", ":", "1:2:3:4", "abc", "-5", "1:-5"] { #expect(Wording.seconds(from: wrong) == nil, "\(wrong)") }
    }

    @Test func readsChecksums() {
        let sum = String(repeating: "0aF9", count: 16)
        let list = "\(String(repeating: "1", count: 64))  yt-dlp_macos\n\(sum)  yt-dlp_macos.zip\r\n\(String(repeating: "2", count: 64))  yt-dlp.exe\nshort  yt-dlp_linux\n"
        #expect(HelperCatalog.checksum(for: "yt-dlp_macos.zip", in: list) == sum.lowercased())
        #expect(HelperCatalog.checksum(for: "yt-dlp_macos", in: list)?.first == "1")
        #expect(HelperCatalog.checksum(for: "yt-dlp_linux", in: list) == nil)
        #expect(HelperCatalog.checksum(for: "missing", in: list) == nil)
        #expect(HelperCatalog.checksum(for: "yt-dlp_macos.zip", in: "") == nil)
    }

    @Test func comparesVersions() {
        #expect(HelperCatalog.isNewer("2026.12.12", than: nil))
        #expect(HelperCatalog.isNewer("2026.12.12", than: "2026.12.2"))
        #expect(HelperCatalog.isNewer("2027.01.03", than: "2026.12.12"))
        #expect(HelperCatalog.isNewer("2026.12.18.232715", than: "2026.12.12"))
        #expect(!HelperCatalog.isNewer("2026.12.12", than: "2026.12.18.232715"))
        #expect(!HelperCatalog.isNewer("2026.12.12", than: "2026.12.12"))
    }
}
