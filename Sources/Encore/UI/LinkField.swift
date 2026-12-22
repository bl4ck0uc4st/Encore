import SwiftUI

/// The paste field. Return or Paste reads the link. It's dark on the curtain, and white with a
/// coloured button when it stands alone in the spotlight.
struct LinkField: View {
    @Binding var text: String
    var prompt: String
    /// Set for the big field on an empty stage.
    var spotlight: Gel?
    var isBusy = false
    let submit: (String) -> Void
    let paste: () -> Void
    @FocusState private var isFocused: Bool

    private var isLarge: Bool { spotlight != nil }
    private var ink: Color { spotlight?.ink ?? .white }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "link")
                .font(.system(size: isLarge ? 15 : 13, weight: .semibold))
                .foregroundStyle(ink.opacity(0.7))
            TextField("", text: $text, prompt: Text(prompt).foregroundStyle(ink.opacity(0.62)))
                .textFieldStyle(.plain)
                .font(.system(size: isLarge ? 17 : 14))
                .foregroundStyle(ink)
                .focused($isFocused)
                .onSubmit {
                    guard !text.isEmpty else { return }
                    isFocused = false
                    submit(text)
                }
                .accessibilityLabel("Link")
            if isBusy {
                ProgressView().controlSize(.small)
            } else if !text.isEmpty {
                Button {
                    text = ""
                    isFocused = true
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(ink.opacity(0.6))
                }
                .buttonStyle(.plain)
                .help("Clear")
                .accessibilityLabel("Clear the link")
            }
            if let spotlight {
                Button("Paste", action: paste).buttonStyle(FilledButton(gel: spotlight))
            } else {
                Button("Paste", action: paste).buttonStyle(StageButton())
            }
        }
        .padding(.leading, isLarge ? 20 : 14)
        .padding(.trailing, isLarge ? 10 : 5)
        .frame(height: isLarge ? 54 : 40)
        .background(Capsule().fill(isLarge ? Color(hex: 0xFFFDFA) : Color(hex: 0x140A0F, opacity: 0.80)))
        .overlay(Capsule().strokeBorder(ink.opacity(isFocused ? 0.6 : (isLarge ? 0 : 0.26)), lineWidth: 1))
        .shadow(color: .black.opacity(isLarge ? 0.28 : 0), radius: 14, y: 6)
        .colorScheme(isLarge ? .light : .dark)
        .onReceive(NotificationCenter.default.publisher(for: .focusLinkField)) { _ in isFocused = true }
    }
}

extension Notification.Name {
    static let focusLinkField = Notification.Name("Encore.focusLinkField")
}

/// Shown under the paste field when a link is waiting on the clipboard.
struct ClipboardChip: View {
    let offer: ClipboardOffer
    let gel: Gel
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            Text(offer.title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(gel.ink)
            Button("Use it") { model.takeClipboardOffer() }
                .buttonStyle(ChipButton(gel: gel))
            Button {
                model.dismissClipboardOffer()
            } label: {
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(gel.ink.opacity(0.8)).padding(4)
            }
            .buttonStyle(.plain)
            .help("Dismiss")
            .accessibilityLabel("Dismiss")
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .padding(.vertical, 5)
        .background(Capsule().fill(Theme.cream.opacity(0.9)))
        .transition(.scale(scale: 0.95).combined(with: .opacity))
    }

    private struct ChipButton: ButtonStyle {
        let gel: Gel
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .font(.system(size: 12.5, weight: .semibold))
                .padding(.horizontal, 12)
                .frame(height: 26)
                .foregroundStyle(.white)
                .background(Capsule().fill(gel.ink.opacity(configuration.isPressed ? 0.8 : 1)))
        }
    }
}

/// The empty stage: one big spotlight and one thing to do.
struct EmptyStage: View {
    let gel: Gel
    let title: String
    let prompt: String
    let hint: String
    @Binding var text: String
    var problem: Problem?
    let submit: (String) -> Void
    var retry: (() -> Void)?
    @EnvironmentObject private var model: AppModel

    var body: some View {
        GeometryReader { space in
            let radius = min(306, space.size.height * 0.43, space.size.width * 0.45)
            ZStack {
                VStack(spacing: 18) {
                    Text(problem == nil ? title : "That didn't work")
                        .font(Theme.poster(problem == nil ? 78 : 50, .black))
                        .foregroundStyle(gel.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .frame(maxWidth: radius * 1.7)
                    if let problem {
                        Text(problem.message)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(gel.ink)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 380)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    LinkField(text: $text, prompt: prompt, spotlight: gel, submit: submit, paste: model.openClipboard)
                        .frame(width: min(460, radius * 1.62))
                    if let problem {
                        recovery(problem)
                    } else if let offer = model.clipboardOffer {
                        ClipboardChip(offer: offer, gel: gel)
                    }
                }
                Text(hint)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.cream)
                    .multilineTextAlignment(.center)
                    .shadow(color: .black.opacity(0.6), radius: 4)
                    .padding(.horizontal, 30)
                    .padding(.bottom, 20)
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
            .frame(width: space.size.width, height: space.size.height)
            .background { StageBackdrop(gel: gel, spot: Spot(radius: radius)).continuesUnderSidebar() }
        }
        .ignoresSafeArea(edges: .vertical)
    }

    private func recovery(_ problem: Problem) -> some View {
        HStack(spacing: 8) {
            if problem.canRetry, let retry { Button("Try again", action: retry).buttonStyle(InkButton(gel: gel)) }
            if [.age, .signIn, .members, .cookies, .toolMissing].contains(problem.kind) {
                Button("Open Settings") { SettingsWindow.shared.show() }.buttonStyle(InkButton(gel: gel))
            }
            if !problem.details.isEmpty { CopyDetailsButton(problem: problem).buttonStyle(InkButton(gel: gel)) }
        }
    }
}

struct InkButton: ButtonStyle {
    let gel: Gel
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 14)
            .frame(height: 30)
            .foregroundStyle(.white)
            .background(Capsule().fill(gel.ink.opacity(configuration.isPressed ? 0.8 : 1)))
    }
}

struct CopyDetailsButton: View {
    let problem: Problem
    @LocalState private var copied = false

    var body: some View {
        Button(copied ? "Copied" : "Copy details") {
            let home = NSHomeDirectory()
            let text = "Encore \(AppInfo.version), macOS \(ProcessInfo.processInfo.operatingSystemVersionString)\n\(problem.message)\n\n\(problem.details)"
                .replacingOccurrences(of: home, with: "~")
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            copied = true
        }
    }
}

enum AppInfo {
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0" }
    static let repository = URL(string: "https://github.com/bl4ck0uc4st/Encore")!
}
