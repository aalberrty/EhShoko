import SwiftUI

/// Stand-in for a picture while it loads: it has the size of the picture it replaces, or fills
/// what it is proposed without an aspect ratio. The spinner is driven by Core Animation off the
/// render loop, so it stays cheap in long lists.
struct ImagePlaceholder: View {
    enum Style {
        case activity
        case plain
        /// The load failed: a static fill with a photo symbol.
        case failure
    }

    let aspectRatio: CGFloat?
    var cornerRadius = Tokens.Radius.image
    let style: Style

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(.fill.tertiary)
            .aspectRatio(aspectRatio, contentMode: .fit)
            .overlay {
                switch style {
                case .activity:
                    ProgressView()
                case .failure:
                    Image(systemName: "photo")
                        .font(.title2)
                        .foregroundStyle(.tertiary)
                case .plain:
                    EmptyView()
                }
            }
            .accessibilityHidden(true)
    }
}

extension View {
    /// Sweeps a soft highlight across the view. Stops under Reduce Motion.
    func shimmering() -> some View {
        modifier(ShimmerModifier())
    }
}

private struct ShimmerModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            content.overlay { ShimmerHighlight().mask(content) }
        }
    }
}

/// The sweep runs on a keyframe timeline of its own, which animates this view alone. An endless
/// `withAnimation` from `onAppear` did not: its transaction also took whatever else changed in
/// the same update, and a scroll view whose first layout held placeholders (Shelf's grid on an
/// iPad) then slid its top inset, and its content with it, up and down for good.
private struct ShimmerHighlight: View {
    var body: some View {
        LinearGradient(
            colors: [.clear, .white.opacity(0.35), .clear],
            startPoint: .leading, endPoint: .trailing
        )
        .keyframeAnimator(initialValue: CGFloat(-1), repeating: true) { content, phase in
            // `visualEffect` reads the size without a GeometryReader and without affecting layout.
            content.visualEffect { content, proxy in
                content.offset(x: proxy.size.width * phase)
            }
        } keyframes: { _ in
            MoveKeyframe(-1)
            LinearKeyframe(1, duration: 1.4)
        }
        .blendMode(.plusLighter)
        .allowsHitTesting(false)
    }
}
