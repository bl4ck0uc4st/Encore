import SwiftUI
import VideoToolbox

/// Video and Audio share this screen: a place for a link first, then the choices for what was found.
struct MediaScreen: View {
    let isAudio: Bool
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var desk: MediaDesk

    var body: some View {
        switch desk.state {
        case .empty:
            start(nil)
        case .failed(let problem):
            start(problem)
        case .search(let page):
            if case .failed(let problem) = page.phase { start(problem) } else { SearchScreen(page: page) }
        case .reading(let preview):
            ReadingPage(preview: preview, isAudio: isAudio)
        case .ready(let media):
            if isAudio { AudioPage(media: media) } else { VideoPage(media: media) }
        case .list(let list):
            PlaylistScreen(list: list, isAudio: isAudio)
        }
    }

    private func start(_ problem: Problem?) -> some View {
        let wantsClip = desk.wantsClip && !isAudio
        return DropZone(sketch: isAudio ? .audio : (wantsClip ? .clip : .video),
                        title: isAudio ? "Paste a link for its sound" : (wantsClip ? "Paste a link to cut a clip" : "Paste a YouTube link"),
                        hint: isAudio ? "A song, a video or a whole album. You pick the format next."
                            : (wantsClip ? "Pick the part you want next, and save it as a video or a GIF." : "You see every quality with its size before anything downloads."),
                        search: isAudio ? "Search for a song" : "Search YouTube",
                        problem: problem,
                        retry: desk.retry,
                        back: problem == nil ? nil : model.wayBack)
    }
}

/// What's known already, with placeholders for the rest, while yt-dlp reads the page.
private struct ReadingPage: View {
    let preview: MediaDesk.Preview
    let isAudio: Bool
    @EnvironmentObject private var model: AppModel

    var body: some View {
        MediaColumns(isAudio: isAudio) {
            Group {
                if let artwork = preview.artwork { Artwork([artwork]) } else { Placeholder(radius: 18) }
            }
            .aspectRatio(isAudio ? 1 : 16 / 9, contentMode: .fit)
            .rounded(18)
            if let title = preview.title {
                Text(title).headline(23).lineLimit(3)
                if let channel = preview.channel { Text(channel).foregroundStyle(Theme.quiet) }
            } else {
                Placeholder().frame(height: 24)
                Placeholder().frame(width: 180, height: 18)
            }
        } choices: {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(preview.isSlow ? "Still reading. YouTube can be slow." : "Reading the link").headline(18)
                    Spacer()
                    Button("Cancel") { model.goBack() }.buttonStyle(LineButton(isSmall: true))
                }
                ForEach(0..<7, id: \.self) { row in
                    HStack {
                        Placeholder().frame(width: 120 + CGFloat((row * 37) % 70), height: 18)
                        Spacer()
                        Placeholder().frame(width: 58, height: 18)
                    }
                    .frame(height: 34)
                }
            }
            .padding(20)
            .cardStyle(18, lifted: true)
        } bar: {
            EmptyView()
        }
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Shared layout

/// The picture on the left, the choices on the right, and a bar with the button under both.
struct MediaColumns<Picture: View, Choices: View, Bar: View>: View {
    let isAudio: Bool
    @ViewBuilder let picture: Picture
    @ViewBuilder let choices: Choices
    @ViewBuilder let bar: Bar

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { space in
                let left = isAudio ? min(320, space.size.width * 0.32) : min(470, space.size.width * 0.435)
                ScrollView {
                    HStack(alignment: .top, spacing: 26) {
                        VStack(alignment: .leading, spacing: 11) { picture }.frame(width: left, alignment: .leading)
                        choices.frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                    .padding(.horizontal, 32)
                    .padding(.top, 5)
                    .padding(.bottom, 26)
                }
                .scrollIndicators(.automatic)
            }
            bar
        }
    }
}

/// The strip at the bottom: where it goes and how big it gets on the left, the button on the right.
struct ActionBar<Choices: View, Action: View>: View {
    var summary = ""
    @ViewBuilder let choices: Choices
    @ViewBuilder let action: Action

    var body: some View {
        HStack(spacing: 12) {
            choices
            Spacer(minLength: 8)
            Text(summary).font(.app(13.5, .medium)).monospacedDigit().foregroundStyle(Theme.quiet).lineLimit(1)
            action
        }
        .padding(.horizontal, 32)
        .frame(height: 68)
        .background(Theme.chrome)
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
    }
}

/// Where files go. A click picks another folder.
struct FolderButton: View {
    let isMusic: Bool
    @AppStorage(Pref.videoFolder) private var videoFolder = ""
    @AppStorage(Pref.musicFolder) private var musicFolder = ""

    var body: some View {
        // Reading both keeps the button in step with Settings.
        let _ = (videoFolder, musicFolder)
        let folder = Pref.folder(forMusic: isMusic)
        Button {
            guard let picked = FolderPicker.pick(startingAt: folder) else { return }
            if isMusic { musicFolder = picked.path(percentEncoded: false) } else { videoFolder = picked.path(percentEncoded: false) }
        } label: {
            Label { Text(Pref.display(folder)).lineLimit(1).truncationMode(.head) } icon: { Image(systemName: "folder") }
        }
        .buttonStyle(LineButton(isSmall: true))
        .frame(maxWidth: 240, alignment: .leading)
        .fixedSize(horizontal: true, vertical: false)
        .help("Choose where to save")
        .accessibilityLabel("Save to \(Pref.display(folder)). Change")
    }
}

@MainActor
enum FolderPicker {
    static func pick(startingAt folder: URL) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        panel.message = "Choose where Encore saves files."
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        panel.directoryURL = folder
        return panel.runModal() == .OK ? panel.url : nil
    }
}

/// The picture, title and channel of a video or song.
private struct MediaFacts: View {
    let media: MediaInfo
    let isAudio: Bool
    @EnvironmentObject private var desk: MediaDesk

    private var artworks: [URL?] {
        guard media.isYouTube, LinkParser.isVideoID(media.id) else { return [media.artwork] }
        return [YouTubeArtwork.large(media.id), media.artwork, YouTubeArtwork.standard(media.id)]
    }

    var body: some View {
        Artwork(artworks, symbol: isAudio ? "music.note" : "movieclapper")
            .aspectRatio(isAudio ? 1 : 16 / 9, contentMode: .fit)
            .overlay(alignment: .bottomTrailing) { if let duration = media.duration { PictureTag(seconds: duration).padding(10) } }
            .rounded(18)
            .shadow(color: Color(hex: 0x3C143C, opacity: 0.10), radius: 14, y: 8)
            .padding(.bottom, 5)
        Text(isAudio ? (media.song ?? media.title) : media.title)
            .headline(23)
            .lineLimit(3)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
            .accessibilityAddTraits(.isHeader)
        Text(isAudio ? (media.artist ?? media.channel) : media.channel).font(.app(14)).foregroundStyle(Theme.quiet).lineLimit(1).padding(.top, -6)
        if let list = desk.surroundingList {
            Button { desk.open(list) } label: { Label("Get the whole playlist", systemImage: "music.note.list") }.buttonStyle(LineButton(isSmall: true))
        }
    }
}

/// One choice in a list, with its size at the end.
struct ChoiceRow: View {
    let name: String
    let note: String
    let size: String
    let isSelected: Bool
    var badge: String?
    var nameWidth: CGFloat = 58
    let action: () -> Void
    @LocalState private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Dot(isOn: isSelected)
                Text(name).font(.app(14.5, .bold)).tracking(-0.2).frame(width: nameWidth, alignment: .leading)
                Text(note).font(.app(13)).foregroundStyle(Theme.quiet).lineLimit(1)
                if let badge { Badge(text: badge, tint: .green) }
                Spacer(minLength: 8)
                Text(size).font(.app(13.5, .semibold)).monospacedDigit().foregroundStyle(isSelected ? Theme.softInk : Theme.quiet).fixedSize()
            }
            .padding(.horizontal, 13)
            .frame(height: 45)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(isSelected ? Theme.soft : (hovering ? Theme.hover : .clear)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([name, note, badge ?? "", size].filter { !$0.isEmpty }.joined(separator: ". "))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - Video

struct VideoPage: View {
    let media: MediaInfo
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var desk: MediaDesk
    @AppStorage(Pref.container) private var containerName = VideoContainer.mp4.rawValue
    @AppStorage(Pref.extras) private var extras = true
    @AppStorage(Pref.subtitles) private var subtitles = false
    @AppStorage(Pref.subtitleLanguage) private var language = "en"
    @AppStorage(Pref.skipSponsors) private var skipSponsors = false
    @AppStorage(Pref.convertForApple) private var convertForApple = false
    @AppStorage(Pref.showVersions) private var showVersions = false

    private var container: VideoContainer { VideoContainer(rawValue: containerName) ?? .mp4 }
    private var picked: VideoQuality? { media.qualities.first { $0.shortSide == desk.quality } }
    private var isGIF: Bool { desk.gif && desk.clipOn }

    var body: some View {
        MediaColumns(isAudio: false) {
            MediaFacts(media: media, isAudio: false)
            ClipCard(media: media, allowsGIF: true).padding(.top, 8)
        } choices: {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Quality").headline(18).accessibilityAddTraits(.isHeader)
                    Spacer()
                    if media.versions.count > 1 {
                        Button(showVersions ? "Show fewer" : "Show every version") {
                            showVersions.toggle()
                            desk.version = nil
                        }
                        .buttonStyle(WordButton())
                    }
                }
                .padding(.horizontal, 5)
                .padding(.bottom, 9)
                VStack(spacing: 1) { if showVersions { versionRows } else { qualityRows } }
                if needsConversionHint { conversionHint }
                Rectangle().fill(Theme.line).frame(height: 1).padding(.top, 14).padding(.bottom, 15)
                HStack(spacing: 13) {
                    Text("File").font(.app(13.5, .bold))
                    Segments(VideoContainer.allCases.map { ($0.rawValue, $0.label) }, selection: $containerName, label: "File type").frame(width: 226).disabled(isGIF)
                    Text(formatNote).font(.app(13)).foregroundStyle(Theme.quiet).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                FlowRow(spacing: 9) {
                    ChoiceChip(title: "Chapters and cover", symbol: "bookmark", isOn: $extras)
                    ChoiceChip(title: "Subtitles", symbol: "captions.bubble", isOn: $subtitles).disabled(desk.clipOn)
                    if media.isYouTube { ChoiceChip(title: "Skip sponsors", symbol: "forward", isOn: $skipSponsors).disabled(desk.clipOn) }
                }
                .padding(.top, 14)
            }
            .padding(.horizontal, 17)
            .padding(.vertical, 18)
            .cardStyle(18, lifted: true)
        } bar: {
            ActionBar(summary: summary) {
                FolderButton(isMusic: false)
            } action: {
                Button(action: download) { Label(buttonTitle, systemImage: "arrow.down.to.line") }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction)
            }
        }
    }

    private var formatNote: String {
        if isGIF { return "Saved as a looping GIF" }
        // An MP4 can hold newer kinds of video that not every app understands.
        guard container == .mp4, let codec = pickedCodec, !codec.playsEverywhereOnMac else { return container.note }
        if needsConversionHint { return convertForApple ? container.note : "\(codec.label), for IINA, VLC and browsers" }
        return "\(codec.label), opens in QuickTime on this Mac"
    }

    private var summary: String {
        if isGIF { return "GIF, \(Wording.clock(desk.clip.length))" }
        let name = desk.version.map { VideoQuality.name(for: $0.nominal ?? 0) } ?? picked?.name ?? "Video"
        if desk.clipOn { return "\(name) \(container.label), \(Wording.clock(desk.clip.length))" }
        let size = (desk.version?.bytes ?? picked?.bytes).map { ", " + Wording.bytes($0) } ?? ""
        return "\(name) \(container.label)\(size)"
    }

    private var buttonTitle: String { desk.clipOn ? (desk.gif ? "Make the GIF" : "Download clip") : "Download" }

    // MARK: Simple list

    @ViewBuilder
    private var qualityRows: some View {
        let qualities = media.qualities, best = qualities.first(where: \.hasMacCodec)?.shortSide
        ForEach(qualities) { quality in
            ChoiceRow(name: quality.name, note: note(for: quality, isSmallest: quality.id == qualities.last?.id && qualities.count > 1),
                      size: quality.bytes.map(Wording.bytes) ?? "Size unknown", isSelected: desk.quality == quality.shortSide,
                      badge: quality.shortSide == best ? "Best for Mac" : nil) {
                desk.quality = quality.shortSide
                UserDefaults.standard.set(quality.shortSide, forKey: Pref.quality)
            }
        }
    }

    private func note(for quality: VideoQuality, isSmallest: Bool) -> String {
        var parts: [String] = []
        if let fps = quality.fps, fps > 30 { parts.append("\(fps) fps") }
        if quality.isHDR { parts.append("HDR") }
        if parts.isEmpty, isSmallest { parts.append("Smallest file") }
        return parts.joined(separator: ", ")
    }

    // MARK: Every version

    @ViewBuilder
    private var versionRows: some View {
        ForEach(media.versions) { stream in
            ChoiceRow(name: VideoQuality.name(for: stream.nominal ?? 0), note: versionNote(stream), size: stream.bytes.map(Wording.bytes) ?? "Size unknown",
                      isSelected: desk.version == stream) {
                desk.version = stream
                desk.quality = stream.shortSide
                if container == .webm, [.h264, .hevc].contains(stream.video ?? .other) { containerName = VideoContainer.mp4.rawValue }
            }
        }
    }

    private func versionNote(_ stream: MediaStream) -> String {
        var parts = [stream.video?.label ?? "Video"]
        if let fps = stream.fps { parts.append("\(Int(fps.rounded())) fps") }
        if stream.isHDR { parts.append("HDR") }
        if let kbps = stream.kbps { parts.append(kbps >= 1000 ? String(format: "%.1f Mbit/s", kbps / 1000) : "\(Int(kbps)) kbit/s") }
        return parts.joined(separator: ", ")
    }

    // MARK: Large videos

    private var pickedCodec: VideoCodec? {
        if let version = desk.version { return version.video }
        guard let picked else { return nil }
        if picked.shortSide <= 1080, picked.hasMacCodec { return .h264 }
        return picked.codecs.contains(.av1) ? .av1 : picked.codecs.first
    }

    private var needsConversionHint: Bool {
        guard container == .mp4, !isGIF, let codec = pickedCodec, !codec.playsEverywhereOnMac else { return false }
        return !(codec == .av1 && VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1))
    }

    private var conversionHint: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("YouTube stores this size as \(pickedCodec?.label ?? "AV1"), which QuickTime on this Mac can't open. IINA and VLC can.").fixedSize(horizontal: false, vertical: true)
            ChoiceChip(title: "Convert it for QuickTime and Photos, takes longer", symbol: "arrow.triangle.2.circlepath", isOn: $convertForApple)
        }
        .font(.app(13))
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Tint.amber.wash))
        .padding(.top, 10)
    }

    // MARK: Going

    private func download() {
        var options = VideoOptions()
        options.shortSide = desk.quality
        options.streamID = showVersions ? desk.version?.id : nil
        options.streamCodec = showVersions ? desk.version?.video : nil
        options.container = container
        options.extras = extras
        options.subtitles = subtitles
        options.subtitleLanguage = language
        options.automaticSubtitles = !media.subtitleLanguages.contains { $0 == language || $0.hasPrefix(language + "-") }
        options.skipSponsors = skipSponsors
        options.convertForApple = convertForApple && needsConversionHint
        options.clip = desk.clipOn ? desk.clip : nil
        options.gif = isGIF
        if options.gif { options.shortSide = min(desk.quality ?? 720, 720) }
        model.download([DownloadRequest(page: media.page, title: media.title, subtitle: media.channel, artwork: media.artwork,
                                        duration: options.clip?.length ?? media.duration, isYouTube: media.isYouTube,
                                        work: .video(options), folder: Pref.folder(forMusic: false))])
    }
}

// MARK: - Audio

struct AudioPage: View {
    let media: MediaInfo
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var desk: MediaDesk
    @AppStorage(Pref.audioFormat) private var formatName = AudioFormat.m4a.rawValue
    @AppStorage(Pref.bitrate) private var bitrate = 320
    @AppStorage(Pref.extras) private var extras = true
    @AppStorage(Pref.skipSponsors) private var skipSponsors = false

    private var format: AudioFormat { AudioFormat(rawValue: formatName) ?? .m4a }
    private var canSplit: Bool { media.chapters.count > 1 && format != .ringtone }
    private var isClip: Bool { desk.clipOn || format == .ringtone }

    var body: some View {
        MediaColumns(isAudio: true) {
            MediaFacts(media: media, isAudio: true)
            ClipCard(media: media, allowsGIF: false, isRingtone: format == .ringtone).padding(.top, 8)
        } choices: {
            VStack(alignment: .leading, spacing: 0) {
                SectionHead("Save it as").padding(.bottom, 11)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 11), GridItem(.flexible(), spacing: 11)], spacing: 11) {
                    ForEach(AudioFormat.allCases) { option in
                        FormatCard(format: option, size: Wording.bytes(Int64(bytes(option))), isSelected: option == format) { formatName = option.rawValue }
                    }
                }
                if format == .mp3 {
                    HStack(spacing: 13) {
                        Text("MP3 quality").font(.app(13.5, .bold))
                        Segments(AudioFormat.bitrates.map { ($0, "\($0)") }, selection: $bitrate, label: "MP3 quality in kilobits per second").frame(width: 250)
                        Text("kbit/s").foregroundStyle(Theme.quiet)
                    }
                    .padding(.top, 15)
                }
                SectionHead("Include").padding(.top, 20).padding(.bottom, 9)
                FlowRow(spacing: 9) {
                    ChoiceChip(title: "Cover and details", symbol: "photo", isOn: $extras).disabled(!format.holdsArtwork)
                    if canSplit { ChoiceChip(title: "One song per chapter (\(media.chapters.count))", symbol: "list.number", isOn: $desk.splitChapters).disabled(desk.clipOn) }
                    if media.isYouTube { ChoiceChip(title: "Cut talking and sponsors", symbol: "scissors", isOn: $skipSponsors).disabled((canSplit && desk.splitChapters) || isClip) }
                }
                Text("YouTube's sound is already compressed. A bigger file won't sound better than M4A.")
                    .font(.app(13)).foregroundStyle(Theme.quiet).padding(.top, 15).fixedSize(horizontal: false, vertical: true)
            }
        } bar: {
            ActionBar(summary: summary) {
                FolderButton(isMusic: true)
            } action: {
                Button(action: download) { Label(buttonTitle, systemImage: "arrow.down.to.line") }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction)
            }
        }
    }

    private var summary: String { "\(format.label), \(Wording.bytes(Int64(bytes(format))))" }

    private var buttonTitle: String {
        if format == .ringtone { return "Make the ringtone" }
        if canSplit, desk.splitChapters, !desk.clipOn { return "Download \(media.chapters.count) songs" }
        return desk.clipOn ? "Download clip" : "Download"
    }

    private func bytes(_ format: AudioFormat) -> Double {
        let length = format == .ringtone ? min(30, media.duration ?? 30) : (desk.clipOn ? desk.clip.length : media.duration ?? 240)
        if !desk.clipOn, format == .m4a, let real = media.soundBytes(codecPrefix: "mp4a") { return Double(real) }
        if !desk.clipOn, format == .opus, let real = media.soundBytes(codecPrefix: "opus") { return Double(real) }
        return max(1, length * format.bytesPerSecond(mp3Bitrate: bitrate))
    }

    private func download() {
        var options = AudioOptions()
        options.format = format
        options.bitrate = bitrate
        options.extras = extras
        options.clip = isClip ? desk.clip : nil
        options.splitChapters = canSplit && desk.splitChapters && !desk.clipOn
        options.skipSponsors = skipSponsors && !options.splitChapters && options.clip == nil
        model.download([DownloadRequest(page: media.page, title: media.song ?? media.title, subtitle: media.artist ?? media.channel,
                                        artwork: media.artwork, duration: options.clip?.length ?? media.duration, isYouTube: media.isYouTube,
                                        work: .audio(options), folder: Pref.folder(forMusic: true),
                                        chapters: options.splitChapters ? media.chapters : [], album: media.album)])
    }
}

extension AudioFormat {
    var tint: Tint {
        switch self {
        case .m4a, .opus: return .amber
        case .mp3, .ringtone: return .rose
        case .flac: return .violet
        case .alac, .ogg: return .sky
        case .wav: return .green
        }
    }
}

private struct FormatCard: View {
    let format: AudioFormat
    let size: String
    let isSelected: Bool
    let action: () -> Void
    @LocalState private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        Button(action: action) {
            HStack(spacing: 12) {
                Group {
                    if format == .ringtone { Image(systemName: "bell").font(.system(size: 16, weight: .semibold)) } else { Text(format.label).font(.app(12.5, .bold)).tracking(-0.2) }
                }
                .foregroundStyle(format.tint.ink)
                .frame(width: 44, height: 44)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(format.tint.wash))
                VStack(alignment: .leading, spacing: 1) {
                    Text(format == .m4a ? "M4A, the original" : format.label).font(.app(14.5, .bold)).tracking(-0.2).lineLimit(1)
                    Text(format.shortNote).font(.app(12.5)).foregroundStyle(Theme.quiet).lineLimit(1)
                }
                Spacer(minLength: 4)
                Text(size).font(.app(12.5, .semibold)).monospacedDigit().foregroundStyle(Theme.quiet).fixedSize()
            }
            .padding(.horizontal, 14)
            .frame(height: 70)
            .background(shape.fill(isSelected ? Theme.soft : (hovering ? Theme.hover : Theme.card)))
            .overlay(shape.strokeBorder(isSelected ? Theme.main : Theme.line, lineWidth: isSelected ? 2 : 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(format.label). \(format.note). \(size)")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - Clips

/// Picks a part of a video or song by dragging two handles over a strip of film, or by typing times.
struct ClipCard: View {
    let media: MediaInfo
    let allowsGIF: Bool
    var isRingtone = false
    @EnvironmentObject private var desk: MediaDesk

    private var isOpen: Bool { desk.clipOn || isRingtone }

    var body: some View {
        if let duration = media.duration, duration > 3 {
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 11) {
                    Emblem(symbol: isRingtone ? "bell" : "scissors", tint: .violet, size: 32)
                    Text(isRingtone ? "Pick up to 40 seconds" : "Keep only a part").font(.app(14.5, .bold)).tracking(-0.2)
                    Spacer(minLength: 0)
                    if !isRingtone {
                        Toggle("Keep only a part", isOn: $desk.clipOn.animation(.snappy(duration: 0.25))).toggleStyle(.switch).labelsHidden().tint(Theme.main)
                    }
                }
                if isOpen {
                    RangeStrip(range: $desk.clip, limits: 0...duration, longest: isRingtone ? AudioFormat.ringtoneLimit : nil, picture: media.artwork).frame(height: 50)
                    HStack {
                        TimeField(label: "Start", value: $desk.clip.start, limits: 0...max(0, desk.clip.end - 0.5))
                        Spacer()
                        Text(Wording.clock(desk.clip.length)).font(.app(13, .semibold)).monospacedDigit().foregroundStyle(Theme.quiet)
                        Spacer()
                        TimeField(label: "End", value: $desk.clip.end, limits: min(duration, desk.clip.start + 0.5)...duration)
                    }
                    if allowsGIF {
                        ChoiceChip(title: desk.clip.length <= 30 ? "Save it as a GIF" : "Save it as a GIF, 30 seconds at most", symbol: "photo.stack", isOn: $desk.gif)
                            .disabled(desk.clip.length > 30)
                            .onChange(of: desk.clip) { if desk.clip.length > 30 { desk.gif = false } }
                    }
                }
            }
            .padding(15)
            .cardStyle()
            .onChange(of: isRingtone) {
                if isRingtone, desk.clip.length > AudioFormat.ringtoneLimit { desk.clip.end = desk.clip.start + 30 }
            }
        }
    }
}

private struct TimeField: View {
    let label: String
    @Binding var value: Double
    let limits: ClosedRange<Double>
    @LocalState private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(label, text: $text)
            .textFieldStyle(.plain)
            .font(.app(13, .semibold))
            .monospacedDigit()
            .multilineTextAlignment(.center)
            .frame(width: 78, height: 30)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.sunken))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(isFocused ? Theme.ring : .clear, lineWidth: 2))
            .focused($isFocused)
            .onAppear { text = Wording.clock(value) }
            .onChange(of: value) { if !isFocused { text = Wording.clock(value) } }
            .onChange(of: isFocused) { if !isFocused { commit() } }
            .onSubmit(commit)
            .accessibilityLabel("\(label) time")
    }

    private func commit() {
        if let typed = Wording.seconds(from: text) { value = min(limits.upperBound, max(limits.lowerBound, typed)) }
        text = Wording.clock(value)
    }
}

/// A strip of film with a bright window over the part to keep.
struct RangeStrip: View {
    @Binding var range: ClipRange
    let limits: ClosedRange<Double>
    var longest: Double?
    let picture: URL?

    private let handle: CGFloat = 13

    var body: some View {
        GeometryReader { space in
            let track = max(1, space.size.width - 2 * handle)
            let length = max(0.1, limits.upperBound - limits.lowerBound)
            let left = track * (range.start - limits.lowerBound) / length
            let right = track * (range.end - limits.lowerBound) / length
            ZStack(alignment: .topLeading) {
                film(space.size).rounded(10)
                Rectangle().fill(Theme.card.opacity(0.74)).frame(width: max(0, left + handle / 2))
                Rectangle().fill(Theme.card.opacity(0.74)).frame(width: max(0, track - right + handle / 2)).offset(x: right + handle * 1.5)
                RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Tint.violet.ink, lineWidth: 3)
                    .frame(width: max(2 * handle, right - left + 2 * handle))
                    .offset(x: left)
                    .allowsHitTesting(false)
                grip("Clip start", range.start).offset(x: left)
                    .gesture(drag(track, length, half: handle / 2) { value in
                        range.start = min(value, range.end - 0.5)
                        if let longest, range.length > longest { range.end = range.start + longest }
                    })
                    .accessibilityAdjustableAction { step in
                        range.start = min(range.end - 0.5, max(limits.lowerBound, range.start + (step == .increment ? 1 : -1)))
                    }
                grip("Clip end", range.end).offset(x: right + handle)
                    .gesture(drag(track, length, half: handle * 1.5) { value in
                        range.end = max(value, range.start + 0.5)
                        if let longest, range.length > longest { range.start = range.end - longest }
                    })
                    .accessibilityAdjustableAction { step in
                        range.end = max(range.start + 0.5, min(limits.upperBound, range.end + (step == .increment ? 1 : -1)))
                    }
            }
            .frame(width: space.size.width, height: space.size.height, alignment: .topLeading)
            .coordinateSpace(name: "range")
        }
    }

    private func film(_ size: CGSize) -> some View {
        let frame = max(30, size.height * 1.5), count = max(1, Int((size.width / frame).rounded()))
        return HStack(spacing: 1.5) {
            ForEach(0..<count, id: \.self) { _ in Artwork([picture], symbol: "waveform") }
        }
        .frame(width: size.width, height: size.height)
        .background(Theme.track)
    }

    private func grip(_ label: String, _ value: Double) -> some View {
        ZStack {
            Rectangle().fill(Tint.violet.ink)
            Capsule().fill(.white).frame(width: 2.5, height: 15)
        }
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: label == "Clip start" ? 9 : 0, bottomLeadingRadius: label == "Clip start" ? 9 : 0,
                                          bottomTrailingRadius: label == "Clip start" ? 0 : 9, topTrailingRadius: label == "Clip start" ? 0 : 9, style: .continuous))
        .frame(width: handle)
        .contentShape(Rectangle().inset(by: -6))
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(Wording.clock(value))
    }

    private func drag(_ track: CGFloat, _ length: Double, half: CGFloat, _ move: @escaping (Double) -> Void) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("range")).onChanged { change in
            let place = (change.location.x - half) / track
            move(limits.lowerBound + min(1, max(0, place)) * length)
        }
    }
}

/// Lays things out in a line and starts a new one when it's full.
struct FlowRow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = arrange(subviews, in: proposal.width ?? .infinity)
        return CGSize(width: proposal.width ?? lines.map(\.width).max() ?? 0, height: lines.last.map { $0.top + $0.height } ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for line in arrange(subviews, in: bounds.width) {
            for (index, left) in line.items {
                subviews[index].place(at: CGPoint(x: bounds.minX + left, y: bounds.minY + line.top + line.height / 2), anchor: .leading, proposal: .unspecified)
            }
        }
    }

    private struct Line {
        var items: [(index: Int, left: CGFloat)] = []
        var top: CGFloat = 0
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(_ subviews: Subviews, in width: CGFloat) -> [Line] {
        var lines = [Line()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified), last = lines[lines.count - 1]
            if !last.items.isEmpty, last.width + spacing + size.width > width { lines.append(Line(top: last.top + last.height + spacing)) }
            var line = lines[lines.count - 1]
            let left = line.items.isEmpty ? 0 : line.width + spacing
            line.items.append((index, left))
            line.width = left + size.width
            line.height = max(line.height, size.height)
            lines[lines.count - 1] = line
        }
        return lines
    }
}
