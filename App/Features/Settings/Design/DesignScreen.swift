import EhCore
import EhFeatures
import EhModels
import SwiftUI

/// Every change applies at once, behind the sheet. The screen is still: its previews draw again
/// only when a choice, the look, the theme or the accent changes.
struct DesignScreen: View {
    var body: some View {
        List {
            DesignSummaryCard()
            DesignLookSection()
            DesignPagesSection()
        }
        .settingsFormStyle()
        .navigationTitle(L10n.Localizable.Settings.design)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct DesignSummaryCard: View {
    @Environment(SettingsStore.self) private var settings
    @Environment(\.look) private var look

    var body: some View {
        let choices = settings.designChoices
        Section {
            VStack(alignment: .leading, spacing: Tokens.Spacing.medium) {
                VStack(alignment: .leading, spacing: Tokens.Spacing.xxSmall) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(choices.localizedStateName)
                            .font(.title2.bold())
                            .lookTitleDesign()
                            .foregroundStyle(look.label)
                        Spacer(minLength: Tokens.Spacing.small)
                        Text(choices.preset == nil ? L10n.Localizable.Settings.Design.ownMix : L10n.Localizable.Settings.Design.preset)
                            .font(.footnote)
                            .foregroundStyle(look.secondaryLabel)
                    }
                    Text(choices.localizedSummary)
                        .font(.footnote)
                        .foregroundStyle(look.secondaryLabel)
                }
                .accessibilityElement(children: .combine)
                DesignPictures(choices: choices, width: 66, height: 106)
                    // Beyond this size the captions break inside their words; the row above
                    // says the same in full.
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                DesignPresetChips(choices: choices, remembered: settings.designCustom)
            }
            .padding(.vertical, Tokens.Spacing.small)
        }
        .settingsRow()
    }
}

/// The first screen, a gallery and the reader as the choices draw them, with their names.
struct DesignPictures: View {
    let choices: DesignChoices
    let width: CGFloat
    let height: CGFloat
    var captionWeight = Font.Weight.regular

    @Environment(\.look) private var look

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
            DesignPreview(subject)
                .frame(width: width, height: height)
            Text(caption)
                .font(.caption2.weight(captionWeight))
                .foregroundStyle(look.secondaryLabel)
                .multilineTextAlignment(.center)
                .accessibilityHidden(true)
        }
        .frame(minWidth: width)
        // One element, the picture's, over the caption too: hidden text outside every element
        // is what the accessibility audit reports as "potentially inaccessible text".
        .accessibilityElement(children: .combine)
    }
}

/// Shelf, Wall, Ledger and, when a mix is current or remembered, Custom. The current preset is
/// filled with the tint; Custom is outlined in it.
private struct DesignPresetChips: View {
    let choices: DesignChoices
    let remembered: DesignChoices?

    @Environment(SettingsStore.self) private var settings
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var taps = 0

    var body: some View {
        let preset = choices.preset
        let showsCustom = preset == nil || remembered != nil
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(FlowLayout(spacing: Tokens.Spacing.small))
            : AnyLayout(HStackLayout(spacing: Tokens.Spacing.small))
        layout {
            ForEach(DesignStyle.allCases, id: \.self) { style in
                DesignChip(title: style.localizedName, style: style == preset ? .filled : .plain) {
                    taps += 1
                    settings.applyDesignPreset(style)
                }
            }
            if showsCustom {
                DesignChip(title: L10n.Localizable.Settings.Design.custom, style: .outlined, isSelected: preset == nil) {
                    taps += 1
                    settings.restoreCustomDesign()
                }
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
    }
}

private struct DesignChip: View {
    enum Style { case plain, filled, outlined }

    let title: String
    let style: Style
    var isSelected: Bool?
    let action: () -> Void

    @Environment(\.look) private var look
    @Environment(\.onTint) private var onTint

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(foreground)
                .padding(.horizontal, Tokens.Spacing.medium)
                .padding(.vertical, Tokens.Spacing.small)
                .frame(maxWidth: .infinity, minHeight: 34)
                .background { background }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits((isSelected ?? (style == .filled)) ? .isSelected : [])
    }

    private var foreground: AnyShapeStyle {
        switch style {
        case .plain: AnyShapeStyle(look.label)
        case .filled: AnyShapeStyle(onTint)
        case .outlined: AnyShapeStyle(.tint)
        }
    }

    @ViewBuilder private var background: some View {
        switch style {
        case .plain: Capsule().fill(look.fill2)
        case .filled: Capsule().fill(.tint)
        case .outlined: Capsule().strokeBorder(.tint, lineWidth: 1.5)
        }
    }
}
