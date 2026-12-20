import EhCore
import EhFeatures
import EhModels
import SwiftUI
import UIKit

private typealias SettingStrings = L10n.Localizable.EhSettingView
private typealias SectionTitle = SettingStrings.Section.Title
private typealias RowTitle = SettingStrings.Title
private typealias SectionDescription = SettingStrings.Description

struct EhSettingScreen: View {
    @State private var model = EhSettingModel()
    @State private var hud: HUDConfiguration?
    @State private var task: Task<Void, Never>?
    @Environment(\.look) private var look

    var body: some View {
        screenContent
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(look.surface)
            .navigationTitle(RowTitle.hostSettings(model.galleryHost.rawValue))
            .toolbar { toolbarContent }
            .sheet(item: $model.destination) { dest in
                switch dest { case .webView(let url): AccountWebView(url: url) }
            }
            .hud($hud)
            .sensoryFeedback(.impact(weight: .light), trigger: model.destination) { _, new in new != nil }
            .sensoryFeedback(.success, trigger: model.successCount)
            .sensoryFeedback(trigger: model.submittingState) { _, state in state.failed == nil ? nil : .error }
            .onChange(of: model.submittingState) { _, state in
                switch state {
                case .idle:
                    if hud?.kind == .loading { hud = nil }
                case .loading:
                    hud = .communicating
                case .failed(let error):
                    hud = .error(caption: error.alertText)
                }
            }
            .onChange(of: model.successCount) { hud = .saved }
            // Re-sync `sp` after returning from `.pickerStyle(.navigationLink)` (push fired `.onDisappear`).
            .onAppear { if model.selectedProfile != nil { model.syncSelectedProfile() } }
            .task { await model.loadIfNeeded() }
            .onDisappear { task?.cancel(); model.restoreAppProfile() }
    }

    @ViewBuilder private var screenContent: some View {
        if let setting = model.setting {
            EhSettingForm(model: model, setting: setting, perform: perform)
        } else if let err = model.loadingState.failed {
            ErrorStateView(error: err) { perform { await model.load() } }
        } else {
            LoadingStateView()
        }
    }

    @ToolbarContentBuilder private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button { model.presentWebView() } label: {
                Label(SettingStrings.ToolbarItem.Button.openWeb, systemImage: "globe")
            }
        }
        ToolbarItem(placement: .confirmationAction) {
            Button { perform { await model.submit() } } label: {
                Label(SettingStrings.ToolbarItem.Button.save, systemImage: "icloud.and.arrow.up")
                    .symbolVariant(model.hasUnsavedChanges ? .fill : .none)
            }.disabled(model.isSubmitDisabled)
        }
        ToolbarItem(placement: .keyboard) {
            Button(SettingStrings.ToolbarItem.Button.done) {
                let act = #selector(UIResponder.resignFirstResponder)
                UIApplication.shared.sendAction(act, to: nil, from: nil, for: nil)
            }.frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private func perform(_ work: @escaping () async -> Void) { task?.cancel(); task = Task { await work() } }
}

/// Equatable slice so editing one setting re-renders only its own section.
private struct Slice<Value: Equatable, Content: View>: View, Equatable {
    let model: EhSettingModel
    let value: Value
    @ViewBuilder let content: (Value) -> Content
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.model === rhs.model && lhs.value == rhs.value }
    var body: some View { content(value) }
}

private struct Pair<First: Equatable, Second: Equatable>: Equatable {
    let first: First, second: Second
    init(_ first: First, _ second: Second) { self.first = first; self.second = second }
}

private struct EhSettingForm: View {
    let model: EhSettingModel
    let setting: EhSetting
    let perform: (@escaping () async -> Void) -> Void
    @Environment(SettingsStore.self) private var settings
    @ScaledMetric(relativeTo: .body) private var fieldWidth: CGFloat = 80
    @ScaledMetric(relativeTo: .subheadline) private var langColWidth: CGFloat = 72

    var body: some View {
        Form {
            SiteAccountSection()
            Group {
                EhProfileSection(
                    model: model, profiles: setting.ehProfiles,
                    canCreate: setting.isCapableOfCreatingNewProfile, perform: perform
                ).equatable()
                imageSections
                listSections
                filterSections
                gallerySections
            }.settingsRow()
        }.settingsFormStyle().scrollDismissesKeyboard(.interactively)
    }

    @ViewBuilder private var imageSections: some View {
        pickerSection(
            \.loadThroughHathSetting, SectionTitle.imageLoadSettings, RowTitle.loadImagesThroughTheHathNetwork,
            setting.loadThroughHathSetting.localizedDescription,
            model.capableLoadThroughHathSettings, name: \.localizedName
        )
        slice(Pair(
            Pair(setting.hahRegion, setting.hahRegions), Pair(setting.detectedCountry, setting.detectedRegion)
        )) { state in
            let country = SiteName.localized(state.second.first)
            let region = SiteName.localized(state.second.second)
            Section {
                Picker(RowTitle.hahRegion, selection: binding(\.hahRegion, state.first.first)) {
                    ForEach(state.first.second) { Text(SiteName.localized($0.text)).tag($0.value) }
                }
                .pickerStyle(.navigationLink)
            } footer: {
                if !country.isEmpty, !region.isEmpty {
                    Text(LocalizedStringKey(SectionDescription.hahRegion(country, region)))
                        .settingsFootnote()
                }
            }
        }
        pickerSection(\.imageResolution, SectionTitle.imageSizeSettings, RowTitle.imageResolution,
                      nil, model.capableImageResolutions, name: \.localizedName)
        slice(setting.useOriginalImages) { useOriginal in
            if let useOriginal {
                Section {
                    Toggle(RowTitle.useOriginalImages, isOn: optionalBinding(\.useOriginalImages, useOriginal))
                } footer: {
                    Text(SectionTitle.originalImages).settingsFootnote()
                }
            }
        }
        section(RowTitle.imageSize, SectionDescription.imageSize,
                Pair(setting.imageSizeWidth, setting.imageSizeHeight)) { pair in
            sliderRow(RowTitle.horizontal, \.imageSizeWidth, pair.first, 0...65535, "px")
            sliderRow(RowTitle.vertical, \.imageSizeHeight, pair.second, 0...65535, "px")
        }
    }

    @ViewBuilder private var listSections: some View {
        pickerSection(\.galleryName, SectionTitle.galleryNameDisplay, RowTitle.galleryName, name: \.localizedName)
        pickerSection(\.archiverBehavior, SectionTitle.archiverSettings, RowTitle.archiverBehavior,
                      name: \.localizedName)
        section(SectionTitle.frontPageSettings, SectionDescription.galleryCategory,
                Pair(Pair(settings.galleryHost, setting.disabledCategories), fieldWidth)) {
            categoryGrid($0.first.first, $0.first.second, $0.second)
        }
        section(nil, nil, Pair(setting.displayMode, setting.showSearchRangeIndicator)) { pair in
            pickerRow(RowTitle.displayMode, \.displayMode, pair.first, nil, \.localizedName)
            Toggle(RowTitle.showSearchRangeIndicator, isOn: binding(\.showSearchRangeIndicator, pair.second))
        }
        toggleSection(\.enableGalleryThumbnailSelector, SectionTitle.optionalUIElements,
                      RowTitle.enableGalleryThumbnailSelector)
        section(SectionTitle.favorites, nil, Pair(settings.galleryHost, setting.favoriteCategories)) { pair in
            ForEach(Array(Category.allFavoritesCases.enumerated()), id: \.element) { idx, cat in
                if pair.second.indices.contains(idx) {
                    HStack(spacing: Tokens.Spacing.large) {
                        Circle().fill(cat.color(for: pair.first)).frame(width: 10, height: 10).accessibilityHidden(true)
                        TextField(text: favoriteBinding(at: idx, fallback: pair.second[idx])) {
                            Text(cat.localizedName)
                        }.autocorrectionDisabled()
                    }
                }
            }
        }
        pickerSection(\.favoritesSortOrder, nil, RowTitle.favoritesSortOrder, name: \.localizedName)
        pickerSection(\.searchResultCount, SectionTitle.searchResultCount, RowTitle.resultCount,
                      nil, model.capableSearchResultCounts, name: \.localizedName)
        pickerSection(\.thumbnailLoadTiming, SectionTitle.thumbnailSettings,
                      RowTitle.thumbnailLoadTiming, name: \.localizedName)
        section(nil, nil, Pair(
            Pair(setting.thumbnailConfigSize, setting.capableThumbnailConfigSizes),
            Pair(
                Pair(setting.thumbnailConfigRows, model.capableThumbnailConfigRowCounts),
                setting.coverScaleFactor
            )
        )) { pair in
            segmentedRow(RowTitle.thumbnailSize, \.thumbnailConfigSize, pair.first.first, pair.first.second,
                         \.localizedName)
            segmentedRow(RowTitle.thumbnailRowCount, \.thumbnailConfigRows, pair.second.first.first,
                         pair.second.first.second, \.localizedName)
            sliderRow(SectionTitle.coverScaling, \.coverScaleFactor, pair.second.second, 75...150, "%")
        }
    }

    @ViewBuilder private var filterSections: some View {
        section(SectionTitle.ratings, SectionDescription.ratingsColor, Pair(setting.ratingsColor, fieldWidth)) { pair in
            EhRatingsColorRow(model: model, current: pair.first, width: pair.second)
        }
        sliderSection(\.tagWatchingThreshold, SectionTitle.tagWatchingThreshold,
                      RowTitle.tagWatchingThreshold, SectionDescription.tagWatchingThreshold, 0...9999)
        section(SectionTitle.tagFilteringThreshold, SectionDescription.tagFilteringThreshold,
                Pair(setting.tagFilteringThreshold, setting.showFilteredRemovalCount)) { pair in
            sliderRow(RowTitle.tagFilteringThreshold, \.tagFilteringThreshold, pair.first, -9999...0)
            Toggle(RowTitle.showFilteredRemovalCount, isOn: binding(\.showFilteredRemovalCount, pair.second))
        }
        section(SectionTitle.excludedLanguages, nil, Pair(setting.excludedLanguages, langColWidth)) {
            excludedLanguagesGrid($0.first, $0.second)
        }
        slice(setting.excludedUploaders) { text in
            Section {
                TextEditor(text: textBinding(\.excludedUploaders, text))
                    .textInputAutocapitalization(.never).autocorrectionDisabled().frame(minHeight: 120, maxHeight: 280)
            } header: {
                Text(SectionTitle.excludedUploaders).settingsSectionHeader()
            } footer: {
                let count = text.split(whereSeparator: \.isNewline).count
                VStack(alignment: .leading, spacing: Tokens.Spacing.small) {
                    Text(SectionDescription.excludedUploaders)
                    Text(LocalizedStringKey(SectionDescription.excludedUploadersCount(count, 1000)))
                }.settingsFootnote()
            }
        }
    }

    @ViewBuilder private var gallerySections: some View {
        sliderSection(\.viewportVirtualWidth, SectionTitle.viewportOverride, RowTitle.virtualWidth,
                      SectionDescription.virtualWidth, 0...9999, "px")
        section(SectionTitle.galleryComments, nil,
                Pair(setting.commentsSortOrder, setting.commentVotesShowTiming)) { pair in
            pickerRow(RowTitle.commentsSortOrder, \.commentsSortOrder, pair.first, nil, \.localizedName)
            pickerRow(RowTitle.commentsVotesShowTiming, \.commentVotesShowTiming, pair.second, nil, \.localizedName)
        }
        pickerSection(\.tagsSortOrder, SectionTitle.galleryTags, RowTitle.tagsSortOrder, name: \.localizedName)
        pickerSection(\.galleryPageNumbering, SectionTitle.galleryPageThumbnailLabeling,
                      RowTitle.showLabelBelowGalleryThumbnails, name: \.localizedName)
        slice(Pair(
            setting.useMultiplePageViewer,
            Pair(setting.multiplePageViewerStyle, setting.multiplePageViewerShowThumbnailPane)
        )) { pair in
            if let isOn = pair.first, let style = pair.second.first, let showsPane = pair.second.second {
                Section {
                    Toggle(RowTitle.useMultiPageViewer, isOn: optionalBinding(\.useMultiplePageViewer, isOn))
                    Picker(RowTitle.displayStyle, selection: optionalBinding(\.multiplePageViewerStyle, style)) {
                        ForEach(EhSetting.MultiplePageViewerStyle.allCases, id: \.self) {
                            Text($0.localizedName).tag($0)
                        }
                    }.pickerStyle(.menu)
                    Toggle(RowTitle.showThumbnailPane,
                           isOn: optionalBinding(\.multiplePageViewerShowThumbnailPane, showsPane))
                } header: { Text(SectionTitle.multiPageViewer).settingsSectionHeader() }
            }
        }
    }

    private func slice<Value: Equatable>(
        _ value: Value, @ViewBuilder _ content: @escaping (Value) -> some View
    ) -> some View {
        Slice(model: model, value: value, content: content).equatable()
    }

    private func section<Value: Equatable>(
        _ title: String?, _ footer: String?, _ value: Value, @ViewBuilder _ content: @escaping (Value) -> some View
    ) -> some View {
        slice(value) { val in
            Section {
                content(val)
            } header: {
                if let title { Text(title).settingsSectionHeader() }
            } footer: {
                if let footer { Text(LocalizedStringKey(footer)).settingsFootnote() }
            }
        }
    }

    private func pickerSection<Value: Hashable & CaseIterable>(
        _ key: WritableKeyPath<EhSetting, Value>, _ title: String?, _ label: String,
        _ footer: String? = nil, _ options: [Value]? = nil, name: @escaping (Value) -> String
    ) -> some View {
        section(title, footer, Pair(setting[keyPath: key], options)) {
            pickerRow(label, key, $0.first, $0.second, name)
        }
    }

    private func toggleSection(
        _ key: WritableKeyPath<EhSetting, Bool>, _ title: String, _ label: String, _ footer: String? = nil
    ) -> some View {
        section(title, footer, setting[keyPath: key]) { Toggle(label, isOn: binding(key, $0)) }
    }

    private func sliderSection(
        _ key: WritableKeyPath<EhSetting, Float>, _ title: String, _ label: String,
        _ footer: String?, _ range: ClosedRange<Float>, _ unit: String = ""
    ) -> some View {
        section(title, footer, setting[keyPath: key]) { sliderRow(label, key, $0, range, unit) }
    }

    private func binding<Value>(_ key: WritableKeyPath<EhSetting, Value>, _ val: Value) -> Binding<Value> {
        Binding(get: { val }, set: { model.setting?[keyPath: key] = $0 })
    }

    private func optionalBinding<Value>(_ key: WritableKeyPath<EhSetting, Value?>, _ val: Value) -> Binding<Value> {
        Binding(get: { val }, set: { model.setting?[keyPath: key] = $0 })
    }

    /// Reads live `model.setting` so IME composition never sees a stale slice snapshot.
    private func textBinding(_ key: WritableKeyPath<EhSetting, String>, _ fallback: String) -> Binding<String> {
        Binding(
            get: { model.setting?[keyPath: key] ?? fallback },
            set: { if model.setting?[keyPath: key] != $0 { model.setting?[keyPath: key] = $0 } }
        )
    }

    /// Element-level binding so rapid edits never clobber sibling favorite indices.
    private func favoriteBinding(at idx: Int, fallback: String) -> Binding<String> {
        Binding(
            get: {
                guard let list = model.setting?.favoriteCategories, list.indices.contains(idx) else { return fallback }
                return list[idx]
            },
            set: {
                guard model.setting?.favoriteCategories.indices.contains(idx) == true,
                      model.setting?.favoriteCategories[idx] != $0 else { return }
                model.setting?.favoriteCategories[idx] = $0
            }
        )
    }

    private func pickerRow<Value: Hashable & CaseIterable>(
        _ title: String, _ key: WritableKeyPath<EhSetting, Value>, _ val: Value,
        _ options: [Value]?, _ name: @escaping (Value) -> String
    ) -> some View {
        Picker(title, selection: binding(key, val)) {
            ForEach(options ?? Array(Value.allCases), id: \.self) { Text(name($0)).tag($0) }
        }.pickerStyle(.menu)
    }

    private func segmentedRow<Value: Hashable>(
        _ title: String, _ key: WritableKeyPath<EhSetting, Value>, _ val: Value,
        _ options: [Value], _ name: @escaping (Value) -> String
    ) -> some View {
        LabeledContent(title) {
            Picker(title, selection: binding(key, val)) {
                ForEach(options, id: \.self) { Text(name($0)).tag($0) }
            }.pickerStyle(.segmented).fixedSize()
        }
    }
    private func sliderRow(
        _ title: String, _ key: WritableKeyPath<EhSetting, Float>, _ val: Float,
        _ range: ClosedRange<Float>, _ unit: String = ""
    ) -> some View {
        EhSliderRow(title: title, value: val, range: range, unit: unit) { next in
            if model.setting?[keyPath: key] != next { model.setting?[keyPath: key] = next }
        }
    }
    private func categoryGrid(_ host: GalleryHost, _ disabled: [Bool], _ minWidth: CGFloat) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: minWidth, maximum: minWidth * 1.25))]) {
            ForEach(Array(Category.allFiltersCases.enumerated()), id: \.element) { idx, cat in
                if disabled.indices.contains(idx) {
                    let isOff = disabled[idx]
                    Button {
                        if model.setting?.disabledCategories.indices.contains(idx) == true {
                            model.setting?.disabledCategories[idx].toggle()
                        }
                    } label: {
                        Text(cat.localizedName).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.7)
                            .foregroundStyle(.white).padding(.vertical, Tokens.Spacing.xSmall)
                            .frame(maxWidth: .infinity).background(
                                cat.color(for: host).opacity(isOff ? 0.3 : 1),
                                in: .rect(cornerRadius: Tokens.Radius.chip, style: .continuous)
                            )
                    }.buttonStyle(.plain).sensoryFeedback(.impact(flexibility: .soft), trigger: isOff)
                        .accessibilityAddTraits(isOff ? [] : .isSelected)
                }
            }
        }.padding(.vertical, Tokens.Spacing.small)
    }
    /// 3n-1 matrix of languages × original / translated / rewrite (Japanese has no "original" flag).
    @ViewBuilder private func excludedLanguagesGrid(_ flags: [Bool], _ colWidth: CGFloat) -> some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            ForEach(EhSetting.ExcludedLanguagesCategory.allCases) {
                Text($0.localizedName).font(.subheadline).lineLimit(1).minimumScaleFactor(0.6).frame(width: colWidth)
            }
        }.accessibilityHidden(true)
        ForEach(Array(Language.allExcludedCases.enumerated()), id: \.element) { row, language in
            HStack(spacing: 0) {
                Text(language.localizedName).font(.subheadline).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ForEach(EhSetting.ExcludedLanguagesCategory.allCases) { cat in
                    let idx = row * 3 + cat.rawValue - 1
                    Group {
                        if flags.indices.contains(idx) {
                            let isOn = flags[idx]
                            Button {
                                withAnimation {
                                    if model.setting?.excludedLanguages.indices.contains(idx) == true {
                                        model.setting?.excludedLanguages[idx].toggle()
                                    }
                                }
                            } label: {
                                Image(systemName: isOn ? "nosign" : "circle").font(.title2)
                                    .foregroundStyle(isOn ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
                                    .contentTransition(.symbolEffect(.replace))
                                    .frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                            }.buttonStyle(.plain).sensoryFeedback(.impact(flexibility: .soft), trigger: isOn)
                                .accessibilityLabel(Text(verbatim: "\(language.localizedName), \(cat.localizedName)"))
                                .accessibilityAddTraits(isOn ? .isSelected : [])
                        } else { Color.clear }
                    }.frame(width: colWidth)
                }
            }
        }
    }
}
