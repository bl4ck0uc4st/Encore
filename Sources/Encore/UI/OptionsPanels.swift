import SwiftUI
import VideoToolbox

// MARK: - Rows shared by both panels

/// One choice in a list, with a bar as long as the file is big.
struct ChoiceRow: View {
    let gel: Gel
    let name: String
    let note: String
    let size: String
    /// 0 to 1, compared with the biggest choice.
    let share: Double
    let isSelected: Bool
    var nameWidth: CGFloat = 66
    var barWidth: CGFloat = 190
    let action: () -> Void
    @LocalState private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 15))
                    .foregroundStyle(isSelected ? gel.accent : Theme.quiet)
                Text(name)
                    .font(.system(size: 14.5, weight: .semibold))
                    .frame(width: nameWidth, alignment: .leading)
                Text(note)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.quiet)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Capsule()
                    .fill(isSelected ? AnyShapeStyle(gel.beam) : AnyShapeStyle(Theme.track))
                    .frame(width: max(7, barWidth * share), height: 7)
                    .frame(width: barWidth, alignment: .leading)
                Text(size)
                    .font(.system(size: 13))
                    .monospacedDigit()
                    .frame(width: 64, alignment: .trailing)
            }
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isSelected ? AnyShapeStyle(gel.wash) : AnyShapeStyle(Color.primary.opacity(hovering ? 0.05 : 0))))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name). \(note). \(size)")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// Gives every row the same bar length, so the bars can be compared. The bars shrink before the words do.
struct ChoiceList<Rows: View>: View {
    var nameWidth: CGFloat = 66
    @ViewBuilder let rows: (CGFloat) -> Rows
    @LocalState private var width: CGFloat = 640

    var body: some View {
        VStack(spacing: 2) { rows(min(190, max(36, width - nameWidth - 392))) }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

struct PanelTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.system(size: 16, weight: .bold)).accessibilityAddTraits(.isHeader)
    }
}

/// A row of small buttons where one is picked.
struct Segments<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var selection: Value
    let label: String

    var body: some View {
        HStack(spacing: 3) {
            ForEach(options, id: \.0) { value, name in
                let isOn = value == selection
                Button {
                    selection = value
                } label: {
                    Text(name)
                        .font(.system(size: 13, weight: isOn ? .semibold : .regular))
                        .frame(maxWidth: .infinity)
                        .frame(height: 28)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(isOn ? AnyShapeStyle(Theme.raised) : AnyShapeStyle(.clear))
                            .shadow(color: .black.opacity(isOn ? 0.16 : 0), radius: 1.5, y: 1))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.sunken))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

/// The save folder, with a button to pick another one.
struct FolderRow: View {
    let isMusic: Bool
    @AppStorage(Pref.videoFolder) private var videoFolder = ""
    @AppStorage(Pref.musicFolder) private var musicFolder = ""

    var body: some View {
        // Reading both keeps the row in step with Settings.
        let _ = (videoFolder, musicFolder)
        Button(action: choose) {
            HStack(spacing: 9) {
                Image(systemName: "folder").foregroundStyle(Theme.quiet)
                Text(Pref.display(Pref.folder(forMusic: isMusic))).lineLimit(1).truncationMode(.head)
                Spacer(minLength: 4)
                Text("Change").foregroundStyle(Theme.quiet)
            }
            .font(.system(size: 13))
            .padding(.horizontal, 12)
            .frame(height: 38)
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.line))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Save to \(Pref.display(Pref.folder(forMusic: isMusic))). Change")
    }

    private func choose() {
        guard let folder = FolderPicker.pick(startingAt: Pref.folder(forMusic: isMusic)) else { return }
        if isMusic { musicFolder = folder.path(percentEncoded: false) } else { videoFolder = folder.path(percentEncoded: false) }
    }
}

/// The same choice for the narrow strip under a list.
struct FolderButton: View {
    let isMusic: Bool
    @AppStorage(Pref.videoFolder) private var videoFolder = ""
    @AppStorage(Pref.musicFolder) private var musicFolder = ""

    var body: some View {
        let _ = (videoFolder, musicFolder)
        let folder = Pref.folder(forMusic: isMusic)
        Button {
            guard let picked = FolderPicker.pick(startingAt: folder) else { return }
            if isMusic { musicFolder = picked.path(percentEncoded: false) } else { videoFolder = picked.path(percentEncoded: false) }
        } label: {
            Label(Pref.display(folder), systemImage: "folder").lineLimit(1).truncationMode(.head)
        }
        .buttonStyle(QuietButton())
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

/// Two columns that become one scrolling column when the window is narrow.
struct OptionsLayout<Choices: View, Saving: View, Action: View>: View {
    let gel: Gel
    @ViewBuilder let choices: Choices
    @ViewBuilder let saving: Saving
    @ViewBuilder let action: Action

    var body: some View {
        HStack(alignment: .top, spacing: 28) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) { choices }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 20)
            }
            .scrollIndicators(.automatic)
            VStack(spacing: 14) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 13) { saving }
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.automatic)
                action
            }
            .frame(width: 280)
            .padding(.vertical, 20)
        }
        .padding(.horizontal, 26)
        .toggleStyle(.checkbox)
        .tint(gel.fill)
        .font(.system(size: 13.5))
    }
}

// MARK: - Video

struct VideoOptionsPanel: View {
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

    private let gel = Gel.velvet
    private var container: VideoContainer { VideoContainer(rawValue: containerName) ?? .mp4 }
    private var picked: VideoQuality? { media.qualities.first { $0.shortSide == desk.quality } }

    var body: some View {
        OptionsLayout(gel: gel) {
            HStack {
                PanelTitle("Quality")
                Spacer()
                if media.versions.count > 1 {
                    Toggle("Show every version", isOn: $showVersions)
                        .foregroundStyle(Theme.quiet)
                        .onChange(of: showVersions) { desk.version = nil }
                }
            }
            if showVersions { versionRows } else { qualityRows }
            if needsConversionHint { conversionHint }
        } saving: {
            PanelTitle("Save")
            Segments(options: VideoContainer.allCases.map { ($0.rawValue, $0.label) }, selection: $containerName, label: "File type")
                .disabled(desk.gif && desk.clipOn)
            Text(formatNote)
                .font(.system(size: 12)).foregroundStyle(Theme.quiet)
            Toggle("Chapters and cover image", isOn: $extras)
            Toggle("Subtitles", isOn: $subtitles).disabled(desk.clipOn)
            if media.isYouTube { Toggle("Cut out sponsor segments", isOn: $skipSponsors).disabled(desk.clipOn) }
            ClipEditor(gel: gel, duration: media.duration, allowsGIF: true)
            FolderRow(isMusic: false)
        } action: {
            Button(buttonTitle, action: download)
                .buttonStyle(FilledButton(gel: gel, large: true))
                .keyboardShortcut(.defaultAction)
        }
    }

    private var formatNote: String {
        if desk.gif, desk.clipOn { return "Saved as a looping GIF" }
        // An MP4 can hold newer kinds of video that not every app understands.
        guard container == .mp4, let codec = pickedCodec, !codec.playsEverywhereOnMac else { return container.note }
        if needsConversionHint { return convertForApple ? container.note : "\(codec.label), for IINA, VLC and browsers" }
        return "\(codec.label), opens in QuickTime on this Mac"
    }

    private var buttonTitle: String {
        if desk.clipOn { return desk.gif ? "Make the GIF" : "Download clip" }
        if let version = desk.version { return "Download \(VideoQuality.name(for: version.nominal ?? 0)) \(version.video?.label ?? "")" }
        return "Download \(picked?.name ?? "video")"
    }

    // MARK: Simple list

    @ViewBuilder
    private var qualityRows: some View {
        let qualities = media.qualities
        let largest = Double(qualities.compactMap(\.bytes).max() ?? 1)
        let best = qualities.first(where: \.hasMacCodec)?.shortSide
        ChoiceList { barWidth in
            ForEach(qualities) { quality in
                ChoiceRow(gel: gel,
                          name: quality.name,
                          note: note(for: quality, isBestForMac: quality.shortSide == best, isSmallest: quality.id == qualities.last?.id && qualities.count > 1),
                          size: quality.bytes.map(Wording.bytes) ?? "Unknown",
                          share: Double(quality.bytes ?? 0) / largest,
                          isSelected: desk.quality == quality.shortSide,
                          barWidth: barWidth) {
                    desk.quality = quality.shortSide
                    UserDefaults.standard.set(quality.shortSide, forKey: Pref.quality)
                }
            }
        }
    }

    private func note(for quality: VideoQuality, isBestForMac: Bool, isSmallest: Bool) -> String {
        if isBestForMac { return "Best for Mac" }
        var parts: [String] = []
        if let fps = quality.fps, fps > 30 { parts.append("\(fps) fps") }
        if quality.isHDR { parts.append("HDR") }
        if parts.isEmpty, isSmallest { parts.append("Smallest file") }
        return parts.joined(separator: ", ")
    }

    // MARK: Every version

    @ViewBuilder
    private var versionRows: some View {
        let versions = media.versions
        let largest = Double(versions.compactMap(\.bytes).max() ?? 1)
        ChoiceList { barWidth in
            ForEach(versions) { stream in
                let lines = VideoQuality.name(for: stream.nominal ?? 0)
                ChoiceRow(gel: gel,
                          name: lines,
                          note: versionNote(stream),
                          size: stream.bytes.map(Wording.bytes) ?? "Unknown",
                          share: Double(stream.bytes ?? 0) / largest,
                          isSelected: desk.version == stream,
                          barWidth: barWidth) {
                    desk.version = stream
                    desk.quality = stream.shortSide
                    if container == .webm, [.h264, .hevc].contains(stream.video ?? .other) { containerName = VideoContainer.mp4.rawValue }
                }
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
        guard container == .mp4, !(desk.gif && desk.clipOn), let codec = pickedCodec, !codec.playsEverywhereOnMac else { return false }
        return !(codec == .av1 && VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1))
    }

    private var conversionHint: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle.fill").foregroundStyle(Theme.warning)
            VStack(alignment: .leading, spacing: 6) {
                Text("YouTube stores this size as \(pickedCodec?.label ?? "AV1"), which QuickTime on this Mac can't open. IINA and VLC can.")
                    .fixedSize(horizontal: false, vertical: true)
                Toggle("Convert it for QuickTime and Photos (takes longer)", isOn: $convertForApple)
            }
        }
        .font(.system(size: 12.5))
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.sunken))
        .padding(.top, 6)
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
        options.gif = desk.clipOn && desk.gif
        if options.gif { options.shortSide = min(desk.quality ?? 720, 720) }
        model.download([DownloadRequest(page: media.page, title: media.title, subtitle: media.channel, artwork: media.artwork,
                                        duration: options.clip?.length ?? media.duration, isYouTube: media.isYouTube,
                                        work: .video(options), folder: Pref.folder(forMusic: false))])
    }
}

// MARK: - Audio

struct AudioOptionsPanel: View {
    let media: MediaInfo
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var desk: MediaDesk
    @AppStorage(Pref.audioFormat) private var formatName = AudioFormat.m4a.rawValue
    @AppStorage(Pref.bitrate) private var bitrate = 320
    @AppStorage(Pref.extras) private var extras = true
    @AppStorage(Pref.skipSponsors) private var skipSponsors = false

    private let gel = Gel.peacock
    private var format: AudioFormat { AudioFormat(rawValue: formatName) ?? .m4a }
    private var canSplit: Bool { media.chapters.count > 1 && format != .ringtone }

    var body: some View {
        OptionsLayout(gel: gel) {
            PanelTitle("Format")
            let largest = AudioFormat.allCases.map(bytes).max() ?? 1
            ChoiceList(nameWidth: 74) { barWidth in
                ForEach(AudioFormat.allCases) { option in
                    ChoiceRow(gel: gel, name: option.label, note: option.note, size: Wording.bytes(Int64(bytes(option))),
                              share: bytes(option) / largest, isSelected: option == format, nameWidth: 74, barWidth: barWidth) { formatName = option.rawValue }
                    if option == .mp3, format == .mp3 {
                        Segments(options: AudioFormat.bitrates.map { ($0, "\($0) kbit/s") }, selection: $bitrate, label: "MP3 quality")
                            .padding(.leading, 40)
                            .padding(.vertical, 4)
                    }
                }
            }
            Text("YouTube sound is already compressed. Bigger files don't sound better.")
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.quiet)
                .padding(.top, 4)
                .padding(.leading, 12)
        } saving: {
            PanelTitle("Save")
            Toggle("Cover image and details", isOn: $extras).disabled(!format.holdsArtwork)
            if canSplit {
                Toggle("One song per chapter (\(media.chapters.count))", isOn: $desk.splitChapters).disabled(desk.clipOn)
            }
            if media.isYouTube { Toggle("Cut out talking and sponsors", isOn: $skipSponsors).disabled(desk.splitChapters || desk.clipOn) }
            ClipEditor(gel: gel, duration: media.duration, allowsGIF: false, isRingtone: format == .ringtone)
            FolderRow(isMusic: true)
        } action: {
            Button(buttonTitle, action: download)
                .buttonStyle(FilledButton(gel: gel, large: true))
                .keyboardShortcut(.defaultAction)
        }
    }

    private var buttonTitle: String {
        if format == .ringtone { return "Make the ringtone" }
        if canSplit, desk.splitChapters, !desk.clipOn { return "Download \(media.chapters.count) songs" }
        return "Download \(format.label)"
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
        options.clip = desk.clipOn || format == .ringtone ? desk.clip : nil
        options.splitChapters = canSplit && desk.splitChapters && !desk.clipOn
        options.skipSponsors = skipSponsors && !options.splitChapters && options.clip == nil
        model.download([DownloadRequest(page: media.page, title: media.song ?? media.title, subtitle: media.artist ?? media.channel,
                                        artwork: media.artwork, duration: options.clip?.length ?? media.duration, isYouTube: media.isYouTube,
                                        work: .audio(options), folder: Pref.folder(forMusic: true),
                                        chapters: options.splitChapters ? media.chapters : [], album: media.album)])
    }
}

// MARK: - Clips

/// Picks a part of a video or song by dragging two handles or typing times.
struct ClipEditor: View {
    let gel: Gel
    let duration: Double?
    let allowsGIF: Bool
    var isRingtone = false
    @EnvironmentObject private var desk: MediaDesk

    private var isOpen: Bool { desk.clipOn || isRingtone }

    var body: some View {
        if let duration, duration > 3 {
            VStack(alignment: .leading, spacing: 9) {
                if isRingtone {
                    Text("Pick up to 40 seconds").font(.system(size: 13.5))
                } else {
                    Toggle("Just a part of it", isOn: $desk.clipOn.animation(.snappy(duration: 0.25)))
                }
                if isOpen {
                    RangeSlider(gel: gel, range: $desk.clip, limits: 0...duration, longest: isRingtone ? AudioFormat.ringtoneLimit : nil)
                        .frame(height: 26)
                    HStack {
                        TimeField(label: "Start", value: $desk.clip.start, limits: 0...max(0, desk.clip.end - 0.5))
                        Spacer()
                        Text(Wording.clock(desk.clip.length)).font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.quiet)
                        Spacer()
                        TimeField(label: "End", value: $desk.clip.end, limits: min(duration, desk.clip.start + 0.5)...duration)
                    }
                    if allowsGIF {
                        Toggle(desk.clip.length <= 30 ? "Save as a GIF" : "Save as a GIF (30 seconds at most)", isOn: $desk.gif)
                            .disabled(desk.clip.length > 30)
                            .onChange(of: desk.clip) { if desk.clip.length > 30 { desk.gif = false } }
                    }
                }
            }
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
            .textFieldStyle(.roundedBorder)
            .font(.system(size: 12.5))
            .monospacedDigit()
            .multilineTextAlignment(.center)
            .frame(width: 72)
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

struct RangeSlider: View {
    let gel: Gel
    @Binding var range: ClipRange
    let limits: ClosedRange<Double>
    var longest: Double?

    private let handle: CGFloat = 18

    var body: some View {
        GeometryReader { space in
            let track = max(1, space.size.width - handle)
            let length = max(0.1, limits.upperBound - limits.lowerBound)
            let left = track * (range.start - limits.lowerBound) / length
            let right = track * (range.end - limits.lowerBound) / length
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.track).frame(height: 6).padding(.horizontal, handle / 2)
                Capsule().fill(gel.beam).frame(width: max(6, right - left), height: 6).offset(x: left + handle / 2)
                knob("Clip start", range.start).offset(x: left)
                    .gesture(drag(track, length) { value in
                        range.start = min(value, range.end - 0.5)
                        if let longest, range.length > longest { range.end = range.start + longest }
                    })
                    .accessibilityAdjustableAction { step in
                        range.start = min(range.end - 0.5, max(limits.lowerBound, range.start + (step == .increment ? 1 : -1)))
                    }
                knob("Clip end", range.end).offset(x: right)
                    .gesture(drag(track, length) { value in
                        range.end = max(value, range.start + 0.5)
                        if let longest, range.length > longest { range.start = range.end - longest }
                    })
                    .accessibilityAdjustableAction { step in
                        range.end = max(range.start + 0.5, min(limits.upperBound, range.end + (step == .increment ? 1 : -1)))
                    }
            }
            .frame(maxHeight: .infinity)
            .coordinateSpace(name: "range")
        }
    }

    private func knob(_ label: String, _ value: Double) -> some View {
        Circle()
            .fill(.white)
            .overlay(Circle().strokeBorder(.black.opacity(0.14)))
            .shadow(color: .black.opacity(0.28), radius: 2.5, y: 1)
            .frame(width: handle, height: handle)
            .contentShape(Circle().inset(by: -6))
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityValue(Wording.clock(value))
    }

    private func drag(_ track: CGFloat, _ length: Double, _ move: @escaping (Double) -> Void) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("range")).onChanged { change in
            let place = (change.location.x - handle / 2) / track
            move(limits.lowerBound + min(1, max(0, place)) * length)
        }
    }
}
