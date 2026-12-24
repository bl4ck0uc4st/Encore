import AppKit
import CoreText

/// The font and pictures that come with the app.
enum Assets {
    /// Release builds only ever look inside the app itself.
    private static let folder: URL? = {
        var places = [Bundle.main.resourceURL].compactMap { $0 }
        #if DEBUG
        places.append(URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../Resources").standardizedFileURL)
        #endif
        return places.first { FileManager.default.fileExists(atPath: $0.appending(path: "Scene/meadow.png").path) }
    }()

    /// False when the font is missing. Everything is then set in the system's own.
    private(set) static var hasFont = false
    private static var pictures: [String: NSImage] = [:]

    static func registerFonts() {
        guard !hasFont, let folder else { return }
        let files = ["Regular", "Medium", "SemiBold", "Bold"].map { folder.appending(path: "Fonts/DMSans-\($0).ttf") }
        for file in files { CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil) }
        hasFont = files.allSatisfy { NSFont(name: $0.deletingPathExtension().lastPathComponent, size: 12) != nil }
    }

    /// The page with buttons for the browser's bookmarks bar.
    static var browserPage: URL? {
        folder.map { $0.appending(path: "Browser/buttons.html") }.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
    }

    /// "day.jpg", "night.jpg" or "meadow.png"
    @MainActor
    static func scene(_ name: String) -> NSImage? {
        if let ready = pictures[name] { return ready }
        guard let folder, let picture = NSImage(contentsOf: folder.appending(path: "Scene/\(name)")) else { return nil }
        pictures[name] = picture
        return picture
    }
}
