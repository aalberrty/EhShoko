import EhFeatures
import SwiftUI

extension View {
    /// "Find in this list" (`Design/designs/README.md` section 5.3): while it is on, a field
    /// pinned above the rows, under the navigation bar, that filters the loaded titles.
    ///
    /// The bar is always attached and only its content comes and goes, so opening it keeps the
    /// list, its scroll position and its state. The list makes room for it at once: what a lazy
    /// list lays out must not change inside an animation (`spikes/S1.md`), so only the bar's
    /// own content fades in. It is a control above content, so on iOS 26
    /// its field and close button are glass, in the pinned top bar where the navigation bar's
    /// scroll edge carries on behind them (`README.md` section 13); on iOS 18 they are material
    /// shapes on the bar material.
    func listFindBar(_ input: ListDesignInput) -> some View {
        topBar(isPresented: input.controls.isFinding, spacing: 0) {
            ListFindBar(text: Binding(get: { input.feed.findText }, set: { input.feed.findText = $0 })) {
                // A toggle: the bar is there only while the list finds. It clears the text.
                input.perform(.find)
            }
        }
    }
}

/// The find field and its close button. Focused when it appears.
private struct ListFindBar: View {
    @Binding var text: String
    let close: () -> Void

    @FocusState private var isFocused: Bool
    /// The bar has faded in; only its own opacity is animated.
    @State private var isShown = false
    @Environment(\.look) private var look

    private static let height: CGFloat = 40

    var body: some View {
        GlassGroup(spacing: Tokens.Spacing.small) {
            HStack(spacing: Tokens.Spacing.small) {
                field
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.body.weight(.medium))
                        .foregroundStyle(look.label)
                        .frame(width: Self.height, height: Self.height)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .glassSurface(in: .circle, isInteractive: true)
                // The symbol carries the system's localized "Close" for VoiceOver.
            }
        }
        .padding(.horizontal, Tokens.Spacing.large)
        .padding(.vertical, Tokens.Spacing.small)
        .opacity(isShown ? 1 : 0)
        .onAppear {
            isFocused = true
            withAnimation(.smooth(duration: 0.25)) { isShown = true }
        }
    }

    private var field: some View {
        HStack(spacing: Tokens.Spacing.small) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(look.secondaryLabel)
            TextField(text: $text, prompt: Text(L10n.Localizable.Searchable.Prompt.filter)) {
                Text(L10n.Localizable.List.find)
            }
            .focused($isFocused)
            .submitLabel(.search)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .onSubmit { isFocused = false }
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(look.tertiaryLabel)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.Localizable.ConfirmationDialog.Button.clear)
            }
        }
        .padding(.horizontal, Tokens.Spacing.medium)
        .frame(height: Self.height)
        .glassSurface(in: .capsule, isInteractive: true)
    }
}
