import EhModels
import SwiftUI

/// One choice of one page as a full-width card, used by the options screen and the setup wizard.
/// It draws its own card, so it can sit in a list row with a clear background or in a plain
/// stack.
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

    static let previewAspect: CGFloat = 1.6
    static let verticalPadding = Tokens.Spacing.small * 2

    var body: some View {
        DesignCard(
            title: option.localizedName, description: part.localizedDescription(of: option),
            isSelected: isSelected, isCurrent: isCurrent, action: action
        ) {
            DesignPreview(.option(part, option), look: look)
                .frame(width: previewWidth, height: previewWidth * Self.previewAspect)
        }
    }
}

/// A card to choose with a tap: a picture, a title over its description, and a radio mark.
struct DesignCard<Picture: View>: View {
    let title: String
    let description: String?
    let isSelected: Bool
    var isCurrent = false
    /// The card of the setup's first step: a smaller title, nearer to its picture.
    var isCompact = false
    let action: () -> Void
    @ViewBuilder let picture: Picture

    @Environment(\.look) private var look

    private static var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 20, style: .continuous) }

    var body: some View {
        Button(action: action) {
            HStack(spacing: isCompact ? Tokens.Spacing.medium : Tokens.Spacing.large) {
                picture
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: isCompact ? Tokens.Spacing.xxSmall : Tokens.Spacing.xSmall) {
                    Text(title)
                        .font(isCompact ? .headline : .title3.weight(.semibold))
                        .foregroundStyle(look.label)
                    if let description {
                        Text(description)
                            .font(.subheadline)
                            .foregroundStyle(look.secondaryLabel)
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
            .background(look.raised, in: Self.shape)
            .overlay {
                Self.shape
                    .strokeBorder(.tint, lineWidth: 2)
                    .opacity(isSelected ? 1 : 0)
            }
            .contentShape(Self.shape)
        }
        .designChoice(isSelected: isSelected, label: title, value: accessibilityValue)
    }

    private var accessibilityValue: String {
        [description, isCurrent ? L10n.Localizable.Settings.Design.Setup.current : nil]
            .compactMap(\.self).joined(separator: ", ")
    }
}

extension View {
    /// A button that is one choice of a design: no press style of its own, its change of
    /// selection animated, one element for VoiceOver.
    func designChoice(isSelected: Bool, label: String, value: String = "") -> some View {
        modifier(DesignChoice(isSelected: isSelected, label: label, value: value))
    }
}

private struct DesignChoice: ViewModifier {
    let isSelected: Bool
    let label: String
    let value: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .buttonStyle(.plain)
            .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: isSelected)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(label))
            .accessibilityValue(Text(value))
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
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
