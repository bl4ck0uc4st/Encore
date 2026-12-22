import SwiftUI

/// The field for links and searches. Return opens a link or looks for words. It's dark on the
/// curtain, and white with a coloured button when it stands alone in the spotlight.
struct LinkField: View {
    @Binding var text: String
    var prompt: String
    /// Set for the big field on an empty stage.
    var spotlight: Gel?
    /// The words that are on the stage already.
    var searched: String?
    var isBusy = false
    let submit: (String) -> Void
    let paste: () -> Void
    @FocusState private var isFocused: Bool

    private var isLarge: Bool { spotlight != nil }
    private var ink: Color { spotlight?.ink ?? .white }
    private var holdsWords: Bool { if case .words = Typed(String(text.prefix(500))) { return true } else { return false } }

    static func prompt(isAudio: Bool) -> String { isAudio ? "Paste a link or search for a song" : "Paste a link or search YouTube" }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: holdsWords ? "magnifyingglass" : "link")
                .font(.system(size: isLarge ? 15 : 13, weight: .semibold))
                .foregroundStyle(ink.opacity(0.7))
                .frame(width: isLarge ? 20 : 17)
            TextField("", text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: isLarge ? 17 : 14))
                .foregroundStyle(ink)
                .focused($isFocused)
                .onSubmit(go)
                .accessibilityLabel(prompt)
                .background(alignment: .leading) { if text.isEmpty { hint } }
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
                .accessibilityLabel("Clear the field")
            }
            if let spotlight {
                button.buttonStyle(FilledButton(gel: spotlight))
            } else {
                button.buttonStyle(StageButton())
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

    /// macOS picks its own colour for a field's prompt, which is too faint to read on white.
    private var hint: some View {
        Text(prompt)
            .font(.system(size: isLarge ? 17 : 14))
            .foregroundStyle((isLarge ? ink : Theme.cream).opacity(0.66))
            .lineLimit(1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// New words are ready to go. Otherwise the clipboard is the quickest way to something new.
    @ViewBuilder
    private var button: some View {
        if holdsWords, text != searched { Button("Search", action: go) } else { Button("Paste", action: paste) }
    }

    private func go() {
        guard Typed(text) != .nothing else { return }
        isFocused = false
        submit(text)
    }
}

/// The field above whatever is on the stage. Things opened from a search have a way back next to it.
struct StageBar: View {
    @Binding var text: String
    var prompt = "Paste another link"
    var searched: String?
    var isBusy = false
    let submit: (String) -> Void
    var back: (() -> Void)?
    @EnvironmentObject private var model: AppModel

    private let backWidth: CGFloat = 82

    var body: some View {
        HStack(spacing: 10) {
            if let back {
                Button(action: back) {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.left").font(.system(size: 12, weight: .bold))
                        Text("Back").font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .frame(width: backWidth, height: 40)
                    .background(Capsule().fill(Color(hex: 0x140A0F, opacity: 0.80)))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.26)))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .help("Back (Esc)")
                .accessibilityLabel("Back")
            }
            LinkField(text: $text, prompt: prompt, searched: searched, isBusy: isBusy, submit: submit, paste: model.openClipboard)
                .frame(maxWidth: 620)
            // As wide as the button, so the field stays in the middle.
            if back != nil { Color.clear.frame(width: backWidth, height: 1) }
        }
        .padding(.top, 14)
        .padding(.horizontal, 24)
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
    /// Set when there are search results to go back to.
    var back: (() -> Void)?
    @EnvironmentObject private var model: AppModel

    var body: some View {
        GeometryReader { space in
            let radius = min(306, space.size.height * 0.43, space.size.width * 0.45)
            ZStack {
                VStack(spacing: 18) {
                    Text(problem?.headline ?? title)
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
            if let back { Button("Back to the results", action: back).buttonStyle(InkButton(gel: gel)).keyboardShortcut(.cancelAction) }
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
