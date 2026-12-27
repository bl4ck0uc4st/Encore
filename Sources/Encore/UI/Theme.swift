import AppKit
import SwiftUI

// MARK: - View state without the @State macro

/// In recent macOS SDKs `@State` is a macro whose plug-in ships only with the full Xcode app, so it
/// doesn't build with just the Command Line Tools. This wrapper keeps the same SwiftUI storage.
@propertyWrapper
struct LocalState<Value>: DynamicProperty {
    private let storage: State<Value>

    init(wrappedValue: Value) { storage = State(initialValue: wrappedValue) }

    var wrappedValue: Value {
        get { storage.wrappedValue }
        nonmutating set { storage.wrappedValue = newValue }
    }

    var projectedValue: Binding<Value> { storage.projectedValue }
}

// MARK: - Colour

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, opacity: opacity)
    }

    /// One colour for light windows and one for dark ones.
    init(light: UInt32, dark: UInt32) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return NSColor(Color(hex: isDark ? dark : light))
        })
    }
}

/// The six colours that tell things apart. Words in `ink` can be read on `wash`.
enum Tint: String, CaseIterable, Hashable {
    case rose, amber, green, violet, orchid, sky

    var ink: Color {
        switch self {
        case .rose: return Color(light: 0xD3275A, dark: 0xFF8FAE)
        case .amber: return Color(light: 0xB85408, dark: 0xFFB876)
        case .green: return Color(light: 0x0A7A4C, dark: 0x6FE0A8)
        case .violet: return Color(light: 0x7244CE, dark: 0xC3A6FF)
        case .orchid: return Color(light: 0xA8259E, dark: 0xF39BEB)
        case .sky: return Color(light: 0x0A71A6, dark: 0x7FD0F7)
        }
    }

    var wash: Color {
        switch self {
        case .rose: return Color(light: 0xFDEAF0, dark: 0x3D1E3A)
        case .amber: return Color(light: 0xFFEFDD, dark: 0x3B2632)
        case .green: return Color(light: 0xDFF5E9, dark: 0x17342F)
        case .violet: return Color(light: 0xF0EAFD, dark: 0x2D2255)
        case .orchid: return Color(light: 0xFBE8F8, dark: 0x3A1B49)
        case .sky: return Color(light: 0xE0F1FB, dark: 0x182F4D)
        }
    }
}

enum Theme {
    static let desk = Color(light: 0xFAF7F9, dark: 0x0F0B1D)
    /// The sidebar and the bar at the bottom.
    static let chrome = Color(light: 0xFFFFFF, dark: 0x171130)
    static let card = Color(light: 0xFFFFFF, dark: 0x1A1435)
    static let text = Color(light: 0x2A1631, dark: 0xF6F1FF)
    static let quiet = Color(light: 0x6B5B73, dark: 0xBCB0D3)
    static let faint = Color(light: 0x76667E, dark: 0x9F93B8)
    static let line = Color(light: 0xECE4EB, dark: 0x2D2549)
    static let hover = Color(light: 0xF5EFF4, dark: 0x221A40)
    static let sunken = Color(light: 0xF2EBF1, dark: 0x130E28)
    static let raised = Color(light: 0xFFFFFF, dark: 0x2E2450)
    static let track = Color(light: 0xEEE5EC, dark: 0x2B2349)
    /// The main button, and whatever is chosen.
    static let main = Color(light: 0xD3275A, dark: 0xFFB27C)
    static let onMain = Color(light: 0xFFFFFF, dark: 0x35132A)
    static let soft = Color(light: 0xFDEAF0, dark: 0x3A213F)
    static let softInk = Color(light: 0xB81C4A, dark: 0xFFC59B)
    static let ring = Color(light: 0xF3A0B8, dark: 0x8D5A5F)
    static let warning = Tint.amber.ink

    static let apricot = Color(hex: 0xFFB27C)
    static let glow = LinearGradient(colors: [Color(hex: 0xFF9B57), Color(hex: 0xF0486A)], startPoint: .leading, endPoint: .trailing)
}

/// Light, dark, or whatever the Mac is set to.
enum Look: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }
    var label: String { self == .system ? "Same as macOS" : rawValue.capitalized }

    @MainActor
    static func apply() {
        switch Look(rawValue: UserDefaults.standard.string(forKey: Pref.look) ?? "") ?? .system {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

// MARK: - Type

extension Font {
    /// DM Sans, which comes with the app.
    static func app(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        guard Assets.hasFont else { return .system(size: size, weight: weight) }
        let name: String
        switch weight {
        case .bold, .heavy, .black: name = "DMSans-Bold"
        case .semibold: name = "DMSans-SemiBold"
        case .medium: name = "DMSans-Medium"
        default: name = "DMSans-Regular"
        }
        return .custom(name, fixedSize: size)
    }
}

extension View {
    /// Headlines are bold and set tightly.
    func headline(_ size: CGFloat) -> some View {
        font(.app(size, .bold)).tracking(-size * 0.032)
    }

    func cardStyle(_ radius: CGFloat = 16, lifted: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(shape.fill(Theme.card).shadow(color: Color(hex: 0x3C143C, opacity: lifted ? 0.07 : 0), radius: 12, y: 6))
            .overlay(shape.strokeBorder(Theme.line))
    }

    func rounded(_ radius: CGFloat) -> some View { clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous)) }
}

// MARK: - Buttons

/// The one thing to do on a screen.
struct MainButton: ButtonStyle {
    var isSmall = false

    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, isSmall: isSmall) }

    private struct Face: View {
        let configuration: Configuration
        let isSmall: Bool
        @Environment(\.isEnabled) private var isEnabled
        @LocalState private var hovering = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: isSmall ? 9 : 11, style: .continuous)
            configuration.label
                .labelStyle(TightLabel())
                .font(.app(isSmall ? 13 : 14, .bold))
                .lineLimit(1)
                .padding(.horizontal, isSmall ? 13 : 20)
                .frame(height: isSmall ? 32 : 42)
                .foregroundStyle(Theme.onMain)
                .background(shape.fill(Theme.main).shadow(color: Color(hex: 0xB41446, opacity: isEnabled ? 0.18 : 0), radius: 3, y: 2))
                .brightness(configuration.isPressed ? -0.08 : (hovering ? 0.03 : 0))
                .opacity(isEnabled ? 1 : 0.45)
                .contentShape(shape)
                .onHover { hovering = $0 }
        }
    }
}

/// Everything else that can be pressed.
struct LineButton: ButtonStyle {
    var isSmall = false
    /// Without a border, for buttons inside rows.
    var isQuiet = false

    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, isSmall: isSmall, isQuiet: isQuiet) }

    private struct Face: View {
        let configuration: Configuration
        let isSmall: Bool
        let isQuiet: Bool
        @Environment(\.isEnabled) private var isEnabled
        @LocalState private var hovering = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: isSmall ? 9 : 11, style: .continuous)
            configuration.label
                .labelStyle(TightLabel())
                .font(.app(13.5, .semibold))
                .lineLimit(1)
                .padding(.horizontal, isSmall ? 12 : 17)
                .frame(height: isSmall ? 32 : 42)
                .foregroundStyle(Theme.text)
                .background(shape.fill(fill))
                .overlay(shape.strokeBorder(isQuiet ? .clear : Theme.line))
                .opacity(isEnabled ? 1 : 0.45)
                .contentShape(shape)
                .onHover { hovering = $0 }
        }

        private var fill: Color {
            if configuration.isPressed { return Theme.track }
            if hovering { return Theme.hover }
            return isQuiet ? Theme.sunken : Theme.card
        }
    }
}

/// Words that can be pressed, such as "Show all".
struct WordButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.app(13, .semibold))
            .foregroundStyle(Theme.softInk)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Rectangle())
    }
}

struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.icon.imageScale(.medium)
            configuration.title
        }
    }
}

struct RoundButton: View {
    let symbol: String
    let label: String
    var isFilled = false
    var size: CGFloat = 34
    let action: () -> Void
    @LocalState private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.38, weight: .semibold))
                .foregroundStyle(hovering ? Theme.text : Theme.quiet)
                .frame(width: size, height: size)
                .background(Circle().fill(hovering ? Theme.track : (isFilled ? Theme.sunken : .clear)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

/// A choice that's on or off. A tick says which.
struct ChoiceChip: View {
    let title: String
    let symbol: String
    @Binding var isOn: Bool
    @Environment(\.isEnabled) private var isEnabled
    @LocalState private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        Button {
            isOn.toggle()
        } label: {
            HStack(spacing: 7) {
                Image(systemName: isOn ? "checkmark" : symbol).font(.system(size: 11.5, weight: .bold)).frame(width: 15)
                Text(title).font(.app(13, .semibold)).lineLimit(1)
            }
            .padding(.horizontal, 12)
            .frame(height: 34)
            .foregroundStyle(isOn ? Theme.softInk : Theme.quiet)
            .background(shape.fill(isOn ? Theme.soft : (hovering ? Theme.hover : Theme.card)))
            .overlay(shape.strokeBorder(isOn ? .clear : Theme.line))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.45)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }
}

/// A row of small buttons where one is picked.
struct Segments<Value: Hashable>: View {
    struct Option {
        let value: Value
        let name: String
        var symbol: String?
    }

    let options: [Option]
    @Binding var selection: Value
    let label: String
    /// Every part as wide as the others.
    var isEven = true
    /// Without names there are only symbols.
    var showsNames = true

    init(_ options: [(Value, String)], selection: Binding<Value>, label: String, isEven: Bool = true) {
        self.options = options.map { Option(value: $0.0, name: $0.1) }
        _selection = selection
        self.label = label
        self.isEven = isEven
    }

    init(symbols options: [(Value, String, String)], selection: Binding<Value>, label: String, showsNames: Bool = true) {
        self.options = options.map { Option(value: $0.0, name: $0.1, symbol: $0.2) }
        _selection = selection
        self.label = label
        self.showsNames = showsNames
    }

    var body: some View {
        HStack(spacing: 3) {
            ForEach(options, id: \.value) { option in
                let isOn = option.value == selection
                Button {
                    selection = option.value
                } label: {
                    HStack(spacing: 6) {
                        if let symbol = option.symbol { Image(systemName: symbol).font(.system(size: 12, weight: .semibold)) }
                        if showsNames { Text(option.name).font(.app(13, .semibold)).lineLimit(1) }
                    }
                    .foregroundStyle(isOn ? Theme.softInk : Theme.faint)
                    .padding(.horizontal, 11)
                    .frame(maxWidth: isEven ? .infinity : nil)
                    .frame(height: 30)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(isOn ? Theme.raised : .clear)
                        .shadow(color: Color(hex: 0x280A28, opacity: isOn ? 0.12 : 0), radius: 1.5, y: 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(showsNames ? "" : option.name)
                .accessibilityLabel(option.name)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Theme.sunken))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

/// A pop-up menu that looks like the other buttons.
struct ChoiceMenu<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var selection: Value
    let label: String

    var body: some View {
        Menu {
            Picker(label, selection: $selection) {
                ForEach(options, id: \.0) { Text($0.1).tag($0.0) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: 7) {
                Text(options.first { $0.0 == selection }?.1 ?? "")
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9.5, weight: .bold)).foregroundStyle(Theme.faint)
            }
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(LineButton(isSmall: true))
        .fixedSize()
        .accessibilityLabel(label)
    }
}

/// A symbol on a tinted square.
struct Emblem: View {
    let symbol: String
    let tint: Tint
    var size: CGFloat = 46

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(tint.ink)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).fill(tint.wash))
            .accessibilityHidden(true)
    }
}

/// A few words on a tinted ground.
struct Badge: View {
    let text: String
    let tint: Tint

    var body: some View {
        Text(text)
            .font(.app(11.5, .bold))
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(tint.ink)
            .padding(.horizontal, 8)
            .frame(height: 22)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(tint.wash))
    }
}

struct CountBadge: View {
    let count: Int

    var body: some View {
        Text(count, format: .number)
            .font(.app(12, .bold))
            .foregroundStyle(Theme.quiet)
            .padding(.horizontal, 7)
            .frame(minWidth: 22, minHeight: 20)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.sunken))
    }
}

/// The heading of one part of a screen, with something to press at the far end.
struct SectionHead<End: View>: View {
    let title: String
    var count: Int?
    @ViewBuilder let end: End

    init(_ title: String, count: Int? = nil, @ViewBuilder end: () -> End) {
        self.title = title
        self.count = count
        self.end = end()
    }

    var body: some View {
        HStack(spacing: 11) {
            Text(title).headline(20).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            if let count { CountBadge(count: count) }
            Spacer(minLength: 8)
            end
        }
        .frame(minHeight: 30)
    }
}

extension SectionHead where End == EmptyView {
    init(_ title: String, count: Int? = nil) { self.init(title, count: count) { EmptyView() } }
}

struct Tick: View {
    let isOn: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        ZStack {
            shape.fill(isOn ? Theme.main : Theme.card)
            shape.strokeBorder(isOn ? .clear : Theme.ring, lineWidth: 1.5)
            if isOn { Image(systemName: "checkmark").font(.system(size: 10, weight: .black)).foregroundStyle(Theme.onMain) }
        }
        .frame(width: 18, height: 18)
    }
}

/// The dot in front of something you pick one of.
struct Dot: View {
    let isOn: Bool

    var body: some View {
        Circle()
            .strokeBorder(isOn ? Theme.main : Theme.ring.opacity(0.75), lineWidth: isOn ? 5.5 : 1.6)
            .background(Circle().fill(Theme.card))
            .frame(width: 18, height: 18)
    }
}

/// How much has arrived.
struct ProgressLine: View {
    let fraction: Double
    var isResting = false
    var height: CGFloat = 7

    var body: some View {
        GeometryReader { space in
            Capsule().fill(Theme.track)
            Capsule()
                .fill(isResting ? AnyShapeStyle(Theme.faint) : AnyShapeStyle(Theme.glow))
                .frame(width: max(height, space.size.width * min(1, max(0, fraction))))
                .opacity(fraction > 0 ? 1 : 0)
        }
        .frame(height: height)
        .animation(.linear(duration: 0.25), value: fraction)
        .accessibilityHidden(true)
    }
}

// MARK: - Glass

extension View {
    /// Liquid Glass where macOS has it, frosted glass where it doesn't.
    @ViewBuilder
    func floatingGlass(cornerRadius: CGFloat = 16) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            glassEffect(.regular, in: shape)
        } else {
            frosted(shape)
        }
        #else
        frosted(shape)
        #endif
    }

    private func frosted(_ shape: RoundedRectangle) -> some View {
        background(.regularMaterial, in: shape)
            .overlay(shape.strokeBorder(Color.primary.opacity(0.1)))
            .shadow(color: .black.opacity(0.22), radius: 16, y: 6)
    }
}

// MARK: - Window

/// Empty places at the top of the window move it, as a title bar would.
struct WindowHandle: NSViewRepresentable {
    final class Handle: NSView {
        override var mouseDownCanMoveWindow: Bool { true }

        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 {
                if UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") == "Minimize" { window?.performMiniaturize(nil) } else { window?.performZoom(nil) }
            } else {
                window?.performDrag(with: event)
            }
        }
    }

    func makeNSView(context: Context) -> Handle { Handle() }
    func updateNSView(_ view: Handle, context: Context) {}
}

// MARK: - Sheets

extension View {
    /// Lets Encore quit while this sheet is open. macOS refuses that unless someone says it's fine.
    func quitsAnytime() -> some View { background(SheetPermit().accessibilityHidden(true)) }
}

private struct SheetPermit: NSViewRepresentable {
    final class Probe: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.preventsApplicationTerminationWhenModal = false
        }
    }

    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) {}
}
