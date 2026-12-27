import AppKit
import SwiftUI

/// Send links from a phone: a code to scan, and what to do with it beside it.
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
            .padding(.horizontal, 28)
            .padding(.top, 26)
            .padding(.bottom, 22)
            .frame(width: 446, alignment: .topLeading)
        }
        .frame(height: 520)
        .background(Theme.desk)
        .foregroundStyle(Theme.text)
        .font(.app(13.5))
        .onAppear { phone.look() }
    }
}

// MARK: - The code

/// The code as a moon over the hills. The night is dark while the feature is off.
private struct CodeStage: View {
    @EnvironmentObject private var phone: PhoneDesk
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var address: String? { phone.isOn && !phone.isBlocked && phone.number != nil ? phone.address : nil }
    private var entrance: AnyTransition { reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity) }

    var body: some View {
        let isLit = address != nil
        ZStack(alignment: .top) {
            LinearGradient(stops: [.init(color: Color(hex: 0x140C30), location: 0), .init(color: Color(hex: 0x37205F), location: 0.5), .init(color: Color(hex: 0x8A4580), location: 1)],
                           startPoint: .top, endPoint: .bottom)
            Circle()
                .fill(RadialGradient(colors: [Color(hex: 0xFF9A6A, opacity: 0.55), Color(hex: 0xFF9A6A, opacity: 0)], center: .center, startRadius: 110, endRadius: 230))
                .frame(width: 460, height: 460)
                .offset(y: -20)
                .opacity(isLit ? 1 : 0)
            Group {
                if let address, let code = QRCode(address) {
                    ZStack {
                        Circle().fill(Color(hex: 0xFFFAF3))
                        QRCodeView(code: code).frame(width: 188, height: 188)
                    }
                    .frame(width: 292, height: 292)
                    .overlay(Circle().stroke(Color(hex: 0xFFD6AA, opacity: 0.9), lineWidth: 5).padding(-2.5))
                    .transition(entrance)
                } else {
                    dark.frame(height: 292)
                }
            }
            .padding(.top, 62)
            if let picture = Assets.scene("meadow.png") {
                Image(nsImage: picture).resizable().interpolation(.high).frame(width: 800, height: 280).offset(y: 292)
                    .frame(width: 360, height: 520, alignment: .top).allowsHitTesting(false)
            }
            caption
                .font(.app(13.5, .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .padding(.horizontal, 20)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 17)
        }
        // The hills are wider than the window's left side, and are cut off there.
        .frame(width: 360, height: 520)
        .clipped()
        .contentShape(Rectangle())
        .animation(reduceMotion ? nil : .easeOut(duration: 0.6), value: isLit)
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
            Image(systemName: symbol).font(.system(size: 44, weight: .medium)).foregroundStyle(Theme.apricot).accessibilityHidden(true)
            Text(message).font(.app(14.5, .medium)).multilineTextAlignment(.center).frame(maxWidth: 236).fixedSize(horizontal: false, vertical: true)
            if !phone.isOn {
                Button("Turn it on") { phone.turnOn() }.buttonStyle(SceneButton(isMain: true)).keyboardShortcut(.defaultAction)
            } else if phone.isBlocked {
                Button("Try again") { phone.tryAgain() }.buttonStyle(SceneButton(isMain: true))
            } else if phone.number != nil {
                ProgressView().controlSize(.small).colorScheme(.dark)
            }
        }
        .foregroundStyle(.white)
    }

    private var symbol: String {
        if !phone.isOn { return "iphone.radiowaves.left.and.right" }
        return phone.isBlocked ? "exclamationmark.triangle" : "wifi.slash"
    }

    private var message: String {
        if !phone.isOn { return "Turn it on to get a code for your phone." }
        if phone.isBlocked { return "Encore couldn't open a way in for your phone. Try again, or restart your Mac." }
        return phone.number == nil ? "This Mac isn't on a network. Connect it to the same Wi-Fi as your phone." : "One moment"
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
                Text("From your phone").headline(25)
                Spacer()
                Toggle("Send from your phone", isOn: isOn).toggleStyle(.switch).labelsHidden().tint(Theme.main)
            }
            VStack(alignment: .leading, spacing: 11) {
                Step(1, "Put your phone on the same Wi-Fi as this Mac, scan the code with its camera and open the page.")
                Step(2, "Keep that page on your Home Screen. You only scan once.")
                Step(3, "Copy a link in any app, paste it there and tap Send.")
            }
            if phone.isOn, let address = phone.address, phone.number != nil {
                AddressBox(address: address)
                if phone.name != nil {
                    VStack(alignment: .leading, spacing: 2) {
                        Toggle("Use this Mac's name instead of its number", isOn: usesName).toggleStyle(.checkbox)
                        Text("The name keeps working when your router gives out new numbers. Some Android phones only understand the number.")
                            .font(.app(12.5)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true).padding(.leading, 20)
                    }
                    .font(.app(13))
                }
            }
            Text("Only phones with this code get in, and only on the same Wi-Fi. Links go straight to this Mac, never through the internet.")
                .font(.app(13)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button("It doesn't open on my phone") { isHelping = true }
                    .popover(isPresented: $isHelping, arrowEdge: .bottom) { Help() }
                Button("Use the Share menu") { page = .shortcut }.disabled(!phone.isOn)
            }
            .buttonStyle(LineButton(isSmall: true))
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                Button("Make a new code") { isAsking = true }.buttonStyle(LineButton(isSmall: true)).disabled(!phone.isOn)
                Spacer()
                Button("Done") { model.showPhone = false }.buttonStyle(MainButton()).keyboardShortcut(.cancelAction)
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
            Text("If the page doesn't open").font(.app(15, .bold))
            line("wifi", "Put both on the same Wi-Fi. Guest networks usually keep devices apart, and a VPN on the phone can too.")
            line("shield", "If macOS asks whether Encore may accept incoming connections, choose Allow. You can change that later in System Settings, Network, Firewall, Options.")
            line("iphone", "If a browser on the phone asks to find devices on your local network, allow it.")
            line("moon.zzz", "Your Mac has to be awake, with Encore open.")
            Button("Open Network Settings") {
                if let place = URL(string: "x-apple.systempreferences:com.apple.Network-Settings.extension") { NSWorkspace.shared.open(place) }
            }
            .buttonStyle(LineButton(isSmall: true))
        }
        .padding(20)
        .frame(width: 360)
    }

    private func line(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.main).frame(width: 18).accessibilityHidden(true)
            Text(text).font(.app(13)).fixedSize(horizontal: false, vertical: true)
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
                Text("From the Share menu").headline(25)
                Text("Make this shortcut once on your iPhone. After that, tap Share in YouTube, Instagram or Spotify and pick it.")
                    .font(.app(13)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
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
                Button("Back to the code") { page = .code }.buttonStyle(LineButton(isSmall: true))
                Spacer()
                Button("Done") { model.showPhone = false }.buttonStyle(MainButton()).keyboardShortcut(.cancelAction)
            }
        }
    }
}

// MARK: - Pieces

/// A number and one thing to do.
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
                .font(.app(12.5, .bold))
                .foregroundStyle(Theme.softInk)
                .frame(width: 23, height: 23)
                .background(Circle().fill(Theme.soft))
            Text(text).font(.app(13.5)).fixedSize(horizontal: false, vertical: true)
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
            .buttonStyle(LineButton(isSmall: true))
        }
        .padding(.leading, 13)
        .padding(.trailing, 9)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Theme.line))
        .onChange(of: address) { copied = false }
    }
}

/// The line in the sidebar. Its dot is on while phones can send links.
struct PhoneRow: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var phone: PhoneDesk

    var body: some View {
        SidebarRow(title: "From your phone", symbol: "iphone", isSelected: false, action: { model.showPhone = true }) {
            if phone.isOn { Circle().fill(phone.isBlocked ? Theme.warning : Tint.green.ink).frame(width: 8, height: 8) }
        }
        .help("Send links to this Mac from your phone")
        .accessibilityValue(phone.isOn ? "On" : "Off")
    }
}
