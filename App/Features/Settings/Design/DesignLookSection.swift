import EhCore
import EhFeatures
import EhModels
import SwiftUI

/// The three settings that together decide the colours: colours and type pick the palette and
/// the typefaces, the theme its light or dark version, the accent replaces the look's own colour.
struct DesignLookSection: View {
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        Section {
            if DesignPart.choosable.contains(.look) {
                DesignPartRow(part: .look, choices: settings.designChoices)
            }
            DesignThemeRow()
            DesignAccentRow()
        } header: {
            Text(L10n.Localizable.Settings.Design.look).settingsSectionHeader()
        } footer: {
            Text(L10n.Localizable.Settings.Design.Look.footer).settingsFootnote()
        }
        .settingsRow()
    }
}

struct DesignPagesSection: View {
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        let choices = settings.designChoices
        Section {
            ForEach(DesignPart.choosable.filter { $0 != .look }, id: \.self) { part in
                DesignPartRow(part: part, choices: choices)
            }
        } header: {
            Text(L10n.Localizable.Settings.Design.pages).settingsSectionHeader()
        } footer: {
            Text(L10n.Localizable.Settings.Design.footer).settingsFootnote()
        }
        .settingsRow()
    }
}

/// The choice's name is in the tint when it differs from the nearest preset.
private struct DesignPartRow: View {
    let part: DesignPart
    let choices: DesignChoices

    @Environment(\.look) private var look
    @Environment(\.dynamicTypeSize) private var typeSize

    private static let thumbnail = CGSize(width: 38, height: 61)

    var body: some View {
        let option = choices[part]
        NavigationLink(value: Route.settings(.designPart(part))) {
            HStack(spacing: Tokens.Spacing.medium) {
                DesignPreview(.option(part, option))
                    .frame(width: Self.thumbnail.width, height: Self.thumbnail.height)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Tokens.Spacing.xxSmall) {
                    Text(part.localizedName)
                        .foregroundStyle(look.label)
                    if let description = part.localizedDescription(of: option) {
                        Text(description)
                            .font(.footnote)
                            .foregroundStyle(look.secondaryLabel)
                    }
                    if typeSize.isAccessibilitySize {
                        choiceName(option)
                    }
                }
                if !typeSize.isAccessibilitySize {
                    Spacer(minLength: Tokens.Spacing.small)
                    choiceName(option)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(DesignPreview.Subject.option(part, option).accessibilityLabel))
        }
    }

    private func choiceName(_ option: DesignOption) -> some View {
        Text(option.localizedName)
            .font(.callout)
            .foregroundStyle(choices.differsFromNearestPreset(part) ? AnyShapeStyle(.tint) : AnyShapeStyle(look.secondaryLabel))
    }
}

/// Under the label at the accessibility sizes.
private struct DesignThemeRow: View {
    @Environment(SettingsStore.self) private var settings
    @Environment(\.look) private var look
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        @Bindable var settings = settings
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Tokens.Spacing.small))
            : AnyLayout(HStackLayout(spacing: Tokens.Spacing.medium))
        layout {
            // The label takes the room the control leaves, with no spacer, which would add a
            // second gap: iOS 18's segmented control is wider than iOS 26's and left the label
            // too little room, so it broke inside the word.
            Text(L10n.Localizable.AppearanceSettingView.Title.theme)
                .foregroundStyle(look.label)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(true)
            Picker(L10n.Localizable.AppearanceSettingView.Title.theme, selection: $settings.preferredColorScheme) {
                ForEach(PreferredColorScheme.allCases) { scheme in
                    Text(scheme.localizedName).tag(scheme)
                }
            }
            .pickerStyle(.segmented)
            .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: false)
        }
    }
}

/// A chosen colour replaces every look's own accent until "Look's own" stores system blue
/// again.
private struct DesignAccentRow: View {
    @Environment(SettingsStore.self) private var settings
    @Environment(\.look) private var look
    @Environment(\.lookTint) private var tint
    @State private var isPicking = false

    var body: some View {
        let isOwn = settings.accentColor.isDefaultAccent
        HStack(spacing: Tokens.Spacing.small) {
            Text(L10n.Localizable.Settings.Design.accent)
                .foregroundStyle(look.label)
                // The menu says it with its value; VoiceOver would read it twice.
                .accessibilityHidden(true)
            Spacer(minLength: Tokens.Spacing.small)
            Circle()
                .fill(tint)
                .frame(width: 22, height: 22)
                .accessibilityHidden(true)
            Menu {
                Button {
                    settings.accentColor = .systemBlue
                } label: {
                    if isOwn {
                        Label(L10n.Localizable.Settings.Design.Accent.own, systemImage: "checkmark")
                    } else {
                        Text(L10n.Localizable.Settings.Design.Accent.own)
                    }
                }
                Button(L10n.Localizable.Settings.Design.Accent.custom) { isPicking = true }
            } label: {
                HStack(spacing: Tokens.Spacing.xSmall) {
                    Text(isOwn ? L10n.Localizable.Settings.Design.Accent.own : L10n.Localizable.Settings.Design.custom)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.footnote.weight(.semibold))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(look.secondaryLabel)
            }
            .accessibilityLabel(Text(L10n.Localizable.Settings.Design.accent))
            .accessibilityValue(Text(isOwn ? L10n.Localizable.Settings.Design.Accent.own : L10n.Localizable.Settings.Design.custom))
        }
        .sheet(isPresented: $isPicking) {
            SystemColorPicker(initial: UIColor(tint)) { color in
                if let rgb = RGBColor(Color(uiColor: color)) { settings.accentColor = rgb }
            }
            .presentationDetents([.medium, .large])
            .ignoresSafeArea()
        }
    }
}
