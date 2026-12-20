import CoreText
import EhModels
import SwiftUI
import UIKit

/// Flat slot index into a `SchematicPalette`'s resolved tokens (`0..<13`) or shared stand-in colors.
nonisolated struct PaletteTone: Sendable {
    let slot: Int

    // Look-dependent tokens (resolved per palette).
    static let ground = PaletteTone(slot: 0)
    static let surface = PaletteTone(slot: 1)
    static let raised = PaletteTone(slot: 2)
    static let label = PaletteTone(slot: 3)
    static let secondary = PaletteTone(slot: 4)
    static let tertiary = PaletteTone(slot: 5)
    static let fill = PaletteTone(slot: 6)
    static let separator = PaletteTone(slot: 7)
    static let accent = PaletteTone(slot: 8)
    static let onAccent = PaletteTone(slot: 9)
    static let onAccentDim = PaletteTone(slot: 10)
    static let readerBackground = PaletteTone(slot: 11)
    static let chrome = PaletteTone(slot: 12)

    // Stand-in colors shared across all looks.
    static let white = PaletteTone(slot: 13)
    static let white90 = PaletteTone(slot: 14)
    static let paper = PaletteTone(slot: 15)
    static let paper85 = PaletteTone(slot: 16)
    static let paper75 = PaletteTone(slot: 17)
    static let ink = PaletteTone(slot: 18)
    static let muted = PaletteTone(slot: 19)
    static let star = PaletteTone(slot: 20)
    static let tokenGrey = PaletteTone(slot: 21)

    static func cover(_ index: Int) -> PaletteTone { PaletteTone(slot: 22 + index % 9) }
    static func coverDim(_ index: Int) -> PaletteTone { PaletteTone(slot: 31 + index % 9) }
    static func category(_ index: Int) -> PaletteTone { PaletteTone(slot: 40 + index % 6) }
    static func categoryDim(_ index: Int) -> PaletteTone { PaletteTone(slot: 46 + index % 6) }
    static func folder(_ index: Int) -> PaletteTone { PaletteTone(slot: 52 + index % 6) }
    static func namespace(_ index: Int) -> PaletteTone { PaletteTone(slot: 58 + index % 4) }
    static func panel(_ index: Int) -> PaletteTone { PaletteTone(slot: 62 + index % 4) }
}

/// Look tokens resolved into sRGB `CGColor`s once per `(look, accent, scheme, contrast)` and cached
/// on `@MainActor` (at most 12 entries), eliminating redundant `UIColor.resolvedColor` work across
/// all 11 previews on `DesignScreen` and every frame of `PresetStage`.
/// `@unchecked Sendable` is safe because every stored color and `CGGradient` is immutable.
nonisolated struct SchematicPalette: Equatable, Hashable, @unchecked Sendable {
    struct Key: Hashable, Sendable {
        let look: Look
        let accent: RGBColor
        let isDark: Bool
        let isHighContrast: Bool
    }

    let key: Key
    let tokens: [CGColor]
    let groundClear: CGColor
    let fadeGradient: CGGradient?
    let wallBackdropGradient: CGGradient?
    let dropAlpha: CGFloat
    let titleDesign: Font.Design

    var ground: CGColor { tokens[0] }
    var label: CGColor { tokens[3] }
    var separator: CGColor { tokens[7] }

    static let srgb = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    static let wallBackdropMid = hex(0x7A3A5A)
    static let wallBackdropCover = hex(0xE86A8A)

    private static let readerLight: [Look: CGColor] = [
        .shelf: hex(0xE6E6EA), .wall: hex(0xE4E4E8), .ledger: hex(0xDEDBD3),
    ]

    private static let sharedColors: [CGColor] = {
        let covers = [0x4F9FD6, 0x8A63D2, 0xF09A3E, 0x5FB37A, 0xE86A8A, 0x2FA7A0, 0xB79A5B, 0xD8553B, 0x5560C8]
        let categories = [0x9E2720, 0xDB6C24, 0xD38F1D, 0x6A936D, 0x5FA9CF, 0x6A32A2]
        let folders = [0x8E8E93, 0xE5484D, 0xF2853B, 0xE5B93C, 0x58B368, 0x4C7CF0]
        let namespacesAndPanels = [0xD9538F, 0x4F7FD6, 0xD9812F, 0x2FA79A, 0xD9D5CC, 0xC4C0B7, 0xE3E0D8, 0xB9B5AD]
        let base = [
            hex(0xFFFFFF), hex(0xFFFFFF, 0.9), hex(0xF4F1EA), hex(0xF4F1EA, 0.85), hex(0xF4F1EA, 0.75),
            hex(0x222222), hex(0x8A857C), hex(0xF0A000), hex(0x8E8E93),
        ]
        return base
            + covers.map { hex($0) } + covers.map { hex($0, 0.28) }
            + categories.map { hex($0) } + categories.map { hex($0, 0.27) }
            + (folders + namespacesAndPanels).map { hex($0) }
    }()

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.key == rhs.key }
    func hash(into hasher: inout Hasher) { hasher.combine(key) }

    func color(_ tone: PaletteTone) -> CGColor {
        tone.slot < 13 ? tokens[tone.slot] : Self.sharedColors[tone.slot - 13]
    }

    static func hex(_ value: Int, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(
            srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: alpha
        )
    }

    @MainActor private static var cache: [Key: SchematicPalette] = [:]

    @MainActor
    static func cached(
        look: Look, accent: RGBColor, colorScheme: ColorScheme, contrast: ColorSchemeContrast
    ) -> SchematicPalette {
        let key = Key(look: look, accent: accent, isDark: colorScheme == .dark, isHighContrast: contrast == .increased)
        if let hit = cache[key] { return hit }
        let tint = look.tint(for: accent)
        let palette = Self(key: key, look: look, accent: tint.tint, onAccent: tint.onTint)
        if cache.count >= 12 { cache.removeAll(keepingCapacity: true) }
        cache[key] = palette
        return palette
    }

    /// Resolves every dynamic UIKit color against a single `UITraitCollection` on `@MainActor`.
    @MainActor
    private init(key: Key, look: Look, accent: Color, onAccent: Color) {
        let traits = UITraitCollection { mutableTraits in
            mutableTraits.userInterfaceStyle = key.isDark ? .dark : .light
            mutableTraits.accessibilityContrast = key.isHighContrast ? .high : .normal
        }
        func resolve(_ color: Color) -> CGColor {
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
            _ = UIColor(color).resolvedColor(with: traits).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
            return CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
        }
        let ground = resolve(look.background)
        let resolvedOnAccent = resolve(onAccent)
        let reader = key.isDark ? Self.hex(0x000000) : (Self.readerLight[look] ?? Self.hex(0xE6E6EA))
        let chrome = look == .ledger
            ? (key.isDark ? Self.hex(0x34312E, 0.96) : Self.hex(0xFFFDF8, 0.97))
            : (key.isDark ? Self.hex(0x3E3E42, 0.94) : Self.hex(0xFCFCFD, 0.96))
        let groundClear = ground.copy(alpha: 0) ?? ground
        self.key = key
        self.groundClear = groundClear
        self.fadeGradient = CGGradient(
            colorsSpace: Self.srgb, colors: [groundClear, ground, ground] as CFArray, locations: [0, 0.7, 1]
        )
        self.wallBackdropGradient = CGGradient(
            colorsSpace: Self.srgb,
            colors: [Self.wallBackdropCover, Self.wallBackdropMid, ground] as CFArray,
            locations: [0, 0.55, 1]
        )
        self.dropAlpha = key.isDark ? 0.5 : 0.16
        self.titleDesign = look.titleDesign
        self.tokens = [
            ground, resolve(look.surface), resolve(look.raised), resolve(look.label),
            resolve(look.secondaryLabel), resolve(look.tertiaryLabel), resolve(look.fill),
            resolve(look.separator), resolve(accent), resolvedOnAccent,
            resolvedOnAccent.copy(alpha: 0.7) ?? resolvedOnAccent, reader, chrome,
        ]
    }
}

/// CoreGraphics drawing primitives on the 100 × 160 schematic coordinate grid.
nonisolated struct SchematicCanvas {
    let context: CGContext
    let palette: SchematicPalette
    let height: CGFloat
    let hairline: CGFloat

    static func addRoundedRect(_ rect: CGRect, radius: CGFloat, in context: CGContext) {
        guard rect.width > 0, rect.height > 0 else { return }
        let clamped = min(radius, rect.width / 2, rect.height / 2)
        if clamped <= 0 {
            context.addRect(rect)
        } else {
            context.addPath(CGPath(roundedRect: rect, cornerWidth: clamped, cornerHeight: clamped, transform: nil))
        }
    }

    static func clipRoundedRect(_ rect: CGRect, radius: CGFloat, in context: CGContext) {
        addRoundedRect(rect, radius: radius, in: context)
        context.clip()
    }

    func box(
        _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ tone: PaletteTone, radius: CGFloat = 1.2
    ) {
        let rect = CGRect(x: x, y: y, width: width, height: height)
        context.setFillColor(palette.color(tone))
        if radius <= 0 {
            context.fill(rect)
        } else {
            Self.addRoundedRect(rect, radius: radius, in: context)
            context.fillPath()
        }
    }

    func boxes(_ items: [(CGFloat, CGFloat, CGFloat, CGFloat, PaletteTone, CGFloat)]) {
        for item in items {
            box(item.0, item.1, item.2, item.3, item.4, radius: item.5)
        }
    }

    func circle(_ x: CGFloat, _ y: CGFloat, _ diameter: CGFloat, _ tone: PaletteTone) {
        context.setFillColor(palette.color(tone))
        context.fillEllipse(in: CGRect(x: x, y: y, width: diameter, height: diameter))
    }

    func ring(_ x: CGFloat, _ y: CGFloat, _ diameter: CGFloat, _ tone: PaletteTone, lineWidth: CGFloat = 1.2) {
        let rect = CGRect(x: x, y: y, width: diameter, height: diameter).insetBy(dx: lineWidth / 2, dy: lineWidth / 2)
        context.setStrokeColor(palette.color(tone))
        context.setLineWidth(lineWidth)
        context.strokeEllipse(in: rect)
    }

    func card(
        _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ tone: PaletteTone, radius: CGFloat
    ) {
        box(x, y, width, height, tone, radius: radius)
        outline(CGRect(x: x, y: y, width: width, height: height), radius: radius, .separator, lineWidth: hairline)
    }

    /// Floating glass pill or button: subtle drop shadow, translucent chrome fill, and hairline border.
    func chrome(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, radius: CGFloat) {
        drop(CGRect(x: x, y: y, width: width, height: height), radius: radius, offsetY: 0.8, strength: 0.7)
        card(x, y, width, height, .chrome, radius: radius)
    }

    func rule(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat) {
        box(x, y, width, 0.4, .separator, radius: 0)
    }

    func verticalRule(_ x: CGFloat, _ y: CGFloat, _ height: CGFloat) {
        box(x, y, 0.4, height, .separator, radius: 0)
    }

    func outline(_ rect: CGRect, radius: CGFloat, _ tone: PaletteTone, lineWidth: CGFloat) {
        Self.addRoundedRect(
            rect.insetBy(dx: lineWidth / 2, dy: lineWidth / 2), radius: max(radius - lineWidth / 2, 0), in: context
        )
        context.setStrokeColor(palette.color(tone))
        context.setLineWidth(lineWidth)
        context.strokePath()
    }

    func drop(_ rect: CGRect, radius: CGFloat, offsetY: CGFloat, strength: CGFloat = 1) {
        let shadowRect = rect.offsetBy(dx: 0, dy: offsetY).insetBy(dx: -0.5, dy: -0.5)
        Self.addRoundedRect(shadowRect, radius: radius + 0.5, in: context)
        context.setFillColor(red: 0, green: 0, blue: 0, alpha: min(palette.dropAlpha * strength, 1))
        context.fillPath()
    }

    func fade(from top: CGFloat) {
        let rect = CGRect(x: 0, y: top, width: 100, height: height - top)
        guard rect.height > 0, let gradient = palette.fadeGradient else { return }
        context.saveGState()
        context.clip(to: rect)
        context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: height), options: [])
        context.restoreGState()
    }

    func rotated(_ degrees: Double, about rect: CGRect, _ body: (SchematicCanvas) -> Void) {
        context.saveGState()
        context.translateBy(x: rect.midX, y: rect.midY)
        context.rotate(by: CGFloat(degrees * .pi / 180))
        context.translateBy(x: -rect.midX, y: -rect.midY)
        body(self)
        context.restoreGState()
    }
}

/// Renders static flat-shape schematics and caches CoreText `"Aa"` glyph outlines once statically.
nonisolated enum SchematicRenderer {
    static let gridWidth: CGFloat = 100
    static let cornerRadius: CGFloat = 9

    /// Cached once as `SwiftUI.Path` (`@unchecked Sendable`) so `Look` previews never rebuild
    /// `UIFont` or `CTFontCreatePathForGlyph` on draw.
    static let aaDefault: Path = makeSampleGlyphs(serif: false)
    static let aaSerif: Path = makeSampleGlyphs(serif: true)

    static func render(
        _ subject: DesignPreview.Subject, palette: SchematicPalette, into graphicsContext: GraphicsContext, size: CGSize
    ) {
        guard size.width > 0, size.height > 0 else { return }
        let unit = size.width / gridWidth
        let height = size.height / unit
        let hairline = 0.5 / unit
        let frame = CGRect(x: 0, y: 0, width: gridWidth, height: height)
        graphicsContext.withCGContext { context in
            context.saveGState()
            defer { context.restoreGState() }
            context.scaleBy(x: unit, y: unit)
            let canvas = SchematicCanvas(context: context, palette: palette, height: height, hairline: hairline)
            context.saveGState()
            SchematicCanvas.clipRoundedRect(frame, radius: cornerRadius, in: context)
            canvas.box(0, 0, gridWidth, height, .ground, radius: 0)
            canvas.draw(subject)
            context.restoreGState()
            canvas.outline(frame, radius: cornerRadius, .separator, lineWidth: hairline)
        }
    }

    private static func makeSampleGlyphs(serif: Bool) -> Path {
        let size: CGFloat = 30
        let bold = UIFont.systemFont(ofSize: size, weight: .bold)
        let descriptor = serif ? bold.fontDescriptor.withDesign(.serif) : nil
        let font = descriptor.map { UIFont(descriptor: $0, size: size) } ?? bold
        var characters = Array("Aa".utf16)
        var glyphs = [CGGlyph](repeating: 0, count: characters.count)
        guard CTFontGetGlyphsForCharacters(font, &characters, &glyphs, characters.count) else { return Path() }
        var advances = [CGSize](repeating: .zero, count: glyphs.count)
        CTFontGetAdvancesForGlyphs(font, .horizontal, glyphs, &advances, glyphs.count)
        let baseline = 4 + CTFontGetAscent(font)
        var x: CGFloat = 7
        var outline = Path()
        for (glyph, advance) in zip(glyphs, advances) {
            if let path = CTFontCreatePathForGlyph(font, glyph, nil) {
                // CoreText glyph outlines grow upward from the baseline; flip into our Y-down grid.
                let transform = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: x, ty: baseline)
                outline.addPath(Path(path), transform: transform)
            }
            x += advance.width - 0.5
        }
        return outline
    }
}
