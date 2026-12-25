import SwiftUI

/// Shown the first time someone needs the download tools.
struct SetupSheet: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var tools: HelperTools
    @ObservedObject private var icon = DesktopIcon.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 16) {
                EchoMark(height: 48)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).headline(25).fixedSize(horizontal: false, vertical: true)
                    Text(subtitle).foregroundStyle(Theme.quiet)
                }
            }
            VStack(spacing: 0) {
                ForEach(HelperKind.allCases) { kind in
                    ToolRow(kind: kind, row: tools.rows[kind], isReady: tools.phase == .ready)
                    if kind != HelperKind.allCases.last { Rectangle().fill(Theme.line).frame(height: 1) }
                }
            }
            .padding(.horizontal, 15)
            .cardStyle(15)
            .padding(.top, 22)

            if case .failed(let problem) = tools.phase {
                VStack(alignment: .leading, spacing: 9) {
                    Label(problem.kind == .toolMissing ? "One of the tools didn't install." : problem.message, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Theme.warning)
                        .fixedSize(horizontal: false, vertical: true)
                    if !problem.details.isEmpty { CopyDetailsButton(problem: problem).buttonStyle(LineButton(isSmall: true)) }
                }
                .font(.app(13.5, .medium))
                .padding(.top, 16)
            } else {
                Text("Encore checks each download and keeps the tools in its own folder. You can keep using the app during setup.")
                    .font(.app(13)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true).padding(.top, 14)
            }

            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Keep an icon on the Desktop").font(.app(14, .semibold)).accessibilityHidden(true)
                    Text(icon.problem ?? "Remove the shortcut at any time.")
                        .font(.app(12.5)).foregroundStyle(icon.problem == nil ? Theme.quiet : Theme.warning).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Toggle("Keep an icon on the Desktop", isOn: icon.choice).toggleStyle(.switch).labelsHidden().tint(Theme.main).disabled(icon.isWorking)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Theme.sunken))
            .padding(.top, 16)

            HStack(spacing: 10) {
                if tools.phase == .installing {
                    ProgressLine(fraction: Double(tools.received) / Double(tools.total)).frame(width: 72)
                    Text("\(Wording.bytes(tools.received)) of \(Wording.bytes(tools.total))").font(.app(12.5)).monospacedDigit().foregroundStyle(Theme.quiet)
                }
                Spacer()
                switch tools.phase {
                case .installing:
                    Button("Cancel") { tools.cancelInstall() }.buttonStyle(LineButton())
                    Button("Continue in background") { model.setupFinished() }.buttonStyle(MainButton(isSmall: true))
                case .ready:
                    Button("Start using Encore") { model.setupFinished() }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction)
                default:
                    Button("Not now") { model.showSetup = false }.buttonStyle(LineButton()).keyboardShortcut(.cancelAction)
                    Button(isRetry ? "Try again" : "Get the tools") {
                        tools.install(replacing: isRetry && tools.isReady)
                    }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction)
                }
            }
            .frame(height: 42)
            .padding(.top, 22)
        }
        .padding(28)
        .frame(width: 540)
        .background(Theme.desk)
        .foregroundStyle(Theme.text)
        .font(.app(14))
        .interactiveDismissDisabled(tools.phase == .installing)
        .onChange(of: tools.phase) { if tools.phase == .ready { model.setupFinished() } }
    }

    private var isRetry: Bool { if case .failed = tools.phase { return true } else { return false } }
    private var title: String { tools.phase == .ready ? "Everything is ready" : "Set up downloads" }
    private var subtitle: String {
        if tools.phase == .ready { return "All three tools are ready." }
        if tools.phase == .installing { return "Downloading and checking the tools." }
        if isRetry && tools.isReady { return "Your previous tools are still available." }
        return "About \(Wording.bytes(tools.bytesToInstall)) from GitHub. No password needed."
    }
}

private struct ToolRow: View {
    let kind: HelperKind
    let row: HelperTools.Row?
    let isReady: Bool

    private var isDone: Bool { isReady || row?.isDone == true }
    private var share: Double { isDone ? 1 : row.map { min(1, Double($0.received) / Double(max(1, $0.total))) } ?? 0 }
    private var look: (symbol: String, tint: Tint) {
        switch kind {
        case .ytdlp: return ("arrow.down", .rose)
        case .ffmpeg: return ("film.stack", .violet)
        case .deno: return ("chevron.left.forwardslash.chevron.right", .sky)
        }
    }

    var body: some View {
        HStack(spacing: 14) {
            Emblem(symbol: look.symbol, tint: look.tint, size: 38)
            VStack(alignment: .leading, spacing: 0) {
                Text(kind.name).font(.app(14.5, .bold))
                Text(kind.purpose).font(.app(12.5)).foregroundStyle(Theme.quiet)
            }
            Spacer()
            if isDone {
                Label("Ready", systemImage: "checkmark").labelStyle(TightLabel()).font(.app(13, .semibold)).foregroundStyle(Tint.green.ink)
            } else if let row {
                Text(row.status.isEmpty ? "\(Int(100 * share))%" : row.status).font(.app(13, .semibold)).monospacedDigit().foregroundStyle(Theme.quiet)
                ProgressLine(fraction: share, height: 5).frame(width: 64)
            }
        }
        .frame(height: 64)
        .accessibilityElement(children: .combine)
    }
}
