import SwiftUI

extension Notification.Name {
    static let focusLinkField = Notification.Name("Encore.focusLinkField")
}

enum AppInfo {
    /// Only programs that weren't put into an app have none, which is how the pictures are taken.
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.3.1" }
    static let repository = URL(string: "https://github.com/bl4ck0uc4st/Encore")!
}

/// The field for links and searches. Return opens a link or looks for words.
struct LinkField: View {
    @Binding var text: String
    var prompt: String
    /// The words that were searched for already.
    var searched: String?
    var isBusy = false
    let submit: (String) -> Void
    @FocusState private var isFocused: Bool

    private var holdsWords: Bool { if case .words = Typed(String(text.prefix(500))) { return true } else { return false } }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        HStack(spacing: 10) {
            Image(systemName: text.isEmpty || holdsWords ? "magnifyingglass" : "link").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.faint).frame(width: 18)
            TextField("", text: $text)
                .textFieldStyle(.plain)
                .font(.app(14))
                .foregroundStyle(Theme.text)
                .focused($isFocused)
                .onSubmit(go)
                .accessibilityLabel(prompt)
                .background(alignment: .leading) {
                    if text.isEmpty { Text(prompt).font(.app(14)).foregroundStyle(Theme.faint).lineLimit(1).allowsHitTesting(false).accessibilityHidden(true) }
                }
            if isBusy {
                ProgressView().controlSize(.small).padding(.trailing, 5)
            } else if text.isEmpty {
                Text("⌘ L")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.faint)
                    .padding(.horizontal, 7)
                    .frame(height: 24)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.desk))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Theme.line))
                    .accessibilityHidden(true)
            } else {
                Button {
                    text = ""
                    isFocused = true
                } label: {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.faint).frame(width: 26, height: 30).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Clear")
                .accessibilityLabel("Clear the field")
                if holdsWords, text != searched { Button("Search", action: go).buttonStyle(MainButton(isSmall: true)) }
            }
        }
        .padding(.leading, 13)
        .padding(.trailing, 6)
        .frame(height: 42)
        .background(shape.fill(Theme.card))
        .overlay(shape.strokeBorder(isFocused ? Theme.ring : Theme.line, lineWidth: isFocused ? 2 : 1))
        .contentShape(shape)
        .onTapGesture { isFocused = true }
        .onReceive(NotificationCenter.default.publisher(for: .focusLinkField)) { _ in isFocused = true }
    }

    private func go() {
        guard Typed(text) != .nothing else { return }
        isFocused = false
        submit(text)
    }
}

/// The start of a tool, and what went wrong if something did: a wide open space for a link.
struct DropZone: View {
    let sketch: Sketch
    let title: String
    let hint: String
    /// The second button, next to the one that pastes.
    enum Aside {
        case search(String)
        case phone
    }
    var aside: Aside?
    var problem: Problem?
    var retry: (() -> Void)?
    /// Set when there are search results to go back to.
    var back: (() -> Void)?
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        VStack(spacing: 0) {
            SketchView(sketch: sketch, width: 164).opacity(problem == nil ? 1 : 0.55).padding(.bottom, 18)
            Text(problem?.headline ?? title).headline(28).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
            Text(problem.map { retry == nil ? $0.message : $0.advice } ?? hint)
                .font(.app(15))
                .foregroundStyle(Theme.quiet)
                .multilineTextAlignment(.center)
                .lineSpacing(2)
                .frame(maxWidth: 430)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
                .padding(.bottom, 22)
            if let problem { recovery(problem) } else { start }
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(shape.fill(Theme.card))
        .overlay(shape.strokeBorder(style: StrokeStyle(lineWidth: 1.6, dash: [7, 6])).foregroundStyle(Theme.ring.opacity(0.65)))
        .padding(.horizontal, 32)
        .padding(.top, 4)
        .padding(.bottom, 30)
    }

    private var start: some View {
        VStack(spacing: 18) {
            HStack(spacing: 11) {
                Button { model.openClipboard() } label: { Label("Paste link", systemImage: "doc.on.clipboard") }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction)
                switch aside {
                case .search(let words)?:
                    Button { NotificationCenter.default.post(name: .focusLinkField, object: nil) } label: { Label(words, systemImage: "magnifyingglass") }.buttonStyle(LineButton())
                case .phone?:
                    Button { model.showPhone = true } label: { Label("From your phone", systemImage: "iphone") }.buttonStyle(LineButton())
                case nil:
                    EmptyView()
                }
            }
            if let offer = model.clipboardOffer { ClipboardChip(offer: offer) }
        }
    }

    @ViewBuilder
    private func recovery(_ problem: Problem) -> some View {
        if problem.wantsSignIn, let retry {
            VStack(spacing: 16) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { browserActions(problem, retry) }.fixedSize()
                    VStack(spacing: 10) { browserActions(problem, retry) }
                }
                HStack(spacing: 10) {
                    Button("Try again", action: retry).buttonStyle(LineButton())
                    if let back { Button("Back", action: back).buttonStyle(LineButton()) }
                    if !problem.details.isEmpty { CopyDetailsButton(problem: problem).buttonStyle(LineButton()) }
                }
                Text(SignInMenu.note).font(.app(12.5)).foregroundStyle(Theme.faint).multilineTextAlignment(.center).frame(maxWidth: 470).fixedSize(horizontal: false, vertical: true)
            }
        } else {
            buttons(problem)
        }
    }

    @ViewBuilder
    private func browserActions(_ problem: Problem, _ retry: @escaping () -> Void) -> some View {
        if !BrowserCookies.installed.isEmpty { SignInMenu(retry: retry) }
        Button("Sign-in settings") { SettingsWindow.shared.show(.downloads) }.buttonStyle(LineButton())
        if problem.kind == .cookies, Pref.engineSettings().instagramCookies == .safari { DiskAccessButton() }
    }

    private func buttons(_ problem: Problem) -> some View {
        HStack(spacing: 10) {
            if problem.canRetry, let retry {
                Button(problem.offersRefresh ? "Refresh link" : "Try again", action: retry).buttonStyle(MainButton())
            }
            if let back { Button("Back to the results", action: back).buttonStyle(LineButton()) }
            if [.age, .signIn, .members, .cookies].contains(problem.kind) { Button("Open Settings") { SettingsWindow.shared.show(.downloads) }.buttonStyle(LineButton()) }
            if problem.kind == .cookies { DiskAccessButton() }
            if problem.kind == .toolMissing || problem.kind == .siteChanged {
                Button("Open Tools") { SettingsWindow.shared.show(.tools) }.buttonStyle(LineButton())
            }
            if !problem.details.isEmpty { CopyDetailsButton(problem: problem).buttonStyle(LineButton()) }
        }
    }
}

/// Safari's sign-in is out of reach until someone turns on Full Disk Access, deep inside System Settings.
private struct DiskAccessButton: View {
    var body: some View {
        Button("Open System Settings") {
            if let place = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") { NSWorkspace.shared.open(place) }
        }
        .buttonStyle(LineButton())
    }
}

/// Lets Encore show Instagram the sign-in from a browser, and tries again at once.
struct SignInMenu: View {
    let retry: () -> Void
    @EnvironmentObject private var model: AppModel
    @AppStorage(Pref.instagramCookies) private var choice = BrowserCookies.off.rawValue

    static let note = "Encore reads the sign-in on this Mac and shows it to nobody but Instagram. macOS may ask for your password first. For Safari, allow Encore Full Disk Access in System Settings."

    var body: some View {
        Menu {
            ForEach(BrowserCookies.installed) { browser in
                Button {
                    model.setInstagramBrowser(browser)
                    retry()
                } label: {
                    if browser.rawValue == choice { Label(browser.label, systemImage: "checkmark") } else { Text(browser.label) }
                }
            }
            if choice != BrowserCookies.off.rawValue {
                Divider()
                Button("Try without signing in") {
                    model.setInstagramBrowser(.off)
                    retry()
                }
            }
        } label: {
            Label("Use my sign-in from a browser", systemImage: "person.crop.circle")
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(MainButton())
        .fixedSize()
    }
}

extension BrowserCookies {
    private var program: String {
        switch self {
        case .off: return ""
        case .safari: return "com.apple.Safari"
        case .chrome: return "com.google.Chrome"
        case .firefox: return "org.mozilla.firefox"
        case .edge: return "com.microsoft.edgemac"
        case .brave: return "com.brave.Browser"
        }
    }

    /// Those that are on this Mac.
    @MainActor static var installed: [BrowserCookies] {
        allCases.filter { $0 != .off && NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.program) != nil }
    }
}

/// Shown when a link is waiting on the clipboard.
struct ClipboardChip: View {
    let offer: ClipboardOffer
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "link").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.softInk)
            Text(offer.title).font(.app(13, .medium)).lineLimit(1)
            Button("Use it") { model.takeClipboardOffer() }.buttonStyle(WordButton()).padding(.leading, 4)
            Button { model.dismissClipboardOffer() } label: {
                Image(systemName: "xmark").font(.system(size: 9.5, weight: .bold)).foregroundStyle(Theme.faint).frame(width: 22, height: 22).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Dismiss")
            .accessibilityLabel("Dismiss")
        }
        .padding(.leading, 13)
        .padding(.trailing, 6)
        .frame(height: 36)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Theme.soft))
        .transition(.scale(scale: 0.95).combined(with: .opacity))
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
