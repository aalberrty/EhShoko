import EhModels
import SwiftUI

struct DesignOptionCard: View {
    let part: DesignPart
    let option: DesignOption
    let isSelected: Bool
    var look: DesignStyle?
    var isCurrent = false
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

struct DesignCard<Picture: View>: View {
    let title: String
    let description: String?
    let isSelected: Bool
    var isCurrent = false
    var isCompact = false
    let action: () -> Void
    @ViewBuilder let picture: Picture

    @Environment(\.look) private var look
    private static var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 20, style: .continuous) }

    var body: some View {
        let value = [description, isCurrent ? L10n.Localizable.Settings.Design.Setup.current : nil]
            .compactMap(\.self).joined(separator: ", ")
        Button(action: action) {
            HStack(spacing: isCompact ? Tokens.Spacing.medium : Tokens.Spacing.large) {
                picture.accessibilityHidden(true)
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
                        Text(L10n.Localizable.Settings.Design.Setup.current)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(look.secondaryLabel)
                            .padding(.horizontal, Tokens.Spacing.small)
                            .padding(.vertical, Tokens.Spacing.xxSmall)
                            .background(look.fill2, in: .capsule)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                RadioMark(isSelected: isSelected)
            }
            .padding(Tokens.Spacing.small)
            .padding(.trailing, Tokens.Spacing.small)
            .background(look.raised, in: Self.shape)
            .overlay { Self.shape.strokeBorder(.tint, lineWidth: 2).opacity(isSelected ? 1 : 0) }
            .contentShape(Self.shape)
        }
        .designChoice(isSelected: isSelected, label: title, value: value)
    }
}

extension View {
    func designChoice(isSelected: Bool, label: String, value: String = "") -> some View {
        modifier(DesignChoice(isSelected: isSelected, label: label, value: value))
    }
}

/// Collapses card/tile subviews into a single selectable VoiceOver button and respects Reduce Motion.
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

/// Concentric selection outline whose corner radius scales with the preview's schematic corner radius.
struct SelectionRing: View {
    let isSelected: Bool
    let width: CGFloat
    var showsCheck = true
    @Environment(\.look) private var look
    @Environment(\.onTint) private var onTint

    var body: some View {
        let outset: CGFloat = 4.5
        let radius = width * SchematicRenderer.cornerRadius / SchematicRenderer.gridWidth + outset
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .strokeBorder(.tint, lineWidth: 2.5)
            .padding(-outset)
            .overlay(alignment: .topTrailing) {
                if showsCheck {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 20))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(onTint, .tint)
                        .background(Circle().fill(look.raised).padding(-1.5))
                        .offset(x: 8, y: -8)
                }
            }
            .opacity(isSelected ? 1 : 0)
            .accessibilityHidden(true)
    }
}

struct DesignPictures: View, Equatable {
    let choices: DesignChoices
    let width: CGFloat
    let height: CGFloat
    var captionWeight = Font.Weight.regular
    @Environment(\.look) private var look

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.choices == rhs.choices && lhs.width == rhs.width
            && lhs.height == rhs.height && lhs.captionWeight == rhs.captionWeight
    }

    var body: some View {
        HStack(alignment: .top, spacing: Tokens.Spacing.medium) {
            picture(.firstScreen(choices), caption: L10n.Localizable.Settings.Design.Part.start)
            picture(.gallery(choices), caption: L10n.Localizable.Settings.Design.Part.gallery)
            picture(.reader(choices), caption: L10n.Localizable.Settings.Design.Part.reader)
        }
        .frame(maxWidth: .infinity)
    }

    private func picture(_ subject: DesignPreview.Subject, caption: String) -> some View {
        VStack(spacing: Tokens.Spacing.xSmall) {
            DesignPreview(subject).frame(width: width, height: height)
            Text(caption)
                .font(.caption2.weight(captionWeight))
                .foregroundStyle(look.secondaryLabel)
                .multilineTextAlignment(.center)
                .accessibilityHidden(true)
        }
        .frame(minWidth: width)
        .accessibilityElement(children: .combine)
    }
}

struct DesignSetupHeading: View {
    let title: String
    let caption: String
    var soFar: String?
    @Environment(\.look) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.xSmall) {
            Text(title)
                .font(.title.bold())
                .lookTitleDesign()
                .foregroundStyle(look.label)
                .accessibilityAddTraits(.isHeader)
            Text(caption)
                .font(.subheadline)
                .foregroundStyle(look.secondaryLabel)
            if let soFar {
                Text(soFar)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tint)
                    .padding(.top, Tokens.Spacing.xSmall)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Tokens.Spacing.small)
        .padding(.top, Tokens.Spacing.large)
        .padding(.bottom, Tokens.Spacing.medium)
    }
}

struct DesignSetupProgress: View {
    let reached: Int
    let total: Int
    @Environment(\.look) private var look
    @Environment(\.lookTint) private var tint
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: Tokens.Spacing.xSmall) {
            ForEach(0..<total, id: \.self) { step in
                Capsule()
                    .fill(step < reached ? tint : look.fill)
                    .frame(height: 4)
            }
        }
        .padding(.horizontal, Tokens.Spacing.xLarge)
        .padding(.vertical, Tokens.Spacing.small)
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: reached)
        .accessibilityHidden(true)
    }
}
