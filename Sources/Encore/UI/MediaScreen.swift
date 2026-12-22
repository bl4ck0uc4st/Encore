import SwiftUI

/// Video and Audio share this screen: the stage on top, the choices below.
struct MediaScreen: View {
    let isAudio: Bool
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var desk: MediaDesk

    private var gel: Gel { isAudio ? .peacock : .velvet }

    var body: some View {
        switch desk.state {
        case .empty:
            empty(nil)
        case .failed(let problem):
            empty(problem)
        case .reading(let preview):
            ReadingStage(gel: gel, preview: preview, isAudio: isAudio, text: $desk.text)
        case .ready(let media):
            GeometryReader { space in
                VStack(spacing: 0) {
                    MediaStage(gel: gel, media: media, isAudio: isAudio, text: $desk.text)
                        .frame(height: min(396, max(300, space.size.height * 0.48)))
                    if isAudio {
                        AudioOptionsPanel(media: media)
                    } else {
                        VideoOptionsPanel(media: media)
                    }
                }
            }
            .ignoresSafeArea(edges: .top)
        case .list(let list):
            PlaylistScreen(list: list, isAudio: isAudio, gel: gel)
        }
    }

    private func empty(_ problem: Problem?) -> some View {
        EmptyStage(gel: gel,
                   title: "Paste a link",
                   prompt: isAudio ? "YouTube video, song or playlist" : "YouTube video or playlist",
                   hint: "Drop a link anywhere in this window, or press Command V.",
                   text: $desk.text,
                   problem: problem,
                   submit: { model.open(text: $0) },
                   retry: desk.retry)
    }
}

/// The spotlight looks for the act while yt-dlp reads the page.
private struct ReadingStage: View {
    let gel: Gel
    let preview: MediaDesk.Preview
    let isAudio: Bool
    @Binding var text: String
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var desk: MediaDesk

    var body: some View {
        VStack(spacing: 0) {
            LinkField(text: $text, prompt: "Paste another link", isBusy: true, submit: { model.open(text: $0) }, paste: model.openClipboard)
                .frame(maxWidth: 620)
                .padding(.top, 14)
                .padding(.horizontal, 24)
            Spacer()
            VStack(spacing: 18) {
                if let artwork = preview.artwork {
                    Artwork([artwork])
                        .frame(width: 300, height: isAudio ? 300 : 169)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .shadow(color: .black.opacity(0.5), radius: 22, y: 12)
                }
                if let title = preview.title {
                    Text(title)
                        .font(Theme.poster(30))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .frame(maxWidth: 560)
                }
                Text(preview.isSlow ? "Still reading. YouTube can be slow." : "Reading the link")
                    .font(.system(size: 14, weight: .medium))
                Button("Cancel") { desk.reset() }.buttonStyle(StageButton())
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.35), radius: 6)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { StageBackdrop(gel: gel, spot: Spot(radius: 210, isSearching: true)).continuesUnderSidebar().ignoresSafeArea(edges: .vertical) }
        .ignoresSafeArea(edges: .top)
        .accessibilityElement(children: .contain)
    }
}

/// The act in its spotlight: artwork, title and channel.
struct MediaStage: View {
    let gel: Gel
    let media: MediaInfo
    let isAudio: Bool
    @Binding var text: String
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var desk: MediaDesk

    private var artworks: [URL?] {
        guard media.isYouTube, LinkParser.isVideoID(media.id) else { return [media.artwork] }
        return [YouTubeArtwork.large(media.id), media.artwork, YouTubeArtwork.standard(media.id)]
    }

    var body: some View {
        VStack(spacing: 0) {
            LinkField(text: $text, prompt: "Paste another link", submit: { model.open(text: $0) }, paste: model.openClipboard)
                .frame(maxWidth: 620)
                .padding(.top, 14)
                .padding(.horizontal, 24)
            GeometryReader { space in
                let height = min(space.size.height - 44, 250)
                HStack(spacing: isAudio ? 92 : 44) {
                    Artwork(artworks, symbol: isAudio ? "waveform" : "play.rectangle")
                        .frame(width: isAudio ? height : height * 16 / 9, height: height)
                        .overlay(alignment: .bottomTrailing) {
                            if let duration = media.duration { TimeTag(seconds: duration).padding(9) }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .shadow(color: gel.dim.opacity(0.7), radius: 24, y: 16)
                    VStack(alignment: .leading, spacing: 12) {
                        Text(isAudio ? (media.song ?? media.title) : media.title)
                            .font(Theme.poster(44))
                            .lineLimit(3)
                            .minimumScaleFactor(0.5)
                            .accessibilityAddTraits(.isHeader)
                        Text(isAudio ? (media.artist ?? media.channel) : media.channel)
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(Theme.cream)
                            .lineLimit(1)
                        if let list = desk.surroundingList {
                            Button("Get the whole playlist") { desk.open(list) }.buttonStyle(StageButton())
                        }
                    }
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.4), radius: 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.leading, inset)
                .padding(.trailing, 32)
                .frame(width: space.size.width, height: space.size.height, alignment: .center)
            }
        }
        .background {
            GeometryReader { space in
                // The light stays on the artwork, so the title never has to compete with it.
                let field = 54.0
                let height = min(space.size.height - field - 44, 250)
                let width = isAudio ? height : height * 16 / 9
                StageBackdrop(gel: gel, spot: Spot(center: UnitPoint(x: (inset + width / 2) / max(1, space.size.width),
                                                                     y: (field + (space.size.height - field) / 2) / max(1, space.size.height)),
                                                   radius: isAudio ? height * 0.82 : width * 0.54))
            }
            .continuesUnderSidebar()
        }
        .clipped()
    }

    private var inset: CGFloat { isAudio ? 96 : 56 }
}

struct TimeTag: View {
    let seconds: Double

    var body: some View {
        Text(Wording.clock(seconds))
            .font(.system(size: 12, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.black.opacity(0.78)))
    }
}
