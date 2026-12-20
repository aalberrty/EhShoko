import Foundation
import SwiftUI
import UIKit

// MARK: - HUDConfiguration

struct HUDConfiguration: Equatable {
    enum Kind: Equatable {
        case loading
        case success
        case error
        case symbol(String)
    }

    let kind: Kind
    let title: String
    var caption: String?

    var announcement: String {
        [title, caption].compactMap(\.self).joined(separator: ", ")
    }

    var dwellDuration: Duration {
        if UIAccessibility.isVoiceOverRunning { return .seconds(3.5) }
        if kind == .error || (caption?.count ?? 0) > 24 || title.count > 24 { return .seconds(2.6) }
        return .seconds(1.2)
    }
}

extension HUDConfiguration {
    static var loading: Self { HUDConfiguration(kind: .loading, title: L10n.Localizable.Hud.Title.loading) }
    static var communicating: Self { HUDConfiguration(kind: .loading, title: L10n.Localizable.Hud.Title.communicating) }
    static var error: Self { error(caption: nil) }
    static let saved = HUDConfiguration(kind: .success, title: L10n.Localizable.Hud.saved, caption: nil)

    static var savedToPhotoLibrary: Self {
        HUDConfiguration(kind: .success, title: L10n.Localizable.Hud.Caption.savedToPhotoLibrary, caption: nil)
    }

    static var copiedToClipboard: Self {
        HUDConfiguration(kind: .success, title: L10n.Localizable.Hud.Caption.copiedToClipboard, caption: nil)
    }

    static func error(caption: String?) -> Self {
        HUDConfiguration(kind: .error, title: L10n.Localizable.Hud.Title.error, caption: caption)
    }

    static func success(caption: String?) -> Self {
        HUDConfiguration(kind: .success, title: L10n.Localizable.Hud.Title.success, caption: caption)
    }

    static func symbol(_ systemName: String, title: String) -> Self {
        HUDConfiguration(kind: .symbol(systemName), title: title)
    }
}

// MARK: - HUD Modifier

extension View {
    func hud(_ configuration: Binding<HUDConfiguration?>) -> some View {
        modifier(HUDModifier(configuration: configuration))
    }

    func hud(
        _ configuration: @autoclosure @escaping () -> HUDConfiguration?, dismiss: @escaping () -> Void
    ) -> some View {
        hud(Binding(get: { configuration() }, set: { if $0 == nil { dismiss() } }))
    }
}

private struct HUDModifier: ViewModifier {
    @Binding var configuration: HUDConfiguration?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay {
                // Animation lives inside the overlay so toggling the HUD never animates the wrapped screen.
                ZStack {
                    if let configuration {
                        if configuration.kind == .loading {
                            Color.black.opacity(0.12)
                                .contentShape(.rect)
                                .ignoresSafeArea()
                                .transition(.opacity)
                        }
                        HUDCard(configuration: configuration)
                            .contentShape(.rect(cornerRadius: Tokens.Radius.card, style: .continuous))
                            .onTapGesture {
                                if configuration.kind != .loading {
                                    self.configuration = nil
                                }
                            }
                            .transition(reduceMotion ? .opacity : .scale(scale: 0.85).combined(with: .opacity))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .allowsHitTesting(configuration != nil)
                .animation(.spring(duration: 0.3), value: configuration)
            }
            .sensoryFeedback(trigger: configuration) { _, newValue in
                switch newValue?.kind {
                case .success: .success
                case .error: .error
                case .loading, .symbol, nil: nil
                }
            }
            .task(id: configuration) { await dismissAfterDelay() }
            .onChange(of: configuration, initial: true) { _, newValue in
                guard let announcement = newValue?.announcement else { return }
                AccessibilityNotification.Announcement(announcement).post()
            }
    }

    private func dismissAfterDelay() async {
        guard let shown = configuration, shown.kind != .loading else { return }
        try? await Task.sleep(for: shown.dwellDuration)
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
        case .loading: ProgressView().controlSize(.large)
        case .success: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .error: Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
        case .symbol(let name): Image(systemName: name).foregroundStyle(.tint)
        }
    }
}
