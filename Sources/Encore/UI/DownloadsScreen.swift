import SwiftUI

/// What's coming in now, and everything saved so far.
struct DownloadsScreen: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var queue: DownloadQueue
    @EnvironmentObject private var history: HistoryStore
    @LocalState private var search = ""
    @LocalState private var confirmingClear = false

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

    var body: some View {
        if queue.items.isEmpty && history.items.isEmpty {
            nothing
        } else {
            VStack(spacing: 0) {
                DownloadsHeader()
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        let now = entries
                        if !now.isEmpty {
                            PanelTitle("Now").padding(.top, 18).padding(.bottom, 4)
                            ForEach(now) { entry in
                                switch entry {
                                case .single(let item): DownloadRow(item: item)
                                case .group(let info, let items): GroupRow(group: info, items: items)
                                }
                            }
                        }
                        if !history.items.isEmpty {
                            savedTitle
                            ForEach(saved) { SavedRow(item: $0) }
                            if saved.isEmpty { Text("Nothing here matches “\(search)”.").foregroundStyle(Theme.quiet).padding(.vertical, 20) }
                        }
                    }
                    .padding(.horizontal, 26)
                    .padding(.bottom, 24)
                }
            }
            .ignoresSafeArea(edges: .top)
        }
    }

    private var savedTitle: some View {
        HStack(spacing: 10) {
            PanelTitle("Saved")
            Spacer()
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.quiet)
                TextField("Find", text: $search).textFieldStyle(.plain).frame(width: 150)
            }
            .font(.system(size: 13))
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(Capsule().fill(Color.primary.opacity(0.07)))
            Button("Clear list") { confirmingClear = true }.buttonStyle(QuietButton())
        }
        .padding(.top, 22)
        .padding(.bottom, 4)
        .confirmationDialog("Clear the list of saved items?", isPresented: $confirmingClear) {
            Button("Clear List", role: .destructive) { history.clear() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your videos and songs stay in their folders.")
        }
    }

    private var nothing: some View {
        VStack(spacing: 16) {
            Text("Nothing here yet").font(Theme.poster(56, .black))
            Text("Everything you download shows up here.").font(.system(size: 15, weight: .medium))
            Button("Paste a link") { model.section = .video }.buttonStyle(InkButton(gel: .velvet))
        }
        .foregroundStyle(Gel.velvet.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { StageBackdrop(gel: .velvet, spot: Spot(radius: 280)).continuesUnderSidebar().ignoresSafeArea(edges: .vertical) }
    }
}

/// A short stretch of curtain that turns gold from left to right as the whole batch comes in.
private struct DownloadsHeader: View {
    @EnvironmentObject private var queue: DownloadQueue

    var body: some View {
        // Totals change with every report, so this view listens to the queue's steady pulse.
        let _ = queue.pulse
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(Theme.poster(42, .black))
                Text(line).font(.system(size: 14.5, weight: .medium)).foregroundStyle(Theme.cream).monospacedDigit()
            }
            Spacer()
            if queue.isBusy {
                Button("Pause all") { queue.pauseAll() }.buttonStyle(StageButton(isDark: true))
            } else if queue.isPaused {
                Button("Resume all") { queue.resumeAll() }.buttonStyle(StageButton(isStrong: true))
            }
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.55), radius: 5)
        .padding(.horizontal, 28)
        .padding(.top, 12)
        .frame(height: 134)
        .background { ProgressCurtain(gel: .house, progress: queue.overall).continuesUnderSidebar() }
    }

    private var title: String {
        let running = queue.unfinished.count
        if running > 0 { return "\(running) to go" }
        return queue.isPaused ? "Paused" : "All saved"
    }

    private var line: String {
        guard queue.isBusy else { return queue.isPaused ? "Pick up where you left off." : "Nothing is downloading right now." }
        var parts: [String] = []
        if queue.totalSpeed > 0 { parts.append(Wording.speed(queue.totalSpeed)) }
        if let left = queue.secondsLeft { parts.append("about " + Wording.timeLeft(left)) }
        return parts.isEmpty ? "Getting started" : parts.joined(separator: ", ")
    }
}

// MARK: - Rows

private struct RowBox<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 16) { content }
            .padding(.vertical, 9)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.line.opacity(0.6)).frame(height: 1) }
    }
}

private struct RowText: View {
    enum Tone { case plain, moving, problem }

    let title: String
    let detail: String
    let status: String
    var tone = Tone.plain

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 14.5, weight: .semibold)).lineLimit(1)
            Text(detail).font(.system(size: 12.5)).foregroundStyle(Theme.quiet).lineLimit(1)
            Text(status)
                .font(.system(size: 12.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var color: Color {
        switch tone {
        case .plain: return Theme.quiet
        case .moving: return Theme.progress
        case .problem: return Theme.warning
        }
    }
}

private struct DownloadRow: View {
    @ObservedObject var item: Download
    @EnvironmentObject private var queue: DownloadQueue

    private var problem: Problem? { if case .failed(let problem) = item.phase { return problem } else { return nil } }
    private var mode: LitArtwork.Mode {
        switch item.phase {
        case .finishing, .finding, .starting: return .finishing
        case .downloading: return .moving
        default: return .resting
        }
    }

    var body: some View {
        RowBox {
            LitArtwork(urls: [item.artwork], progress: item.fraction, symbol: item.request.isVideo ? "play.rectangle" : "waveform", mode: mode)
                .frame(width: item.request.isVideo ? 128 : 72, height: 72)
                .frame(width: 128)
            RowText(title: item.request.title, detail: [item.request.subtitle, item.request.summary].filter { !$0.isEmpty }.joined(separator: ", "),
                    status: item.status, tone: problem != nil ? .problem : (item.phase.isRunning ? .moving : .plain))
            controls
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(item.status)
        .contextMenu {
            Button("Copy Link") { copy(item.request.page) }
            Button("Open Page") { NSWorkspace.shared.open(item.request.page) }
            Divider()
            Button("Remove", role: .destructive) { queue.cancel(item) }
        }
    }

    @ViewBuilder
    private var controls: some View {
        HStack(spacing: 8) {
            if let problem {
                if problem.canRetry { Button("Try again") { queue.retry(item) }.buttonStyle(QuietButton()) }
                if !problem.details.isEmpty { CopyDetailsButton(problem: problem).buttonStyle(QuietButton()) }
                Button("Remove") { queue.cancel(item) }.buttonStyle(QuietButton())
            } else {
                if item.phase == .paused {
                    IconButton(symbol: "play.fill", label: "Resume") { queue.resume(item) }
                } else {
                    IconButton(symbol: "pause.fill", label: "Pause") { queue.pause(item) }
                }
                IconButton(symbol: "xmark", label: "Cancel") { queue.cancel(item) }
            }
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
            RowBox {
                LitArtwork(urls: [group.artwork, items.first?.artwork], progress: fraction, symbol: "music.note.list", mode: active ? .moving : .resting)
                    .frame(width: 72, height: 72)
                    .frame(width: 128)
                RowText(title: group.name, detail: "\(group.isSpotify ? "Spotify" : "YouTube") playlist, \(Wording.count(items.count, word))",
                        status: status(fraction), tone: active ? .moving : (failed.isEmpty ? .plain : .problem))
                HStack(spacing: 8) {
                    if !failed.isEmpty, !active { Button("Retry failed") { queue.retryFailed(in: group.id) }.buttonStyle(QuietButton()) }
                    IconButton(symbol: isOpen ? "chevron.up" : "chevron.down", label: isOpen ? "Hide \(word)s" : "Show \(word)s") {
                        withAnimation(.snappy(duration: 0.25)) { isOpen.toggle() }
                    }
                    if active {
                        IconButton(symbol: "pause.fill", label: "Pause") { items.forEach(queue.pause) }
                    } else if items.contains(where: { $0.phase == .paused }) {
                        IconButton(symbol: "play.fill", label: "Resume") { items.forEach(queue.resume) }
                    }
                    IconButton(symbol: "xmark", label: "Cancel") { queue.cancelGroup(group.id) }
                }
            }
            if isOpen {
                LazyVStack(spacing: 0) { ForEach(items) { SongLine(item: $0) } }
                    .padding(.leading, 144)
                    .padding(.vertical, 6)
            }
        }
    }

    private func status(_ fraction: Double) -> String {
        var parts = ["\(done) of \(items.count) saved"]
        if active { parts.insert("\(Int(fraction * 100))%", at: 0) }
        if !failed.isEmpty { parts.append("\(failed.count) didn't work") }
        return parts.joined(separator: ", ")
    }
}

private struct SongLine: View {
    @ObservedObject var item: Download
    @EnvironmentObject private var queue: DownloadQueue

    var body: some View {
        HStack(spacing: 10) {
            symbol.frame(width: 16)
            Text(item.request.title).font(.system(size: 13)).lineLimit(1)
            Text(item.request.subtitle).font(.system(size: 12)).foregroundStyle(Theme.quiet).lineLimit(1)
            Spacer(minLength: 8)
            if case .failed(let problem) = item.phase {
                Text(problem.message).font(.system(size: 12)).foregroundStyle(Theme.warning).lineLimit(1).help(problem.message)
                Button("Try again") { queue.retry(item) }.buttonStyle(QuietButton())
            } else if item.phase != .done, item.phase != .waiting {
                Text(item.status).font(.system(size: 12)).monospacedDigit().foregroundStyle(Theme.quiet).lineLimit(1)
            }
        }
        .frame(minHeight: 28)
    }

    @ViewBuilder
    private var symbol: some View {
        switch item.phase {
        case .done: Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Gel.fern.accent).accessibilityLabel("Saved")
        case .failed: Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11)).foregroundStyle(Theme.warning).accessibilityLabel("Didn't work")
        case .waiting, .paused: Image(systemName: "clock").font(.system(size: 11)).foregroundStyle(Theme.quiet).accessibilityLabel("Waiting")
        default: ProgressView().controlSize(.mini)
        }
    }
}

private struct SavedRow: View {
    let item: HistoryItem
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var history: HistoryStore

    var body: some View {
        let isHere = item.exists
        RowBox {
            Button {
                if isHere { model.play(item) }
            } label: {
                LitArtwork(urls: [item.artworkURL], progress: isHere ? 1 : 0, symbol: item.kind == .video ? "play.rectangle" : "music.note")
                    .frame(width: item.kind == .video ? 107 : 60, height: 60)
                    .overlay {
                        if isHere {
                            Image(systemName: "play.fill").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                                .frame(width: 30, height: 30).background(Circle().fill(.black.opacity(0.6)))
                        }
                    }
            }
            .buttonStyle(.plain)
            .frame(width: 128)
            .accessibilityLabel("Play \(item.title)")
            RowText(title: item.title, detail: item.subtitle, status: detail(isHere))
            HStack(spacing: 8) {
                if AppleMusic.canAdd(item), isHere {
                    IconButton(symbol: "music.note", label: "Add to Apple Music") { Task { await model.sendToAppleMusic(item) } }
                }
                Button("Show in Finder") { model.reveal(item) }.buttonStyle(QuietButton())
                IconButton(symbol: "xmark", label: "Remove from this list") { history.remove(item) }
            }
        }
        .contentShape(Rectangle())
        .onDrag {
            guard let file = item.firstFile, isHere, let provider = NSItemProvider(contentsOf: file) else { return NSItemProvider() }
            provider.suggestedName = file.lastPathComponent
            return provider
        }
        .contextMenu {
            Button("Play") { model.play(item) }.disabled(!isHere)
            Button("Show in Finder") { model.reveal(item) }
            if AppleMusic.canAdd(item) { Button("Add to Apple Music") { Task { await model.sendToAppleMusic(item) } } }
            if let page = item.page {
                Divider()
                Button("Copy Link") { copy(page) }
                Button("Open Page") { NSWorkspace.shared.open(page) }
            }
            Divider()
            Button("Remove from This List") { history.remove(item) }
        }
    }

    private func detail(_ isHere: Bool) -> String {
        guard isHere else { return "The file was moved or deleted" }
        var parts = [item.summary, Wording.bytes(item.bytes)]
        parts.append(item.date.formatted(.relative(presentation: .named)))
        return parts.joined(separator: ", ")
    }
}

@MainActor
private func copy(_ url: URL) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(url.absoluteString, forType: .string)
}
