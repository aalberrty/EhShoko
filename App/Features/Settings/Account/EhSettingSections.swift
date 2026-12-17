import EhCore
import EhFeatures
import EhModels
import SwiftUI

private typealias Words = L10n.Localizable.EhSettingView

/// The sections of the site's settings, in the page's order.
struct EhSettingSections: View {
    let model: EhSettingModel
    let setting: EhSetting
    let perform: (@escaping () async -> Void) -> Void
    @Environment(SettingsStore.self) private var settings

    private var editor: EhSettingEditor { EhSettingEditor(model: model) }

    var body: some View {
        EhProfileSection(
            model: model, profiles: setting.ehProfiles,
            canCreate: setting.isCapableOfCreatingNewProfile, perform: perform
        )
        imageSections
        listSections
        filterSections
        gallerySections
    }

    @ViewBuilder private var imageSections: some View {
        ImageLoadSection(
            editor: editor, value: setting.loadThroughHathSetting,
            options: setting.capableLoadThroughHathSettings,
            region: setting.hahRegion, regions: setting.hahRegions,
            detectedCountry: SiteName.localized(setting.detectedCountry),
            detectedRegion: SiteName.localized(setting.detectedRegion)
        )
        ImageSizeSection(
            editor: editor, resolution: setting.imageResolution,
            resolutions: setting.capableImageResolutions, useOriginalImages: setting.useOriginalImages,
            width: setting.imageSizeWidth, height: setting.imageSizeHeight
        )
    }

    /// How lists and galleries look on the site.
    @ViewBuilder private var listSections: some View {
        single(\.galleryName, Words.Section.Title.galleryNameDisplay, Words.Description.galleryName) {
            OptionPicker(title: Words.Title.galleryName, selection: $0, name: \.localizedName)
        }
        single(\.archiverBehavior, Words.Section.Title.archiverSettings, Words.Description.archiverBehavior) {
            OptionPicker(title: Words.Title.archiverBehavior, selection: $0, name: \.localizedName)
        }
        FrontPageSection(
            editor: editor, host: settings.galleryHost, disabledCategories: setting.disabledCategories,
            displayMode: setting.displayMode, showsRangeIndicator: setting.showSearchRangeIndicator
        )
        single(
            \.enableGalleryThumbnailSelector, Words.Section.Title.optionalUIElements, Words.Description.optionalUIElements
        ) {
            Toggle(Words.Title.enableGalleryThumbnailSelector, isOn: $0)
        }
        FavoritesSection(
            editor: editor, host: settings.galleryHost,
            names: setting.favoriteCategories, sortOrder: setting.favoritesSortOrder
        )
        SearchResultCountSection(
            editor: editor, value: setting.searchResultCount, options: setting.capableSearchResultCounts
        )
        ThumbnailSection(
            editor: editor, timing: setting.thumbnailLoadTiming, size: setting.thumbnailConfigSize,
            sizes: setting.capableThumbnailConfigSizes, rows: setting.thumbnailConfigRows,
            rowOptions: setting.capableThumbnailConfigRowCounts
        )
        single(\.coverScaleFactor, Words.Section.Title.coverScaling, Words.Description.coverScaleFactor) {
            ValueSlider(title: Words.Title.scaleFactor, value: $0, range: 75...150, unit: "%")
        }
    }

    /// What the site filters out or highlights.
    @ViewBuilder private var filterSections: some View {
        single(\.ratingsColor, Words.Section.Title.ratings, Words.Description.ratingsColor) { text in
            LabeledContent(Words.Title.ratingsColor) { RatingsColorField(text: text) }
        }
        single(\.tagWatchingThreshold, Words.Section.Title.tagWatchingThreshold, Words.Description.tagWatchingThreshold) {
            ValueSlider(title: Words.Title.tagWatchingThreshold, value: $0, range: 0...9999)
        }
        single(\.tagFilteringThreshold, Words.Section.Title.tagFilteringThreshold, Words.Description.tagFilteringThreshold) {
            ValueSlider(title: Words.Title.tagFilteringThreshold, value: $0, range: -9999...0)
        }
        single(\.showFilteredRemovalCount, Words.Section.Title.filteredRemovalCount, Words.Description.filteredRemovalCount) {
            Toggle(Words.Title.showFilteredRemovalCount, isOn: $0)
        }
        ExcludedLanguagesSection(editor: editor, values: setting.excludedLanguages)
        ExcludedUploadersSection(editor: editor, text: setting.excludedUploaders)
    }

    /// The gallery and viewer pages.
    @ViewBuilder private var gallerySections: some View {
        single(\.viewportVirtualWidth, Words.Section.Title.viewportOverride, Words.Description.virtualWidth) {
            ValueSlider(title: Words.Title.virtualWidth, value: $0, range: 0...9999, unit: "px")
        }
        CommentsSection(editor: editor, order: setting.commentsSortOrder, timing: setting.commentVotesShowTiming)
        single(\.tagsSortOrder, Words.Section.Title.galleryTags) {
            OptionPicker(title: Words.Title.tagsSortOrder, selection: $0, name: \.localizedName)
        }
        single(\.galleryPageNumbering, Words.Section.Title.galleryPageThumbnailLabeling) {
            OptionPicker(title: Words.Title.showLabelBelowGalleryThumbnails, selection: $0, name: \.localizedName)
        }
        MultiPageViewerSection(
            editor: editor, isOn: setting.useMultiplePageViewer,
            style: setting.multiplePageViewerStyle, showsPane: setting.multiplePageViewerShowThumbnailPane
        )
    }

    private func single<Value: Equatable>(
        _ keyPath: WritableKeyPath<EhSetting, Value>, _ title: String, _ description: String? = nil,
        @ViewBuilder control: @escaping (Binding<Value>) -> some View
    ) -> some View {
        SingleSettingSection(
            editor: editor, keyPath: keyPath, value: setting[keyPath: keyPath], title: title, description: description,
            control: control
        )
    }
}
