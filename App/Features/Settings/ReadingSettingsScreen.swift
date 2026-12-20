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
                if settings.readingDirection == .vertical {
                    Picker(Strings.Title.separatorHeight, selection: $settings.contentDividerHeight) {
                        ForEach([0, 5, 10, 15, 20], id: \.self) { points in
                            if points == 0 {
                                Text(L10n.Localizable.Common.none).tag(Double(points))
                            } else {
                                Text(verbatim: "\(points)pt").tag(Double(points))
                            }
                        }
                    }
                }
                LabeledSlider(
                    title: Strings.Title.maximumScaleFactor, value: $settings.maximumScaleFactor, range: 1.5...10
                )
                LabeledSlider(
                    title: Strings.Title.doubleTapScaleFactor, value: $settings.doubleTapScaleFactor, range: 1.5...5
                )
            } header: { Text(Strings.Section.Title.appearance).settingsSectionHeader() }
            .settingsRow()
        }
        .pickerStyle(.menu)
        .animation(.default, value: settings.readingDirection)
        .settingsFormStyle()
        .navigationTitle(Strings.Title.reading)
    }
}
