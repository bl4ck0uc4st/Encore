import AppKit
import SwiftUI

/// Copy a link anywhere, press the shortcut, and it downloads with your usual choices. A small
/// card in the corner says what's happening.
@MainActor
final class QuickDownload {
    static let shared = QuickDownload()
    private let card = QuickCard()

    func start(_ text: String, model: AppModel) {
        guard let link = LinkParser.all(in: text, forDownload: true).first else {
            card.show(title: "No link copied", detail: "Copy a link from YouTube, Instagram or Spotify, then press \(GlobalShortcut.label).", symbol: "link", isWorking: false)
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
        if link.isSpotify {
            let collection = try await SpotifyClient().collection(link)
            let items = UsualChoice.requests(for: collection)
            let format = AudioFormat(rawValue: UserDefaults.standard.string(forKey: Pref.songFormat) ?? "") ?? .m4a
            return Plan(items: items, title: collection.name,
                        detail: collection.kind == .track ? "Downloading \(format.label)" : "Downloading \(Wording.count(items.count, "song"))",
                        artwork: collection.artwork)
        }

        let media: MediaInfo
        let reader = Reader(tools: try await model.tools.ready(), settings: Pref.engineSettings())
        let result = try await reader.readForDownload(link)
        guard !link.isInstagram || reader.settings.instagramCookies == Pref.engineSettings().instagramCookies else {
            throw Problem(.signInChanged, site: .instagram)
        }
        switch result {
        case .media(let info): media = info
        case .playlist(let post) where link.isInstagram:
            let items = UsualChoice.requests(for: post, asAudio: false)
            return Plan(items: items, title: post.title, detail: "Downloading \(Wording.count(items.count, "video"))", artwork: post.entries.first?.artwork)
        case .playlist: throw Problem(.unsupported, details: "Open playlists in Encore's window to pick videos.")
        }
        let request = UsualChoice.request(for: media, asAudio: UsualChoice.wantsAudio(link))
        let detail: String
        if case .audio(let options) = request.work {
            detail = "Downloading \(options.format.label)"
        } else {
            detail = "Downloading \(media.quality(upTo: UserDefaults.standard.integer(forKey: Pref.quality))?.name ?? "video")"
        }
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
                            Theme.main
                            if isWorking { ProgressView().controlSize(.small) } else { Image(systemName: symbol).font(.system(size: 17, weight: .bold)).foregroundStyle(Theme.onMain) }
                        }
                    }
                }
                .frame(width: 48, height: 48)
                .rounded(11)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.app(14.5, .bold)).tracking(-0.2).lineLimit(1)
                    Text(detail).font(.app(13)).foregroundStyle(Theme.quiet).lineLimit(2)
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
