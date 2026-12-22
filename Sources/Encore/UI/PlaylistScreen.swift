import SwiftUI

/// Pick which items of a playlist or channel to download.
struct PlaylistScreen: View {
    let list: PlaylistInfo
    let isAudio: Bool
    let gel: Gel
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
    private var picked: [PlaylistEntry] { list.entries.filter { desk.chosen.contains($0.id) } }
    private var format: AudioFormat { AudioFormat(rawValue: formatName).flatMap { $0 == .ringtone ? nil : $0 } ?? .m4a }

    var body: some View {
        VStack(spacing: 0) {
            ListStage(gel: gel, title: list.title, line: line, artwork: [list.entries.first?.artwork], isWide: !isAudio, text: $desk.text,
                      submit: { model.open(text: $0) })
            ListToolbar(count: list.entries.filter(\.isAvailable).count, chosen: desk.chosen.count, filter: $filter,
                        all: { desk.chosen = Set(list.entries.filter(\.isAvailable).map(\.id)) }, none: { desk.chosen = [] })
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { _, entry in
                        EntryRow(entry: entry, gel: gel, isOn: Binding(get: { desk.chosen.contains(entry.id) },
                                                                       set: { if $0 { desk.chosen.insert(entry.id) } else { desk.chosen.remove(entry.id) } }))
                    }
                }
                .padding(.horizontal, 26)
                .padding(.bottom, 12)
            }
            bar
        }
        .ignoresSafeArea(edges: .top)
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
        ActionBar {
            if isAudio {
                Picker("Format", selection: $formatName) {
                    ForEach(AudioFormat.songFormats) { Text($0.label).tag($0.rawValue) }
                }
                .fixedSize()
                if format == .mp3 { BitratePicker(bitrate: $bitrate) }
            } else {
                Picker("Quality", selection: $quality) {
                    Text("Best there is").tag(0)
                    ForEach([4320, 2160, 1440, 1080, 720, 480, 360, 240, 144], id: \.self) { Text(VideoQuality.name(for: $0)).tag($0) }
                }
                .fixedSize()
                Picker("File type", selection: $containerName) {
                    ForEach(VideoContainer.allCases) { Text($0.label).tag($0.rawValue) }
                }
                .fixedSize()
            }
            FolderButton(isMusic: isAudio)
        } action: {
            Button("Download \(Wording.count(picked.count, isAudio ? "song" : "video"))", action: download)
                .buttonStyle(FilledButton(gel: gel, large: true))
                .frame(width: 230)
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
            return DownloadRequest(page: entry.page, title: entry.title, subtitle: entry.channel, artwork: entry.artwork, duration: entry.duration,
                                   work: work, folder: folder, album: isAudio ? list.title : nil, group: group, position: index + 1, numbersFile: true)
        }
        model.download(requests)
    }
}

private struct EntryRow: View {
    let entry: PlaylistEntry
    let gel: Gel
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: 12) {
                Artwork([entry.artwork])
                    .frame(width: 64, height: 36)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.title).font(.system(size: 13.5, weight: .medium)).lineLimit(1)
                    Text(entry.isAvailable ? entry.channel : "Not available").font(.system(size: 12)).foregroundStyle(Theme.quiet).lineLimit(1)
                }
                Spacer(minLength: 8)
                if let duration = entry.duration {
                    Text(Wording.clock(duration)).font(.system(size: 12.5)).monospacedDigit().foregroundStyle(Theme.quiet)
                }
            }
            .frame(height: 50)
            .contentShape(Rectangle())
        }
        .toggleStyle(.checkbox)
        .disabled(!entry.isAvailable)
        .opacity(entry.isAvailable ? 1 : 0.5)
    }
}

// MARK: - Shared by YouTube playlists and Spotify

/// A shorter stage for lists.
struct ListStage: View {
    let gel: Gel
    let title: String
    let line: String
    let artwork: [URL?]
    var isWide = false
    @Binding var text: String
    let submit: (String) -> Void
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            LinkField(text: $text, prompt: "Paste another link", submit: submit, paste: model.openClipboard)
                .frame(maxWidth: 620)
                .padding(.top, 14)
                .padding(.horizontal, 24)
            HStack(spacing: isWide ? 52 : 84) {
                Artwork(artwork, symbol: "music.note.list")
                    .frame(width: cover.width, height: cover.height)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .shadow(color: gel.dim.opacity(0.7), radius: 18, y: 10)
                VStack(alignment: .leading, spacing: 8) {
                    Text(title)
                        .font(Theme.poster(isWide ? 44 : 54))
                        .lineLimit(2)
                        .minimumScaleFactor(0.5)
                        .accessibilityAddTraits(.isHeader)
                    Text(line).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.cream).lineLimit(1)
                }
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.4), radius: 5)
                Spacer(minLength: 0)
            }
            .padding(.leading, inset)
            .padding(.trailing, 32)
            .frame(maxHeight: .infinity)
        }
        .frame(height: 256)
        .background {
            GeometryReader { space in
                StageBackdrop(gel: gel, spot: Spot(center: UnitPoint(x: (inset + cover.width / 2) / max(1, space.size.width), y: 155.0 / 256), radius: isWide ? 154 : 136))
            }
            .continuesUnderSidebar()
        }
        .clipped()
    }

    private var cover: CGSize { isWide ? CGSize(width: 250, height: 141) : CGSize(width: 150, height: 150) }
    private var inset: CGFloat { isWide ? 64 : 96 }
}

struct ListToolbar: View {
    let count: Int
    let chosen: Int
    var note = ""
    @Binding var filter: String
    let all: () -> Void
    let none: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Text("\(chosen) of \(count) picked").font(.system(size: 13, weight: .semibold)).monospacedDigit()
            Button("All", action: all).buttonStyle(QuietButton())
            Button("None", action: none).buttonStyle(QuietButton())
            Spacer()
            if !note.isEmpty { Text(note).font(.system(size: 12.5)).monospacedDigit().foregroundStyle(Theme.quiet).lineLimit(1) }
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.quiet)
                TextField("Find", text: $filter).textFieldStyle(.plain).frame(width: 140)
            }
            .font(.system(size: 13))
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(Capsule().fill(Color.primary.opacity(0.07)))
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 12)
    }
}

/// The strip at the bottom of a list: format choices on the left, the button on the right.
struct ActionBar<Choices: View, Action: View>: View {
    @ViewBuilder let choices: Choices
    @ViewBuilder let action: Action

    var body: some View {
        HStack(spacing: 14) {
            choices
            Spacer(minLength: 8)
            action
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 14)
        .background(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
    }
}

struct BitratePicker: View {
    @Binding var bitrate: Int

    var body: some View {
        Picker("Bitrate", selection: $bitrate) {
            ForEach(AudioFormat.bitrates, id: \.self) { Text("\($0) kbit/s").tag($0) }
        }
        .labelsHidden()
        .fixedSize()
    }
}
