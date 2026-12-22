import AppKit
import SwiftUI

/// Send links from a phone: a code to scan in the spotlight, and what to do with it beside it.
struct PhoneSheet: View {
    enum Page { case code, shortcut }

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var phone: PhoneDesk
    @LocalState private var page: Page

    init(page: Page = .code) { _page = LocalState(wrappedValue: page) }

    var body: some View {
        HStack(spacing: 0) {
            CodeStage().frame(width: 360)
            Group {
                switch page {
                case .code: CodePage(page: $page)
                case .shortcut: ShortcutPage(page: $page)
                }
            }
            .padding(.horizontal, 26)
            .padding(.top, 24)
            .padding(.bottom, 20)
            .frame(width: 432, alignment: .topLeading)
        }
        .frame(height: 506)
        .onAppear { phone.look() }
    }
}

// MARK: - The code

/// The curtain with the code in the follow spot. The light is out while the feature is off.
private struct CodeStage: View {
    @EnvironmentObject private var phone: PhoneDesk
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var address: String? { phone.isOn && !phone.isBlocked && phone.number != nil ? phone.address : nil }
    private var entrance: AnyTransition { reduceMotion ? .opacity : .scale(scale: 0.86).combined(with: .opacity) }

    var body: some View {
        let isLit = address != nil
        ZStack {
            // The curtain hangs as wide as on the big stage and is cut off at the sides. Squeezed into
            // this narrow strip, its folds would be too fine.
            StageBackdrop(gel: .velvet, spot: Spot(center: UnitPoint(x: 0.5, y: 0.47), radius: 172, brightness: isLit ? 1 : 0.14))
                .frame(width: 900)
                .frame(width: 360)
                .clipped()
            GeometryReader { space in
                Group {
                    if let address, let code = QRCode(address) {
                        Disc(code: code).transition(entrance)
                    } else {
                        dark
                    }
                }
                .position(x: space.size.width * 0.5, y: space.size.height * 0.47)
            }
            caption
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.cream)
                .shadow(color: .black.opacity(0.6), radius: 4)
                .lineLimit(1)
                .padding(.horizontal, 22)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 24)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.45), value: isLit)
        .animation(.easeOut(duration: 0.2), value: phone.isVisited)
        .animation(.easeOut(duration: 0.2), value: phone.arrival)
    }

    @ViewBuilder
    private var caption: some View {
        if address != nil {
            if let title = phone.arrival {
                Label("Got \(title)", systemImage: "arrow.down.circle.fill")
            } else if phone.isVisited {
                Label("Your phone is connected", systemImage: "checkmark.circle.fill")
            } else {
                Text("Point your phone's camera here")
            }
        }
    }

    private var dark: some View {
        VStack(spacing: 14) {
            Group {
                Image(systemName: symbol).font(.system(size: 46, weight: .light)).accessibilityHidden(true)
                Text(message).font(.system(size: 14, weight: .medium)).multilineTextAlignment(.center).frame(maxWidth: 230)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .shadow(color: .black.opacity(0.5), radius: 4)
            if !phone.isOn {
                Button("Turn it on") { phone.turnOn() }.buttonStyle(StageButton(isStrong: true)).keyboardShortcut(.defaultAction)
            } else if phone.isBlocked {
                Button("Try again") { phone.tryAgain() }.buttonStyle(StageButton(isStrong: true))
            } else if phone.number != nil {
                ProgressView().controlSize(.small).colorScheme(.dark)
            }
        }
        .foregroundStyle(Theme.cream)
    }

    private var symbol: String {
        if !phone.isOn { return "iphone" }
        return phone.isBlocked ? "exclamationmark.triangle" : "wifi.slash"
    }

    private var message: String {
        if !phone.isOn { return "Turn it on to get a code for your phone." }
        if phone.isBlocked { return "Encore couldn't open a way in for your phone. Try again, or restart your Mac." }
        return phone.number == nil ? "This Mac isn't on a network. Connect it to the same Wi-Fi as your phone." : "One moment"
    }

    /// The code on a cream pool of light. The cream reaches well past the corners, because a camera
    /// needs a clear border, and only then melts into the lit velvet.
    private struct Disc: View {
        let code: QRCode

        var body: some View {
            ZStack {
                Circle()
                    .fill(RadialGradient(stops: [.init(color: Color(hex: 0xFFFAF1), location: 0), .init(color: Color(hex: 0xFFF5E6), location: 0.88),
                                                 .init(color: Color(hex: 0xFFE6C4, opacity: 0.86), location: 0.94), .init(color: Color(hex: 0xFFD9A8, opacity: 0), location: 1)],
                                         center: .center, startRadius: 0, endRadius: 170))
                    .frame(width: 340, height: 340)
                QRCodeView(code: code).frame(width: 204, height: 204)
            }
        }
    }
}

private struct CodePage: View {
    @Binding var page: PhoneSheet.Page
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var phone: PhoneDesk
    @LocalState private var isAsking = false
    @LocalState private var isHelping = false

    private var isOn: Binding<Bool> { Binding(get: { phone.isOn }, set: { $0 ? phone.turnOn() : phone.turnOff() }) }
    private var usesName: Binding<Bool> { Binding(get: { phone.usesName }, set: { phone.use(name: $0) }) }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(alignment: .center) {
                Text("From your phone").font(Theme.poster(30, .black))
                Spacer()
                Toggle("Send from your phone", isOn: isOn).toggleStyle(.switch).labelsHidden().tint(Gel.velvet.fill)
            }
            VStack(alignment: .leading, spacing: 11) {
                Step(1, "Scan the code with your phone's camera and open the page.")
                Step(2, "Keep that page on your Home Screen. You only scan once.")
                Step(3, "Copy a link in any app, paste it there and tap Send.")
            }
            if phone.isOn, let address = phone.address, phone.number != nil {
                AddressBox(address: address)
                if phone.name != nil {
                    VStack(alignment: .leading, spacing: 2) {
                        Toggle("Use this Mac's name instead of its number", isOn: usesName).toggleStyle(.checkbox)
                        Text("The name keeps working when your router gives out new numbers. Some Android phones only understand the number.")
                            .font(.system(size: 12)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true).padding(.leading, 20)
                    }
                    .font(.system(size: 13))
                }
            }
            Text("Only phones with this code get in, and only on the same Wi-Fi. Links go straight to this Mac, never through the internet.")
                .font(.system(size: 13)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button("It doesn't open on my phone") { isHelping = true }
                    .popover(isPresented: $isHelping, arrowEdge: .bottom) { Help() }
                Button("Use the Share menu") { page = .shortcut }.disabled(!phone.isOn)
            }
            .buttonStyle(QuietButton())
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                Button("Make a new code") { isAsking = true }.buttonStyle(QuietButton()).disabled(!phone.isOn)
                Spacer()
                Button("Done") { model.showPhone = false }.buttonStyle(FilledButton(gel: .velvet)).keyboardShortcut(.cancelAction)
            }
        }
        .confirmationDialog("Make a new code?", isPresented: $isAsking) {
            Button("Make a New Code") { phone.makeNewCode() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Phones that used the old code can't send links anymore until they scan the new one.")
        }
    }
}

/// What usually stands between a phone and a Mac.
private struct Help: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("If the page doesn't open").font(.system(size: 14, weight: .bold))
            line("wifi", "Put both on the same Wi-Fi. Guest networks usually keep devices apart, and a VPN on the phone can too.")
            line("shield", "If macOS asks whether Encore may accept incoming connections, choose Allow. You can change that later in System Settings, Network, Firewall, Options.")
            line("iphone", "If a browser on the phone asks to find devices on your local network, allow it.")
            line("moon.zzz", "Your Mac has to be awake, with Encore open.")
            Button("Open Network Settings") {
                if let place = URL(string: "x-apple.systempreferences:com.apple.Network-Settings.extension") { NSWorkspace.shared.open(place) }
            }
            .buttonStyle(QuietButton())
        }
        .padding(18)
        .frame(width: 350)
    }

    private func line(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(Gel.velvet.accent).frame(width: 18).accessibilityHidden(true)
            Text(text).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - The Share menu

/// How to send links from an iPhone's Share menu, with a shortcut the person makes once.
private struct ShortcutPage: View {
    @Binding var page: PhoneSheet.Page
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var phone: PhoneDesk

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            VStack(alignment: .leading, spacing: 5) {
                Text("From the Share menu").font(Theme.poster(30, .black))
                Text("Make this shortcut once on your iPhone. After that, tap Share in YouTube or Spotify and pick it.")
                    .font(.system(size: 13)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 11) {
                Step(1, "In the Shortcuts app, tap the plus and add the action **Get Contents of URL**.")
                Step(2, "Paste this address into it. For sound only, end it with audio instead of video.")
                if let address = phone.address { AddressBox(address: address + "video").padding(.leading, 34) }
                Step(3, "Open the action's options. Set Method to **POST**, add a Text field named **link**, and choose **Shortcut Input** as its value.")
                Step(4, "Tap the info button, turn on **Show in Share Sheet**, and name it Send to Encore.")
                Step(5, "The first time you use it, allow it to connect to your Mac.")
            }
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                Button("Back to the code") { page = .code }.buttonStyle(QuietButton())
                Spacer()
                Button("Done") { model.showPhone = false }.buttonStyle(FilledButton(gel: .velvet)).keyboardShortcut(.cancelAction)
            }
        }
    }
}

// MARK: - Pieces

/// A numbered lamp and one thing to do.
private struct Step: View {
    let number: Int
    let text: LocalizedStringKey

    init(_ number: Int, _ text: LocalizedStringKey) {
        self.number = number
        self.text = text
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 11) {
            Text("\(number)")
                .font(Theme.poster(14, .heavy))
                .foregroundStyle(Gel.velvet.ink)
                .frame(width: 23, height: 23)
                .background(Circle().fill(RadialGradient(colors: [Color(hex: 0xFFE9CC), Theme.light], center: .center, startRadius: 0, endRadius: 12)))
            Text(text).font(.system(size: 13.5)).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct AddressBox: View {
    let address: String
    @LocalState private var copied = false

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Text(address)
                .font(.system(size: 12, design: .monospaced))
                .textSelection(.enabled)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel("Address for your phone")
                .accessibilityValue(address)
            Button(copied ? "Copied" : "Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(address, forType: .string)
                copied = true
            }
            .buttonStyle(QuietButton())
        }
        .padding(.leading, 13)
        .padding(.trailing, 9)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Theme.sunken))
        .onChange(of: address) { copied = false }
    }
}

/// A quiet line at the bottom of the sidebar. Its lamp is on while phones can send links.
struct PhoneRow: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var phone: PhoneDesk
    @LocalState private var hovering = false

    var body: some View {
        Button {
            model.showPhone = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "iphone").font(.system(size: 13, weight: .medium)).frame(width: 16)
                Text("From your phone").font(.system(size: 12.5)).lineLimit(1)
                Spacer(minLength: 0)
                if phone.isOn {
                    Circle()
                        .fill(phone.isBlocked ? Theme.warning : Theme.light)
                        .frame(width: 7, height: 7)
                        .shadow(color: Theme.light.opacity(0.9), radius: 3)
                }
            }
            .foregroundStyle(Theme.quiet)
            .padding(.horizontal, 9)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(hovering ? 0.07 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Send links to this Mac from your phone")
        .accessibilityValue(phone.isOn ? "On" : "Off")
    }
}
