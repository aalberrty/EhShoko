import EhCore
import EhFeatures
import SwiftUI

/// In debug builds it also opens the harnesses.
struct LaboratorySettingsScreen: View {
    @Environment(SettingsStore.self) private var settings
    @Environment(\.look) private var look

    var body: some View {
        // `AppModel` applies the setting to the transport whenever it changes.
        @Bindable var settings = settings
        Form {
            Section {
                Toggle(isOn: $settings.bypassesSNIFiltering) {
                    Label {
                        Text(L10n.Localizable.LaboratorySettingView.Title.bypassesSNIFiltering)
                            .foregroundStyle(look.label)
                    } icon: {
                        Image(systemName: "theatermasks")
                            .foregroundStyle(settings.bypassesSNIFiltering ? AnyShapeStyle(.tint) : AnyShapeStyle(look.secondaryLabel))
                            .accessibilityHidden(true)
                    }
                }
            }
            .settingsRow()
            #if DEBUG
            Section {
                ReaderHarnessLauncher()
                ListHarnessLauncher()
                PartHarnessLauncher()
            } header: {
                Text(verbatim: "Debug").settingsSectionHeader()
            }
            .settingsRow()
            #endif
        }
        .settingsFormStyle()
        .navigationTitle(L10n.Localizable.LaboratorySettingView.Title.laboratory)
        .animation(.default, value: settings.bypassesSNIFiltering)
        .sensoryFeedback(.impact(flexibility: .soft), trigger: settings.bypassesSNIFiltering)
    }
}
