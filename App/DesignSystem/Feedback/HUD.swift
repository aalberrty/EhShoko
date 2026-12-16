import SwiftUI

extension View {
    /// Shows a centred glass HUD while `configuration` is non-nil. A loading HUD blocks touches
    /// to the content underneath; any other sets the binding back to `nil` after a second, unless
    /// it changed in the meantime. VoiceOver announces the title and caption.
    func hud(_ configuration: Binding<HUDConfiguration?>) -> some View {
        modifier(HUDModifier(configuration: configuration))
    }

    /// A HUD for a model's state, which `dismiss` clears.
    func hud(_ configuration: @autoclosure @escaping () -> HUDConfiguration?, dismiss: @escaping () -> Void) -> some View {
        hud(Binding(get: { configuration() }, set: { if $0 == nil { dismiss() } }))
    }
}

private struct HUDModifier: ViewModifier {
    @Binding var configuration: HUDConfiguration?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay {
                if let configuration {
                    HUDCard(configuration: configuration)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background {
                            if configuration.kind == .loading {
                                Color.clear.contentShape(.rect).ignoresSafeArea()
                            }
                        }
                        // Reduce Motion: it fades in place.
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.85).combined(with: .opacity))
                }
            }
            .animation(.spring(duration: 0.3), value: configuration)
            .task(id: configuration) { await dismissAfterDelay() }
            .onChange(of: configuration, initial: true) { _, newValue in
                guard let announcement = newValue?.announcement else { return }
                AccessibilityNotification.Announcement(announcement).post()
            }
    }

    private func dismissAfterDelay() async {
        guard let shown = configuration, shown.kind != .loading else { return }
        try? await Task.sleep(for: .seconds(1))
        guard !Task.isCancelled, configuration == shown else { return }
        configuration = nil
    }
}

private struct HUDCard: View {
    let configuration: HUDConfiguration
    @State private var bounce = 0

    var body: some View {
        VStack(spacing: Tokens.Spacing.small) {
            icon
                .font(.largeTitle)
                .imageScale(.large)
                .symbolEffect(.bounce, value: bounce)
            Text(configuration.title).font(.headline)
            if let caption = configuration.caption {
                Text(caption).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, Tokens.Spacing.xxLarge)
        .padding(.vertical, Tokens.Spacing.xLarge)
        .frame(minWidth: 140, maxWidth: 280)
        .glassSurface(in: .rect(cornerRadius: Tokens.Radius.card, style: .continuous))
        .accessibilityElement(children: .combine)
        .onAppear { bounce += 1 }
        .onChange(of: configuration) { bounce += 1 }
    }

    @ViewBuilder
    private var icon: some View {
        switch configuration.kind {
        case .loading:
            ProgressView().controlSize(.large)
        case .success:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .error:
            Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
        case .symbol(let name):
            Image(systemName: name).foregroundStyle(.tint)
        }
    }
}
