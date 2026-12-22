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
            Text("Uninstall Encore").font(Theme.poster(30, .black))
            if let parts {
                VStack(spacing: 0) {
                    ForEach(parts) { part in
                        row(part)
                        if part.id != parts.last?.id { Rectangle().fill(Theme.line).frame(height: 1) }
                    }
                }
                .padding(.horizontal, 14)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.sunken))
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 270)
            }
            Text(includesDownloads ? "Your saved videos and songs move to the Trash with Encore, so you can still take them back."
                                   : "Your saved videos and songs stay in their folders.")
                .font(.system(size: 13)).foregroundStyle(Theme.quiet)
            if let problem {
                Label(problem.details.isEmpty ? problem.message : problem.details, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                Spacer()
                if isWorking { ProgressView().controlSize(.small) }
                Button("Keep Encore") { model.showUninstall = false }.buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
                Button("Uninstall", role: .destructive, action: go).buttonStyle(FilledButton(gel: .velvet))
            }
            .disabled(isWorking || parts == nil)
        }
        .padding(26)
        .frame(width: 540)
        .interactiveDismissDisabled(isWorking)
        .task { if let example { parts = example } else { parts = await Uninstaller.parts(history: model.history.items) } }
    }

    @ViewBuilder
    private func row(_ part: Uninstaller.Part) -> some View {
        HStack(spacing: 12) {
            if part.isOptional {
                Toggle(isOn: $includesDownloads) { EmptyView() }.toggleStyle(.checkbox).labelsHidden().accessibilityLabel(part.title).disabled(part.bytes == 0)
            } else {
                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.quiet).frame(width: 16).accessibilityLabel("Will be removed")
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(part.title).font(.system(size: 13.5, weight: .semibold))
                Text(part.detail).font(.system(size: 12.5)).foregroundStyle(Theme.quiet)
            }
            Spacer()
            if part.bytes > 0 { Text(Wording.bytes(part.bytes)).font(.system(size: 13)).monospacedDigit().foregroundStyle(Theme.quiet) }
        }
        .frame(height: 52)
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
