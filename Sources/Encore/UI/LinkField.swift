import SwiftUI

/// The paste field on the curtain. Return or Paste reads the link.
struct LinkField: View {
    @Binding var text: String
    var prompt: String
    var isLarge = false
    var isBusy = false
    let submit: (String) -> Void
    let paste: () -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "link")
                .font(.system(size: isLarge ? 15 : 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.75))
            TextField("", text: $text, prompt: Text(prompt).foregroundStyle(.white.opacity(0.72)))
                .textFieldStyle(.plain)
                .font(.system(size: isLarge ? 16 : 14))
                .foregroundStyle(.white)
                .focused($isFocused)
                .onSubmit { if !text.isEmpty { submit(text) } }
                .accessibilityLabel("Link")
            if isBusy {
                ProgressView().controlSize(.small).colorScheme(.dark)
            } else if !text.isEmpty {
                Button {
                    text = ""
                    isFocused = true
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.7))
                }
                .buttonStyle(.plain)
                .help("Clear")
                .accessibilityLabel("Clear the link")
            }
            Button("Paste", action: paste)
                .buttonStyle(StageButton(isStrong: isLarge && text.isEmpty))
        }
        .padding(.leading, isLarge ? 18 : 14)
        .padding(.trailing, isLarge ? 8 : 5)
        .frame(height: isLarge ? 50 : 40)
        .background(Capsule().fill(Color(hex: 0x1E0A11, opacity: 0.80)))
        .overlay(Capsule().strokeBorder(.white.opacity(isFocused ? 0.55 : 0.26), lineWidth: 1))
        .colorScheme(.dark)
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
        VStack(spacing: 0) {
            Spacer(minLength: 40)
            VStack(spacing: 20) {
                Text(problem == nil ? title : "That didn't work")
                    .font(Theme.poster(problem == nil ? 68 : 46, .black))
                    .foregroundStyle(gel.ink)
                    .multilineTextAlignment(.center)
                if let problem {
                    Text(problem.message)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(gel.ink)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 380)
                        .fixedSize(horizontal: false, vertical: true)
                }
                LinkField(text: $text, prompt: prompt, isLarge: true, submit: submit, paste: model.openClipboard)
                    .frame(width: 440)
                if let problem {
                    HStack(spacing: 8) {
                        if problem.canRetry, let retry { Button("Try again", action: retry).buttonStyle(InkButton(gel: gel)) }
                        if [.age, .signIn, .members, .cookies, .toolMissing].contains(problem.kind) {
                            Button("Open Settings") { SettingsWindow.shared.show() }.buttonStyle(InkButton(gel: gel))
                        }
                        if !problem.details.isEmpty { CopyDetailsButton(problem: problem).buttonStyle(InkButton(gel: gel)) }
                    }
                } else if let offer = model.clipboardOffer {
                    ClipboardChip(offer: offer, gel: gel)
                }
            }
            Spacer(minLength: 40)
            Text(hint)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.cream)
                .shadow(color: .black.opacity(0.5), radius: 4)
                .padding(.bottom, 26)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            StageBackdrop(gel: gel, spot: Spot(center: UnitPoint(x: 0.5, y: 0.47), radius: 270))
                .continuesUnderSidebar()
                .ignoresSafeArea()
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
