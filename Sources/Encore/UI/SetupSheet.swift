import SwiftUI

/// First launch: explains the three helper programs and fetches them once.
struct SetupSheet: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var tools: HelperTools

    private var size: String { Wording.bytes(HelperTools.expectedBytes) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 60, height: 60).accessibilityHidden(true)
                Text(title).font(Theme.poster(30, .black)).fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 0) {
                ForEach(HelperKind.allCases) { kind in
                    ToolRow(kind: kind, row: tools.rows[kind], isReady: tools.phase == .ready)
                    if kind != HelperKind.allCases.last { Rectangle().fill(Theme.line).frame(height: 1) }
                }
            }
            .padding(.horizontal, 14)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.sunken))

            if tools.phase == .installing {
                VStack(alignment: .leading, spacing: 7) {
                    ProgressView(value: Double(tools.received), total: Double(tools.total)).tint(Gel.velvet.fill)
                    Text("\(Wording.bytes(tools.received)) of \(Wording.bytes(tools.total))").font(.system(size: 12.5)).monospacedDigit().foregroundStyle(Theme.quiet)
                }
            } else if case .failed(let problem) = tools.phase {
                VStack(alignment: .leading, spacing: 8) {
                    Label(problem.kind == .toolMissing ? "One of the tools didn't install." : problem.message, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Theme.warning)
                        .fixedSize(horizontal: false, vertical: true)
                    if !problem.details.isEmpty { CopyDetailsButton(problem: problem).buttonStyle(QuietButton()) }
                }
                .font(.system(size: 13, weight: .medium))
            }

            Text("About \(size), downloaded once into Encore's own folder. Nothing else on your Mac changes, and no password is needed.")
                .font(.system(size: 13))
                .foregroundStyle(Theme.quiet)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                Spacer()
                switch tools.phase {
                case .installing:
                    Button("Cancel") { tools.cancelInstall() }.buttonStyle(QuietButton())
                    Button("Start using Encore") {}.buttonStyle(FilledButton(gel: .velvet)).disabled(true)
                case .ready:
                    Button("Start using Encore") { model.setupFinished() }.buttonStyle(FilledButton(gel: .velvet)).keyboardShortcut(.defaultAction)
                default:
                    Button("Not now") { model.showSetup = false }.buttonStyle(QuietButton())
                    Button(isRetry ? "Try again" : "Download the tools") { tools.install() }
                        .buttonStyle(FilledButton(gel: .velvet)).keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(26)
        .frame(width: 540)
        .interactiveDismissDisabled(tools.phase == .installing)
    }

    private var isRetry: Bool { if case .failed = tools.phase { return true } else { return false } }
    private var title: String { tools.phase == .ready ? "Everything is ready" : "Encore needs three free tools" }
}

private struct ToolRow: View {
    let kind: HelperKind
    let row: HelperTools.Row?
    let isReady: Bool

    private var isDone: Bool { isReady || row?.isDone == true }

    var body: some View {
        HStack(spacing: 14) {
            ToolLamp(progress: isDone ? 1 : row.map { Double($0.received) / Double(max(1, $0.total)) } ?? 0, isDone: isDone)
            VStack(alignment: .leading, spacing: 2) {
                Text(kind.name).font(.system(size: 14, weight: .semibold))
                Text(kind.purpose).font(.system(size: 12.5)).foregroundStyle(Theme.quiet)
            }
            Spacer()
            if isDone {
                Text("Ready").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.quiet)
            } else if let row {
                Text(row.status.isEmpty ? "\(Int(100 * min(1, Double(row.received) / Double(max(1, row.total)))))%" : row.status)
                    .font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(Theme.quiet)
            }
        }
        .frame(height: 62)
        .accessibilityElement(children: .combine)
    }
}

/// A small round lamp that fills with light as its tool arrives.
private struct ToolLamp: View {
    let progress: Double
    let isDone: Bool

    var body: some View {
        ZStack(alignment: .leading) {
            Cloth(gel: .velvet, isLit: false).scaledToFill()
            Cloth(gel: .velvet, isLit: true).scaledToFill().mask(alignment: .leading) { Rectangle().frame(width: 38 * min(1, max(0, progress))) }
            if isDone {
                Image(systemName: "checkmark").font(.system(size: 14, weight: .black)).foregroundStyle(Gel.velvet.ink).frame(width: 38, height: 38)
            }
        }
        // The cloth is wider than the lamp. Its left end is the part that shows.
        .frame(width: 38, height: 38, alignment: .leading)
        .clipShape(Circle())
        .shadow(color: Gel.velvet.halo.opacity(isDone ? 0.6 : 0), radius: 6)
        .animation(.linear(duration: 0.2), value: progress)
        .accessibilityHidden(true)
    }
}
