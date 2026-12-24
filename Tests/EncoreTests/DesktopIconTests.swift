import Foundation
import Testing
@testable import Encore

/// The icon on the Desktop, with folders that stand in for the Desktop and for Applications.
@MainActor
@Suite(.serialized)
struct DesktopIconTests {
    private let folder: URL, app: URL, desktop: URL
    private let defaults: UserDefaults
    private let manager = FileManager.default

    init() throws {
        folder = Sandbox.folder.appending(path: "Icon-\(UUID().uuidString)", directoryHint: .isDirectory)
        app = folder.appending(path: "Applications/Encore.app", directoryHint: .isDirectory)
        desktop = folder.appending(path: "Desktop", directoryHint: .isDirectory)
        defaults = try #require(UserDefaults(suiteName: "EncoreIconTests-\(UUID().uuidString)"))
        try Self.build(app, "one")
        try FileManager.default.createDirectory(at: desktop, withIntermediateDirectories: true)
    }

    private static func build(_ app: URL, _ mark: String) throws {
        try FileManager.default.createDirectory(at: app.appending(path: "Contents"), withIntermediateDirectories: true)
        try Data(mark.utf8).write(to: app.appending(path: "Contents/mark"))
    }

    private var icon: DesktopIcon { DesktopIcon(app: app, desktop: desktop, defaults: defaults) }
    private var things: [String] { ((try? manager.contentsOfDirectory(atPath: desktop.path)) ?? []).sorted() }

    private func mark(behind alias: String) throws -> String {
        let target = try URL(resolvingAliasFileAt: desktop.appending(path: alias), options: [.withoutUI])
        return try String(contentsOf: target.appending(path: "Contents/mark"), encoding: .utf8)
    }

    @Test func itComesAndGoes() async throws {
        let icon = icon
        #expect(!icon.isOn)
        await icon.set(true)
        #expect(icon.isOn && icon.problem == nil)
        #expect(things == ["Encore"])
        #expect(try mark(behind: "Encore") == "one")
        // The next start knows about it.
        let next = self.icon
        await next.look()
        #expect(next.isOn)
        await icon.set(false)
        #expect(!icon.isOn)
        #expect(things.isEmpty)
        #expect(manager.fileExists(atPath: app.path), "Taking away the icon took Encore along")
    }

    @Test func throwingItAwayLeavesEncore() async throws {
        let icon = icon
        await icon.set(true)
        try manager.removeItem(at: desktop.appending(path: "Encore"))
        await icon.look()
        #expect(!icon.isOn)
        #expect(manager.fileExists(atPath: app.path))
        await icon.set(true)
        #expect(icon.isOn && things == ["Encore"])
    }

    /// An update puts a new app in the place of the old one.
    @Test func itLeadsToTheNewVersion() async throws {
        await icon.set(true)
        let fresh = folder.appending(path: "New/Encore.app", directoryHint: .isDirectory)
        try Self.build(fresh, "two")
        _ = try manager.replaceItemAt(app, withItemAt: fresh, backupItemName: nil, options: .usingNewMetadataOnly)
        #expect(try mark(behind: "Encore") == "two")
        // Asking again doesn't make a second one.
        await icon.set(true)
        #expect(things == ["Encore"])
    }

    @Test func otherThingsStay() async throws {
        let songs = desktop.appending(path: "Encore", directoryHint: .isDirectory)
        try manager.createDirectory(at: songs, withIntermediateDirectories: true)
        let icon = icon
        await icon.set(true)
        #expect(things == ["Encore", "Encore 2"])
        // Someone puts a file of their own in its place.
        try manager.removeItem(at: desktop.appending(path: "Encore 2"))
        try Data("mine".utf8).write(to: desktop.appending(path: "Encore 2"))
        await icon.set(false)
        #expect(things == ["Encore", "Encore 2"])
    }

    @Test func itNeedsAnAppThatStays() async {
        let icon = DesktopIcon(app: folder.appending(path: "debug", directoryHint: .isDirectory), desktop: desktop, defaults: defaults)
        await icon.set(true)
        #expect(!icon.isOn && icon.problem != nil && things.isEmpty)
    }

    @Test func aDesktopThatCannotBeUsedIsExplained() async throws {
        try manager.setAttributes([.posixPermissions: 0o500], ofItemAtPath: desktop.path)
        defer { try? manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: desktop.path) }
        let icon = icon
        await icon.set(true)
        #expect(!icon.isOn && icon.problem?.contains("Privacy") == true)
    }
}
