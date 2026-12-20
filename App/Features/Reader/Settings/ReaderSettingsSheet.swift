import EhCore
import EhModels
import SwiftUI

/// Reading settings presented as a medium-detent sheet over the reader.
struct ReaderSettingsSheet: View {
    let showsLandscapeSetting: Bool

    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss

    private typealias Strings = L10n.Localizable.ReadingSettingView

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            Form {
                Section {
                    Picker(Strings.Title.direction, selection: $settings.readingDirection) {
                        ForEach(ReadingDirection.allCases) { direction in
                            Text(direction.localizedName).tag(direction)
                        }
                    }
                    Picker(Strings.Title.preloadLimit, selection: $settings.prefetchLimit) {
                        ForEach([6, 10, 14, 18], id: \.self) { limit in
                            Text(L10n.Localizable.Common.Value.pages("\(limit)")).tag(limit)
                        }
                    }
                    if showsLandscapeSetting {
                        Toggle(Strings.Title.enablesLandscape, isOn: $settings.enablesLandscape)
                    }
                }
                Section(Strings.Section.Title.appearance) {
                    if settings.readingDirection == .vertical {
                        Picker(Strings.Title.separatorHeight, selection: $settings.contentDividerHeight) {
                            ForEach([0, 5, 10, 15, 20], id: \.self) { height in
                                Text(height == 0 ? L10n.Localizable.Common.`none` : "\(height)pt")
                                    .tag(Double(height))
                            }
                        }
                    }
                    LabeledSlider(
                        title: Strings.Title.maximumScaleFactor,
                        value: $settings.maximumScaleFactor, range: 1.5...10
                    )
                    LabeledSlider(
                        title: Strings.Title.doubleTapScaleFactor,
                        value: $settings.doubleTapScaleFactor, range: 1.5...5
                    )
                }
            }
            .pickerStyle(.menu)
            .navigationTitle(Strings.Title.reading)
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.Localizable.EhSettingView.ToolbarItem.Button.done) { dismiss() }
                }
            }
            .onChange(of: settings.maximumScaleFactor) { _, maximum in
                if settings.doubleTapScaleFactor > maximum {
                    settings.doubleTapScaleFactor = maximum
                }
            }
            .onChange(of: settings.doubleTapScaleFactor) { _, doubleTap in
                if doubleTap > settings.maximumScaleFactor {
                    settings.doubleTapScaleFactor = settings.maximumScaleFactor
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
