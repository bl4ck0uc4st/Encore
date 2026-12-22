import AppKit
import SwiftUI

/// Copy a link anywhere, press the shortcut, and it downloads with your usual choices. A small
/// card in the corner says what's happening.
@MainActor
final class QuickDownload {
    static let shared = QuickDownload()
    private let card = QuickCard()

    func start(_ text: String, model: AppModel) {
        guard let link = LinkParser.first(in: text) else {
            card.show(title: "No link copied", detail: "Copy a YouTube or Spotify link, then press \(GlobalShortcut.label).", symbol: "link", isWorking: false)
            return
        }
        guard model.tools.isReady else {
            AppDelegate.shared?.showMain()
            model.showSetup = true
            return
        }
        card.show(title: "Reading the link", detail: link.shortName, symbol: "magnifyingglass", isWorking: true)
        Task {
            do {
                let requests = try await requests(for: link, model: model)
                model.queue.add(requests.items)
                card.show(title: requests.title, detail: requests.detail, symbol: "arrow.down.circle.fill", isWorking: false, artwork: requests.artwork)
            } catch {
                card.show(title: "That didn't work", detail: Problem.wrap(error).message, symbol: "exclamationmark.triangle.fill", isWorking: false)
            }
        }
    }

    private struct Plan {
        var items: [DownloadRequest]
        var title: String
        var detail: String
        var artwork: URL?
    }

    private func requests(for link: Link, model: AppModel) async throws -> Plan {
        let defaults = UserDefaults.standard
        let bitrate = defaults.integer(forKey: Pref.bitrate)

        if link.isSpotify {
            let collection = try await SpotifyClient().collection(link)
            let format = AudioFormat(rawValue: defaults.string(forKey: Pref.songFormat) ?? "") ?? .m4a
            let single = collection.kind == .track
            let base = Pref.folder(forMusic: true)
            let folder = single ? base : base.appending(path: FileNaming.clean(collection.name), directoryHint: .isDirectory)
            let group = single ? nil : GroupInfo(id: UUID(), name: collection.name, artwork: collection.artwork, isSpotify: true, count: collection.tracks.count,
                                                 writesPlaylist: collection.kind == .playlist && defaults.bool(forKey: Pref.playlistFile))
            let items = collection.tracks.enumerated().map { index, track in
                DownloadRequest(page: track.page, title: track.title, subtitle: track.artistLine, artwork: track.artwork, duration: track.duration,
                                work: .song(track, nil, format, bitrate: bitrate), folder: folder, album: track.album, group: group,
                                position: index + 1, numbersFile: collection.kind == .album)
            }
            return Plan(items: items, title: collection.name, detail: single ? "Downloading \(format.label)" : "Downloading \(Wording.count(items.count, "song"))",
                        artwork: collection.artwork)
        }

        guard case .media(let media) = try await Reader(tools: try await model.tools.ready(), settings: Pref.engineSettings()).read(link) else {
            throw Problem(.unsupported, details: "Open playlists in Encore's window to pick videos.")
        }
        var wantsAudio = defaults.string(forKey: Pref.lastSection) == AppSection.audio.rawValue
        if case .video(_, _, true) = link { wantsAudio = true }
        let work: DownloadRequest.Work
        let detail: String
        if wantsAudio {
            var options = AudioOptions()
            let saved = AudioFormat(rawValue: defaults.string(forKey: Pref.audioFormat) ?? "") ?? .m4a
            options.format = saved == .ringtone ? .m4a : saved
            options.bitrate = bitrate
            options.extras = defaults.bool(forKey: Pref.extras)
            work = .audio(options)
            detail = "Downloading \(options.format.label)"
        } else {
            var options = VideoOptions()
            let saved = defaults.integer(forKey: Pref.quality)
            let sizes = media.qualities.map(\.shortSide)
            options.shortSide = saved == 0 ? sizes.first : (sizes.first { $0 <= saved } ?? sizes.last)
            options.container = VideoContainer(rawValue: defaults.string(forKey: Pref.container) ?? "") ?? .mp4
            options.extras = defaults.bool(forKey: Pref.extras)
            options.skipSponsors = defaults.bool(forKey: Pref.skipSponsors)
            work = .video(options)
            detail = "Downloading \(options.shortSide.map { VideoQuality.name(for: $0) } ?? "video")"
        }
        let request = DownloadRequest(page: media.page, title: wantsAudio ? (media.song ?? media.title) : media.title,
                                      subtitle: wantsAudio ? (media.artist ?? media.channel) : media.channel, artwork: media.artwork,
                                      duration: media.duration, isYouTube: media.isYouTube, work: work, folder: Pref.folder(forMusic: wantsAudio), album: media.album)
        return Plan(items: [request], title: media.title, detail: detail, artwork: media.artwork)
    }
}

/// A small floating card that never takes the keyboard away from the app you're in.
@MainActor
private final class QuickCard {
    private var panel: NSPanel?
    private var hiding: Task<Void, Never>?

    func show(title: String, detail: String, symbol: String, isWorking: Bool, artwork: URL? = nil) {
        let view = CardView(title: title, detail: detail, symbol: symbol, isWorking: isWorking, artwork: artwork)
        let panel = panel ?? make()
        self.panel = panel
        panel.contentView = NSHostingView(rootView: view)
        let size = NSSize(width: 348, height: 84)
        if let screen = NSScreen.main?.visibleFrame {
            panel.setFrame(NSRect(x: screen.maxX - size.width - 14, y: screen.maxY - size.height - 10, width: size.width, height: size.height), display: true)
        }
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        hiding?.cancel()
        guard !isWorking else { return }
        hiding = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.3
                panel.animator().alphaValue = 0
            }, completionHandler: { MainActor.assumeIsolated { if panel.alphaValue == 0 { panel.orderOut(nil) } } })
        }
    }

    private func make() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        return panel
    }

    private struct CardView: View {
        let title: String
        let detail: String
        let symbol: String
        let isWorking: Bool
        let artwork: URL?

        var body: some View {
            HStack(spacing: 13) {
                Group {
                    if let artwork {
                        Artwork([artwork])
                    } else {
                        ZStack {
                            Gel.velvet.fill
                            if isWorking { ProgressView().controlSize(.small).colorScheme(.dark) } else { Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white) }
                        }
                    }
                }
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    Text(detail).font(.system(size: 12.5)).foregroundStyle(Theme.quiet).lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(width: 332)
            .floatingGlass(cornerRadius: 20)
            .padding(8)
        }
    }
}
