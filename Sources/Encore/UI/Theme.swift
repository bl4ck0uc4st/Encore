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
enum Gel: String, CaseIterable, Hashable {
    case velvet, peacock, fern

    /// Shades across one fold of the curtain, from shadow to ridge and back.
    var folds: [(at: Double, hex: UInt32)] {
        switch self {
        case .velvet: return [(0, 0x6D0B22), (0.22, 0x9C1531), (0.46, 0xD42C51), (0.62, 0xB01A3C), (0.84, 0x7D0F2A), (1, 0x6D0B22)]
        case .peacock: return [(0, 0x08324D), (0.22, 0x0F557E), (0.46, 0x1F88BA), (0.62, 0x11628C), (0.84, 0x0A3C5C), (1, 0x08324D)]
        case .fern: return [(0, 0x0A3D24), (0.22, 0x136540), (0.46, 0x279F63), (0.62, 0x167245), (0.84, 0x0D4A2C), (1, 0x0A3D24)]
        }
    }

    /// Main buttons. White text on it passes 4.5:1.
    var fill: Color {
        switch self {
        case .velvet: return Color(hex: 0xD3203F)
        case .peacock: return Color(hex: 0x0B6F9C)
        case .fern: return Color(hex: 0x167A45)
        }
    }

    /// Icons and small accents.
    var accent: Color {
        switch self {
        case .velvet: return Color(light: 0xC81C3B, dark: 0xFF6B84)
        case .peacock: return Color(light: 0x0B6F9C, dark: 0x5CC3EC)
        case .fern: return Color(light: 0x14713F, dark: 0x69D28A)
        }
    }

    /// Behind a selected row.
    var wash: Color {
        switch self {
        case .velvet: return Color(light: 0xFBE4E8, dark: 0x4A1A28)
        case .peacock: return Color(light: 0xDDEFF8, dark: 0x12384C)
        case .fern: return Color(light: 0xDDF2E5, dark: 0x133D28)
        }
    }

    /// The bar that shows how big a file is.
    var beam: LinearGradient {
        let start: Color
        switch self {
        case .velvet: start = Color(hex: 0xEF4462)
        case .peacock: start = Color(hex: 0x2C9ED2)
        case .fern: start = Color(hex: 0x35B36C)
        }
        return LinearGradient(colors: [start, Theme.light], startPoint: .leading, endPoint: .trailing)
    }

    /// Text set directly in the spotlight.
    var ink: Color {
        switch self {
        case .velvet: return Color(hex: 0x33040F)
        case .peacock: return Color(hex: 0x04202F)
        case .fern: return Color(hex: 0x04240F)
        }
    }
}

extension AppSection {
    var gel: Gel {
        switch self {
        case .video, .downloads: return .velvet
        case .audio: return .peacock
        case .spotify: return .fern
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
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(minHeight: 30)
            .foregroundStyle(isStrong ? Color(hex: 0x2A0610) : .white)
            .background(Capsule().fill(isStrong ? AnyShapeStyle(Theme.cream) : AnyShapeStyle(.white.opacity(configuration.isPressed ? 0.3 : 0.2))))
            .opacity(isEnabled ? 1 : 0.5)
            .contentShape(Capsule())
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
