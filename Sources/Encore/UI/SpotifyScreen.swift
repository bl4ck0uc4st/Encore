import SwiftUI

/// Songs from a Spotify link, each with the YouTube Music song it was matched to.
struct SpotifyScreen: View {
    @EnvironmentObject private var desk: SpotifyDesk

    var body: some View {
        switch desk.state {
        case .empty: start(nil)
        case .failed(let problem): start(problem)
        case .reading: reading
        case .ready(let collection): SpotifyList(collection: collection)
        }
    }

    private func start(_ problem: Problem?) -> some View {
        DropZone(sketch: .list, title: "Paste a Spotify playlist", hint: "Albums and single songs work too. Encore finds each song on YouTube Music and adds the title, artist, album and cover.",
                 problem: problem, retry: desk.retry)
    }

    private var reading: some View {
        VStack(spacing: 0) {
            HStack(spacing: 20) {
                Placeholder(radius: 16).frame(width: 104, height: 104)
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("Reading the songs").headline(24)
                    }
                    Button("Cancel") { desk.reset() }.buttonStyle(LineButton(isSmall: true))
                }
                Spacer()
            }
            .padding(.horizontal, 32)
            .padding(.top, 4)
            .padding(.bottom, 18)
            ListCard {
                Text("Song")
                Spacer()
            } rows: {
                ForEach(0..<9, id: \.self) { row in
                    HStack(spacing: 14) {
                        Placeholder(radius: 9).frame(width: 42, height: 42)
                        Placeholder().frame(width: 140 + CGFloat((row * 47) % 110), height: 16)
                        Spacer()
                        Placeholder().frame(width: 70, height: 16)
                    }
                    .padding(.horizontal, 18)
                    .frame(height: 58)
                }
            }
        }
    }
}

private struct SpotifyList: View {
    let collection: SpotifyCollection
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var desk: SpotifyDesk
    @AppStorage(Pref.songFormat) private var formatName = AudioFormat.m4a.rawValue
    @AppStorage(Pref.bitrate) private var bitrate = 320
    @AppStorage(Pref.playlistFile) private var writesPlaylist = true
    @AppStorage(Pref.addToMusic) private var addToMusic = false
    @LocalState private var filter = ""
    @LocalState private var onlyUnsure = false
    @LocalState private var inspected: SpotifyTrack? = nil

    private var format: AudioFormat { AudioFormat(rawValue: formatName) ?? .m4a }

    private var shown: [SpotifyTrack] {
        collection.tracks.filter { track in
            (!onlyUnsure || needsLook(track))
                && (filter.isEmpty || track.title.localizedCaseInsensitiveContains(filter) || track.artistLine.localizedCaseInsensitiveContains(filter))
        }
    }

    private func needsLook(_ track: SpotifyTrack) -> Bool {
        switch desk.matches[track.id] {
        case .unsure, .missing, .failed: return true
        default: return false
        }
    }

    /// Ticked songs, minus the ones nothing was found for.
    private var ready: [SpotifyTrack] {
        desk.chosenTracks.filter { desk.matches[$0.id] != .missing }
    }

    var body: some View {
        VStack(spacing: 0) {
            ListHead(title: collection.name, line: line, artwork: [collection.artwork], badges: badges) {
                HStack(spacing: 10) {
                    if collection.tracks.contains(where: needsLook) || onlyUnsure {
                        Segments([(false, "All songs"), (true, "To check")], selection: $onlyUnsure, label: "Which songs").frame(width: 190)
                    }
                    FilterField(text: $filter)
                }
            }
            if collection.mayBeCut { cutNotice }
            ListCard {
                TickAll(chosen: desk.chosen.count, count: collection.tracks.count) { desk.chosen = $0 ? Set(collection.tracks.map(\.id)) : [] }
                Text("Song").padding(.leading, 58).frame(maxWidth: .infinity, alignment: .leading)
                Text("Artist").frame(maxWidth: 230, alignment: .leading)
                Text("On YouTube Music").frame(width: 138, alignment: .leading)
                Text("Time").frame(width: 44, alignment: .trailing)
            } rows: {
                ForEach(shown) { track in
                    TrackRow(track: track, fallback: collection.kind == .album ? collection.artwork : nil, match: desk.matches[track.id], isOn: desk.chosen.contains(track.id),
                             toggle: { if desk.chosen.contains(track.id) { desk.chosen.remove(track.id) } else { desk.chosen.insert(track.id) } },
                             inspect: { inspected = track }, retry: { desk.search(again: track) })
                }
            }
            bar
        }
        .sheet(item: $inspected) { track in MatchSheet(track: track).quitsAnytime().environmentObject(desk) }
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

    /// "21 matched", "2 to check", "1 not found"
    private var badges: [Badge] {
        var found = 0, unsure = 0, missing = 0, looking = 0
        for track in collection.tracks {
            switch desk.matches[track.id] {
            case .found: found += 1
            case .unsure: unsure += 1
            case .missing, .failed: missing += 1
            default: looking += 1
            }
        }
        if looking > 0 { return [Badge(text: "Matching, \(collection.tracks.count - looking) of \(collection.tracks.count)", tint: .violet)] }
        var list = [Badge(text: "\(found) matched", tint: .green)]
        if unsure > 0 { list.append(Badge(text: "\(unsure) to check", tint: .amber)) }
        if missing > 0 { list.append(Badge(text: "\(missing) not found", tint: .rose)) }
        return list
    }

    private var cutNotice: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "info.circle.fill").foregroundStyle(Theme.warning)
            Text("Spotify only shows the first 100 songs of a playlist here. For a longer one, select all songs in the Spotify app, press Command C, and paste them into Encore.")
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .font(.app(13))
        .padding(13)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Tint.amber.wash))
        .padding(.horizontal, 32)
        .padding(.bottom, 14)
    }

    private var bar: some View {
        ActionBar {
            FolderButton(isMusic: true)
            ChoiceMenu(options: AudioFormat.songFormats.map { ($0.rawValue, $0.label) }, selection: $formatName, label: "Format")
            if format == .mp3 { ChoiceMenu(options: AudioFormat.bitrates.map { ($0, "\($0) kbit/s") }, selection: $bitrate, label: "MP3 quality") }
            ChoiceChip(title: "Add to Apple Music", symbol: "music.note", isOn: $addToMusic).help("Finished songs go straight into Apple Music. A playlist arrives as a playlist.")
            if collection.kind == .playlist {
                ChoiceChip(title: "Playlist file", symbol: "doc.text", isOn: $writesPlaylist).help("Also saves an .m3u8 file, so other players keep the order.")
            }
        } action: {
            Button(action: download) { Label("Download \(Wording.count(ready.count, "song"))", systemImage: "arrow.down.to.line") }
                .buttonStyle(MainButton())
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
    let isOn: Bool
    let toggle: () -> Void
    let inspect: () -> Void
    let retry: () -> Void

    var body: some View {
        ListRow(isOn: isOn, title: track.title, action: toggle) {
            Artwork([track.artwork, match?.song?.candidate.artwork, fallback], symbol: "music.note").frame(width: 44, height: 44).rounded(9)
            HStack(spacing: 7) {
                Text(track.title).font(.app(14, .bold)).tracking(-0.2).lineLimit(1)
                if track.isExplicit {
                    Text("E").font(.app(9.5, .bold)).foregroundStyle(Theme.quiet).frame(width: 15, height: 15)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Theme.sunken)).accessibilityLabel("Explicit")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(track.artistLine).foregroundStyle(Theme.quiet).lineLimit(1).frame(maxWidth: 230, alignment: .leading)
            status.frame(width: 138, alignment: .leading)
            Text(Wording.clock(track.duration)).font(.app(13)).monospacedDigit().foregroundStyle(Theme.quiet).frame(width: 44, alignment: .trailing)
        }
    }

    @ViewBuilder
    private var status: some View {
        switch match {
        case .searching:
            HStack(spacing: 7) {
                ProgressView().controlSize(.mini)
                Text("Looking").font(.app(13)).foregroundStyle(Theme.quiet)
            }
        case .found(let song):
            Button(action: inspect) { Label("Matched", systemImage: "checkmark").labelStyle(TightLabel()).font(.app(13, .semibold)).foregroundStyle(Tint.green.ink) }
                .buttonStyle(.plain)
                .help("\(song.candidate.title), \(song.candidate.channel)")
        case .unsure: tinted("Check match", "questionmark.circle", .amber, inspect)
        case .missing: tinted("Paste a link", "link", .rose, inspect).help("Nothing came up on YouTube Music")
        case .failed: tinted("Look again", "arrow.clockwise", .amber, retry)
        case nil: EmptyView()
        }
    }

    private func tinted(_ title: String, _ symbol: String, _ tint: Tint, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .labelStyle(TightLabel())
                .font(.app(12.5, .bold))
                .foregroundStyle(tint.ink)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(tint.wash))
        }
        .buttonStyle(.plain)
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
            Text("Pick the right song").headline(24)
            Text("\(track.title) by \(track.artistLine), \(Wording.clock(track.duration))").font(.app(13.5)).foregroundStyle(Theme.quiet)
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
                Button("Use link", action: useLink).buttonStyle(LineButton(isSmall: true)).disabled(link.isEmpty)
            }
            if linkIsWrong { Text("That isn't a YouTube video link.").font(.app(13)).foregroundStyle(Theme.warning) }
            HStack {
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(MainButton()).keyboardShortcut(.cancelAction)
            }
        }
        .padding(24)
        .frame(width: 580)
        .background(Theme.card)
        .foregroundStyle(Theme.text)
        .font(.app(14))
        .task { options = await desk.options(for: track) }
    }

    private func row(_ option: SongMatch) -> some View {
        let isCurrent = desk.matches[track.id]?.song?.candidate.id == option.candidate.id
        return HStack(spacing: 12) {
            Artwork([option.candidate.artwork, YouTubeArtwork.standard(option.candidate.id)], symbol: "music.note")
                .frame(width: 44, height: 44)
                .rounded(9)
            VStack(alignment: .leading, spacing: 2) {
                Text(option.candidate.title).font(.app(14, .bold)).lineLimit(1)
                Text([option.candidate.channel, option.candidate.album].compactMap { $0 }.joined(separator: ", "))
                    .font(.app(12.5)).foregroundStyle(Theme.quiet).lineLimit(1)
            }
            Spacer(minLength: 8)
            if let duration = option.candidate.duration {
                Text(Wording.clock(duration)).font(.app(13)).monospacedDigit().foregroundStyle(Theme.quiet)
            }
            SwiftUI.Link(destination: option.candidate.page) { Image(systemName: "play.circle") }.help("Listen on YouTube").accessibilityLabel("Listen on YouTube")
            Button(isCurrent ? "Chosen" : "Choose") {
                desk.choose(option.candidate, for: track)
                dismiss()
            }
            .buttonStyle(LineButton(isSmall: true))
            .disabled(isCurrent && desk.matches[track.id] == .found(option))
        }
        .padding(.horizontal, 10)
        .frame(height: 56)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(isCurrent ? Theme.soft : .clear))
    }

    private func useLink() {
        if desk.use(link, for: track) { dismiss() } else { linkIsWrong = true }
    }
}
