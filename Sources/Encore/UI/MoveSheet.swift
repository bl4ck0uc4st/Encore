import SwiftUI

/// Encore was opened from its disk image. One click puts it where apps belong.
struct MoveSheet: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var mover = Mover.shared

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 24) {
                Image(nsImage: NSApp.applicationIconImage).resizable().interpolation(.high).frame(width: 92, height: 92)
                Image(systemName: "arrow.right").font(.system(size: 24, weight: .bold)).foregroundStyle(Theme.softInk)
                Image(nsImage: NSWorkspace.shared.icon(forFile: "/Applications")).resizable().interpolation(.high).frame(width: 92, height: 92)
            }
            .accessibilityHidden(true)
            .padding(.bottom, 20)
            Text("Move Encore to Applications?").headline(25)
            Text("It's still running from its disk image. In Applications it stays when you eject the disk, and it can update itself.")
                .foregroundStyle(Theme.quiet).multilineTextAlignment(.center).lineSpacing(2).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
            if let problem = mover.problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill").font(.app(13, .medium)).foregroundStyle(Theme.warning)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 14)
            }
            HStack(spacing: 10) {
                Button("Not now") { model.stayInDiskImage() }.buttonStyle(LineButton()).keyboardShortcut(.cancelAction)
                Button { model.moveToApplications() } label: {
                    HStack(spacing: 8) {
                        if mover.isWorking { ProgressView().controlSize(.small) }
                        Text(mover.isWorking ? "Moving" : "Move and reopen")
                    }
                }
                .buttonStyle(MainButton())
                .keyboardShortcut(.defaultAction)
            }
            .disabled(mover.isWorking)
            .padding(.top, 24)
        }
        .padding(30)
        .frame(width: 440)
        .background(Theme.desk)
        .foregroundStyle(Theme.text)
        .font(.app(14))
        .interactiveDismissDisabled()
    }
}
