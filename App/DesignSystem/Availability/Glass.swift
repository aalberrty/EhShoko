import SwiftUI
import UIKit

/// Material fallback for `glassSurface` on iOS 18.
enum GlassFallback {
    case regular
    case thin
}

extension View {
    /// Liquid Glass on iOS 26; `fallback` material with a hairline edge (or solid tint) on iOS 18.
    func glassSurface(
        in shape: some Shape, isInteractive: Bool = false, tint: Color? = nil, fallback: GlassFallback = .regular
    ) -> some View {
        modifier(GlassSurface(shape: shape, isInteractive: isInteractive, tint: tint, fallback: fallback))
    }

    /// `.buttonStyle(.glass)` on iOS 26; `.bordered` on iOS 18. Reads no environment.
    func glassButtonStyle() -> some View {
        modifier(GlassRegularButtonStyle())
    }

    /// `.buttonStyle(.glassProminent)` on iOS 26; `.borderedProminent` on iOS 18, tinted with `\.onTint`.
    func glassProminentButtonStyle() -> some View {
        modifier(GlassProminentButtonStyle())
    }

    /// Morphs glass shapes sharing `id` inside a `GlassGroup` (`glassEffectID` on iOS 26,
    /// `matchedGeometryEffect` on iOS 18); materialises/fades in place under Reduce Motion.
    func glassMorphID(_ id: some Hashable & Sendable, in namespace: Namespace.ID) -> some View {
        modifier(GlassMorph(id: id, namespace: namespace))
    }
}

struct GlassGroup<Content: View>: View {
    var spacing: CGFloat?
    @ViewBuilder let content: Content

    var body: some View {
        if #available(iOS 26, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

private struct GlassSurface<S: Shape>: ViewModifier {
    let shape: S
    let isInteractive: Bool
    let tint: Color?
    let fallback: GlassFallback

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(.regular.tint(tint).interactive(isInteractive), in: shape)
        } else {
            content
                .background {
                    switch fallback {
                    case .regular: shape.fill(.regularMaterial)
                    case .thin: shape.fill(.thinMaterial)
                    }
                    if let tint { shape.fill(tint) }
                }
                .overlay { shape.stroke(.quaternary, lineWidth: 1).allowsHitTesting(false) }
        }
    }
}

private struct GlassRegularButtonStyle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.buttonStyle(.glass)
        } else {
            content.buttonStyle(.bordered)
        }
    }
}

private struct GlassProminentButtonStyle: ViewModifier {
    @Environment(\.onTint) private var onTint

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.buttonStyle(.glassProminent).foregroundStyle(onTint)
        } else {
            content.buttonStyle(.borderedProminent).foregroundStyle(onTint)
        }
    }
}

/// Tactile press feedback for custom-shaped glass buttons on iOS 18; no-op on iOS 26 where
/// interactive Liquid Glass supplies its own touch response.
struct GlassPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        if #available(iOS 26, *) {
            configuration.label
        } else {
            let reduceMotion = UIAccessibility.isReduceMotionEnabled
            configuration.label
                .scaleEffect(!reduceMotion && configuration.isPressed ? 0.94 : 1)
                .opacity(configuration.isPressed ? 0.72 : 1)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: configuration.isPressed)
        }
    }
}

extension ButtonStyle where Self == GlassPressButtonStyle {
    static var glassPress: GlassPressButtonStyle { GlassPressButtonStyle() }
}

private struct GlassMorph<ID: Hashable & Sendable>: ViewModifier {
    let id: ID
    let namespace: Namespace.ID
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            if reduceMotion {
                content.glassEffectID(id, in: namespace).glassEffectTransition(.materialize)
            } else {
                content.glassEffectID(id, in: namespace)
            }
        } else if reduceMotion {
            content.transition(.opacity)
        } else {
            content.matchedGeometryEffect(id: id, in: namespace).transition(.opacity)
        }
    }
}
