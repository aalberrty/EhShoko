import EhModels
import SwiftUI

/// One choice of one page as a full-width card, used by the options screen and the setup wizard.
/// It draws its own card, so it can sit in a list row with a clear background or in a plain
/// stack. A tap calls `action`; the card decides nothing.
struct DesignOptionCard: View {
    let part: DesignPart
    let option: DesignOption
    let isSelected: Bool
    /// The look the preview is drawn in: `nil` for the app's; the wizard passes its draft's.
    var look: DesignStyle?
    /// The wizard marks the option the app uses now with a small "Current" tag.
    var isCurrent = false
    /// The preview's height is 1.6 times that. 95 to 105 on the options screen, 84 in the
    /// wizard on a phone, less in an iPad's form sheet so three cards fit.
    var previewWidth: CGFloat = 100
    let action: () -> Void

    @Environment(\.look) private var appLook
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let cornerRadius: CGFloat = 20
    static let previewAspect: CGFloat = 1.6
    static let verticalPadding = Tokens.Spacing.small * 2

    var body: some View {
        Button(action: action) {
            HStack(spacing: Tokens.Spacing.large) {
                DesignPreview(.option(part, option), look: look)
                    .frame(width: previewWidth, height: previewWidth * Self.previewAspect)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Tokens.Spacing.xSmall) {
                    Text(option.localizedName)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(appLook.label)
                    if let description {
                        Text(description)
                            .font(.subheadline)
                            .foregroundStyle(appLook.secondaryLabel)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if isCurrent {
                        CurrentTag()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                RadioMark(isSelected: isSelected)
            }
            .padding(Tokens.Spacing.small)
            .padding(.trailing, Tokens.Spacing.small)
            .background(appLook.raised, in: .rect(cornerRadius: Self.cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                    .strokeBorder(.tint, lineWidth: 2)
                    .opacity(isSelected ? 1 : 0)
            }
            .contentShape(.rect(cornerRadius: Self.cornerRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: isSelected)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(option.localizedName))
        .accessibilityValue(Text(accessibilityValue))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var description: String? {
        part.localizedDescription(of: option)
    }

    private var accessibilityValue: String {
        [description, isCurrent ? L10n.Localizable.Settings.Design.Setup.current : nil]
            .compactMap(\.self).joined(separator: ", ")
    }
}

struct RadioMark: View {
    let isSelected: Bool

    @Environment(\.look) private var look
    @Environment(\.onTint) private var onTint

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(look.tertiaryLabel, lineWidth: 1.5)
                .opacity(isSelected ? 0 : 1)
            Image(systemName: "checkmark.circle.fill")
                .resizable()
                .symbolRenderingMode(.palette)
                .foregroundStyle(onTint, .tint)
                .opacity(isSelected ? 1 : 0)
        }
        .frame(width: 24, height: 24)
        .accessibilityHidden(true)
    }
}

private struct CurrentTag: View {
    @Environment(\.look) private var look

    var body: some View {
        Text(L10n.Localizable.Settings.Design.Setup.current)
            .font(.caption.weight(.semibold))
            .foregroundStyle(look.secondaryLabel)
            .padding(.horizontal, Tokens.Spacing.small)
            .padding(.vertical, Tokens.Spacing.xxSmall)
            .background(look.fill2, in: .capsule)
    }
}
