import EhCore
import EhFeatures
import EhModels
import SwiftUI
import UniformTypeIdentifiers

struct GeneralSettingsScreen: View {
    @State private var model = GeneralSettingsModel()
    @State private var isConfirmingClearCache = false
    @State private var hud: HUDConfiguration?
    @State private var feedbackCount = 0
    @Environment(SettingsStore.self) private var settings
    @Environment(\.look) private var look

    private typealias Strings = L10n.Localizable.GeneralSettingView

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Button { Task { await model.openSystemSettings() } } label: {
                    LabeledContent {
                        HStack(spacing: Tokens.Spacing.xSmall) {
                            Text(Self.languageName).foregroundStyle(.tint)
                            Image(systemName: "arrow.up.forward")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(look.tertiaryLabel)
                                .accessibilityHidden(true)
                        }
                    } label: {
                        Text(Strings.Title.language).foregroundStyle(look.label)
                    }
                }
                NavigationLink(value: Route.settings(.logs)) {
                    Text(Strings.Button.logs).foregroundStyle(look.label)
                }
            }
            .settingsRow()
            TagTranslationSection {
                hud = .saved
                feedbackCount += 1
            }
            Section {
                Toggle(Strings.Title.redirectsLinksToTheSelectedHost, isOn: $settings.redirectsLinksToSelectedHost)
                Toggle(Strings.Title.detectsLinksFromClipboard, isOn: $settings.detectsLinksFromClipboard)
            } header: { Text(Strings.Section.Title.navigation).settingsSectionHeader() }
            .settingsRow()
            SecuritySection(isPasscodeSet: model.isPasscodeSet)
            Section {
                clearCacheRow
            } header: { Text(Strings.Section.Title.caches).settingsSectionHeader() }
            .settingsRow()
        }
        .settingsFormStyle()
        .navigationTitle(Strings.Title.general)
        .hud($hud)
        .sensoryFeedback(.success, trigger: feedbackCount)
        .task { await model.onAppear() }
    }

    private var clearCacheRow: some View {
        let isEmpty = model.imageCacheSize == 0
        return Button { isConfirmingClearCache = true } label: {
            LabeledContent {
                if model.isClearingImageCache {
                    ProgressView()
                } else if let size = model.imageCacheSize {
                    Text(Int64(size), format: .byteCount(style: .file))
                        .foregroundStyle(isEmpty ? AnyShapeStyle(look.secondaryLabel) : AnyShapeStyle(.tint))
                }
            } label: { Text(Strings.Button.clearImageCaches).foregroundStyle(look.label) }
        }
        .disabled(model.isClearingImageCache || isEmpty)
        .confirmationDialog(
            Strings.Confirmation.clearCache,
            isPresented: $isConfirmingClearCache, titleVisibility: .visible
        ) {
            Button(L10n.Localizable.ConfirmationDialog.Button.clear, role: .destructive) {
                Task {
                    await model.clearImageCache()
                    hud = .saved
                    feedbackCount += 1
                }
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

private struct SecuritySection: View {
    let isPasscodeSet: Bool
    @Environment(SettingsStore.self) private var settings

    private typealias Strings = L10n.Localizable.GeneralSettingView

    var body: some View {
        @Bindable var settings = settings
        let blurLabel = settings.backgroundBlurRadius == 0
            ? L10n.Localizable.Enum.AutoPlayPolicy.Value.off
            : "\(Int(settings.backgroundBlurRadius))%"
        Section {
            Picker(Strings.Title.autoLock, selection: $settings.autoLockPolicy) {
                ForEach(AutoLockPolicy.allCases, id: \.self) { Text($0.localizedName).tag($0) }
            }
            .pickerStyle(.menu)
            VStack(alignment: .leading, spacing: Tokens.Spacing.xSmall) {
                LabeledContent(Strings.Title.backgroundBlurRadius) {
                    Text(verbatim: blurLabel).monospacedDigit().foregroundStyle(.tint)
                }
                Slider(value: $settings.backgroundBlurRadius, in: 0...100, step: 10) {
                    Text(Strings.Title.backgroundBlurRadius)
                } minimumValueLabel: { Image(systemName: "eye") } maximumValueLabel: { Image(systemName: "eye.slash") }
                .accessibilityValue(Text(verbatim: blurLabel))
            }
        } header: {
            Text(Strings.Section.Title.security).settingsSectionHeader()
        } footer: {
            if !isPasscodeSet && settings.autoLockPolicy != .never {
                Text(Strings.Footer.autoLockPasscode).settingsFootnote()
            } else if settings.autoLockPolicy != .never {
                Text(Strings.Footer.autoLockBlur).settingsFootnote()
            }
        }
        .settingsRow()
    }
}

struct TagTranslationSection: View {
    var onSaved: () -> Void = {}

    @State private var model = TagTranslationSettingsModel()
    @State private var isImporting = false
    @State private var isConfirmingRemoval = false
    @State private var importFailed = false
    @State private var lastActionWasImport = false
    @Environment(SettingsStore.self) private var settings

    private typealias Strings = L10n.Localizable.GeneralSettingView

    var body: some View {
        @Bindable var settings = settings
        Section {
            Toggle(isOn: Binding(
                get: { settings.enablesTagsExtension },
                set: { isOn in
                    importFailed = false
                    lastActionWasImport = false
                    Task { await model.setEnablesTagsExtension(isOn) }
                }
            )) {
                HStack {
                    Text(Strings.Title.enablesTagsExtension)
                    Spacer()
                    if model.isLoading { ProgressView() }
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
                            importFailed = false
                            lastActionWasImport = false
                            Task {
                                await model.removeCustomTranslations()
                                if model.failure == nil { onSaved() }
                            }
                        }
                    }
            }
        } header: {
            Text(Strings.Section.Title.tags).settingsSectionHeader()
        } footer: {
            footerContent
        }
        .settingsRow()
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url):
                importFailed = false
                lastActionWasImport = true
                Task {
                    await model.importCustomTranslations(from: url)
                    if model.failure == nil { onSaved() }
                }
            case .failure:
                importFailed = true
            }
        }
        .task { await model.onAppear() }
        .animation(.default, value: model.showsTranslationOptions)
        .animation(.default, value: model.hasCustomTranslations)
        .animation(.default, value: model.isLoading)
    }

    @ViewBuilder
    private var footerContent: some View {
        let isInvalidFile = importFailed
            || (model.failure == .parseFailed && (model.fileReadFailed || lastActionWasImport))
        if isInvalidFile {
            Label {
                Text(Strings.Error.invalidTagsFile)
            } icon: {
                Image(systemName: "exclamationmark.triangle").accessibilityHidden(true)
            }
            .settingsFootnote()
        } else if let failure = model.failure {
            Label { Text(failure.alertText) } icon: { Image(systemName: failure.symbol).accessibilityHidden(true) }
                .settingsFootnote()
        } else if model.showsEmptyWarning {
            Text(Strings.Footer.tagsUnavailable).settingsFootnote()
        }
    }
}

/// Experimental user-facing features housed in Settings › Laboratory.
/// Add an entry to `all` to automatically surface Laboratory in Settings and render it below.
struct LaboratoryFeature: Identifiable {
    let id: String
    let makeRow: @MainActor () -> AnyView

    static let all: [LaboratoryFeature] = []
}

struct LaboratorySettingsScreen: View {
    static var hasContent: Bool {
        #if DEBUG
        true
        #else
        !LaboratoryFeature.all.isEmpty
        #endif
    }

    var body: some View {
        Form {
            if !LaboratoryFeature.all.isEmpty {
                Section {
                    ForEach(LaboratoryFeature.all) { feature in
                        feature.makeRow()
                    }
                }
                .settingsRow()
            }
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
    }
}
