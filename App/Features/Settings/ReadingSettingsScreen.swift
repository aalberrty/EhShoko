import EhCore
import EhFeatures
import EhModels
import SwiftUI
import UIKit

struct ReadingSettingsScreen: View {
    @State private var model = ReadingSettingsModel()
    @Environment(SettingsStore.self) private var settings

    private typealias Strings = L10n.Localizable.ReadingSettingView

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Picker(Strings.Title.direction, selection: $settings.readingDirection) {
                    ForEach(ReadingDirection.allCases) { Text($0.localizedName).tag($0) }
                }
                Picker(Strings.Title.preloadLimit, selection: $settings.prefetchLimit) {
                    ForEach([6, 10, 14, 18], id: \.self) { Text(L10n.Localizable.Common.Value.pages("\($0)")).tag($0) }
                }
                if UIDevice.current.userInterfaceIdiom != .pad {
                    Toggle(
                        Strings.Title.enablesLandscape,
                        isOn: Binding(get: { settings.enablesLandscape }, set: { model.setEnablesLandscape($0) })
                    )
                }
            }
            .settingsRow()
            Section {
                Picker(Strings.Title.separatorHeight, selection: $settings.contentDividerHeight) {
                    ForEach([0, 5, 10, 15, 20], id: \.self) { Text(verbatim: "\($0)pt").tag(Double($0)) }
                }
                .disabled(settings.readingDirection != .vertical)
                scaleSlider(Strings.Title.maximumScaleFactor, $settings.maximumScaleFactor, 1.5...10)
                scaleSlider(Strings.Title.doubleTapScaleFactor, $settings.doubleTapScaleFactor, 1.5...5)
            } header: { Text(Strings.Section.Title.appearance).settingsSectionHeader() }
            .settingsRow()
        }
        .pickerStyle(.menu)
        .settingsFormStyle()
        .navigationTitle(Strings.Title.reading)
    }

    private func scaleSlider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        let format = { (val: Double) in val.formatted(.number.precision(.fractionLength(1))) + "x" }
        let label = format(value.wrappedValue)
        return VStack(alignment: .leading) {
            LabeledContent(title) { Text(label).foregroundStyle(.tint).monospacedDigit() }
            Slider(value: value, in: range, step: 0.5) { Text(title) } minimumValueLabel: {
                Text(format(range.lowerBound)).font(.callout.weight(.medium))
            } maximumValueLabel: {
                Text(format(range.upperBound)).font(.callout.weight(.medium))
            }
            .accessibilityValue(label)
        }
        .padding(.vertical, Tokens.Spacing.xSmall)
    }
}
