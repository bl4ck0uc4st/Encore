import SwiftUI

/// What's coming in now, and everything saved so far.
struct DownloadsScreen: View {
    enum Filter: Hashable { case all, active, finished }

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var queue: DownloadQueue
    @EnvironmentObject private var history: HistoryStore
    @AppStorage(Pref.downloadsAsList) private var asList = false
    @LocalState private var filter = Filter.all
    @LocalState private var search = ""
    @LocalState private var confirmingClear = false
    @LocalState private var width: CGFloat = 960

    /// Playlists show as one row, single downloads as their own.
    private enum Entry: Identifiable {
        case single(Download)
        case group(GroupInfo, [Download])

        var id: UUID {
            switch self {
            case .single(let item): return item.id
            case .group(let info, _): return info.id
            }
        }
    }

    private var entries: [Entry] {
        var list: [Entry] = []
        var members: [UUID: [Download]] = [:]
        for item in queue.items { if let group = item.request.group { members[group.id, default: []].append(item) } }
        var seen = Set<UUID>()
        for item in queue.items {
            if let group = item.request.group {
                if seen.insert(group.id).inserted { list.append(.group(group, members[group.id] ?? [])) }
            } else if item.phase != .done {
                list.append(.single(item))
            }
        }
        return list
    }

    private var saved: [HistoryItem] {
        search.isEmpty ? history.items
            : history.items.filter { $0.title.localizedCaseInsensitiveContains(search) || $0.subtitle.localizedCaseInsensitiveContains(search) }
    }

    /// Today, yesterday, and everything before.
    private var days: [(name: String, items: [HistoryItem])] {
        let calendar = Calendar.current
        let groups = Dictionary(grouping: saved) { calendar.isDateInToday($0.date) ? 0 : (calendar.isDateInYesterday($0.date) ? 1 : 2) }
        return [(0, "Today"), (1, "Yesterday"), (2, "Earlier")].compactMap { key, name in groups[key].map { (name, $0) } }
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .top), count: min(6, max(3, Int((width - 64) / 215))))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                head.padding(.bottom, 20)
                if queue.items.isEmpty && history.items.isEmpty {
                    nothing
                } else {
                    if filter != .finished { active }
                    if filter != .active { finished }
                }
            }
            .padding(.horizontal, 32)
            .padding(.top, 4)
            .padding(.bottom, 30)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        }
        .scrollIndicators(.automatic)
        .confirmationDialog("Clear the list of saved items?", isPresented: $confirmingClear) {
            Button("Clear List", role: .destructive) { history.clear() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your videos and songs stay in their folders.")
        }
    }

    private var head: some View {
        HStack(spacing: 14) {
            Emblem(symbol: "arrow.down.to.line", tint: .rose)
            VStack(alignment: .leading, spacing: 0) {
                Text("Downloads").headline(28).accessibilityAddTraits(.isHeader)
                QueueLine()
            }
            Spacer(minLength: 12)
            Segments([(Filter.all, "All"), (.active, "Active"), (.finished, "Finished")], selection: $filter, label: "Show", isEven: false).fixedSize()
            if queue.isBusy {
                Button { queue.pauseAll() } label: { Label("Pause all", systemImage: "pause.fill") }.buttonStyle(LineButton(isSmall: true))
            } else if queue.isPaused {
                Button { queue.resumeAll() } label: { Label("Resume all", systemImage: "play.fill") }.buttonStyle(MainButton(isSmall: true))
            }
        }
    }

    // MARK: Now

    @ViewBuilder
    private var active: some View {
        let now = entries
        if !now.isEmpty {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Text("On their way").headline(16).accessibilityAddTraits(.isHeader)
                    CountBadge(count: now.count)
                    Spacer()
                }
                .padding(.horizontal, 17)
                .frame(height: 50)
                ForEach(now) { entry in
                    Rectangle().fill(Theme.line).frame(height: 1)
                    switch entry {
                    case .single(let item): DownloadRow(item: item)
                    case .group(let info, let items): GroupRow(group: info, items: items)
                    }
                }
            }
            .cardStyle(16, lifted: true)
            .padding(.bottom, 24)
        } else if filter == .active {
            quiet("Nothing is downloading right now.")
        }
    }

    // MARK: Saved

    @ViewBuilder
    private var finished: some View {
        if history.items.isEmpty {
            if filter == .finished { quiet("Nothing saved yet.") }
        } else {
            HStack(spacing: 10) {
                FilterField(text: $search)
                Spacer()
                Button("Clear list") { confirmingClear = true }.buttonStyle(WordButton()).padding(.trailing, 6)
                Segments(symbols: [(false, "Pictures", "square.grid.2x2"), (true, "List", "list.bullet")], selection: $asList, label: "Pictures or list", showsNames: false).frame(width: 92)
            }
            .padding(.bottom, 14)
            if saved.isEmpty { quiet("Nothing here matches “\(search)”.") }
            ForEach(days, id: \.name) { day in
                SectionHead(day.name, count: day.items.count).padding(.bottom, 11)
                if asList {
                    LazyVStack(spacing: 0) {
                        ForEach(day.items) { item in
                            if item.id != day.items.first?.id { Rectangle().fill(Theme.line).frame(height: 1) }
                            SavedRow(item: item)
                        }
                    }
                    .cardStyle(16, lifted: true)
                    .padding(.bottom, 24)
                } else {
                    LazyVGrid(columns: columns, spacing: 20) { ForEach(day.items) { SavedTile(item: $0, showsFacts: true) } }.padding(.bottom, 26)
                }
            }
        }
    }

    private func quiet(_ text: String) -> some View {
        Text(text).foregroundStyle(Theme.quiet).frame(maxWidth: .infinity).padding(.vertical, 46)
    }

    private var nothing: some View {
        VStack(spacing: 0) {
            SketchView(sketch: .video, width: 164).padding(.bottom, 16)
            Text("Nothing here yet").headline(28)
            Text("Everything you save shows up here.").font(.app(15)).foregroundStyle(Theme.quiet).padding(.top, 5).padding(.bottom, 22)
            Button { model.openClipboard() } label: { Label("Paste link", systemImage: "doc.on.clipboard") }.buttonStyle(MainButton())
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 90)
    }
}

/// How fast everything together is, and how long it still takes.
private struct QueueLine: View {
    @EnvironmentObject private var queue: DownloadQueue

    var body: some View {
        // Totals change with every report, so this view listens to the queue's steady pulse.
        let _ = queue.pulse
        Text(line).font(.app(13.5)).monospacedDigit().foregroundStyle(Theme.quiet).lineLimit(1)
    }

    private var line: String {
        guard queue.isBusy else { return queue.isPaused ? "Paused. Pick up where you left off." : "Nothing is downloading right now." }
        var parts = ["\(queue.unfinished.count) to go"]
        if queue.totalSpeed > 0 { parts.append(Wording.speed(queue.totalSpeed)) }
        if let left = queue.secondsLeft { parts.append("about " + Wording.timeLeft(left)) }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Rows

/// Picture, title with a percentage, a line that fills up, and two facts under it.
private struct ProgressRow<Buttons: View>: View {
    let artwork: [URL?]
    let symbol: String
    let title: String
    let detail: String
    let status: String
    let fraction: Double
    var isResting = false
    var isProblem = false
    @ViewBuilder let buttons: Buttons

    var body: some View {
        HStack(spacing: 16) {
            Artwork(artwork, symbol: symbol).frame(width: 116, height: 65).rounded(11)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(title).font(.app(14.5, .bold)).tracking(-0.2).lineLimit(1)
                    Spacer(minLength: 0)
                    if !isProblem { Text("\(Int(min(1, max(0, fraction)) * 100))%").font(.app(14, .bold)).monospacedDigit() }
                }
                if !isProblem { ProgressLine(fraction: fraction, isResting: isResting).padding(.vertical, 7) }
                HStack(spacing: 14) {
                    Text(detail).lineLimit(1)
                    Spacer(minLength: 0)
                    if !isProblem { Text(status).lineLimit(1).layoutPriority(1) }
                }
                .foregroundStyle(Theme.quiet)
                if isProblem { Text(status).foregroundStyle(Theme.warning).lineLimit(2).padding(.top, 3) }
            }
            .font(.app(12.5))
            .monospacedDigit()
            HStack(spacing: 6) { buttons }
        }
        .padding(.leading, 16)
        .padding(.trailing, 14)
        .padding(.vertical, 13)
    }
}

private struct DownloadRow: View {
    @ObservedObject var item: Download
    @EnvironmentObject private var queue: DownloadQueue

    private var problem: Problem? { if case .failed(let problem) = item.phase { return problem } else { return nil } }

    /// The percentage has its own place, so the line says everything else.
    private var status: String {
        guard case .downloading = item.phase else { return item.phase == .paused ? "Paused" : item.status }
        return [item.speed.map(Wording.speed), item.secondsLeft.map(Wording.timeLeft)].compactMap { $0 }.joined(separator: ", ")
    }

    private var detail: String {
        if let total = item.total, total > 0, item.phase == .downloading || item.phase == .paused {
            return "\(item.request.summary), \(Wording.bytes(item.received)) of \(Wording.bytes(total))"
        }
        return [item.request.summary, item.request.subtitle].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    var body: some View {
        ProgressRow(artwork: [item.artwork], symbol: item.request.isVideo ? "movieclapper" : "music.note", title: item.request.title, detail: detail, status: problem?.message ?? status,
                    fraction: item.fraction, isResting: !item.phase.isRunning, isProblem: problem != nil) {
            if let problem {
                if problem.wantsSignIn {
                    Button("Sign-in settings") { SettingsWindow.shared.show(.downloads) }.buttonStyle(LineButton(isSmall: true))
                }
                if problem.canRetry { Button("Try again") { queue.retry(item) }.buttonStyle(LineButton(isSmall: true)) }
                if !problem.details.isEmpty { CopyDetailsButton(problem: problem).buttonStyle(LineButton(isSmall: true)) }
            } else if item.phase == .paused {
                RoundButton(symbol: "play.fill", label: "Resume", isFilled: true) { queue.resume(item) }
            } else {
                RoundButton(symbol: "pause.fill", label: "Pause", isFilled: true) { queue.pause(item) }
            }
            RoundButton(symbol: "xmark", label: "Stop and remove") { queue.cancel(item) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(item.request.title)
        .accessibilityValue(item.status)
        .contextMenu {
            Button("Copy Link") { item.request.page.copy() }
            Button("Open Page") { NSWorkspace.shared.open(item.request.page) }
            Divider()
            Button("Remove", role: .destructive) { queue.cancel(item) }
        }
    }
}

private struct GroupRow: View {
    let group: GroupInfo
    let items: [Download]
    @EnvironmentObject private var queue: DownloadQueue
    @LocalState private var isOpen = false

    private var done: Int { items.filter { $0.phase == .done }.count }
    private var failed: [Download] { items.filter { if case .failed = $0.phase { return true } else { return false } } }
    private var active: Bool { items.contains { $0.phase.isRunning || $0.phase == .waiting } }
    private var word: String { items.first?.request.isVideo == true ? "video" : "song" }

    var body: some View {
        // Songs finish quickly, so the row follows the queue instead of every single song.
        let _ = queue.pulse
        let fraction = items.isEmpty ? 0 : items.reduce(0) { $0 + ($1.phase == .done ? 1 : $1.fraction) } / Double(items.count)
        VStack(spacing: 0) {
            ProgressRow(artwork: [group.artwork, items.first?.artwork], symbol: "music.note.list", title: group.name, detail: "\(done) of \(Wording.count(items.count, word))",
                        status: status, fraction: fraction, isResting: !active) {
                if !failed.isEmpty, !active { Button("Try again") { queue.retryFailed(in: group.id) }.buttonStyle(LineButton(isSmall: true)) }
                RoundButton(symbol: isOpen ? "chevron.up" : "chevron.down", label: isOpen ? "Hide \(word)s" : "Show \(word)s") {
                    withAnimation(.snappy(duration: 0.25)) { isOpen.toggle() }
                }
                if active {
                    RoundButton(symbol: "pause.fill", label: "Pause", isFilled: true) { items.forEach(queue.pause) }
                } else if items.contains(where: { $0.phase == .paused }) {
                    RoundButton(symbol: "play.fill", label: "Resume", isFilled: true) { items.forEach(queue.resume) }
                }
                RoundButton(symbol: "xmark", label: "Stop and remove") { queue.cancelGroup(group.id) }
            }
            if isOpen {
                LazyVStack(spacing: 0) { ForEach(items) { SongLine(item: $0) } }
                    .padding(.leading, 148)
                    .padding(.trailing, 20)
                    .padding(.bottom, 12)
            }
        }
    }

    private var status: String {
        if !failed.isEmpty { return "\(failed.count) didn't work" }
        guard active else { return "Paused" }
        let now = items.filter(\.phase.isRunning).count
        return now > 1 ? "\(now) at once" : "Downloading"
    }
}

private struct SongLine: View {
    @ObservedObject var item: Download
    @EnvironmentObject private var queue: DownloadQueue

    var body: some View {
        HStack(spacing: 10) {
            symbol.frame(width: 16)
            Text(item.request.title).font(.app(13, .semibold)).lineLimit(1)
            Text(item.request.subtitle).font(.app(12.5)).foregroundStyle(Theme.quiet).lineLimit(1)
            Spacer(minLength: 8)
            if case .failed(let problem) = item.phase {
                Text(problem.message).font(.app(12.5)).foregroundStyle(Theme.warning).lineLimit(1).help(problem.message)
                Button("Try again") { queue.retry(item) }.buttonStyle(WordButton())
            } else if item.phase != .done, item.phase != .waiting {
                Text(item.status).font(.app(12.5)).monospacedDigit().foregroundStyle(Theme.quiet).lineLimit(1)
            }
        }
        .frame(minHeight: 29)
    }

    @ViewBuilder
    private var symbol: some View {
        switch item.phase {
        case .done: Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Tint.green.ink).accessibilityLabel("Saved")
        case .failed: Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11)).foregroundStyle(Theme.warning).accessibilityLabel("Didn't work")
        case .waiting, .paused: Image(systemName: "clock").font(.system(size: 11)).foregroundStyle(Theme.faint).accessibilityLabel("Waiting")
        default: ProgressView().controlSize(.mini)
        }
    }
}

private struct SavedRow: View {
    let item: HistoryItem
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var history: HistoryStore
    @LocalState private var hovering = false

    var body: some View {
        let isHere = item.exists
        HStack(spacing: 14) {
            Artwork([item.artworkURL], symbol: item.kind == .video ? "movieclapper" : "music.note")
                .frame(width: 84, height: 47)
                .overlay {
                    if isHere, hovering {
                        ZStack {
                            Color(hex: 0x14051E, opacity: 0.42)
                            Image(systemName: "play.fill").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                        }
                    }
                }
                .rounded(9)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).font(.app(14, .bold)).tracking(-0.2).lineLimit(1)
                Text(item.subtitle).font(.app(12.5)).foregroundStyle(Theme.quiet).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(isHere ? item.summary : "Moved or deleted").foregroundStyle(isHere ? Theme.quiet : Theme.warning).lineLimit(1).frame(width: 110, alignment: .leading)
            Text(Wording.bytes(item.bytes)).monospacedDigit().foregroundStyle(Theme.quiet).frame(width: 66, alignment: .trailing)
            Text(item.date.formatted(.relative(presentation: .named))).foregroundStyle(Theme.quiet).lineLimit(1).frame(width: 106, alignment: .trailing)
            HStack(spacing: 2) {
                if AppleMusic.canAdd(item), isHere { RoundButton(symbol: "music.note", label: "Add to Apple Music") { Task { await model.sendToAppleMusic(item) } } }
                RoundButton(symbol: "folder", label: "Show in Finder") { model.reveal(item) }
                RoundButton(symbol: "xmark", label: "Remove from this list") { history.remove(item) }
            }
            .frame(width: 108, alignment: .trailing)
        }
        .font(.app(13))
        .padding(.leading, 12)
        .padding(.trailing, 10)
        .frame(height: 66)
        .background(hovering ? Theme.hover : .clear)
        .contentShape(Rectangle())
        .onTapGesture { if isHere { model.play(item) } }
        .onDrag { item.provider }
        .onHover { hovering = $0 }
        .contextMenu { SavedMenu(item: item) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(item.title)
        .accessibilityAction(named: "Play") { if isHere { model.play(item) } }
    }
}
