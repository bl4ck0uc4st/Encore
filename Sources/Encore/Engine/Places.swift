import Foundation

/// Every folder Encore uses, so the uninstaller and the rest of the app can't disagree.
enum Places {
    static let bundleID = "io.github.bl4ck0uc4st.Encore"

    /// Tests and the self-check point this at a temporary folder.
    nonisolated(unsafe) static var override: URL?

    static var support: URL {
        override ?? URL.applicationSupportDirectory.appending(path: "Encore", directoryHint: .isDirectory)
    }
    static var caches: URL {
        override?.appending(path: "Caches", directoryHint: .isDirectory)
            ?? URL.cachesDirectory.appending(path: bundleID, directoryHint: .isDirectory)
    }
    static var tools: URL { support.appending(path: "Tools", directoryHint: .isDirectory) }
    static var partial: URL { support.appending(path: "Partial", directoryHint: .isDirectory) }
    static var artwork: URL { support.appending(path: "Artwork", directoryHint: .isDirectory) }
    static var history: URL { support.appending(path: "history.json") }
    static var queue: URL { support.appending(path: "queue.json") }
    static var pages: URL { caches.appending(path: "Pages", directoryHint: .isDirectory) }

    static func create() {
        for folder in [support, tools, partial, artwork, caches, pages] {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
    }

    /// True where an app can't stay: on a disk image, or in the place macOS starts a downloaded app from.
    static func isPassing(_ app: URL) -> Bool {
        app.path.contains("/AppTranslocation/") || (try? app.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly) == true
    }

    /// Where Encore belongs. Someone without the right to change Applications has their own folder for apps.
    static var home: URL {
        let shared = URL(filePath: "/Applications", directoryHint: .isDirectory)
        let folder = FileManager.default.isWritableFile(atPath: shared.path) ? shared : URL.homeDirectory.appending(path: "Applications", directoryHint: .isDirectory)
        return folder.appending(path: "Encore.app", directoryHint: .isDirectory)
    }

    private static let elsewhere = ".encore-partial"

    /// Where a download is put together. It sits on the same disk as the finished file, so the last
    /// step is a quick rename even for a huge video on an external drive.
    static func staging(for id: UUID, savingTo folder: URL) -> URL {
        let sameDisk = volume(of: support) == volume(of: folder)
        let base = sameDisk ? partial : folder.appending(path: elsewhere, directoryHint: .isDirectory)
        return base.appending(path: id.uuidString, directoryHint: .isDirectory)
    }

    /// Removes a download's working folder, and the hidden one around it on another disk once it's empty.
    static func clear(staging: URL) {
        try? FileManager.default.removeItem(at: staging)
        let base = staging.deletingLastPathComponent()
        if base.lastPathComponent == elsewhere { rmdir(base.path) }
    }

    /// Removes working folders that no unfinished download uses anymore.
    static func sweep(keeping ids: Set<UUID>) {
        for item in (try? FileManager.default.contentsOfDirectory(at: partial, includingPropertiesForKeys: nil)) ?? [] {
            if let id = UUID(uuidString: item.lastPathComponent), !ids.contains(id) { try? FileManager.default.removeItem(at: item) }
        }
    }

    private static func volume(of url: URL) -> String? {
        var place = url
        while !FileManager.default.fileExists(atPath: place.path), place.path != "/" { place.deleteLastPathComponent() }
        guard let id = try? place.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier else { return nil }
        return "\(id)"
    }

    /// Free space on the disk that holds this folder.
    static func room(near folder: URL) -> Int64 {
        Int64((try? folder.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity) ?? .max)
    }

    static func size(of url: URL) -> Int64 {
        let manager = FileManager.default
        var isFolder: ObjCBool = false
        guard manager.fileExists(atPath: url.path, isDirectory: &isFolder) else { return 0 }
        if !isFolder.boolValue { return Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .isRegularFileKey]
        guard let walker = manager.enumerator(at: url, includingPropertiesForKeys: Array(keys)) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in walker {
            guard let values = try? file.resourceValues(forKeys: keys), values.isRegularFile == true else { continue }
            total += Int64(values.totalFileAllocatedSize ?? 0)
        }
        return total
    }
}
