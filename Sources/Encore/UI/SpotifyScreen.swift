import SwiftUI

/// Songs from a Spotify link, each with the YouTube Music song it was matched to.
struct SpotifyScreen: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var desk: SpotifyDesk

    private let gel = Gel.fern

    var body: some View {
        switch desk.state {
        case .empty: empty(nil)
        case .failed(let problem): empty(problem)
        case .reading: reading
        case .ready(let collection): SpotifyList(collection: collection)
        }
    }

    private func empty(_ problem: Problem?) -> some View {
        EmptyStage(gel: gel,
                   title: "Paste a playlist",
                   prompt: "Spotify playlist, album or song",
                   hint: "Encore finds each song on YouTube Music and adds the title, artist, album and cover.",
                   text: $desk.text,
                   problem: problem,
                   submit: { model.open(text: $0) },
                   retry: desk.retry)
    }

    private var reading: some View {
        VStack(spacing: 18) {
            Spacer()
            Text("Reading the songs").font(Theme.poster(34))
            Button("Cancel") { desk.reset() }.buttonStyle(StageButton())
            Spacer()
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.35), radius: 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { StageBackdrop(gel: gel, spot: Spot(radius: 210, isSearching: true)).continuesUnderSidebar().ignoresSafeArea(edges: .vertical) }
        .ignoresSafeArea(edges: .top)
    }
}

private struct SpotifyList: View {
    let collection: SpotifyCollection
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var desk: SpotifyDesk
    @AppStorage(Pref.songFormat) private var formatName = AudioFormat.m4a.rawValue
    @AppStorage(Pref.bitrate) private var bitrate = 320
    @AppStorage(Pref.playlistFile) private var writesPlaylist = true
    @LocalState private var filter = ""
    @LocalState private var inspected: SpotifyTrack? = nil

    private let gel = Gel.fern
    private var format: AudioFormat { AudioFormat(rawValue: formatName) ?? .m4a }

    private var shown: [SpotifyTrack] {
        filter.isEmpty ? collection.tracks
            : collection.tracks.filter { $0.title.localizedCaseInsensitiveContains(filter) || $0.artistLine.localizedCaseInsensitiveContains(filter) }
    }

    /// Ticked songs, minus the ones nothing was found for.
    private var ready: [SpotifyTrack] {
        desk.chosenTracks.filter { desk.matches[$0.id] != .missing }
    }

    var body: some View {
        VStack(spacing: 0) {
            ListStage(gel: gel, title: collection.name, line: line, artwork: [collection.artwork], text: $desk.text, submit: { model.open(text: $0) })
            if collection.mayBeCut { cutNotice }
            ListToolbar(count: collection.tracks.count, chosen: desk.chosen.count, note: matchNote, filter: $filter,
                        all: { desk.chosen = Set(collection.tracks.map(\.id)) }, none: { desk.chosen = [] })
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(shown) { track in
                        TrackRow(track: track, fallback: collection.kind == .album ? collection.artwork : nil,
                                 match: desk.matches[track.id],
                                 isOn: Binding(get: { desk.chosen.contains(track.id) },
                                               set: { if $0 { desk.chosen.insert(track.id) } else { desk.chosen.remove(track.id) } }),
                                 inspect: { inspected = track }, retry: { desk.search(again: track) })
                    }
                }
                .padding(.horizontal, 26)
                .padding(.bottom, 12)
            }
            bar
        }
        .ignoresSafeArea(edges: .top)
        .sheet(item: $inspected) { track in MatchSheet(track: track).environmentObject(desk) }
    }

    private var line: String {
        var parts = [String]()
        switch collection.kind {
        case .playlist: if !collection.owner.isEmpty, collection.name != "Pasted songs" { parts.append("Playlist by \(collection.owner)") }
        case .album: parts.append("Album by \(collection.owner)")
        case .artist: parts.append("Top songs")
        case .track: parts.append(collection.owner)
        }
        if collection.kind != .track { parts.append(Wording.count(collection.tracks.count, "song")) }
        parts.append(Wording.length(collection.length))
        return parts.joined(separator: ", ")
    }

    /// "21 matched, 2 to check, 1 not found"
    private var matchNote: String {
        var found = 0, unsure = 0, missing = 0, looking = 0
        for track in collection.tracks {
            switch desk.matches[track.id] {
            case .found: found += 1
            case .unsure: unsure += 1
            case .missing, .failed: missing += 1
            default: looking += 1
            }
        }
        if looking > 0 { return "Matching, \(collection.tracks.count - looking) of \(collection.tracks.count)" }
        var parts = ["\(found) matched"]
        if unsure > 0 { parts.append("\(unsure) to check") }
        if missing > 0 { parts.append("\(missing) not found") }
        return parts.joined(separator: ", ")
    }

    private var cutNotice: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle.fill").foregroundStyle(Theme.warning)
            Text("Spotify only shows the first 100 songs of a playlist here. For a longer one, select all songs in the Spotify app, press Command C, and paste them into Encore.")
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .font(.system(size: 12.5))
        .padding(.horizontal, 26)
        .padding(.vertical, 10)
        .background(Theme.sunken)
    }

    private var bar: some View {
        ActionBar {
            Picker("Format", selection: $formatName) {
                ForEach(AudioFormat.songFormats) { Text($0.label).tag($0.rawValue) }
            }
            .fixedSize()
            if format == .mp3 { BitratePicker(bitrate: $bitrate) }
            if collection.kind == .playlist {
                Toggle("Playlist file", isOn: $writesPlaylist).toggleStyle(.checkbox)
                    .help("Also saves an .m3u8 file, so other players keep the order.")
            }
            FolderButton(isMusic: true)
        } action: {
            Button("Download \(Wording.count(ready.count, "song"))", action: download)
                .buttonStyle(FilledButton(gel: gel, large: true))
                .frame(width: 230)
                .disabled(ready.isEmpty)
                .keyboardShortcut(.defaultAction)
        }
    }

    private func download() {
        let base = Pref.folder(forMusic: true)
        let single = collection.kind == .track
        let folder = single ? base : base.appending(path: FileNaming.clean(collection.name), directoryHint: .isDirectory)
        let songs = ready
        let group = single ? nil : GroupInfo(id: UUID(), name: collection.name, artwork: collection.artwork, isSpotify: true, count: songs.count,
                                             writesPlaylist: writesPlaylist && collection.kind == .playlist)
        model.download(songs.enumerated().map { index, track in
            DownloadRequest(page: track.page, title: track.title, subtitle: track.artistLine,
                            artwork: track.artwork ?? desk.matches[track.id]?.song?.candidate.artwork, duration: track.duration,
                            work: .song(track, desk.matches[track.id]?.song, format, bitrate: bitrate), folder: folder, album: track.album,
                            group: group, position: index + 1, numbersFile: collection.kind == .album)
        })
    }
}

private struct TrackRow: View {
    let track: SpotifyTrack
    let fallback: URL?
    let match: SpotifyDesk.Match?
    @Binding var isOn: Bool
    let inspect: () -> Void
    let retry: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Toggle(isOn: $isOn) { EmptyView() }
                .toggleStyle(.checkbox)
                .labelsHidden()
                .accessibilityLabel(track.title)
            Artwork([track.artwork, match?.song?.candidate.artwork, fallback], symbol: "music.note")
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(track.title).font(.system(size: 13.5, weight: .medium)).lineLimit(1)
                    if track.isExplicit {
                        Text("E").font(.system(size: 9, weight: .bold)).padding(.horizontal, 4).padding(.vertical, 1)
                            .background(RoundedRectangle(cornerRadius: 3).fill(Color.primary.opacity(0.14))).accessibilityLabel("Explicit")
                    }
                }
                Text(track.artistLine).font(.system(size: 12)).foregroundStyle(Theme.quiet).lineLimit(1)
            }
            Spacer(minLength: 8)
            status
            Text(Wording.clock(track.duration)).font(.system(size: 12.5)).monospacedDigit().foregroundStyle(Theme.quiet).frame(width: 46, alignment: .trailing)
        }
        .frame(height: 52)
        .contentShape(Rectangle())
        .onTapGesture { isOn.toggle() }
    }

    @ViewBuilder
    private var status: some View {
        switch match {
        case .searching:
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text("Looking").font(.system(size: 12.5)).foregroundStyle(Theme.quiet)
            }
        case .found(let song):
            Button(action: inspect) {
                Label("Matched", systemImage: "checkmark").font(.system(size: 12.5, weight: .medium)).foregroundStyle(Gel.fern.accent)
            }
            .buttonStyle(.plain)
            .help("\(song.candidate.title), \(song.candidate.channel)")
        case .unsure:
            Button(action: inspect) { Label("Check match", systemImage: "questionmark.circle").foregroundStyle(Theme.warning) }.buttonStyle(QuietButton())
        case .missing:
            HStack(spacing: 8) {
                Text("Not found").font(.system(size: 12.5)).foregroundStyle(Theme.quiet)
                Button("Paste link", action: inspect).buttonStyle(QuietButton())
            }
        case .failed:
            Button("Look again", action: retry).buttonStyle(QuietButton())
        case nil:
            EmptyView()
        }
    }
}

/// Shows the YouTube options for one song, best first, and takes a pasted link.
private struct MatchSheet: View {
    let track: SpotifyTrack
    @EnvironmentObject private var desk: SpotifyDesk
    @Environment(\.dismiss) private var dismiss
    @LocalState private var options: [SongMatch]? = nil
    @LocalState private var link = ""
    @LocalState private var linkIsWrong = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Pick the right song").font(Theme.poster(26))
            Text("\(track.title) by \(track.artistLine), \(Wording.clock(track.duration))").font(.system(size: 13.5)).foregroundStyle(Theme.quiet)
            if let options {
                if options.isEmpty {
                    Text("Nothing came up on YouTube Music.").frame(maxWidth: .infinity, minHeight: 120)
                } else {
                    ScrollView {
                        VStack(spacing: 2) { ForEach(options, id: \.candidate.id) { row($0) } }
                    }
                    .frame(height: 290)
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 290)
            }
            HStack(spacing: 8) {
                TextField("Or paste a YouTube link for this song", text: $link).textFieldStyle(.roundedBorder).onSubmit(useLink)
                Button("Use link", action: useLink).buttonStyle(QuietButton()).disabled(link.isEmpty)
            }
            if linkIsWrong { Text("That isn't a YouTube video link.").font(.system(size: 12.5)).foregroundStyle(Theme.warning) }
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(22)
        .frame(width: 560)
        .task { options = await desk.options(for: track) }
    }

    private func row(_ option: SongMatch) -> some View {
        let isCurrent = desk.matches[track.id]?.song?.candidate.id == option.candidate.id
        return HStack(spacing: 12) {
            Artwork([option.candidate.artwork, YouTubeArtwork.standard(option.candidate.id)], symbol: "music.note")
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(option.candidate.title).font(.system(size: 13.5, weight: .medium)).lineLimit(1)
                Text([option.candidate.channel, option.candidate.album].compactMap { $0 }.joined(separator: ", "))
                    .font(.system(size: 12)).foregroundStyle(Theme.quiet).lineLimit(1)
            }
            Spacer(minLength: 8)
            if let duration = option.candidate.duration {
                Text(Wording.clock(duration)).font(.system(size: 12.5)).monospacedDigit().foregroundStyle(Theme.quiet)
            }
            SwiftUI.Link(destination: option.candidate.page) { Image(systemName: "play.circle") }.help("Listen on YouTube").accessibilityLabel("Listen on YouTube")
            Button(isCurrent ? "Chosen" : "Choose") {
                desk.choose(option.candidate, for: track)
                dismiss()
            }
            .buttonStyle(QuietButton())
            .disabled(isCurrent && desk.matches[track.id] == .found(option))
        }
        .padding(.horizontal, 10)
        .frame(height: 56)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(isCurrent ? AnyShapeStyle(Gel.fern.wash) : AnyShapeStyle(.clear)))
    }

    private func useLink() {
        if desk.use(link, for: track) { dismiss() } else { linkIsWrong = true }
    }
}
