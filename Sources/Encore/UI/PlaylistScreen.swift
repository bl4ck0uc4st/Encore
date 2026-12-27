import SwiftUI

/// Pick which items of a playlist or channel to download.
struct PlaylistScreen: View {
    let list: PlaylistInfo
    let isAudio: Bool
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var desk: MediaDesk
    @AppStorage(Pref.quality) private var quality = 1080
    @AppStorage(Pref.container) private var containerName = VideoContainer.mp4.rawValue
    @AppStorage(Pref.audioFormat) private var formatName = AudioFormat.m4a.rawValue
    @AppStorage(Pref.bitrate) private var bitrate = 320
    @AppStorage(Pref.extras) private var extras = true
    @AppStorage(Pref.skipSponsors) private var skipSponsors = false
    @LocalState private var filter = ""

    private var shown: [PlaylistEntry] {
        filter.isEmpty ? list.entries : list.entries.filter { $0.title.localizedCaseInsensitiveContains(filter) || $0.channel.localizedCaseInsensitiveContains(filter) }
    }
    private var available: [String] { list.entries.filter(\.isAvailable).map(\.id) }
    private var picked: [PlaylistEntry] { list.entries.filter { desk.chosen.contains($0.id) } }
    private var format: AudioFormat { AudioFormat(rawValue: formatName).flatMap { $0 == .ringtone ? nil : $0 } ?? .m4a }

    var body: some View {
        VStack(spacing: 0) {
            ListHead(title: list.title, line: line, artwork: [list.entries.first?.artwork], isWide: !isAudio) { FilterField(text: $filter) }
            ListCard {
                TickAll(chosen: desk.chosen.count, count: available.count) { desk.chosen = $0 ? Set(available) : [] }
                Text("Title").frame(maxWidth: .infinity, alignment: .leading)
                Text("Time")
            } rows: {
                ForEach(shown) { entry in
                    EntryRow(entry: entry, isAudio: isAudio, isOn: desk.chosen.contains(entry.id)) {
                        if desk.chosen.contains(entry.id) { desk.chosen.remove(entry.id) } else { desk.chosen.insert(entry.id) }
                    }
                }
            }
            bar
        }
    }

    private var line: String {
        var parts = [String]()
        if !list.channel.isEmpty { parts.append(list.channel) }
        parts.append(Wording.count(list.entries.count, isAudio ? "item" : "video"))
        let length = list.entries.compactMap(\.duration).reduce(0, +)
        if length > 0 { parts.append(Wording.length(length)) }
        return parts.joined(separator: ", ")
    }

    private var bar: some View {
        ActionBar(summary: "\(picked.count) of \(available.count) picked") {
            FolderButton(isMusic: isAudio)
            if isAudio {
                ChoiceMenu(options: AudioFormat.songFormats.map { ($0.rawValue, $0.label) }, selection: $formatName, label: "Format")
                if format == .mp3 { ChoiceMenu(options: AudioFormat.bitrates.map { ($0, "\($0) kbit/s") }, selection: $bitrate, label: "MP3 quality") }
            } else {
                ChoiceMenu(options: VideoQuality.usual, selection: $quality, label: "Quality")
                ChoiceMenu(options: VideoContainer.allCases.map { ($0.rawValue, $0.label) }, selection: $containerName, label: "File type")
            }
        } action: {
            Button(action: download) { Label("Download \(Wording.count(picked.count, isAudio ? "song" : "video"))", systemImage: "arrow.down.to.line") }
                .buttonStyle(MainButton())
                .disabled(picked.isEmpty)
                .keyboardShortcut(.defaultAction)
        }
    }

    private func download() {
        let folder = Pref.folder(forMusic: isAudio).appending(path: FileNaming.clean(list.title), directoryHint: .isDirectory)
        let group = GroupInfo(id: UUID(), name: list.title, artwork: list.entries.first?.artwork, isSpotify: false, count: picked.count)
        let requests = picked.enumerated().map { index, entry -> DownloadRequest in
            let work: DownloadRequest.Work
            if isAudio {
                work = .audio(AudioOptions(format: format, bitrate: bitrate, extras: extras, skipSponsors: skipSponsors))
            } else {
                var options = VideoOptions()
                options.shortSide = quality == 0 ? nil : quality
                options.container = VideoContainer(rawValue: containerName) ?? .mp4
                options.extras = extras
                options.skipSponsors = skipSponsors
                work = .video(options)
            }
            return DownloadRequest(page: entry.page, title: entry.title, subtitle: entry.channel, artwork: entry.artwork, duration: entry.duration, isYouTube: Site(of: entry.page) == .youTube,
                                   work: work, folder: folder, album: isAudio ? list.title : nil, group: group, position: index + 1, numbersFile: true)
        }
        model.download(requests)
    }
}

extension VideoQuality {
    /// The choices when nobody has looked at the video yet. The closest one below is taken.
    static let usual: [(Int, String)] = [(0, "Best there is")] + [4320, 2160, 1440, 1080, 720, 480, 360, 240, 144].map { ($0, name(for: $0)) }
}

private struct EntryRow: View {
    let entry: PlaylistEntry
    let isAudio: Bool
    let isOn: Bool
    let toggle: () -> Void

    var body: some View {
        ListRow(isOn: isOn, title: entry.title, action: toggle) {
            Artwork([entry.artwork], symbol: isAudio ? "music.note" : "movieclapper").frame(width: isAudio ? 44 : 76, height: isAudio ? 44 : 43).rounded(9)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.title).font(.app(14, .bold)).tracking(-0.2).lineLimit(1)
                Text(entry.isAvailable ? entry.channel : "Not available").font(.app(12.5)).foregroundStyle(Theme.quiet).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(entry.duration.map(Wording.clock) ?? "").font(.app(13)).monospacedDigit().foregroundStyle(Theme.quiet)
        }
        .disabled(!entry.isAvailable)
        .opacity(entry.isAvailable ? 1 : 0.5)
    }
}

// MARK: - Shared by YouTube playlists and Spotify

/// The cover, name and length of a list.
struct ListHead<End: View>: View {
    let title: String
    let line: String
    let artwork: [URL?]
    var isWide = false
    var badges: [Badge] = []
    @ViewBuilder let end: End

    init(title: String, line: String, artwork: [URL?], isWide: Bool = false, badges: [Badge] = [], @ViewBuilder end: () -> End) {
        self.title = title
        self.line = line
        self.artwork = artwork
        self.isWide = isWide
        self.badges = badges
        self.end = end()
    }

    var body: some View {
        HStack(alignment: .center, spacing: 20) {
            Artwork(artwork, symbol: "music.note.list")
                .frame(width: isWide ? 172 : 104, height: isWide ? 97 : 104)
                .rounded(16)
                .shadow(color: Color(hex: 0x3C143C, opacity: 0.12), radius: 10, y: 5)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).headline(30).lineLimit(1).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
                Text(line).foregroundStyle(Theme.quiet).lineLimit(1).padding(.top, 3)
                if !badges.isEmpty { HStack(spacing: 8) { ForEach(badges, id: \.text) { $0 } }.padding(.top, 11) }
            }
            Spacer(minLength: 12)
            end.frame(maxHeight: .infinity, alignment: .bottom)
        }
        .frame(height: 104)
        .padding(.horizontal, 32)
        .padding(.top, 4)
        .padding(.bottom, 18)
    }
}

/// A list on a white card that scrolls under its own heading.
struct ListCard<Heads: View, Rows: View>: View {
    @ViewBuilder let heads: Heads
    @ViewBuilder let rows: Rows
    /// How tall all rows are together, so a short list gets a short card.
    @LocalState private var tall: CGFloat = .infinity

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) { heads }
                .font(.app(12.5, .semibold))
                .foregroundStyle(Theme.faint)
                .lineLimit(1)
                .padding(.horizontal, 18)
                .frame(height: 42)
            Rectangle().fill(Theme.line).frame(height: 1)
            ScrollView {
                LazyVStack(spacing: 0) { rows }.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = max(58, $0) }
            }
            .scrollIndicators(.automatic)
            .frame(maxHeight: tall)
        }
        .rounded(16)
        .cardStyle(16, lifted: true)
        .padding(.horizontal, 32)
        .padding(.bottom, 20)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// One line of a list, with a tick in front. A click anywhere turns it on or off.
struct ListRow<Content: View>: View {
    let isOn: Bool
    let title: String
    let action: () -> Void
    @ViewBuilder let content: Content
    @LocalState private var hovering = false

    var body: some View {
        HStack(spacing: 14) {
            Button(action: action) { Tick(isOn: isOn).contentShape(Rectangle().inset(by: -8)) }
                .buttonStyle(.plain)
                .accessibilityLabel(title)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            content
        }
        .padding(.horizontal, 18)
        .frame(height: 58)
        .background(hovering ? Theme.hover : .clear)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
        .onHover { hovering = $0 }
    }
}

struct TickAll: View {
    let chosen: Int
    let count: Int
    let set: (Bool) -> Void

    var body: some View {
        let all = count > 0 && chosen >= count
        Button { set(!all) } label: { Tick(isOn: all).contentShape(Rectangle().inset(by: -8)) }
            .buttonStyle(.plain)
            .help(all ? "Pick none" : "Pick all")
            .accessibilityLabel(all ? "Pick none" : "Pick all")
    }
}

struct FilterField: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.faint)
            TextField("Find", text: $text).textFieldStyle(.plain).font(.app(13)).frame(width: 130)
        }
        .padding(.horizontal, 11)
        .frame(height: 34)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.line))
    }
}
