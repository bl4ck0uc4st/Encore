import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @LocalState private var dropping = false

    var body: some View {
        NavigationSplitView {
            Sidebar()
                .toolbar(removing: .sidebarToggle)
                // The width only counts when it's the outermost setting of the column.
                .navigationSplitViewColumnWidth(min: 208, ideal: 216, max: 260)
        } detail: {
            ZStack(alignment: .bottom) {
                screen
                ToastBar()
                    .padding(.bottom, 22)
            }
            .background(Theme.window)
        }
        .frame(minWidth: 940, minHeight: 640)
        // Buttons behind the stage would still answer to Return and Escape.
        .disabled(model.stage != nil)
        .overlay {
            if let stage = model.stage {
                StageView(stage: stage, leave: model.leaveStage)
                    .ignoresSafeArea()
                    .transition(.opacity)
            }
        }
        .overlay { if dropping { DropHint(gel: model.section.gel) } }
        .onDrop(of: [.url, .plainText, .utf8PlainText], isTargeted: $dropping, perform: accept)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: dropping)
        .sheet(isPresented: $model.showSetup) { SetupSheet().environmentObject(model).environmentObject(model.tools) }
        .sheet(isPresented: $model.showUninstall) { UninstallSheet().environmentObject(model) }
        .sheet(isPresented: $model.showPhone) { PhoneSheet().environmentObject(model).environmentObject(model.phone) }
        .confirmationDialog("You already have this.", isPresented: hasDuplicate, titleVisibility: .visible, presenting: model.duplicate) { item in
            Button("Show in Finder") { model.reveal(item) }
            Button("Download Again") { model.downloadAgain() }
            Button("Cancel", role: .cancel) {}
        } message: { item in
            Text("“\(item.title)” was saved on \(item.date.formatted(date: .abbreviated, time: .omitted)).")
        }
        .onChange(of: model.section) { model.rememberSection() }
    }

    private var hasDuplicate: Binding<Bool> {
        Binding(get: { model.duplicate != nil }, set: { if !$0 { model.duplicate = nil } })
    }

    @ViewBuilder
    private var screen: some View {
        switch model.section {
        case .video: MediaScreen(isAudio: false).environmentObject(model.desk)
        case .audio: MediaScreen(isAudio: true).environmentObject(model.desk)
        case .spotify: SpotifyScreen().environmentObject(model.spotify)
        case .downloads: DownloadsScreen().environmentObject(model.queue).environmentObject(model.history)
        }
    }

    private func accept(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        if provider.canLoadObject(ofClass: URL.self) {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url, !url.isFileURL else { return }
                DispatchQueue.main.async { model.open(text: url.absoluteString) }
            }
            return true
        }
        if provider.canLoadObject(ofClass: String.self) {
            _ = provider.loadObject(ofClass: String.self) { text, _ in
                guard let text else { return }
                DispatchQueue.main.async { model.open(text: text) }
            }
            return true
        }
        return false
    }
}

private struct DropHint: View {
    let gel: Gel

    var body: some View {
        ZStack {
            Rectangle().fill(.black.opacity(0.45))
            Label("Drop the link", systemImage: "link")
                .font(Theme.poster(34))
                .foregroundStyle(gel.ink)
                .padding(.horizontal, 34)
                .padding(.vertical, 20)
                .background(Capsule().fill(Theme.cream))
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .transition(.opacity)
    }
}

// MARK: - Sidebar

struct Sidebar: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SidebarRow(section: .video)
            SidebarRow(section: .audio)
            SidebarRow(section: .spotify)
            Spacer().frame(height: 14)
            SidebarRow(section: .downloads)
            Spacer(minLength: 0)
            PhoneRow().environmentObject(model.phone)
            SidebarStatus().environmentObject(model.tools)
        }
        .padding(.horizontal, 10)
        .padding(.top, 10)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct SidebarRow: View {
    let section: AppSection
    @EnvironmentObject private var model: AppModel
    @LocalState private var hovering = false

    private var isSelected: Bool { model.section == section }

    var body: some View {
        Button {
            model.section = section
        } label: {
            HStack(spacing: 10) {
                Image(systemName: section.symbol)
                    .font(.system(size: 15, weight: .medium))
                    .frame(width: 22)
                    .foregroundStyle(isSelected ? .white : section.gel.accent)
                Text(section.title)
                    .font(.system(size: 14, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                    .foregroundStyle(isSelected ? .white : .primary)
                Spacer(minLength: 0)
                if section == .downloads { QueueBadge(isSelected: isSelected).environmentObject(model.queue) }
            }
            .padding(.horizontal, 9)
            .frame(height: 38)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(background))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var background: AnyShapeStyle {
        if isSelected { return AnyShapeStyle(section.gel.fill) }
        return AnyShapeStyle(Color.primary.opacity(hovering ? 0.07 : 0))
    }
}

private struct QueueBadge: View {
    let isSelected: Bool
    @EnvironmentObject private var queue: DownloadQueue

    var body: some View {
        let count = queue.unfinished.count
        if count > 0 {
            Text("\(count)")
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
                .fixedSize()
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .foregroundStyle(isSelected ? Color(hex: 0x33040F) : .primary)
                .background(Capsule().fill(isSelected ? AnyShapeStyle(Theme.cream) : AnyShapeStyle(Color.primary.opacity(0.14))))
                .accessibilityLabel(Wording.count(count, "download") + " to go")
        }
    }
}

/// One quiet line about the download tools, which turns into a button when something is wrong.
private struct SidebarStatus: View {
    @EnvironmentObject private var tools: HelperTools
    @EnvironmentObject private var model: AppModel

    var body: some View {
        switch tools.phase {
        case .checking, .ready:
            Text(tools.isUpdating ? "Updating download tools" : "Tools up to date")
                .font(.system(size: 12))
                .foregroundStyle(Theme.quiet)
                .padding(.horizontal, 9)
        case .installing:
            VStack(alignment: .leading, spacing: 6) {
                ProgressView(value: Double(tools.received), total: Double(tools.total)).tint(Gel.velvet.accent)
                Text("Getting download tools").font(.system(size: 12)).foregroundStyle(Theme.quiet)
            }
            .padding(.horizontal, 9)
        case .missing, .failed:
            Button {
                model.showSetup = true
            } label: {
                Label("Finish setting up", systemImage: "wrench.and.screwdriver")
            }
            .buttonStyle(QuietButton())
        }
    }
}

// MARK: - Messages

struct ToastBar: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if let toast = model.toast {
            HStack(spacing: 10) {
                Image(systemName: toast.symbol)
                    .foregroundStyle(toast.isProblem ? Theme.warning : Gel.fern.accent)
                Text(toast.text).lineLimit(2)
                if let item = toast.item {
                    Button("Play") {
                        model.dismissToast()
                        model.play(item)
                    }
                    .buttonStyle(QuietButton())
                }
                if let file = toast.file {
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([file])
                        model.dismissToast()
                    }
                    .buttonStyle(QuietButton())
                }
            }
            .font(.system(size: 13, weight: .medium))
            .padding(.leading, 16)
            .padding(.trailing, toast.file == nil ? 16 : 8)
            .padding(.vertical, toast.file == nil ? 11 : 7)
            .frame(maxWidth: 560)
            .fixedSize(horizontal: true, vertical: false)
            .floatingGlass()
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .id(toast.id)
            .accessibilityElement(children: .combine)
        }
    }
}
