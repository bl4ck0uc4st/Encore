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

/// Each part of Encore is lit through its own coloured gel, the way stage lights are.
/// `house` is the plain charcoal curtain behind the Downloads list, which turns gold as things arrive.
enum Gel: String, CaseIterable, Hashable {
    case velvet, peacock, fern, house

    typealias Ramp = [(at: Double, hex: UInt32)]

    /// Shades across one fold of the unlit curtain, from shadow to ridge and back.
    var cloth: Ramp {
        switch self {
        case .velvet: return [(0, 0x6D0B22), (0.22, 0x99132F), (0.46, 0xCF2A4E), (0.62, 0xB01A3C), (0.84, 0x7D0F2A), (1, 0x6D0B22)]
        case .peacock: return [(0, 0x08324D), (0.22, 0x0D4F76), (0.46, 0x1C83B4), (0.62, 0x11628C), (0.84, 0x0A3C5C), (1, 0x08324D)]
        case .fern: return [(0, 0x0A3D24), (0.22, 0x115A37), (0.46, 0x22955C), (0.62, 0x167245), (0.84, 0x0D4A2C), (1, 0x0A3D24)]
        case .house: return [(0, 0x242027), (0.22, 0x37323C), (0.46, 0x544C58), (0.62, 0x3F3944), (0.84, 0x2B272E), (1, 0x242027)]
        }
    }

    /// The same folds in the spotlight.
    var lit: Ramp {
        switch self {
        case .velvet: return [(0, 0xD2443F), (0.22, 0xF27D4F), (0.46, 0xFFC488), (0.62, 0xFFA66B), (0.84, 0xE25A48), (1, 0xD2443F)]
        case .peacock: return [(0, 0x145F83), (0.22, 0x2788B3), (0.46, 0x7CCDE9), (0.62, 0x3A9CC7), (0.84, 0x176B92), (1, 0x145F83)]
        case .fern: return [(0, 0x17653A), (0.22, 0x2A8B50), (0.46, 0x8AD6A3), (0.62, 0x3FA668), (0.84, 0x1A7042), (1, 0x17653A)]
        case .house: return [(0, 0x5A3C1D), (0.22, 0x8A6234), (0.46, 0xD9A55F), (0.62, 0xA97A44), (0.84, 0x684824), (1, 0x5A3C1D)]
        }
    }

    /// Darkness of the house when the spot is on.
    var dim: Color {
        switch self {
        case .velvet: return Color(hex: 0x12040A)
        case .peacock: return Color(hex: 0x030C14)
        case .fern: return Color(hex: 0x020E08)
        case .house: return Color(hex: 0x0C0A0D)
        }
    }

    /// Light that spills past the edge of the spot.
    var halo: Color {
        switch self {
        case .velvet: return Color(hex: 0xFF8A5C)
        case .peacock: return Color(hex: 0x4FB6E0)
        case .fern: return Color(hex: 0x58C586)
        case .house: return Color(hex: 0xE0A85C)
        }
    }

    /// Main buttons. White text on it passes 4.5:1.
    var fill: Color {
        switch self {
        case .velvet: return Color(hex: 0xD3203F)
        case .peacock: return Color(hex: 0x0B6F9C)
        case .fern: return Color(hex: 0x167A45)
        case .house: return Color(light: 0x5F5963, dark: 0x57515B)
        }
    }

    /// Icons and small accents.
    var accent: Color {
        switch self {
        case .velvet: return Color(light: 0xC81C3B, dark: 0xFF6B84)
        case .peacock: return Color(light: 0x0B6F9C, dark: 0x5CC3EC)
        case .fern: return Color(light: 0x14713F, dark: 0x69D28A)
        case .house: return Color(light: 0x4A444E, dark: 0xD6D1D5)
        }
    }

    /// Behind a selected row.
    var wash: Color {
        switch self {
        case .velvet: return Color(light: 0xFBE4E8, dark: 0x4A1A28)
        case .peacock: return Color(light: 0xDDEFF8, dark: 0x12384C)
        case .fern: return Color(light: 0xDDF2E5, dark: 0x173B27)
        case .house: return Theme.sunken
        }
    }

    /// The bar that shows how big a file is.
    var beam: LinearGradient {
        let start: Color
        switch self {
        case .velvet: start = Color(hex: 0xEF4462)
        case .peacock: start = Color(hex: 0x2C9ED2)
        case .fern: start = Color(hex: 0x35B36C)
        case .house: start = Color(hex: 0xC48A45)
        }
        return LinearGradient(colors: [start, Theme.light], startPoint: .leading, endPoint: .trailing)
    }

    /// Text set directly in the spotlight.
    var ink: Color {
        switch self {
        case .velvet: return Color(hex: 0x33040F)
        case .peacock: return Color(hex: 0x04202F)
        case .fern: return Color(hex: 0x04240F)
        case .house: return Color(hex: 0x241604)
        }
    }
}

extension AppSection {
    var gel: Gel {
        switch self {
        case .video: return .velvet
        case .audio: return .peacock
        case .spotify: return .fern
        case .downloads: return .house
        }
    }
}

enum Theme {
    /// The warm light every gel shines into.
    static let light = Color(hex: 0xFFC98A)
    static let cream = Color(hex: 0xFFF1E4)
    static let window = Color(light: 0xFFFFFF, dark: 0x1D1C1F)
    static let sunken = Color(light: 0xF1EEF2, dark: 0x343138)
    static let raised = Color(light: 0xFFFFFF, dark: 0x6A646D)
    static let line = Color(light: 0xDAD4DC, dark: 0x4A464E)
    static let quiet = Color(light: 0x5F5963, dark: 0xC4BEC3)
    static let track = Color(light: 0xCFC8D1, dark: 0x5B565E)
    static let warning = Color(light: 0x9A5300, dark: 0xFFC069)
    /// Figures that change while something downloads.
    static let progress = Color(light: 0x8A4B00, dark: 0xFFC98A)

    /// Headlines are set like a gig poster: heavy and narrow.
    static func poster(_ size: CGFloat, _ weight: Font.Weight = .heavy) -> Font {
        .system(size: size, weight: weight).width(.condensed)
    }
}

// MARK: - Buttons

struct FilledButton: ButtonStyle {
    var gel: Gel
    var large = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: large ? 16 : 13, weight: large ? .bold : .semibold))
            .lineLimit(1)
            .padding(.horizontal, large ? 22 : 14)
            .frame(minHeight: large ? 48 : 30)
            .frame(maxWidth: large ? .infinity : nil)
            .foregroundStyle(.white)
            .background(Capsule().fill(gel.fill))
            .overlay(Capsule().strokeBorder(.white.opacity(0.16), lineWidth: 1))
            .brightness(configuration.isPressed ? -0.08 : 0)
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(Capsule())
    }
}

struct QuietButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(minHeight: 28)
            .foregroundStyle(Color.primary)
            .background(Capsule().fill(Color.primary.opacity(configuration.isPressed ? 0.16 : 0.09)))
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(Capsule())
    }
}

/// Buttons that sit on the curtain, in any appearance.
struct StageButton: ButtonStyle {
    var isStrong = false
    /// For cloth that may be brightly lit behind the button.
    var isDark = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(minHeight: 30)
            .foregroundStyle(isStrong ? Color(hex: 0x2A0610) : .white)
            .background(Capsule().fill(background(configuration.isPressed)))
            .overlay(Capsule().strokeBorder(.white.opacity(isDark ? 0.24 : 0)))
            .opacity(isEnabled ? 1 : 0.5)
            .contentShape(Capsule())
    }

    private func background(_ isPressed: Bool) -> Color {
        if isStrong { return Theme.cream }
        return isDark ? .black.opacity(isPressed ? 0.75 : 0.58) : .white.opacity(isPressed ? 0.3 : 0.2)
    }
}

struct IconButton: View {
    let symbol: String
    let label: String
    var role: ButtonRole?
    let action: () -> Void
    @LocalState private var hovering = false

    var body: some View {
        Button(role: role, action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 30, height: 30)
                .background(Circle().fill(Color.primary.opacity(hovering ? 0.14 : 0.07)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

// MARK: - Glass

extension View {
    /// Liquid Glass where macOS has it, a frosted capsule where it doesn't.
    @ViewBuilder
    func floatingGlass(cornerRadius: CGFloat = 22) -> some View {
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

    /// Lets the curtain continue behind the sidebar on systems that support it.
    @ViewBuilder
    func continuesUnderSidebar() -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            backgroundExtensionEffect()
        } else {
            self
        }
        #else
        self
        #endif
    }
}
