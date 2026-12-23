import SwiftUI

/// What's new, and one button that does the rest.
struct UpdateSheet: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var updater: Updater
    @EnvironmentObject private var queue: DownloadQueue
    @AppStorage(Pref.autoUpdate) private var isAutomatic = true

    private static let looks: [(String, Tint)] = [("sparkles", .rose), ("star", .amber), ("checkmark.seal", .green), ("wand.and.stars", .violet), ("bolt", .sky)]

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                UpdateBanner().frame(height: 124)
                Image(nsImage: NSApp.applicationIconImage).resizable().interpolation(.high).frame(width: 100, height: 100).offset(x: 20, y: 40).accessibilityHidden(true)
            }
            .zIndex(1)
            VStack(alignment: .leading, spacing: 0) {
                Text("Encore \(updater.release?.name ?? "") is ready").headline(25)
                Text("You have \(updater.current.description). Your downloads and settings stay as they are.").font(.app(13.5)).foregroundStyle(Theme.quiet).padding(.top, 3)
                notes.padding(.top, 20)
                HStack {
                    Text("Install updates automatically").font(.app(13.5, .semibold)).accessibilityHidden(true)
                    Spacer()
                    Toggle("Install updates automatically", isOn: $isAutomatic).toggleStyle(.switch).labelsHidden().tint(Theme.main)
                }
                .padding(.horizontal, 15)
                .frame(height: 48)
                .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Theme.desk))
                .padding(.top, 20)
                bottom.padding(.top, 18)
            }
            .padding(.top, 50)
            .padding(.horizontal, 30)
            .padding(.bottom, 24)
        }
        .frame(width: 474)
        .background(Theme.card)
        .foregroundStyle(Theme.text)
        .font(.app(14))
        .interactiveDismissDisabled(updater.phase == .installing)
    }

    @ViewBuilder
    private var notes: some View {
        let list = Array((updater.release?.notes ?? []).prefix(5))
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(list.enumerated()), id: \.offset) { index, note in
                    let look = Self.looks[index % Self.looks.count]
                    HStack(alignment: .center, spacing: 13) {
                        Emblem(symbol: look.0, tint: look.1, size: 38)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(note.title).font(.app(14.5, .bold)).tracking(-0.2).lineLimit(2)
                            if !note.text.isEmpty { Text(note.text).font(.app(13)).foregroundStyle(Theme.quiet).lineLimit(2) }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    @ViewBuilder
    private var bottom: some View {
        if case .failed(let problem) = updater.phase {
            VStack(alignment: .leading, spacing: 14) {
                Label(problem.details.isEmpty ? problem.message : problem.details, systemImage: "exclamationmark.triangle.fill")
                    .font(.app(13, .medium)).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Button("Get it from GitHub") { NSWorkspace.shared.open(updater.release?.page ?? AppInfo.repository) }.buttonStyle(WordButton())
                    Spacer()
                    Button("Later") { model.showUpdate = false }.buttonStyle(LineButton()).keyboardShortcut(.cancelAction)
                    Button("Try again") { model.installUpdate() }.buttonStyle(MainButton())
                }
            }
        } else {
            HStack(spacing: 10) {
                if case .fetching(let part) = updater.phase {
                    ProgressLine(fraction: max(0.03, part)).frame(width: 120)
                    Text("\(Int(part * 100))%").font(.app(12.5, .medium)).monospacedDigit().foregroundStyle(Theme.quiet)
                } else if updater.phase == .installing {
                    ProgressView().controlSize(.small)
                } else if queue.isBusy {
                    Text("Downloads carry on afterwards.").font(.app(12.5)).foregroundStyle(Theme.quiet)
                }
                Spacer(minLength: 0)
                Button("Later") { model.showUpdate = false }.buttonStyle(LineButton()).keyboardShortcut(.cancelAction).disabled(updater.phase == .installing)
                Button("Install and reopen") { model.installUpdate() }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction).disabled(updater.phase == .installing)
            }
        }
    }
}

private struct UpdateBanner: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { space in
            if let picture = Assets.scene(scheme == .dark ? "night.jpg" : "day.jpg") {
                let height = space.size.height * 2.1
                Image(nsImage: picture).resizable().interpolation(.high).frame(width: height * 3, height: height)
                    .offset(x: space.size.width - height * 2.62, y: -height * 0.27)
            } else {
                Theme.glow
            }
        }
        .clipped()
        .accessibilityHidden(true)
    }
}

/// The same news in the sidebar.
struct UpdateCard: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var updater: Updater

    var body: some View {
        if updater.hasNews, let release = updater.release {
            VStack(alignment: .leading, spacing: 9) {
                Button { model.showUpdate = true } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Encore \(release.name) is ready").font(.app(13, .bold)).foregroundStyle(Theme.softInk).lineLimit(1)
                        Text("See what's new").font(.app(12)).foregroundStyle(Theme.quiet)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Button { model.installUpdate() } label: { Text(title).frame(maxWidth: .infinity) }
                    .buttonStyle(MainButton(isSmall: true))
                    .disabled(isWorking)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.soft))
        }
    }

    private var isWorking: Bool {
        if case .fetching = updater.phase { return true }
        return updater.phase == .installing
    }

    private var title: String {
        if case .fetching(let part) = updater.phase { return "Getting it, \(Int(part * 100))%" }
        return updater.phase == .installing ? "Installing" : "Install and reopen"
    }
}
