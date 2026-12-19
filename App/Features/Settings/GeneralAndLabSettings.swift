import EhCore
import EhFeatures
import EhModels
import SwiftUI
import UniformTypeIdentifiers

struct GeneralSettingsScreen: View {
    @State private var model = GeneralSettingsModel()
    @State private var isConfirmingClearCache = false
    @Environment(SettingsStore.self) private var settings
    @Environment(\.look) private var look

    private typealias Strings = L10n.Localizable.GeneralSettingView

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Button { Task { await model.openSystemSettings() } } label: {
                    LabeledContent { Text(Self.languageName).foregroundStyle(.tint) } label: {
                        Text(Strings.Title.language).foregroundStyle(look.label)
                    }
                }
                NavigationLink(value: Route.settings(.logs)) {
                    Text(Strings.Button.logs).foregroundStyle(look.label)
                }
            }
            .settingsRow()
            TagTranslationSection()
            Section {
                Toggle(Strings.Title.redirectsLinksToTheSelectedHost, isOn: $settings.redirectsLinksToSelectedHost)
                Toggle(Strings.Title.detectsLinksFromClipboard, isOn: $settings.detectsLinksFromClipboard)
            } header: { Text(Strings.Section.Title.navigation).settingsSectionHeader() }
            .settingsRow()
            securitySection
            Section {
                clearCacheRow
            } header: { Text(Strings.Section.Title.caches).settingsSectionHeader() }
            .settingsRow()
        }
        .settingsFormStyle()
        .navigationTitle(Strings.Title.general)
        .task { await model.onAppear() }
    }

    @ViewBuilder
    private var securitySection: some View {
        @Bindable var settings = settings
        Section {
            Picker(selection: $settings.autoLockPolicy) {
                ForEach(AutoLockPolicy.allCases, id: \.self) { Text($0.localizedName).tag($0) }
            } label: {
                HStack {
                    Text(Strings.Title.autoLock)
                    if !model.isPasscodeSet && settings.autoLockPolicy != .never {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
                    }
                }
            }
            .pickerStyle(.menu)
            VStack(alignment: .leading) {
                Text(Strings.Title.backgroundBlurRadius)
                Slider(value: $settings.backgroundBlurRadius, in: 0...100, step: 10) {
                    Text(Strings.Title.backgroundBlurRadius)
                } minimumValueLabel: { Image(systemName: "eye") } maximumValueLabel: { Image(systemName: "eye.slash") }
                .accessibilityValue(Text(settings.backgroundBlurRadius, format: .number))
            }
        } header: { Text(Strings.Section.Title.security).settingsSectionHeader() }
        .settingsRow()
    }

    private var clearCacheRow: some View {
        Button { isConfirmingClearCache = true } label: {
            LabeledContent {
                if model.isClearingImageCache {
                    ProgressView()
                } else if let size = model.imageCacheSize {
                    Text(Int64(size), format: .byteCount(style: .file)).foregroundStyle(.tint)
                }
            } label: { Text(Strings.Button.clearImageCaches).foregroundStyle(look.label) }
        }
        .disabled(model.isClearingImageCache)
        .confirmationDialog(
            L10n.Localizable.ConfirmationDialog.Title.clear,
            isPresented: $isConfirmingClearCache, titleVisibility: .visible
        ) {
            Button(L10n.Localizable.ConfirmationDialog.Button.clear, role: .destructive) {
                Task { await model.clearImageCache() }
            }
        }
    }

    private static var languageName: String {
        Locale.current.language.languageCode
            .map(\.identifier)
            .flatMap(Locale.current.localizedString(forLanguageCode:))
            ?? Strings.Value.defaultLanguageDescription
    }
}

struct TagTranslationSection: View {
    @State private var model = TagTranslationSettingsModel()
    @State private var isImporting = false
    @State private var isConfirmingRemoval = false
    @Environment(SettingsStore.self) private var settings

    private typealias Strings = L10n.Localizable.GeneralSettingView

    var body: some View {
        @Bindable var settings = settings
        Section {
            Toggle(isOn: Binding(
                get: { settings.enablesTagsExtension },
                set: { isOn in Task { await model.setEnablesTagsExtension(isOn) } }
            )) {
                HStack {
                    Text(Strings.Title.enablesTagsExtension)
                    Spacer()
                    if model.isLoading {
                        ProgressView()
                    } else if model.showsEmptyWarning {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
                    }
                }
            }
            if model.showsTranslationOptions {
                Toggle(Strings.Title.translatesTags, isOn: $settings.translatesTags)
                Toggle(Strings.Title.showsTagsSearchSuggestion, isOn: $settings.showsTagsSearchSuggestion)
                Toggle(Strings.Title.showsImagesInTags, isOn: $settings.showsImagesInTags)
            }
            Button(Strings.Button.importCustomTranslations) { isImporting = true }.disabled(model.isLoading)
            if model.hasCustomTranslations {
                Button(Strings.Button.removeCustomTranslations, role: .destructive) { isConfirmingRemoval = true }
                    .confirmationDialog(
                        L10n.Localizable.ConfirmationDialog.Title.removeCustomTranslations,
                        isPresented: $isConfirmingRemoval, titleVisibility: .visible
                    ) {
                        Button(L10n.Localizable.ConfirmationDialog.Button.remove, role: .destructive) {
                            Task { await model.removeCustomTranslations() }
                        }
                    }
            }
        } header: { Text(Strings.Section.Title.tags).settingsSectionHeader() } footer: {
            if let failure = model.failure {
                Label { Text(failure.alertText) } icon: { Image(systemName: failure.symbol).accessibilityHidden(true) }
                    .settingsFootnote()
            }
        }
        .settingsRow()
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
            if case .success(let url) = result { Task { await model.importCustomTranslations(from: url) } }
        }
        .task { await model.onAppear() }
        .animation(.default, value: model.showsTranslationOptions)
        .animation(.default, value: model.hasCustomTranslations)
        .animation(.default, value: model.isLoading)
    }
}

struct LaboratorySettingsScreen: View {
    @Environment(SettingsStore.self) private var settings
    @Environment(\.look) private var look

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Toggle(isOn: $settings.bypassesSNIFiltering) {
                    Label {
                        Text(L10n.Localizable.LaboratorySettingView.Title.bypassesSNIFiltering)
                            .foregroundStyle(look.label)
                    } icon: {
                        let style = settings.bypassesSNIFiltering
                            ? AnyShapeStyle(.tint) : AnyShapeStyle(look.secondaryLabel)
                        Image(systemName: "theatermasks")
                            .foregroundStyle(style)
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
            } header: { Text(verbatim: "Debug").settingsSectionHeader() }
            .settingsRow()
            #endif
        }
        .settingsFormStyle()
        .navigationTitle(L10n.Localizable.LaboratorySettingView.Title.laboratory)
        .animation(.default, value: settings.bypassesSNIFiltering)
        .sensoryFeedback(.impact(flexibility: .soft), trigger: settings.bypassesSNIFiltering)
    }
}
