import SwiftUI

/// Reels, and posts with videos, from Instagram: paste a link, and keep the video or only its sound.
struct InstagramScreen: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var desk: MediaDesk

    var body: some View {
        switch desk.state {
        case .empty, .search: start(nil)
        case .failed(let problem): start(problem)
        case .reading(let preview): ReelReading(isSlow: preview.isSlow)
        case .ready(let media): ReelPage(media: media)
        case .list(let post): PostPage(post: post)
        }
    }

    private func start(_ problem: Problem?) -> some View {
        DropZone(sketch: .reel, title: "Paste an Instagram link", hint: "A reel, or a post with videos.\nIn Instagram, tap Share and then Copy link.",
                 aside: .phone, problem: problem, retry: desk.retry, back: problem == nil ? nil : model.wayBack)
    }
}

enum InstagramChoices {
    /// The first compatible row is the highest quality that skips conversion.
    static func badge(for row: VideoQuality, in rows: [VideoQuality]) -> String? {
        guard rows.count > 1, let best = rows.first else { return nil }
        if row.id == best.id { return "Best picture" }
        if !best.hasMacCodec, row.id == rows.first(where: \.hasMacCodec)?.id { return "Saves faster" }
        return nil
    }

    /// Zero means the best available. A saved low resolution should never become zero.
    static func qualityLimit(_ preferred: Int) -> Int {
        guard preferred != 0 else { return 0 }
        return VideoQuality.usual.first { $0.0 > 0 && $0.0 <= preferred }?.0 ?? 144
    }

    /// Only count sizes we can estimate. A partial estimate says how many of the picks it covers.
    static func size(of picked: [PlaylistEntry], upTo quality: Int, audio: AudioFormat?, bitrate: Int) -> String? {
        guard !picked.isEmpty else { return nil }
        let sizes = picked.compactMap { entry -> Int64? in
            guard let media = entry.media else { return nil }
            if let audio {
                if audio == .m4a, let bytes = media.soundBytes(codecPrefix: "mp4a") { return bytes }
                if audio == .opus, let bytes = media.soundBytes(codecPrefix: "opus") { return bytes }
                guard let duration = media.duration, duration > 0 else { return nil }
                return Int64(exactly: (duration * audio.bytesPerSecond(mp3Bitrate: bitrate)).rounded())
            }
            guard let row = media.quality(upTo: quality) else { return nil }
            return media.savedBytes(of: row)
        }.filter { $0 > 0 }
        guard !sizes.isEmpty else { return "Size unknown" }
        let estimate = "About " + Wording.bytes(sizes.reduce(0, +))
        return sizes.count == picked.count ? estimate : "\(estimate) for \(sizes.count) of \(picked.count)"
    }
}

// MARK: - Layout

/// Reels are upright, so the picture gets the height of the window, and everything to read and press goes beside it.
struct ReelRoom {
    /// The shape of the picture. Sound has a square cover.
    static func shape(of media: MediaInfo, isSound: Bool) -> CGFloat { isSound ? 1 : CGFloat(min(1.91, max(0.5, media.ratio ?? 9.0 / 16))) }

    /// How wide the picture can be, so that it and the card under it are in view together.
    static func width(in size: CGSize, shape: CGFloat, isSound: Bool) -> CGFloat {
        let high = max(240, size.height - above - below - gap - card)
        let most = isSound ? min(270, (size.width - 64) * 0.32) : (shape < 0.9 ? 330 : min(440, (size.width - 64) * 0.44))
        return max(200, min(most, high * shape))
    }

    static let above: CGFloat = 5, below: CGFloat = 26, gap: CGFloat = 16
    /// The one that leads to Trim.
    static let card: CGFloat = 66
}

private struct ReelColumns<Picture: View, Under: View, Choices: View, Bar: View>: View {
    let shape: CGFloat
    let isSound: Bool
    @ViewBuilder let picture: Picture
    @ViewBuilder let under: Under
    @ViewBuilder let choices: Choices
    @ViewBuilder let bar: Bar

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { space in
                let width = ReelRoom.width(in: space.size, shape: shape, isSound: isSound)
                ScrollView {
                    HStack(alignment: .top, spacing: 30) {
                        VStack(alignment: .leading, spacing: ReelRoom.gap) {
                            picture
                                .frame(width: width, height: width / shape)
                                .rounded(22)
                                .shadow(color: Color(hex: 0x3C143C, opacity: 0.14), radius: 14, y: 8)
                            under
                        }
                        .frame(width: width)
                        choices.frame(maxWidth: .infinity, alignment: .topLeading).environment(\.choicesWidth, space.size.width - 64 - 30 - width)
                    }
                    .padding(.horizontal, 32)
                    .padding(.top, ReelRoom.above)
                    .padding(.bottom, ReelRoom.below)
                }
                .scrollIndicators(.automatic)
            }
            bar
        }
    }
}

/// The first choice for anything from Instagram.
private struct WhatToSave: View {
    @EnvironmentObject private var desk: MediaDesk

    var body: some View {
        Segments(symbols: [(false, "Video", "movieclapper"), (true, "Only the sound", "waveform")], selection: $desk.wantsSound, label: "What to save").frame(width: 300)
    }
}

/// The same layout with nothing in it yet.
private struct ReelReading: View {
    let isSlow: Bool
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var desk: MediaDesk

    var body: some View {
        ReelColumns(shape: desk.wantsSound ? 1 : 9.0 / 16, isSound: desk.wantsSound) {
            Placeholder(radius: 22)
        } under: {
            EmptyView()
        } choices: {
            VStack(alignment: .leading, spacing: 15) {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(isSlow ? "Still reading. Instagram can be slow." : "Reading the link").headline(20)
                    Spacer()
                    Button("Cancel") { model.goBack() }.buttonStyle(LineButton(isSmall: true))
                }
                Placeholder().frame(height: 26)
                Placeholder().frame(width: 150, height: 17)
                Placeholder(radius: 11).frame(width: 300, height: 36).padding(.top, 8)
                Placeholder(radius: 18).frame(height: 168)
            }
        } bar: {
            EmptyView()
        }
        .accessibilityElement(children: .contain)
    }
}

// MARK: - One video

private struct ReelPage: View {
    let media: MediaInfo
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var desk: MediaDesk
    @AppStorage(Pref.audioFormat) private var formatName = AudioFormat.m4a.rawValue
    @AppStorage(Pref.bitrate) private var bitrate = 320
    @AppStorage(Pref.extras) private var extras = true

    private var isSound: Bool { desk.wantsSound }
    private var format: AudioFormat { AudioFormat(rawValue: formatName) ?? .m4a }
    private var isRingtone: Bool { isSound && format == .ringtone && !media.isSilent }

    var body: some View {
        ReelColumns(shape: ReelRoom.shape(of: media, isSound: isSound), isSound: isSound) {
            Artwork([media.artwork], symbol: isSound ? "music.note" : "movieclapper")
                .overlay(alignment: .bottomTrailing) { if let duration = media.duration { PictureTag(seconds: duration).padding(11) } }
        } under: {
            if isRingtone { ClipCard(media: media) } else if !(isSound && media.isSilent) { TrimCard(media: media, isAudio: isSound) }
        } choices: {
            VStack(alignment: .leading, spacing: 0) {
                words
                WhatToSave().padding(.top, 20).padding(.bottom, 14)
                if isSound { sound } else { video }
            }
        } bar: {
            ActionBar(summary: summary) {
                FolderButton(isMusic: isSound)
            } action: {
                Button(action: download) { Label(isRingtone ? "Make the ringtone" : "Download", systemImage: "arrow.down.to.line") }
                    .buttonStyle(MainButton())
                    .keyboardShortcut(.defaultAction)
                    .disabled(isSound && media.isSilent)
            }
        }
    }

    // MARK: Words

    private var words: some View {
        let rest = InstagramAnswer.rest(of: media.caption ?? "", after: media.title)
        return VStack(alignment: .leading, spacing: 0) {
            Text(media.title)
                .headline(26)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 8) {
                Text(media.channel).font(.app(14.5, .semibold)).foregroundStyle(Theme.softInk)
                if let name = media.artist, "@" + name.lowercased() != media.channel.lowercased() { Text(name).foregroundStyle(Theme.quiet) }
            }
            .lineLimit(1)
            .padding(.top, 4)
            if !rest.isEmpty {
                Text(rest).font(.app(13.5)).foregroundStyle(Theme.quiet).lineSpacing(2).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled).padding(.top, 9)
            }
            HStack(spacing: 18) {
                if let caption = media.caption, !caption.isEmpty { CopyButton(title: "Copy the caption", text: caption) }
                if let whole = desk.surroundingList {
                    Button("Show all \(media.siblings) videos of this post") { desk.post == nil ? desk.open(whole, forSound: isSound) : desk.back() }.buttonStyle(WordButton())
                }
            }
            .padding(.top, 9)
        }
    }

    // MARK: Video

    private var video: some View {
        let rows = media.qualities
        return VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 1) {
                ForEach(rows) { row in
                    ChoiceRow(name: row.name, note: note(for: row, isLast: rows.count > 1 && row.id == rows.last?.id), size: media.savedBytes(of: row).map(Wording.bytes) ?? "Size unknown",
                              isSelected: desk.quality == row.shortSide, badge: InstagramChoices.badge(for: row, in: rows)) { desk.quality = row.shortSide }
                }
                if rows.isEmpty { ChoiceRow(name: "Video", note: "The only version there is", size: "", isSelected: true) {} }
            }
            Text(videoNote)
                .font(.app(13)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 13).padding(.top, 10).padding(.bottom, 5)
        }
        .padding(10)
        .cardStyle(18, lifted: true)
    }

    private var videoNote: String {
        guard let quality = desk.quality else { return "Saves as an MP4." }
        if media.needsConversion(quality) { return "Encore converts this size so it plays everywhere. That takes a little longer." }
        return "Saves as MP4 without converting the picture."
    }

    private func note(for row: VideoQuality, isLast: Bool) -> String {
        let shape = media.streams.first { $0.shortSide == row.shortSide && $0.hasPicture }
        let size = shape.flatMap { stream in stream.width.flatMap { width in stream.height.map { "\(width) × \($0)" } } }
        return [size, isLast ? "smallest file" : nil].compactMap { $0 }.joined(separator: ", ")
    }

    // MARK: Sound

    @ViewBuilder
    private var sound: some View {
        if media.isSilent {
            HStack(spacing: 14) {
                Emblem(symbol: "speaker.slash", tint: .orchid)
                VStack(alignment: .leading, spacing: 2) {
                    Text("This video has no sound").font(.app(15, .bold)).tracking(-0.2)
                    Text("It was posted without any.").foregroundStyle(Theme.quiet)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .cardStyle()
        } else {
            VStack(alignment: .leading, spacing: 13) {
                SoundFormats(media: media)
                Text("Instagram's sound is already compressed. A bigger file won't sound better than M4A.")
                    .font(.app(13)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Going

    private var summary: String {
        if isSound { return media.isSilent ? "" : "\(format.label), \(Wording.bytes(media.size(as: format, bitrate: bitrate, clip: desk.clip)))" }
        guard let row = media.qualities.first(where: { $0.shortSide == desk.quality }) else { return "Video MP4" }
        // What converting makes of a file can only be guessed.
        return "\(row.name) MP4" + (media.savedBytes(of: row).map { (row.hasMacCodec ? ", " : ", about ") + Wording.bytes($0) } ?? "")
    }

    private func download() {
        if isSound {
            var options = AudioOptions()
            options.format = format
            options.bitrate = bitrate
            options.extras = extras
            options.clip = isRingtone ? desk.clip : nil
            model.download([DownloadRequest(page: media.page, title: media.title, subtitle: media.artist ?? media.channel, artwork: media.artwork,
                                            duration: options.clip?.length ?? media.duration, isYouTube: false, work: .audio(options), folder: Pref.folder(forMusic: true))])
        } else {
            var options = VideoOptions()
            options.shortSide = desk.quality
            options.extras = extras
            model.download([DownloadRequest(page: media.page, title: media.title, subtitle: media.channel, artwork: media.artwork, duration: media.duration,
                                            isYouTube: false, work: .video(media.suited(options)), folder: Pref.folder(forMusic: false))])
        }
    }
}

/// Puts words on the clipboard and says so.
private struct CopyButton: View {
    let title: String
    let text: String
    @LocalState private var isDone = false

    var body: some View {
        Button(isDone ? "Copied" : title) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            isDone = true
        }
        .buttonStyle(WordButton())
    }
}

// MARK: - A post with several videos

private struct PostPage: View {
    let post: PlaylistInfo
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var desk: MediaDesk
    @AppStorage(Pref.quality) private var usual = 1080
    @AppStorage(Pref.audioFormat) private var formatName = AudioFormat.m4a.rawValue
    @AppStorage(Pref.bitrate) private var bitrate = 320
    private var usable: [PlaylistEntry] { post.entries.filter { !desk.wantsSound || $0.media?.isSilent == false } }
    private var picked: [PlaylistEntry] { usable.filter { desk.chosen.contains($0.id) } }
    private var quality: Int { desk.postQuality ?? InstagramChoices.qualityLimit(usual) }
    private var format: AudioFormat { .forSongs(formatName) }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { space in
                let tiles = PostTiles(count: post.entries.count, shape: shape, in: space.size)
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        words
                        LazyVGrid(columns: Array(repeating: GridItem(.fixed(tiles.width), spacing: PostTiles.gap), count: tiles.columns), alignment: .leading, spacing: PostTiles.gap) {
                            ForEach(Array(post.entries.enumerated()), id: \.element.id) { index, entry in
                                PostTile(entry: entry, shape: shape, name: "Video \(index + 1) of \(post.entries.count)", isOn: picked.contains { $0.id == entry.id },
                                         isUsable: usable.contains { $0.id == entry.id }) {
                                    if desk.chosen.contains(entry.id) { desk.chosen.remove(entry.id) } else { desk.chosen.insert(entry.id) }
                                } open: {
                                    desk.open(entry, of: post)
                                }
                            }
                        }
                        .padding(.top, 20)
                    }
                    .padding(.horizontal, PostTiles.edge)
                    .padding(.top, 4)
                    .padding(.bottom, 26)
                }
                .scrollIndicators(.automatic)
            }
            bar
        }
    }

    private var words: some View {
        HStack(alignment: .bottom, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text(post.title).headline(28).lineLimit(2).accessibilityAddTraits(.isHeader)
                HStack(spacing: 14) {
                    Text(post.channel).foregroundStyle(Theme.quiet).lineLimit(1)
                    if !usable.isEmpty {
                        Text("\(picked.count) of \(usable.count) picked").foregroundStyle(Theme.quiet).fixedSize()
                        let isAll = picked.count == usable.count
                        Button(isAll ? "Pick none" : "Pick all") { desk.chosen = isAll ? [] : Set(usable.map(\.id)) }.buttonStyle(WordButton())
                    }
                }
            }
            Spacer(minLength: 12)
            WhatToSave()
        }
    }

    /// All videos of a post have the same shape.
    private var shape: CGFloat { post.entries.first?.media.map { ReelRoom.shape(of: $0, isSound: false) } ?? 0.8 }

    private var bar: some View {
        let size = InstagramChoices.size(of: picked, upTo: quality, audio: desk.wantsSound ? format : nil, bitrate: bitrate)
        return ActionBar(summary: size ?? (usable.isEmpty ? "No sound in this post" : "Nothing picked")) {
            FolderButton(isMusic: desk.wantsSound)
            if desk.wantsSound {
                ChoiceMenu(options: AudioFormat.songFormats.map { ($0.rawValue, $0.label) }, selection: Binding(get: { format.rawValue }, set: { formatName = $0 }), label: "Format")
                if format == .mp3 { ChoiceMenu(options: AudioFormat.bitrates.map { ($0, "\($0) kbit/s") }, selection: $bitrate, label: "MP3 quality") }
            } else {
                ChoiceMenu(options: VideoQuality.usual, selection: Binding(get: { quality }, set: { desk.postQuality = $0 }), label: "Quality limit")
                    .help("Up to this quality for each video, or its smallest size if none fit.")
            }
        } action: {
            let title = "Download \(Wording.count(picked.count, desk.wantsSound ? "sound" : "video"))"
            Button(action: download) {
                ViewThatFits(in: .horizontal) {
                    Label(title, systemImage: "arrow.down.to.line")
                    Text("Download")
                }
            }
            .buttonStyle(MainButton())
            .accessibilityLabel(title)
            .disabled(picked.isEmpty)
            .keyboardShortcut(.defaultAction)
        }
    }

    private func download() {
        model.download(UsualChoice.requests(for: post, picked: Set(picked.map(\.id)), asAudio: desk.wantsSound, upTo: quality))
    }
}

/// A few videos fill the row, and more of them get smaller, down to a size that's still easy to tell apart.
struct PostTiles: Equatable {
    static let gap: CGFloat = 16, edge: CGFloat = 32
    let columns: Int
    let width: CGFloat

    init(count: Int, shape: CGFloat, in size: CGSize) {
        let room = max(200, size.width - Self.edge * 2)
        let fitting = max(2, Int((room + Self.gap) / (164 + Self.gap)))
        // One row is in view as a whole, with the words above it.
        let highest = max(164, (size.height - 130) * shape)
        columns = min(fitting, max(2, count))
        let share = (room - Self.gap * CGFloat(columns - 1)) / CGFloat(columns)
        width = min(share, highest, shape < 1 ? 300 : 440).rounded(.down)
    }
}

/// One video of a post. A click picks it, and Open shows everything it comes in.
private struct PostTile: View {
    let entry: PlaylistEntry
    let shape: CGFloat
    let name: String
    let isOn: Bool
    let isUsable: Bool
    let toggle: () -> Void
    let open: () -> Void

    var body: some View {
        let edge = RoundedRectangle(cornerRadius: 16, style: .continuous)
        ZStack(alignment: .topTrailing) {
            Button(action: toggle) {
                Color.clear
                    .aspectRatio(shape, contentMode: .fit)
                    .overlay { Artwork([entry.artwork], symbol: "movieclapper") }
                    .overlay { if !isOn { Theme.desk.opacity(0.6) } }
                    .overlay(alignment: .bottomTrailing) {
                        if !isUsable { PictureTag("No sound").padding(9) } else if let duration = entry.duration { PictureTag(seconds: duration).padding(9) }
                    }
                    .clipShape(edge)
                    .overlay { edge.strokeBorder(isOn ? Theme.main : Theme.line, lineWidth: isOn ? 2.5 : 1) }
                    .overlay(alignment: .topLeading) { Tick(isOn: isOn).scaleEffect(1.25).padding(13) }
                    .contentShape(edge)
            }
            .buttonStyle(.plain)
            .disabled(!isUsable)
            .accessibilityLabel([name, entry.duration.map(Wording.spoken) ?? "", isUsable ? "" : "No sound"].filter { !$0.isEmpty }.joined(separator: ", "))
            .accessibilityAddTraits(isOn ? .isSelected : [])
            Button("Open", action: open)
                .buttonStyle(LineButton(isSmall: true))
                .accessibilityLabel("Open \(name)")
                .help("See the available sizes or trim this video")
                .padding(9)
        }
    }
}
