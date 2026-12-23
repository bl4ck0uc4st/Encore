import AppKit
import Carbon.HIToolbox
import SwiftUI

/// What came up for the words in the field: videos as cards, songs as a list.
struct SearchScreen: View {
    let page: SearchPage
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var desk: MediaDesk
    @LocalState private var width: CGFloat = 960

    private var isAudio: Bool { page.kind == .songs }
    private var columns: Int { isAudio ? 1 : min(5, max(2, Int((width - 48) / 268))) }

    private var line: String {
        switch page.phase {
        case .looking(let isSlow): return isSlow ? "Still searching. \(page.kind.site) can be slow." : "Searching \(page.kind.site)"
        // When YouTube Music doesn't answer, Audio shows videos.
        default: return page.results.contains(where: \.isSong) ? "Songs on YouTube Music" : "Videos on YouTube"
        }
    }

    var body: some View {
        ScrollViewReader { scroller in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .center, spacing: 14) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(page.words).headline(28).lineLimit(1).accessibilityAddTraits(.isHeader)
                            Text(line).foregroundStyle(Theme.quiet)
                        }
                        Spacer()
                        if page.isLooking { Button("Cancel") { model.goBack() }.buttonStyle(LineButton(isSmall: true)) }
                    }
                    if page.results.isEmpty { waiting } else { results }
                }
                .padding(.horizontal, 32)
                .padding(.top, 4)
                .padding(.bottom, 30)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .onAppear { if let id = desk.picked, id != page.results.first?.id { scroller.scrollTo(id, anchor: .center) } }
            .onChange(of: desk.picked) { if let id = desk.picked { scroller.scrollTo(id) } }
            .onChange(of: page.isLooking) {
                guard !page.isLooking else { return }
                if let first = page.results.first { scroller.scrollTo(first.id, anchor: .top) }
                announce()
            }
        }
        .background { KeyListener(hear: press) }
        .environmentObject(model.queue)
    }

    private var grid: [GridItem] { Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .top), count: columns) }

    private var results: some View {
        Group {
            if isAudio {
                LazyVStack(spacing: 0) {
                    ForEach(page.results) { result in SongRow(result: result, isPicked: result.id == desk.picked).id(result.id) }
                }
                .padding(6)
                .cardStyle(16, lifted: true)
            } else {
                LazyVGrid(columns: grid, spacing: 20) {
                    ForEach(page.results) { result in VideoCard(result: result, isPicked: result.id == desk.picked).id(result.id) }
                }
            }
        }
        .opacity(page.isLooking ? 0.35 : 1)
        .disabled(page.isLooking)
    }

    @ViewBuilder
    private var waiting: some View {
        if isAudio {
            VStack(spacing: 14) {
                ForEach(0..<8, id: \.self) { row in
                    HStack(spacing: 14) {
                        Placeholder(radius: 9).frame(width: 46, height: 46)
                        Placeholder().frame(width: 150 + CGFloat((row * 53) % 120), height: 16)
                        Spacer()
                        Placeholder().frame(width: 40, height: 16)
                    }
                }
            }
            .padding(18)
            .cardStyle(16, lifted: true)
        } else {
            LazyVGrid(columns: grid, spacing: 20) {
                ForEach(0..<(columns * 3), id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 9) {
                        Color.clear.aspectRatio(16 / 9, contentMode: .fit).overlay { Placeholder(radius: 14) }
                        Placeholder().frame(height: 16)
                        Placeholder().frame(width: 110, height: 13)
                    }
                }
            }
        }
    }

    /// The arrow keys move through the results, Return opens one and Command Return saves it.
    private func press(_ event: NSEvent) -> Bool {
        let held = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard !page.isLooking, !page.results.isEmpty, !model.isPlayerOpen, held.isEmpty || held == .command else { return false }
        let place = page.results.firstIndex { $0.id == desk.picked }
        func go(_ steps: Int) {
            let next = (place ?? (steps > 0 ? -steps : 0)) + steps
            // Without a full row above or below, the picked one stays.
            if page.results.indices.contains(next) { desk.picked = page.results[next].id } else if abs(steps) == 1 || place == nil { desk.picked = page.results[max(0, min(page.results.count - 1, next))].id }
        }
        switch Int(event.keyCode) {
        case kVK_UpArrow where held.isEmpty: go(-columns)
        case kVK_DownArrow where held.isEmpty: go(columns)
        case kVK_LeftArrow where held.isEmpty && !isAudio: go(-1)
        case kVK_RightArrow where held.isEmpty && !isAudio: go(1)
        case kVK_Return, kVK_ANSI_KeypadEnter:
            guard let place, !event.isARepeat else { return false }
            if held.isEmpty { model.open(page.results[place]) } else { model.download(page.results[place], asAudio: isAudio) }
        default:
            return false
        }
        return true
    }

    private func announce() {
        guard let window = NSApp.keyWindow, !page.results.isEmpty else { return }
        let news = Wording.count(page.results.count, isAudio ? "song" : "video") + " found"
        NSAccessibility.post(element: window, notification: .announcementRequested,
                             userInfo: [.announcement: news, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }
}

/// Hears keys anywhere in the window, so nothing has to be clicked first. Text fields and sheets keep
/// their keys to themselves.
private struct KeyListener: NSViewRepresentable {
    /// Says whether it had a use for the key.
    let hear: (NSEvent) -> Bool

    final class Ear: NSView {
        var hear: ((NSEvent) -> Bool)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let window = self.window, event.window === window, window.attachedSheet == nil,
                      !(window.firstResponder is NSText), self.hear?(event) == true else { return event }
                return nil
            }
        }
    }

    func makeNSView(context: Context) -> Ear { Ear() }
    func updateNSView(_ ear: Ear, context: Context) { ear.hear = hear }
}

// MARK: - Results

private struct VideoCard: View {
    let result: SearchResult
    let isPicked: Bool
    @EnvironmentObject private var model: AppModel
    @LocalState private var hovering = false

    var body: some View {
        Button { model.open(result) } label: {
            VStack(alignment: .leading, spacing: 0) {
                Color.clear
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay { Artwork([result.thumbnail], symbol: "movieclapper") }
                    .overlay(alignment: .bottomTrailing) { if let duration = result.duration { PictureTag(seconds: duration).padding(8) } }
                    .rounded(14)
                Text(result.title).font(.app(14, .bold)).tracking(-0.2).lineLimit(2).padding(.top, 9)
                Text(result.channel).font(.app(12.5)).foregroundStyle(Theme.quiet).lineLimit(1).padding(.top, 2)
                if !result.note.isEmpty { Text(result.note).font(.app(12.5)).foregroundStyle(Theme.faint).lineLimit(1) }
            }
            .multilineTextAlignment(.leading)
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(isPicked ? Theme.soft : (hovering ? Theme.hover : .clear)))
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(result.spoken)
        .accessibilityHint("Opens it with every quality and format")
        .accessibilityAddTraits(isPicked ? .isSelected : [])
        .overlay(alignment: .topTrailing) {
            SaveButton(result: result, isAudio: false, isOnPicture: true).padding(16).opacity(hovering || isPicked || model.isComing(result, asAudio: false) ? 1 : 0)
        }
        .onHover { hovering = $0 }
        .contextMenu { ResultMenu(result: result, isAudio: false) }
    }
}

private struct SongRow: View {
    let result: SearchResult
    let isPicked: Bool
    @EnvironmentObject private var model: AppModel
    @LocalState private var hovering = false

    var body: some View {
        Button { model.open(result) } label: {
            HStack(spacing: 14) {
                Artwork([result.thumbnail], symbol: "music.note").frame(width: 46, height: 46).rounded(9)
                Text(result.title).font(.app(14.5, .bold)).tracking(-0.2).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                Text(result.channel).foregroundStyle(Theme.quiet).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                Text(result.album ?? result.note).foregroundStyle(Theme.faint).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                Text(result.duration.map(Wording.clock) ?? "").font(.app(13)).monospacedDigit().foregroundStyle(Theme.quiet).frame(width: 52, alignment: .trailing)
            }
            .padding(.leading, 10)
            .padding(.trailing, 62)
            .frame(height: 60)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(isPicked ? Theme.soft : (hovering ? Theme.hover : .clear)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(result.spoken)
        .accessibilityHint("Opens it with every quality and format")
        .accessibilityAddTraits(isPicked ? .isSelected : [])
        .overlay(alignment: .trailing) { SaveButton(result: result, isAudio: true).padding(.trailing, 13) }
        .onHover { hovering = $0 }
        .contextMenu { ResultMenu(result: result, isAudio: true) }
    }
}

private struct ResultMenu: View {
    let result: SearchResult
    let isAudio: Bool
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Button("Open") { model.open(result) }
        Button("Download") { model.download(result, asAudio: isAudio) }
        Divider()
        Button("Copy Link") { result.link.url.copy() }
        Button("Open Page") { NSWorkspace.shared.open(result.link.url) }
    }
}

/// Saves a result with the usual quality or format. A tick means it's in Downloads.
private struct SaveButton: View {
    let result: SearchResult
    let isAudio: Bool
    var isOnPicture = false
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var queue: DownloadQueue
    @LocalState private var hovering = false

    var body: some View {
        let isComing = model.isComing(result, asAudio: isAudio)
        let choice = (isAudio ? "as " : "in ") + UsualChoice.name(asAudio: isAudio)
        let isStrong = isOnPicture || hovering
        Button { model.download(result, asAudio: isAudio) } label: {
            Image(systemName: isComing ? "checkmark" : "arrow.down.to.line")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(isStrong ? Theme.onMain : Theme.softInk)
                .frame(width: 34, height: 34)
                .background(Circle().fill(isStrong ? Theme.main : Theme.soft))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(isComing ? "In Downloads" : "Download \(choice)")
        .accessibilityLabel(isComing ? "\(result.title) is in Downloads" : "Download \(result.title) \(choice)")
    }
}
