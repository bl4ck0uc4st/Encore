import SwiftUI

/// Lists exactly what goes and what stays before anything is removed.
struct UninstallSheet: View {
    @EnvironmentObject private var model: AppModel
    /// Made-up sizes for the picture in the README.
    var example: [Uninstaller.Part]?
    @LocalState private var parts: [Uninstaller.Part]? = nil
    @LocalState private var includesDownloads = false
    @LocalState private var isWorking = false
    @LocalState private var problem: Problem? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Uninstall Encore").headline(25)
                Text("This is everything it put on your Mac.").foregroundStyle(Theme.quiet)
            }
            if let parts {
                VStack(spacing: 0) {
                    ForEach(parts) { part in
                        row(part)
                        if part.id != parts.last?.id { Rectangle().fill(Theme.line).frame(height: 1) }
                    }
                }
                .padding(.horizontal, 15)
                .cardStyle(15)
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 270)
            }
            Text(includesDownloads ? "Your saved videos and songs move to the Trash with Encore, so you can still take them back."
                                   : "Your saved videos and songs stay in their folders.")
                .font(.app(13)).foregroundStyle(Theme.quiet)
            if let problem {
                Label(problem.details.isEmpty ? problem.message : problem.details, systemImage: "exclamationmark.triangle.fill")
                    .font(.app(13, .medium)).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                Spacer()
                if isWorking { ProgressView().controlSize(.small) }
                Button("Keep Encore") { model.showUninstall = false }.buttonStyle(LineButton()).keyboardShortcut(.cancelAction)
                Button("Uninstall", role: .destructive, action: go).buttonStyle(MainButton())
            }
            .disabled(isWorking || parts == nil)
        }
        .padding(28)
        .frame(width: 540)
        .background(Theme.desk)
        .foregroundStyle(Theme.text)
        .font(.app(14))
        .interactiveDismissDisabled(isWorking)
        .task { if let example { parts = example } else { parts = await Uninstaller.parts(history: model.history.items) } }
    }

    @ViewBuilder
    private func row(_ part: Uninstaller.Part) -> some View {
        HStack(spacing: 12) {
            if part.isOptional {
                Button { includesDownloads.toggle() } label: { Tick(isOn: includesDownloads).contentShape(Rectangle().inset(by: -8)) }
                    .buttonStyle(.plain).disabled(part.bytes == 0).accessibilityLabel(part.title).accessibilityAddTraits(includesDownloads ? .isSelected : [])
            } else {
                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.faint).frame(width: 18).accessibilityLabel("Will be removed")
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(part.title).font(.app(14, .bold))
                Text(part.detail).font(.app(12.5)).foregroundStyle(Theme.quiet)
            }
            Spacer()
            if part.bytes > 0 { Text(Wording.bytes(part.bytes)).font(.app(13)).monospacedDigit().foregroundStyle(Theme.quiet) }
        }
        .frame(height: 56)
    }

    private func go() {
        isWorking = true
        problem = nil
        Task {
            do { try await Uninstaller.run(model: model, includingDownloads: includesDownloads) } catch { problem = Problem.wrap(error) }
            isWorking = false
        }
    }
}
