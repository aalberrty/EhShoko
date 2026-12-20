import EhFeatures
import EhModels
import SwiftUI

/// Edits the search filter of one `FilterRange`. Changes save immediately, so Done closes the sheet.
struct FiltersSheet: View {
    @State private var model: FiltersModel
    @FocusState private var focusedBound: FiltersModel.Bound?
    @Environment(\.dismiss) private var dismiss

    init(range: FilterRange) {
        _model = State(initialValue: FiltersModel(range: range))
    }

    var body: some View {
        let summary = FilterSummary(model.filter)
        NavigationStack {
            Form {
                FiltersRangeSection(model: model)
                FiltersCategorySection(model: model, categoriesShown: summary.categoriesShown)
                FiltersNarrowingSection(
                    model: model, advancedCount: summary.advancedOptionCount, focusedBound: $focusedBound
                )
            }
            .lookFormStyle(sectionSpacing: .compact)
            .navigationTitle(L10n.Localizable.FiltersView.Title.filters)
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    FiltersResetButton(model: model)
                }
                ToolbarItem(placement: .confirmationAction) {
                    SheetConfirmButton { dismiss() }
                }
            }
        }
        .onChange(of: model.focusedBound) { _, bound in
            if focusedBound != bound { focusedBound = bound }
        }
        .onChange(of: focusedBound) { _, bound in
            if model.focusedBound != bound { model.focusedBound = bound }
        }
    }
}

private struct FiltersResetButton: View {
    @Bindable var model: FiltersModel

    var body: some View {
        Button(L10n.Localizable.ConfirmationDialog.Button.reset) {
            model.presentResetConfirmation()
        }
        .confirmationDialog(
            L10n.Localizable.ConfirmationDialog.Title.reset,
            isPresented: $model.isResetConfirmationPresented, titleVisibility: .visible
        ) {
            Button(L10n.Localizable.ConfirmationDialog.Button.reset, role: .destructive) { model.reset() }
        }
    }
}

private struct FiltersRangeSection: View {
    @Bindable var model: FiltersModel

    private static let ranges: [FilterRange] = [.global, .watched, .search]

    var body: some View {
        Section {
            Picker(selection: $model.range) {
                ForEach(Self.ranges) { range in
                    Text(range.localizedName).tag(range)
                }
            } label: {
                EmptyView()
            }
            .pickerStyle(.segmented)
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets())
    }
}

// MARK: - Categories

private struct FiltersCategorySection: View {
    let model: FiltersModel
    let categoriesShown: Int

    var body: some View {
        Section {
            FiltersCategoryGrid(model: model)
        } header: {
            Text(L10n.Localizable.List.Filter.Summary.categories(categoriesShown, FilterSummary.categoryCount))
                .lookFormHeader()
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets())
    }
}

private struct FiltersCategoryGrid: View {
    let model: FiltersModel
    @State private var toggles = 0

    private static let rows: [[EhModels.Category]] = stride(from: 0, to: FiltersModel.categories.count, by: 2)
        .map { Array(FiltersModel.categories[$0..<min($0 + 2, FiltersModel.categories.count)]) }

    var body: some View {
        Grid(horizontalSpacing: 8, verticalSpacing: 8) {
            ForEach(Self.rows.indices, id: \.self) { index in
                GridRow {
                    ForEach(Self.rows[index]) { category in
                        FiltersCategoryTile(category: category, isExcluded: model.isExcluded(category)) {
                            toggles += 1
                            model.toggleExclusion(of: category)
                        }
                        .equatable()
                    }
                }
            }
        }
        .sensoryFeedback(.impact(flexibility: .soft), trigger: toggles)
    }
}

private struct FiltersCategoryTile: View, Equatable {
    let category: EhModels.Category
    let isExcluded: Bool
    let toggle: () -> Void

    @Environment(\.look) private var look
    @ScaledMetric(relativeTo: .subheadline) private var height: CGFloat = 40
    @ScaledMetric(relativeTo: .subheadline) private var markSize: CGFloat = 18

    private static let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.category == rhs.category && lhs.isExcluded == rhs.isExcluded
    }

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 9) {
                mark
                Text(category.localizedName)
                    .font(.subheadline.weight(.semibold))
                    .strikethrough(isExcluded, color: look.tertiaryLabel)
                    .foregroundStyle(isExcluded ? look.tertiaryLabel : look.label)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: height)
            .background(isExcluded ? look.fill3 : category.markColor.opacity(0.22), in: Self.shape)
            .contentShape(Self.shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isExcluded ? [] : .isSelected)
    }

    @ViewBuilder
    private var mark: some View {
        if isExcluded {
            Circle()
                .strokeBorder(look.tertiaryLabel, lineWidth: 1.5)
                .frame(width: markSize, height: markSize)
                .accessibilityHidden(true)
        } else {
            Circle()
                .fill(category.markColor)
                .frame(width: markSize, height: markSize)
                .overlay {
                    Image(systemName: "checkmark")
                        .font(.system(size: markSize * 0.5, weight: .bold))
                        .foregroundStyle(look.background)
                }
                .accessibilityHidden(true)
        }
    }
}

// MARK: - Narrowing & Advanced

private struct FiltersNarrowingSection: View {
    @Bindable var model: FiltersModel
    let advancedCount: Int
    var focusedBound: FocusState<FiltersModel.Bound?>.Binding

    var body: some View {
        Section {
            Toggle(L10n.Localizable.FiltersView.Title.advancedSettings, isOn: $model.filter.advanced)
                .lookFormRow()
            Group {
                Toggle(L10n.Localizable.FiltersView.Title.setMinimumRating, isOn: $model.filter.minRatingActivated)
                    .lookFormRow()
                LabeledContent(L10n.Localizable.FiltersView.Title.minimumRating) {
                    FiltersStarPicker(rating: $model.filter.minRating)
                }
                .lookFormRow()
                .disabled(!model.filter.minRatingActivated)
                Toggle(L10n.Localizable.FiltersView.Title.setPagesRange, isOn: $model.filter.pageRangeActivated)
                    .lookFormRow()
                    .disabled(model.isPageRangeToggleDisabled)
                FiltersPagesRow(model: model, focusedBound: focusedBound)
                    .lookFormRow()
                    .disabled(!model.filter.pageRangeActivated)
                NavigationLink {
                    FiltersAdvancedScreen(model: model)
                } label: {
                    FiltersAdvancedLabel(changed: advancedCount)
                }
                .lookFormRow(.labelDimmedBySystem)
            }
            .disabled(!model.filter.advanced)
        } header: {
            Text(L10n.Localizable.FiltersView.Section.Title.narrowDown)
        } footer: {
            Text(L10n.Localizable.FiltersView.Section.Footer.separateFilters)
        }
    }
}

private struct FiltersStarPicker: View {
    @Binding var rating: Int

    @Environment(\.look) private var look
    @Environment(\.isEnabled) private var isEnabled

    private static let choices = 2...5

    var body: some View {
        HStack(spacing: 4) {
            ForEach(1...5, id: \.self) { star in
                Button { rating = max(star, Self.choices.lowerBound) } label: {
                    Image(systemName: "star.fill")
                        .foregroundStyle(star <= rating ? look.rating : look.fill)
                }
                .buttonStyle(.borderless)
            }
        }
        .font(.title2)
        .opacity(isEnabled ? 1 : 0.4)
        .sensoryFeedback(.selection, trigger: rating)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.Localizable.FiltersView.Title.minimumRating)
        .accessibilityValue(L10n.Localizable.Common.Value.stars("\(rating)"))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: rating = min(rating + 1, Self.choices.upperBound)
            case .decrement: rating = max(rating - 1, Self.choices.lowerBound)
            @unknown default: break
            }
        }
    }
}

private struct FiltersPagesRow: View {
    @Bindable var model: FiltersModel
    var focusedBound: FocusState<FiltersModel.Bound?>.Binding
    @Environment(\.look) private var look

    var body: some View {
        LabeledContent {
            HStack(spacing: 6) {
                FiltersBoundField(
                    text: $model.filter.pageLowerBound,
                    accessibilityLabel: L10n.Localizable.Gallery.Figure.pages
                )
                .focused(focusedBound, equals: .lower)
                .submitLabel(.next)
                Text(L10n.Localizable.FiltersView.Title.pagesSeparator)
                    .foregroundStyle(look.secondaryLabel)
                    .accessibilityHidden(true)
                FiltersBoundField(
                    text: $model.filter.pageUpperBound,
                    accessibilityLabel: "\(L10n.Localizable.Gallery.Figure.pages), \(L10n.Localizable.Reader.end)"
                )
                .focused(focusedBound, equals: .upper)
                .submitLabel(.done)
            }
        } label: {
            Text(L10n.Localizable.Gallery.Figure.pages)
        }
        .onSubmit { model.submitBound() }
    }
}

private struct FiltersBoundField: View {
    @Binding var text: String
    let accessibilityLabel: String

    @Environment(\.look) private var look
    @Environment(\.isEnabled) private var isEnabled
    @ScaledMetric(relativeTo: .callout) private var width: CGFloat = 64
    @ScaledMetric(relativeTo: .callout) private var height: CGFloat = 34

    var body: some View {
        TextField(text: $text) {
            Text(L10n.Localizable.FiltersView.Title.any)
        }
        .accessibilityLabel(accessibilityLabel)
        .font(.callout.weight(.semibold).monospacedDigit())
        .foregroundStyle(isEnabled ? look.label : look.tertiaryLabel)
        .keyboardType(.numbersAndPunctuation)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .multilineTextAlignment(.center)
        .frame(width: width, height: height)
        .background(look.fill3, in: .rect(cornerRadius: 10, style: .continuous))
    }
}

private struct FiltersAdvancedLabel: View {
    let changed: Int
    @Environment(\.look) private var look

    var body: some View {
        LabeledContent {
            if changed > 0 {
                Text(L10n.Localizable.FiltersView.Title.optionsOn(changed))
                    .foregroundStyle(look.secondaryLabel)
            }
        } label: {
            Text(L10n.Localizable.FiltersView.Section.Title.advanced)
        }
    }
}

private struct FiltersAdvancedScreen: View {
    @Bindable var model: FiltersModel

    var body: some View {
        Form {
            Section {
                toggle(L10n.Localizable.FiltersView.Title.searchGalleryName, \.galleryName)
                toggle(L10n.Localizable.FiltersView.Title.searchGalleryTags, \.galleryTags)
                toggle(L10n.Localizable.FiltersView.Title.searchGalleryDescription, \.galleryDesc)
                toggle(L10n.Localizable.FiltersView.Title.searchTorrentFilenames, \.torrentFilenames)
                toggle(L10n.Localizable.FiltersView.Title.onlyShowGalleriesWithTorrents, \.onlyWithTorrents)
                toggle(L10n.Localizable.FiltersView.Title.searchLowPowerTags, \.lowPowerTags)
                toggle(L10n.Localizable.FiltersView.Title.searchDownvotedTags, \.downvotedTags)
                toggle(L10n.Localizable.FiltersView.Title.searchExpungedGalleries, \.expungedGalleries)
            }
            Section {
                toggle(L10n.Localizable.FiltersView.Title.disableLanguageFilter, \.disableLanguage)
                toggle(L10n.Localizable.FiltersView.Title.disableUploaderFilter, \.disableUploader)
                toggle(L10n.Localizable.FiltersView.Title.disableTagsFilter, \.disableTags)
            } header: {
                Text(L10n.Localizable.FiltersView.Section.Title.defaultFilter)
                    .lookFormHeader()
            }
        }
        .disabled(!model.filter.advanced)
        .lookFormStyle(sectionSpacing: .compact)
        .navigationTitle(L10n.Localizable.FiltersView.Section.Title.advanced)
        .toolbarTitleDisplayMode(.inline)
    }

    private func toggle(_ title: String, _ keyPath: WritableKeyPath<Filter, Bool>) -> some View {
        Toggle(title, isOn: $model.filter[dynamicMember: keyPath]).lookFormRow()
    }
}
