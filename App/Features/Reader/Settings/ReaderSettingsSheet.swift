import EhCore
import EhModels
import SwiftUI

/// Reading settings presented as a medium-detent sheet over the reader.
struct ReaderSettingsSheet: View {
    let showsLandscapeSetting: Bool

    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass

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
                    Picker(Strings.Title.separatorHeight, selection: $settings.contentDividerHeight) {
                        ForEach([0, 5, 10, 15, 20], id: \.self) { height in
                            Text(verbatim: "\(height)pt").tag(Double(height))
                        }
                    }
                    .disabled(settings.readingDirection != .vertical)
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
                if verticalSizeClass == .compact {
                    ToolbarItem(placement: .cancellationAction) {
                        Button { dismiss() } label: { Image(systemName: "chevron.down") }
                            .accessibilityLabel(L10n.Localizable.Common.close)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
