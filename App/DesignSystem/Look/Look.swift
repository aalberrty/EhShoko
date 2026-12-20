import EhModels
import SwiftUI
import UIKit

// MARK: - Look & Environment

nonisolated enum Look: Hashable, Sendable, CaseIterable {
    case shelf, wall, ledger

    init(_ style: DesignStyle) {
        switch style {
        case .shelf: self = .shelf
        case .wall: self = .wall
        case .ledger: self = .ledger
        }
    }
}

extension EnvironmentValues {
    @Entry var look: Look = .shelf
    @Entry var onTint: Color = .white
    @Entry var lookTint: Color = .accentColor
}

extension View {
    func lookEnvironment(_ look: Look, accent: RGBColor) -> some View {
        modifier(LookEnvironment(look: look, accent: accent))
    }

    func windowLook(_ look: Look) -> some View {
        background(WindowLookWriter(look: look))
    }

    func lookSectionHeader() -> some View { modifier(LookSectionHeader()) }
    func lookTitleDesign() -> some View { modifier(LookFontDesign(isTitle: true)) }
    func lookSyntaxDesign() -> some View { modifier(LookFontDesign(isTitle: false)) }
}

private struct LookEnvironment: ViewModifier {
    let look: Look
    let accent: RGBColor

    func body(content: Content) -> some View {
        let resolved = look.tint(for: accent)
        content
            .environment(\.look, look)
            .environment(\.onTint, resolved.onTint)
            .environment(\.lookTint, resolved.tint)
            .tint(resolved.tint)
    }
}

// MARK: - Color Tokens

nonisolated extension Look {
    var background: Color { palette.background.color }
    var surface: Color { palette.surface.color }
    var raised: Color { palette.raised.color }
    var label: Color { palette.label.color }
    var secondaryLabel: Color { palette.secondaryLabel.color }
    var tertiaryLabel: Color { palette.tertiaryLabel.color }
    var separator: Color { palette.separator.color }
    var fill: Color { palette.fill.color }
    var fill2: Color { palette.fill2.color }
    var fill3: Color { palette.fill3.color }
    var defaultAccent: Color { palette.defaultAccent.color }
    var onAccent: Color { palette.onAccent.color }
    var rating: Color { LookPalette.rating.color }

    static let traitSeparator = Color(uiColor: UIColor { traits in
        traits[LookTrait.self].palette.separator.uiColor.resolvedColor(with: traits)
    })

    var uiLabel: UIColor { palette.label.uiColor }
    var uiSecondaryLabel: UIColor { palette.secondaryLabel.uiColor }
    var uiDefaultAccent: UIColor { palette.defaultAccent.uiColor }

    fileprivate var palette: LookPalette {
        switch self {
        case .shelf: .shelf
        case .wall: .wall
        case .ledger: .ledger
        }
    }
}

private nonisolated struct LookColor: Sendable {
    let uiColor: UIColor
    let color: Color

    init(light: (UInt32, Double), dark: (UInt32, Double)) {
        let lightRGBA = Self.rgba(light.0, alpha: light.1)
        let darkRGBA = Self.rgba(dark.0, alpha: dark.1)
        let resolved = UIColor { traits in
            let vals = traits.userInterfaceStyle == .dark ? darkRGBA : lightRGBA
            let alpha = traits.accessibilityContrast == .high ? vals.3 + (1 - vals.3) / 3 : vals.3
            return UIColor(red: vals.0, green: vals.1, blue: vals.2, alpha: alpha)
        }
        uiColor = resolved
        color = Color(uiColor: resolved)
    }

    init(_ lightHex: UInt32, _ darkHex: UInt32) {
        self.init(light: (lightHex, 1), dark: (darkHex, 1))
    }

    private static func rgba(_ hex: UInt32, alpha: Double) -> (Double, Double, Double, Double) {
        (Double((hex >> 16) & 0xFF) / 255, Double((hex >> 8) & 0xFF) / 255, Double(hex & 0xFF) / 255, alpha)
    }
}

private nonisolated struct LookPalette: Sendable {
    let background, surface, raised, label, secondaryLabel, tertiaryLabel: LookColor
    let separator, fill, fill2, fill3, defaultAccent, onAccent: LookColor

    static let rating = LookColor(0xC87D00, 0xFFD60A)
    private static let coolFill1 = LookColor(light: (0x787880, 0.20), dark: (0x787880, 0.32))
    private static let coolFill2 = LookColor(light: (0x787880, 0.13), dark: (0x787880, 0.22))
    private static let coolFill3 = LookColor(light: (0x787880, 0.075), dark: (0x787880, 0.13))
    private static let coolSec = LookColor(light: (0x3C3C43, 0.73), dark: (0xEBEBF5, 0.66))
    private static let coolTert = LookColor(light: (0x3C3C43, 0.42), dark: (0xEBEBF5, 0.40))
    private static let coolSep = LookColor(light: (0x3C3C43, 0.17), dark: (0x787880, 0.38))

    static let shelf = LookPalette(
        background: LookColor(0xFFFFFF, 0x000000), surface: LookColor(0xF2F2F7, 0x1C1C1E),
        raised: LookColor(0xFFFFFF, 0x2C2C2E), label: LookColor(0x000000, 0xFFFFFF),
        secondaryLabel: coolSec, tertiaryLabel: coolTert, separator: coolSep,
        fill: coolFill1, fill2: coolFill2, fill3: coolFill3,
        defaultAccent: LookColor(0x5856D6, 0x5E5CE6), onAccent: LookColor(0xFFFFFF, 0xFFFFFF)
    )

    static let wall = LookPalette(
        background: LookColor(0xFFFFFF, 0x000000), surface: LookColor(0xF0F0F3, 0x18181A),
        raised: LookColor(0xFFFFFF, 0x2A2A2D), label: LookColor(0x000000, 0xFFFFFF),
        secondaryLabel: coolSec, tertiaryLabel: coolTert, separator: coolSep,
        fill: coolFill1, fill2: coolFill2, fill3: coolFill3,
        defaultAccent: LookColor(0x000000, 0xFFFFFF), onAccent: LookColor(0xFFFFFF, 0x000000)
    )

    static let ledger = LookPalette(
        background: LookColor(0xF7F4EE, 0x121110), surface: LookColor(0xEFEBE3, 0x1C1B19),
        raised: LookColor(0xFFFDF8, 0x262422), label: LookColor(0x1B1A18, 0xF3EFE8),
        secondaryLabel: LookColor(light: (0x2E2820, 0.70), dark: (0xF0E8DC, 0.68)),
        tertiaryLabel: LookColor(light: (0x2E2820, 0.44), dark: (0xF0E8DC, 0.42)),
        separator: LookColor(light: (0x2E2820, 0.16), dark: (0xF0E8DC, 0.14)),
        fill: LookColor(light: (0x6E6454, 0.20), dark: (0x968C7D, 0.30)),
        fill2: LookColor(light: (0x6E6454, 0.13), dark: (0x968C7D, 0.20)),
        fill3: LookColor(light: (0x6E6454, 0.08), dark: (0x968C7D, 0.12)),
        defaultAccent: LookColor(0xC2371F, 0xFF7256), onAccent: LookColor(0xFFFFFF, 0x1F0B06)
    )
}

// MARK: - Type Tokens

nonisolated struct SectionHeaderStyle: Equatable, Sendable {
    let font: Font
    let isUppercase: Bool
    let tracking: CGFloat
    let isSecondary: Bool
}

nonisolated extension Look {
    var titleDesign: Font.Design { self == .ledger ? .serif : .default }
    var syntaxDesign: Font.Design { self == .shelf ? .default : .monospaced }

    var sectionHeader: SectionHeaderStyle {
        switch self {
        case .shelf: SectionHeaderStyle(font: .title2.bold(), isUppercase: false, tracking: 0, isSecondary: false)
        case .wall: SectionHeaderStyle(font: .footnote.bold(), isUppercase: true, tracking: 0.5, isSecondary: true)
        case .ledger: SectionHeaderStyle(font: .caption2.bold(), isUppercase: true, tracking: 0.9, isSecondary: true)
        }
    }
}

private struct LookSectionHeader: ViewModifier {
    @Environment(\.look) private var look

    func body(content: Content) -> some View {
        let style = look.sectionHeader
        content
            .font(style.font)
            .tracking(style.tracking)
            .textCase(style.isUppercase ? .uppercase : nil)
            .foregroundStyle(style.isSecondary ? look.secondaryLabel : look.label)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct LookFontDesign: ViewModifier {
    let isTitle: Bool
    @Environment(\.look) private var look

    func body(content: Content) -> some View {
        content.fontDesign(isTitle ? look.titleDesign : look.syntaxDesign)
    }
}

// MARK: - Accent Resolution

struct LookTint {
    let tint: Color
    let onTint: Color
    let uiTint: UIColor
}

extension Look {
    func tint(for accent: RGBColor) -> LookTint {
        guard !accent.isDefaultAccent else {
            return LookTint(tint: defaultAccent, onTint: onAccent, uiTint: uiDefaultAccent)
        }
        let uiColor = UIColor(red: accent.red, green: accent.green, blue: accent.blue, alpha: 1)
        return LookTint(tint: Color(uiColor: uiColor), onTint: accent.isLight ? .black : .white, uiTint: uiColor)
    }
}

extension RGBColor {
    var isDefaultAccent: Bool {
        let tolerance = 1.5 / 255
        return Self.defaultAccentVariants.contains { variant in
            abs(red - variant.red) < tolerance && abs(green - variant.green) < tolerance
                && abs(blue - variant.blue) < tolerance
        }
    }

    private static let defaultAccentVariants: [RGBColor] = {
        var variants: [RGBColor] = [
            .systemBlue, RGBColor(hex: "0A84FF"), RGBColor(hex: "0040DD"), RGBColor(hex: "409CFF")
        ].compactMap(\.self)
        for style in [UIUserInterfaceStyle.light, .dark] {
            for contrast in [UIAccessibilityContrast.normal, .high] {
                let traits = UITraitCollection { mutable in
                    mutable.userInterfaceStyle = style
                    mutable.accessibilityContrast = contrast
                }
                var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
                let resolved = UIColor.systemBlue.resolvedColor(with: traits)
                if resolved.getRed(&red, green: &green, blue: &blue, alpha: &alpha) {
                    variants.append(RGBColor(red: red, green: green, blue: blue))
                }
            }
        }
        return variants
    }()
}

// MARK: - Window LookTrait & Mark Colors

nonisolated struct LookTrait: UITraitDefinition {
    static let defaultValue = Look.shelf
    static let affectsColorAppearance = true
}

private struct WindowLookWriter: UIViewRepresentable {
    let look: Look

    func makeUIView(context: Context) -> Anchor {
        let view = Anchor()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ view: Anchor, context: Context) { view.look = look }

    final class Anchor: UIView {
        var look = Look.shelf { didSet { apply() } }
        private var replaced: Look?

        override func didMoveToWindow() { super.didMoveToWindow(); apply() }

        override func willMove(toWindow newWindow: UIWindow?) {
            super.willMove(toWindow: newWindow)
            if newWindow == nil, let window, let replaced {
                window.traitOverrides[LookTrait.self] = replaced
                self.replaced = nil
            }
        }

        private func apply() {
            guard let window else { return }
            let current = window.traitCollection[LookTrait.self]
            guard current != look else { return }
            if replaced == nil { replaced = current }
            window.traitOverrides[LookTrait.self] = look
        }
    }
}

nonisolated extension EhModels.Category {
    private static let fallbackMarkColor = Color("Look/Category/\(Self.misc.rawValue)")
    private static let markColors: [Self: Color] = Dictionary(
        uniqueKeysWithValues: allCases.map { category in
            let named: Self = category == .private ? .misc : category
            return (category, Color("Look/Category/\(named.rawValue)"))
        }
    )

    var markColor: Color {
        Self.markColors[self] ?? Self.fallbackMarkColor
    }
}

nonisolated extension TagNamespace {
    private static let fallbackMarkColor = Color("Look/Namespace/\(Self.other.rawValue)")
    private static let markColors: [Self: Color] = Dictionary(
        uniqueKeysWithValues: allCases.map { namespace in
            let named: TagNamespace = switch namespace {
            case .language, .reclass, .temp: .other
            default: namespace
            }
            return (namespace, Color("Look/Namespace/\(named.rawValue)"))
        }
    )

    var markColor: Color {
        Self.markColors[self] ?? Self.fallbackMarkColor
    }
}

nonisolated enum FolderColor {
    private static let colors: [Color] = (0...9).map { Color("Look/Folder/Folder \($0)") }

    static func color(forFolder index: Int) -> Color {
        colors[min(max(index, 0), 9)]
    }
}
