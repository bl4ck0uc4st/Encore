import SwiftUI

/// The video on the cutting table: its parts, what the timeline shows, and how it will be saved.
@MainActor
final class TrimDesk: ObservableObject {
    enum Saving: String, CaseIterable { case video, sound, gif }
    enum Side: Hashable { case parts, chapters, words }

    enum WordsState: Equatable {
        case none, loading, ready([SpokenLine]), failed
    }

    @Published private(set) var media: MediaInfo?
    @Published var plan = TrimPlan(duration: 1)
    @Published var span = TimelineSpan(duration: 1)
    @Published var saving = Saving.video
    /// Several parts become one file.
    @Published var isJoined = false
    @Published var shape = FrameShape.original
    /// Where the slice for another shape sits, from 0 to 1.
    @Published var framing = 0.5
    @Published var quality: Int?
    @Published var side = Side.parts
    @Published private(set) var words = WordsState.none
    @Published private(set) var highlights: [ClipRange] = []
    @Published var isLooping = true { didSet { follow() } }

    /// Set for pictures of the app, in place of the preview.
    private(set) var still: NSImage?

    let player = PreviewPlayer()
    let pictures = TimelinePictures()

    private var listening: Task<Void, Never>?
    private var hasChosenJoining = false

    var duration: Double { plan.duration }

    // MARK: Opening

    /// Lays a video on the table. The same one keeps its parts, so a look at another screen costs nothing.
    func open(_ media: MediaInfo, at moment: (start: Double, end: Double?)? = nil) {
        guard media.id != self.media?.id || media.page != self.media?.page || moment != nil else { return }
        close()
        self.media = media
        let length = max(TrimPlan.shortest, media.duration ?? 0)
        plan = TrimPlan(duration: length)
        span = TimelineSpan(duration: length)
        if let moment, moment.start < length - 1 {
            // Whoever copies a link at a moment wants what comes next.
            plan.choose(ClipRange(start: moment.start, end: min(length, moment.end ?? moment.start + 30)))
            span.reveal(plan.active.range)
        }
        quality = media.quality(upTo: UserDefaults.standard.integer(forKey: Pref.quality))?.shortSide
        if !media.hasPicture { saving = .sound }
        highlights = Highlights.find(in: media.heat)
        pictures.open(media)
        player.open(media.previews, duration: length, at: plan.active.start)
        follow()
    }

    func close() {
        listening?.cancel()
        listening = nil
        player.close()
        pictures.close()
        media = nil
        if saving == .sound { saving = .video }
        isJoined = false
        hasChosenJoining = false
        shape = .original
        framing = 0.5
        side = .parts
        words = .none
        highlights = []
    }

    /// The preview repeats the part that's being worked on.
    private func follow() { player.loop = isLooping && !plan.isWhole ? plan.active.range : nil }

    // MARK: The parts

    /// Every change of the parts comes through here.
    func change(_ work: (inout TrimPlan) -> Void) {
        var next = plan
        work(&next)
        guard next != plan else { return }
        plan = next
        follow()
        if plan.parts.count < 2 { isJoined = false }
    }

    var now: Double { player.clock.now }

    func startHere() {
        let now = now
        change { $0.setStart(now, of: $0.activeID, carrying: true) }
        showIfTiny()
    }

    func endHere() {
        let now = now
        change { $0.setEnd(now, of: $0.activeID, carrying: true) }
        showIfTiny()
    }

    /// Half a minute out of three hours is a hair on the timeline, so that goes closer by itself.
    private func showIfTiny() {
        guard plan.active.length < span.length * 0.03 else { return }
        withAnimation(.snappy(duration: 0.3)) { span.reveal(plan.active.range) }
    }

    /// Splits the part that's playing, or adds one where there's room.
    func cutHere() {
        let now = now
        var cut = TrimPlan.Cut.nothing
        change { cut = $0.makeCut(at: now) }
        // Whoever splits a part mostly wants something out of the middle, and one film in the end.
        if case .split = cut, !hasChosenJoining { isJoined = true }
        if case .add(let range) = cut { withAnimation(.snappy(duration: 0.3)) { span.reveal(range) } }
    }

    func join(_ isOn: Bool) {
        hasChosenJoining = true
        isJoined = isOn
    }

    func removeActive() { change { $0.remove($0.activeID) } }

    /// Picks a stretch from outside, such as a chapter, and shows it.
    func take(_ range: ClipRange, name: String? = nil, asAnother: Bool = false) {
        withAnimation(.snappy(duration: 0.3)) {
            change { if asAnother { $0.add(range, name: name) } else { $0.choose(range, name: name) } }
            span.reveal(range)
        }
        player.seek(to: range.start)
    }

    func takeAllChapters() {
        guard let media else { return }
        withAnimation(.snappy(duration: 0.3)) {
            change { $0.replace(with: media.chapters.map { (ClipRange(start: $0.start, end: $0.end), $0.title) }) }
            span.showAll()
        }
        hasChosenJoining = true
        isJoined = false
        side = .parts
    }

    func startOver() {
        withAnimation(.snappy(duration: 0.3)) {
            change { $0.reset() }
            span.showAll()
        }
        hasChosenJoining = false
    }

    // MARK: Words

    /// Fetched only when someone wants to read them.
    func listen() {
        guard let source = media?.words, listening == nil, words == .none || words == .failed else { return }
        words = .loading
        listening = Task { [weak self] in
            let data = try? await Web.get(source.address)
            let lines = data.map(Words.read) ?? []
            guard !Task.isCancelled, let self else { return }
            self.words = lines.isEmpty ? .failed : .ready(lines)
            self.listening = nil
        }
    }

    // MARK: Saving

    /// Several parts in one file are a song, not a ringtone.
    func soundFormat(_ name: String) -> AudioFormat {
        let format = AudioFormat(rawValue: name) ?? .m4a
        return isJoined && format == .ringtone ? .m4a : format
    }

    /// GIFs get huge, and an iPhone doesn't take a longer ringtone.
    func longest(_ format: AudioFormat) -> Double? {
        switch saving {
        case .gif: return 30
        case .sound: return format == .ringtone ? AudioFormat.ringtoneLimit : nil
        case .video: return nil
        }
    }

    func isTooLong(_ format: AudioFormat) -> Bool {
        guard let longest = longest(format) else { return false }
        return isJoined ? plan.total > longest + 0.5 : plan.parts.contains { $0.length > longest + 0.5 }
    }

    /// What will be downloaded, one request per file.
    func requests() -> [DownloadRequest] {
        guard let media else { return [] }
        let isSound = saving == .sound, folder = Pref.folder(forMusic: isSound), defaults = UserDefaults.standard
        let title = isSound ? (media.song ?? media.title) : media.title, maker = isSound ? (media.artist ?? media.channel) : media.channel

        func work(_ clip: ClipRange?, _ parts: [ClipRange]?) -> DownloadRequest.Work {
            if isSound {
                var options = AudioOptions()
                options.format = soundFormat(defaults.string(forKey: Pref.audioFormat) ?? "")
                options.bitrate = defaults.integer(forKey: Pref.bitrate)
                options.extras = defaults.bool(forKey: Pref.extras)
                options.clip = clip
                options.parts = parts
                return .audio(options)
            }
            var options = VideoOptions()
            options.shortSide = quality
            options.extras = defaults.bool(forKey: Pref.extras)
            options.clip = clip
            options.parts = parts
            options.gif = saving == .gif
            if options.gif { options.shortSide = min(quality ?? 720, 720) }
            options.isQuick = saving == .video && parts == nil && shape == .original && defaults.bool(forKey: Pref.quickCut)
            options.shape = shape
            options.framing = framing
            options.ratio = media.ratio
            return .video(options)
        }
        func request(_ title: String, _ length: Double, _ work: DownloadRequest.Work) -> DownloadRequest {
            DownloadRequest(page: media.page, title: title, subtitle: maker, artwork: media.artwork, duration: length, isYouTube: media.isYouTube,
                            work: work, folder: folder, album: isSound ? media.album : nil)
        }

        // Nothing was cut off, so this is an ordinary download.
        if plan.isWhole, saving != .gif, shape == .original { return [request(title, plan.duration, work(nil, nil))] }
        if isJoined, plan.parts.count > 1 { return [request(title, plan.total, work(nil, plan.ranges))] }
        let named = plan.parts.filter { $0.name != nil }.count
        guard named == plan.parts.count, named > 3 else {
            return plan.parts.map { part in request(part.name.map { "\(title), \($0)" } ?? title, part.length, work(part.range, nil)) }
        }
        // All chapters of a video belong together, in a folder of their own and in order.
        let group = GroupInfo(id: UUID(), name: title, artwork: media.artwork, isSpotify: false, count: named)
        return plan.parts.enumerated().map { index, part in
            var item = request(part.name ?? title, part.length, work(part.range, nil))
            item.folder = folder.appending(path: FileNaming.clean(title), directoryHint: .isDirectory)
            item.group = group
            item.position = index + 1
            item.numbersFile = true
            return item
        }
    }

    // MARK: Pictures

    /// For previews and screenshots.
    func pretend(still: NSImage?, words: [SpokenLine], at now: Double) {
        self.still = still
        if !words.isEmpty { self.words = .ready(words) }
        player.pretend(at: now)
    }
}
