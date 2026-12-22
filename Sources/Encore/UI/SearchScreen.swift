import AppKit
import Carbon.HIToolbox
import SwiftUI

/// What came up for the words in the field. The curtain hangs all the way down while the light looks
/// around, and rises when there's something to show.
struct SearchScreen: View {
    let gel: Gel
    let page: SearchPage
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var desk: MediaDesk
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isAudio: Bool { page.kind == .songs }

    var body: some View {
        GeometryReader { space in
            VStack(spacing: 0) {
                SearchStage(gel: gel, page: page, text: $desk.text)
                    .frame(height: page.results.isEmpty ? space.size.height : SearchStage.height)
                    .zIndex(1)
                if !page.results.isEmpty { list.transition(.identity) }
            }
        }
        .ignoresSafeArea(edges: .top)
        .transaction { if reduceMotion { $0.animation = nil } }
        .onChange(of: page.isLooking) { if !page.isLooking { announce() } }
    }

    private var list: some View {
        ScrollViewReader { scroller in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(page.results) { result in
                        ResultRow(result: result, gel: gel, isAudio: isAudio, isPicked: result.id == desk.picked)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
            .onAppear { if let id = desk.picked, id != page.results.first?.id { scroller.scrollTo(id, anchor: .center) } }
            .onChange(of: desk.picked) { if let id = desk.picked { scroller.scrollTo(id) } }
            .onChange(of: page.isLooking) { if !page.isLooking, let first = page.results.first { scroller.scrollTo(first.id, anchor: .top) } }
        }
        .background { KeyListener(hear: press) }
        .environmentObject(model.queue)
        .opacity(page.isLooking ? 0.35 : 1)
        .disabled(page.isLooking)
    }

    /// Up and down move through the results, Return opens one and Command Return saves it.
    private func press(_ event: NSEvent) -> Bool {
        let held = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard !page.isLooking, model.stage == nil, held.isEmpty || held == .command else { return false }
        let place = page.results.firstIndex { $0.id == desk.picked }
        switch Int(event.keyCode) {
        case kVK_UpArrow where held.isEmpty:
            desk.picked = page.results[max(0, (place ?? 0) - 1)].id
        case kVK_DownArrow where held.isEmpty:
            desk.picked = page.results[min(page.results.count - 1, (place ?? -1) + 1)].id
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

// MARK: - The stage

/// The words like a gig poster. While Encore searches, the light sweeps across the curtain, and then it
/// rests on the first few results.
private struct SearchStage: View {
    static let height: CGFloat = 212

    let gel: Gel
    let page: SearchPage
    @Binding var text: String
    @EnvironmentObject private var model: AppModel

    private var isAudio: Bool { page.kind == .songs }
    private var card: CGSize { isAudio ? CGSize(width: 106, height: 106) : CGSize(width: 174, height: 98) }
    private var fan: CGFloat { card.width * (isAudio ? 1.8 : 1.56) }
    private var inset: CGFloat { isAudio ? 72 : 48 }

    private var line: String {
        switch page.phase {
        case .looking(let isSlow): return isSlow ? "Still searching. \(page.kind.site) can be slow." : "Searching \(page.kind.site)"
        // When YouTube Music doesn't answer, Audio shows videos.
        default: return page.results.contains(where: \.isSong) ? "Songs on YouTube Music" : "Videos on YouTube"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            StageBar(text: $text, prompt: LinkField.prompt(isAudio: isAudio), searched: page.words, isBusy: page.isLooking,
                     submit: { model.submit($0) }, back: { model.goBack() })
            if page.results.isEmpty { waiting } else { found }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background {
            GeometryReader { space in StageBackdrop(gel: gel, spot: spot(in: space.size)) }.continuesUnderSidebar()
        }
        .clipped()
    }

    private var waiting: some View {
        VStack(spacing: 14) {
            Spacer()
            Text(page.words)
                .font(Theme.poster(56))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.5)
                .accessibilityAddTraits(.isHeader)
            Text(line).font(.system(size: 14, weight: .medium))
            Button("Cancel") { model.goBack() }.buttonStyle(StageButton())
            Spacer()
            Spacer()
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.35), radius: 6)
        .frame(maxWidth: 620)
        .padding(.horizontal, 40)
    }

    private var found: some View {
        HStack(spacing: isAudio ? 40 : 34) {
            Cards(results: page.results, size: card, spread: (fan - card.width) / 2)
                .frame(width: fan, height: card.height)
                .opacity(page.isLooking ? 0 : 1)
            VStack(alignment: .leading, spacing: 6) {
                Text(page.words)
                    .font(Theme.poster(48))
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

    private func spot(in size: CGSize) -> Spot {
        guard !page.results.isEmpty else { return Spot(radius: 210, isSearching: page.isLooking) }
        let field: CGFloat = 54
        let place = CGPoint(x: inset + fan / 2, y: field + (Self.height - field) / 2)
        return Spot(center: UnitPoint(x: place.x / max(1, size.width), y: place.y / Self.height),
                    radius: isAudio ? 116 : 138, isSearching: page.isLooking)
    }
}

/// The first three results, held into the light like a hand of cards.
private struct Cards: View {
    let results: [SearchResult]
    let size: CGSize
    let spread: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @LocalState private var isOpen = false

    var body: some View {
        ZStack {
            ForEach(Array(results.prefix(3).enumerated()), id: \.element.id) { index, result in
                let side: CGFloat = index == 0 || !isOpen ? 0 : (index == 1 ? -1 : 1)
                Artwork([result.thumbnail], symbol: result.isSong ? "music.note" : "play.rectangle")
                    .frame(width: size.width, height: size.height)
                    .overlay(Color.black.opacity(index == 0 ? 0 : 0.22))
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .shadow(color: .black.opacity(0.42), radius: 9, y: 5)
                    .scaleEffect(index == 0 ? 1 : 0.84)
                    .rotationEffect(.degrees(Double(side) * 8))
                    .offset(x: side * (spread + size.width * 0.08), y: side == 0 ? 0 : 5)
                    .zIndex(Double(-index))
            }
        }
        .onAppear { withAnimation(reduceMotion ? nil : Animation.bouncy(duration: 0.55).delay(0.12)) { isOpen = true } }
        .accessibilityHidden(true)
    }
}

// MARK: - Rows

private struct ResultRow: View {
    let result: SearchResult
    let gel: Gel
    let isAudio: Bool
    let isPicked: Bool
    @EnvironmentObject private var model: AppModel
    @LocalState private var hovering = false

    var body: some View {
        Button {
            model.open(result)
        } label: {
            HStack(spacing: 16) {
                picture
                VStack(alignment: .leading, spacing: 4) {
                    Text(result.title).font(.system(size: 14.5, weight: .semibold)).lineLimit(isAudio ? 1 : 2)
                    if !result.channel.isEmpty { Text(result.channel).font(.system(size: 13)).lineLimit(1) }
                    if !result.note.isEmpty { Text(result.note).font(.system(size: 12.5)).foregroundStyle(Theme.quiet).lineLimit(1) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if isAudio, let duration = result.duration {
                    Text(Wording.clock(duration)).font(.system(size: 13)).monospacedDigit().foregroundStyle(Theme.quiet)
                }
            }
            .multilineTextAlignment(.leading)
            .padding(.leading, 10)
            .padding(.trailing, 64)
            .padding(.vertical, isAudio ? 7 : 9)
            .background(RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(isPicked ? gel.wash : Color.primary.opacity(hovering ? 0.05 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(result.spoken)
        .accessibilityHint("Opens it with every quality and format")
        .accessibilityAddTraits(isPicked ? .isSelected : [])
        .overlay(alignment: .trailing) {
            SaveButton(result: result, gel: gel, isAudio: isAudio, isBright: isPicked || hovering).padding(.trailing, 16)
        }
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Open") { model.open(result) }
            Button("Download") { model.download(result, asAudio: isAudio) }
            Divider()
            Button("Copy Link") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(result.link.url.absoluteString, forType: .string)
            }
            Button("Open Page") { NSWorkspace.shared.open(result.link.url) }
        }
    }

    private var picture: some View {
        Artwork([result.thumbnail], symbol: isAudio ? "music.note" : "play.rectangle")
            .frame(width: isAudio ? 56 : 128, height: isAudio ? 56 : 72)
            .overlay(alignment: .bottomTrailing) {
                if !isAudio, let duration = result.duration { TimeTag(seconds: duration).scaleEffect(0.88, anchor: .bottomTrailing).padding(5) }
            }
            .clipShape(RoundedRectangle(cornerRadius: isAudio ? 7 : 8, style: .continuous))
    }
}

/// Saves a result with the usual quality or format. A tick means it's in Downloads.
private struct SaveButton: View {
    let result: SearchResult
    let gel: Gel
    let isAudio: Bool
    let isBright: Bool
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var queue: DownloadQueue

    var body: some View {
        let isComing = model.isComing(result, asAudio: isAudio)
        let choice = (isAudio ? "as " : "in ") + UsualChoice.name(asAudio: isAudio)
        Button {
            model.download(result, asAudio: isAudio)
        } label: {
            Image(systemName: isComing ? "checkmark" : "arrow.down")
                .font(.system(size: 13.5, weight: .bold))
                .foregroundStyle(isBright ? Color.white : Color.primary)
                .frame(width: 34, height: 34)
                .background(Circle().fill(isBright ? gel.fill : Color.primary.opacity(0.08)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(isComing ? "In Downloads" : "Download \(choice)")
        .accessibilityLabel(isComing ? "\(result.title) is in Downloads" : "Download \(result.title) \(choice)")
    }
}
