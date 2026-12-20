import EhCore
import EhFeatures
import EhModels
import Foundation
import SwiftUI
import UIKit

private typealias Design = L10n.Localizable.Settings.Design
private typealias Appearance = L10n.Localizable.AppearanceSettingView

struct DesignScreen: View {
    @Environment(SettingsStore.self) private var settings
    @Environment(\.look) private var look
    @Environment(\.onTint) private var onTint
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var taps = 0

    private static let pageParts = DesignPart.allCases.filter { $0 != .look }

    var body: some View {
        let choices = settings.designChoices
        let preset = choices.preset
        let nearest = DesignChoices(preset: choices.nearestPreset)
        List {
            Section {
                VStack(alignment: .leading, spacing: Tokens.Spacing.medium) {
                    VStack(alignment: .leading, spacing: Tokens.Spacing.xxSmall) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(choices.localizedStateName)
                                .font(.title2.bold())
                                .lookTitleDesign()
                                .foregroundStyle(look.label)
                            Spacer(minLength: Tokens.Spacing.small)
                            Text(preset == nil ? Design.ownMix : Design.preset)
                                .font(.footnote)
                                .foregroundStyle(look.secondaryLabel)
                        }
                        Text(choices.localizedSummary)
                            .font(.footnote)
                            .foregroundStyle(look.secondaryLabel)
                    }
                    .accessibilityElement(children: .combine)
                    DesignPictures(choices: choices, width: 66, height: 106)
                        .equatable()
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    presetChips(preset: preset, showsCustom: preset == nil || settings.designCustom != nil)
                }
                .padding(.vertical, Tokens.Spacing.small)
            }
            .settingsRow()
            DesignLookSection(nearestChoices: nearest)
            Section {
                ForEach(Self.pageParts, id: \.self) { part in
                    let option = choices[part]
                    DesignPartRow(part: part, option: option, differsFromPreset: option != nearest[part])
                        .equatable()
                }
            } header: { Text(Design.pages).settingsSectionHeader() }
            .settingsRow()
        }
        .settingsFormStyle()
        .navigationTitle(L10n.Localizable.Settings.design)
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
    }

    private func presetChips(preset: DesignStyle?, showsCustom: Bool) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(FlowLayout(spacing: Tokens.Spacing.small))
            : AnyLayout(HStackLayout(spacing: Tokens.Spacing.small))
        return layout {
            ForEach(DesignStyle.allCases, id: \.self) { style in
                chip(style.localizedName, filled: style == preset, outlined: false, isSelected: style == preset) {
                    taps += 1
                    settings.applyDesignPreset(style)
                }
            }
            if showsCustom {
                chip(Design.custom, filled: preset == nil, outlined: preset != nil, isSelected: preset == nil) {
                    taps += 1
                    settings.restoreCustomDesign()
                }
            }
        }
    }

    private func chip(
        _ title: String, filled: Bool, outlined: Bool, isSelected: Bool, action: @escaping () -> Void
    ) -> some View {
        let textStyle = filled
            ? AnyShapeStyle(onTint) : outlined ? AnyShapeStyle(.tint) : AnyShapeStyle(look.label)
        return Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(textStyle)
                .padding(.horizontal, Tokens.Spacing.medium)
                .padding(.vertical, Tokens.Spacing.small)
                .frame(maxWidth: .infinity, minHeight: 34)
                .background {
                    if filled {
                        Capsule().fill(.tint)
                    } else if outlined {
                        Capsule().strokeBorder(.tint, lineWidth: 1.5)
                    } else {
                        Capsule().fill(look.fill2)
                    }
                }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct ExperienceSection: View {
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        Section {
            PresetTiles()
            NavigationLink(value: Route.settings(.design)) {
                SettingsRowLabel(
                    symbol: "slider.horizontal.3", title: Design.customise,
                    description: settings.designChoices.localizedSummary
                )
            }
            NavigationLink(value: Route.settings(.designSetup())) {
                SettingsRowLabel(symbol: "wand.and.stars", title: Design.setup)
            }
        } header: { Text(L10n.Localizable.Settings.design).settingsSectionHeader() }
        .settingsRow()
    }
}

struct PresetTiles: View {
    private enum Kind: Hashable {
        case preset(DesignStyle)
        case custom(DesignChoices)
    }

    @Environment(SettingsStore.self) private var settings
    @Environment(\.look) private var look
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var taps = 0

    var body: some View {
        let current = settings.designChoices
        let preset = current.preset
        let custom = preset == nil ? current : settings.designCustom
        let tiles = DesignStyle.allCases.map(Kind.preset) + (custom.map { [.custom($0)] } ?? [])
        let size = tiles.count > 3 ? CGSize(width: 80, height: 128) : CGSize(width: 106, height: 170)
        let rows = typeSize.isAccessibilitySize
            ? stride(from: 0, to: tiles.count, by: 2).map { Array(tiles[$0..<min($0 + 2, tiles.count)]) }
            : [tiles]
        VStack(spacing: Tokens.Spacing.medium) {
            ForEach(rows, id: \.self) { row in
                HStack(alignment: .top, spacing: 0) {
                    ForEach(row, id: \.self) { kind in
                        tile(kind, size: size, preset: preset).frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .padding(.vertical, Tokens.Spacing.small)
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
    }

    private func tile(_ kind: Kind, size: CGSize, preset: DesignStyle?) -> some View {
        let isSelected = switch kind {
        case .preset(let style): style == preset
        case .custom: preset == nil
        }
        let (name, detail) = switch kind {
        case .preset(let style): (style.localizedName, Design.preset)
        case .custom: (Design.custom, Design.ownMix)
        }
        return Button {
            taps += 1
            switch kind {
            case .preset(let style): settings.applyDesignPreset(style)
            case .custom: settings.restoreCustomDesign()
            }
        } label: {
            VStack(spacing: Tokens.Spacing.small) {
                Group {
                    switch kind {
                    case .preset(let style): DesignPreview(.firstScreen(DesignChoices(preset: style)), look: style)
                    case .custom(let choices): DesignPreview(.firstScreen(choices))
                    }
                }
                .frame(width: size.width, height: size.height)
                .accessibilityHidden(true)
                .overlay { SelectionRing(isSelected: isSelected, width: size.width) }
                Text(name)
                    .font(.footnote.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? look.label : look.secondaryLabel)
                    .multilineTextAlignment(.center)
            }
            .contentShape(.rect)
        }
        .designChoice(isSelected: isSelected, label: name, value: detail)
    }
}

struct DesignLookSection: View {
    let nearestChoices: DesignChoices
    @Environment(SettingsStore.self) private var settings
    @Environment(\.look) private var look
    @Environment(\.lookTint) private var tint
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var isPicking = false

    var body: some View {
        @Bindable var settings = settings
        let lookOption = settings.designChoices[.look]
        let isOwn = settings.accentColor.isDefaultAccent
        let accentValue = isOwn ? Design.Accent.own : Design.custom
        let themeLayout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Tokens.Spacing.small))
            : AnyLayout(HStackLayout(spacing: Tokens.Spacing.medium))
        Section {
            DesignPartRow(
                part: .look, option: lookOption, differsFromPreset: lookOption != nearestChoices[.look]
            )
            .equatable()
            themeLayout {
                Text(Appearance.Title.theme)
                    .foregroundStyle(look.label)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityHidden(true)
                Picker(Appearance.Title.theme, selection: $settings.preferredColorScheme) {
                    ForEach(PreferredColorScheme.allCases) { Text($0.localizedName).tag($0) }
                }
                .pickerStyle(.segmented)
                .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: false)
            }
            HStack(spacing: Tokens.Spacing.small) {
                Text(Design.accent).foregroundStyle(look.label).accessibilityHidden(true)
                Spacer(minLength: Tokens.Spacing.small)
                Circle().fill(tint).frame(width: 22, height: 22).accessibilityHidden(true)
                Menu {
                    Button { settings.accentColor = .systemBlue } label: {
                        if isOwn { Label(Design.Accent.own, systemImage: "checkmark") } else { Text(Design.Accent.own) }
                    }
                    Button { isPicking = true } label: {
                        if !isOwn {
                            Label(Design.Accent.custom, systemImage: "checkmark")
                        } else {
                            Text(Design.Accent.custom)
                        }
                    }
                } label: {
                    HStack(spacing: Tokens.Spacing.xSmall) {
                        Text(accentValue)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.footnote.weight(.semibold))
                            .accessibilityHidden(true)
                    }
                    .foregroundStyle(look.secondaryLabel)
                }
                .accessibilityLabel(Text(Design.accent))
                .accessibilityValue(Text(accentValue))
            }
            .sheet(isPresented: $isPicking) {
                SystemColorPicker(initial: UIColor(tint)) { color in
                    if let rgb = RGBColor(Color(uiColor: color)) { settings.accentColor = rgb }
                }
                .presentationDetents([.medium, .large])
                .ignoresSafeArea()
            }
        } header: { Text(Design.look).settingsSectionHeader() }
        .settingsRow()
    }
}

private struct DesignPartRow: View, Equatable {
    let part: DesignPart
    let option: DesignOption
    let differsFromPreset: Bool
    @Environment(\.look) private var look
    @Environment(\.dynamicTypeSize) private var typeSize

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.part == rhs.part && lhs.option == rhs.option && lhs.differsFromPreset == rhs.differsFromPreset
    }

    var body: some View {
        let choiceStyle = differsFromPreset
            ? AnyShapeStyle(.tint) : AnyShapeStyle(look.secondaryLabel)
        let choice = Text(option.localizedName).font(.callout).foregroundStyle(choiceStyle)
        NavigationLink(value: Route.settings(.designPart(part))) {
            HStack(spacing: Tokens.Spacing.medium) {
                DesignPreview(.option(part, option))
                    .frame(width: 38, height: 61)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Tokens.Spacing.xxSmall) {
                    Text(part.localizedName).foregroundStyle(look.label)
                    if let desc = part.localizedDescription(of: option) {
                        Text(desc).font(.footnote).foregroundStyle(look.secondaryLabel)
                    }
                    if typeSize.isAccessibilitySize { choice }
                }
                if !typeSize.isAccessibilitySize {
                    Spacer(minLength: Tokens.Spacing.small)
                    choice
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(DesignPreview.Subject.option(part, option).accessibilityLabel))
        }
    }
}

struct DesignOptionsScreen: View {
    let part: DesignPart
    @Environment(SettingsStore.self) private var settings
    @Environment(\.look) private var look
    @State private var choices = 0

    var body: some View {
        @Bindable var settings = settings
        let selected = settings.designChoices[part]
        let isDimmed = settings.designList == .ledger
        List {
            Section {
                ForEach(part.options, id: \.self) { option in
                    DesignOptionCard(part: part, option: option, isSelected: option == selected) {
                        choices += 1
                        settings.setDesign(option, for: part)
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                }
            }
            if part == .list {
                Section {
                    Toggle(isOn: $settings.showsTagsInList) {
                        Text(Appearance.Title.showsTagsInList)
                            .foregroundStyle(isDimmed ? look.tertiaryLabel : look.label)
                    }
                    Picker(selection: $settings.listTagsNumberMaximum) {
                        Text(Appearance.Menu.Title.infite).tag(0)
                        ForEach(Array(stride(from: 5, through: 20, by: 5)), id: \.self) { count in
                            Text(count, format: .number).tag(count)
                        }
                    } label: {
                        Text(Appearance.Title.maximumNumberOfTags)
                            .foregroundStyle(isDimmed || !settings.showsTagsInList ? look.tertiaryLabel : look.label)
                    }
                    .pickerStyle(.menu)
                    .disabled(!settings.showsTagsInList)
                } header: { Text(Design.Lists.header).settingsSectionHeader() }
                footer: { Text(Design.Lists.tagsNote).settingsFootnote() }
                .settingsRow()
                .disabled(isDimmed)
            } else if part == .gallery {
                Section {
                    Toggle(Appearance.Title.displaysJapaneseTitle, isOn: $settings.displaysJapaneseTitle)
                } header: { Text(Design.Gallery.header).settingsSectionHeader() }
                .settingsRow()
            }
        }
        .settingsFormStyle()
        .navigationTitle(part.localizedName)
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: choices)
    }
}

struct SystemColorPicker: UIViewControllerRepresentable {
    let initial: UIColor
    let onSelect: (UIColor) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIColorPickerViewController {
        let picker = UIColorPickerViewController()
        picker.supportsAlpha = false
        picker.selectedColor = initial
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIColorPickerViewController, context: Context) {
        context.coordinator.parent = self
    }

    static func dismantleUIViewController(
        _ uiViewController: UIColorPickerViewController, coordinator: Coordinator
    ) {
        // Interactive swipe-down dismissal skips `didFinish`; flush any dragged color asynchronously.
        coordinator.flushPending(deferring: true)
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    /// Defers `onSelect` while the user drags continuously across the color wheel so theme and
    /// schematic caches aren't rebuilt on every drag frame.
    final class Coordinator: NSObject, UIColorPickerViewControllerDelegate {
        var parent: SystemColorPicker
        private var pending: UIColor?

        init(parent: SystemColorPicker) { self.parent = parent }

        func colorPickerViewController(
            _ viewController: UIColorPickerViewController, didSelect color: UIColor, continuously: Bool
        ) {
            if continuously {
                pending = color
            } else {
                pending = nil
                parent.onSelect(color)
            }
        }

        func flushPending(deferring: Bool = false) {
            guard let color = pending else { return }
            pending = nil
            let onSelect = parent.onSelect
            if deferring {
                Task { onSelect(color) }
            } else {
                onSelect(color)
            }
        }

        func colorPickerViewControllerDidFinish(_ viewController: UIColorPickerViewController) {
            flushPending()
            parent.dismiss()
        }
    }
}

extension DesignChoices {
    var localizedStateName: String { preset?.localizedName ?? Design.custom }

    var localizedSummary: String {
        if let preset { return Design.everyPage(preset.localizedName) }
        let nearest = nearestPreset
        let parts = differences(from: nearest)
        guard parts.count <= 2 else { return Design.changed(parts.count, nearest.localizedName) }
        return parts.enumerated().map { index, part in
            let name = index == 0 ? part.localizedName : part.localizedName.lowercasingFirstLetter
            return Design.from(name, self[part].sourceDesign.localizedName)
        }.formatted(.list(type: .and))
    }

    func differsFromNearestPreset(_ part: DesignPart) -> Bool {
        self[part] != DesignChoices(preset: nearestPreset)[part]
    }

    var localizedSoFar: String {
        switch DesignSetupModel.state(of: self) {
        case .preset(let style): style.localizedName
        case .presetWithLook(let style, let look): Design.Setup.withColours(style.localizedName, look.localizedName)
        case .custom(let changed, let nearest):
            changed.count == 1
                ? Design.Setup.CustomChanged.one(nearest.localizedName)
                : Design.Setup.customChanged(changed.count, nearest.localizedName)
        }
    }

    var localizedSetupSentence: String {
        if let preset { return Design.everyPage(preset.localizedName) }
        let nearest = nearestPreset
        let parts = differences(from: nearest)
        let list = parts.map { part in
            Design.from(part.localizedName.lowercasingFirstLetter, self[part].sourceDesign.localizedName)
        }.formatted(.list(type: .and))
        return parts.count == 1
            ? Design.Setup.Differ.one(nearest.localizedName, list)
            : Design.Setup.Differ.many(parts.count, nearest.localizedName, list)
    }
}

private extension String {
    var lowercasingFirstLetter: String {
        guard let first else { return self }
        return String(first).lowercased(with: .current) + dropFirst()
    }
}
