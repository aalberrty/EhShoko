import EhCore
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
        NavigationStack {
            Form {
                FiltersRangeSection(model: model)
                FiltersCategorySection(model: model)
                FiltersNarrowingSection(model: model, focusedBound: $focusedBound)
            }
            .scrollDismissesKeyboard(.interactively)
            .lookFormStyle(sectionSpacing: .compact)
            .navigationTitle(L10n.Localizable.FiltersView.Title.filters)
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    FiltersResetButton(model: model)
                }
                ToolbarItem(placement: .confirmationAction) {
                    SheetConfirmButton {
                        focusedBound = nil
                        dismiss()
                    }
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
    @State private var resets = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(L10n.Localizable.ConfirmationDialog.Button.reset) {
            model.presentResetConfirmation()
        }
        .disabled(model.filter == Filter())
        .confirmationDialog(
            L10n.Localizable.FiltersView.Confirmation.resetRange(model.range.localizedName),
            isPresented: $model.isResetConfirmationPresented, titleVisibility: .visible
        ) {
            Button(L10n.Localizable.ConfirmationDialog.Button.reset, role: .destructive) {
                resets += 1
                withAnimation(reduceMotion ? .none : .smooth(duration: 0.22)) { model.reset() }
            }
        }
        .sensoryFeedback(.impact(flexibility: .soft), trigger: resets)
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
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        } footer: {
            Text(L10n.Localizable.FiltersView.Section.Footer.separateFilters)
        }
    }
}

// MARK: - Categories

private struct FiltersCategorySection: View {
    let model: FiltersModel

    var body: some View {
        let categoriesShown = FilterSummary(model.filter).categoriesShown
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
    @State private var rejects = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let rows: [[EhModels.Category]] = stride(from: 0, to: FiltersModel.categories.count, by: 2)
        .map { Array(FiltersModel.categories[$0..<min($0 + 2, FiltersModel.categories.count)]) }

    var body: some View {
        Grid(horizontalSpacing: 8, verticalSpacing: 8) {
            ForEach(Self.rows.indices, id: \.self) { index in
                GridRow {
                    ForEach(Self.rows[index]) { category in
                        let isExcluded = model.isExcluded(category)
                        FiltersCategoryTile(category: category, isExcluded: isExcluded) {
                            handleToggle(of: category, isExcluded: isExcluded)
                        }
                        .equatable()
                    }
                }
            }
        }
        .sensoryFeedback(.impact(flexibility: .soft), trigger: toggles)
        .sensoryFeedback(.warning, trigger: rejects)
    }

    private func handleToggle(of category: EhModels.Category, isExcluded: Bool) {
        if !isExcluded, model.filter.categoryMask.nonzeroBitCount == FilterSummary.categoryCount - 1 {
            rejects += 1
            return
        }
        toggles += 1
        withAnimation(reduceMotion ? .none : .smooth(duration: 0.18)) {
            model.toggleExclusion(of: category)
        }
    }
}

private struct FiltersCategoryTile: View, Equatable {
    let category: EhModels.Category
    let isExcluded: Bool
    let toggle: () -> Void

    @Environment(\.look) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
        .buttonStyle(.cardPress)
        .animation(reduceMotion ? nil : .smooth(duration: 0.18), value: isExcluded)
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
    var focusedBound: FocusState<FiltersModel.Bound?>.Binding
    @Environment(\.look) private var look

    var body: some View {
        Section {
            Toggle(L10n.Localizable.FiltersView.Title.advancedSettings, isOn: $model.filter.advanced)
                .lookFormRow()
            Group {
                Toggle(L10n.Localizable.FiltersView.Title.setMinimumRating, isOn: $model.filter.minRatingActivated)
                    .lookFormRow()
                VStack(alignment: .leading, spacing: 2) {
                    LabeledContent(L10n.Localizable.FiltersView.Title.minimumRating) {
                        Text(L10n.Localizable.List.Filter.minRating(model.filter.minRating))
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(model.filter.minRatingActivated ? look.secondaryLabel : look.tertiaryLabel)
                    }
                    FiltersStarPicker(rating: $model.filter.minRating)
                        .frame(maxWidth: .infinity, alignment: .trailing)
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
                    FiltersAdvancedLabel(model: model)
                }
                .lookFormRow(.labelDimmedBySystem)
            }
            .disabled(!model.filter.advanced)
        } header: {
            Text(L10n.Localizable.FiltersView.Section.Title.narrowDown)
        }
    }
}

private struct FiltersStarPicker: View {
    @Binding var rating: Int

    @State private var taps = 0
    @Environment(\.look) private var look
    @Environment(\.isEnabled) private var isEnabled

    private static let choices = 2...5

    var body: some View {
        HStack(spacing: 0) {
            ForEach(1...5, id: \.self) { star in
                let isFloor = star < Self.choices.lowerBound
                Button {
                    taps += 1
                    rating = max(star, Self.choices.lowerBound)
                } label: {
                    Image(systemName: "star.fill")
                        .symbolRenderingMode(isFloor ? .hierarchical : .monochrome)
                        .foregroundStyle(starColor(star: star, isFloor: isFloor))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.borderless)
            }
        }
        .font(.title2)
        .opacity(isEnabled ? 1 : 0.4)
        .sensoryFeedback(.impact(flexibility: .soft), trigger: taps)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.Localizable.FiltersView.Title.minimumRating)
        .accessibilityValue(L10n.Localizable.Common.Value.stars("\(rating)"))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                rating = min(rating + 1, Self.choices.upperBound)
                taps += 1
            case .decrement:
                rating = max(rating - 1, Self.choices.lowerBound)
                taps += 1
            @unknown default:
                break
            }
        }
    }

    private func starColor(star: Int, isFloor: Bool) -> Color {
        if isFloor { return look.rating.opacity(0.55) }
        return star <= rating ? look.rating : look.fill
    }
}

private struct FiltersPagesRow: View {
    @Bindable var model: FiltersModel
    var focusedBound: FocusState<FiltersModel.Bound?>.Binding
    @State private var lower = ""
    @State private var upper = ""
    @Environment(FilterStore.self) private var filterStore: FilterStore?
    @Environment(\.look) private var look

    private var isInvalidRange: Bool {
        guard let low = Int(lower), let high = Int(upper) else { return false }
        return low > high
    }

    var body: some View {
        LabeledContent {
            HStack(spacing: 6) {
                FiltersBoundField(
                    text: $lower, isInvalid: isInvalidRange,
                    accessibilityLabel: L10n.Localizable.Gallery.Figure.pages
                )
                .focused(focusedBound, equals: .lower)
                .submitLabel(.next)
                Text(L10n.Localizable.FiltersView.Title.pagesSeparator)
                    .foregroundStyle(look.secondaryLabel)
                    .accessibilityHidden(true)
                FiltersBoundField(
                    text: $upper, isInvalid: isInvalidRange,
                    accessibilityLabel: "\(L10n.Localizable.Gallery.Figure.pages), \(L10n.Localizable.Reader.end)"
                )
                .focused(focusedBound, equals: .upper)
                .submitLabel(.done)
            }
        } label: {
            Text(L10n.Localizable.Gallery.Figure.pages)
        }
        .onAppear { syncFromModel() }
        .onDisappear { commit() }
        .onSubmit {
            commit()
            model.submitBound()
        }
        .onChange(of: focusedBound.wrappedValue) { old, new in
            if old != nil, old != new { commit() }
        }
        .onChange(of: model.range) { oldRange, _ in
            commit(to: oldRange)
            syncFromModel()
        }
        .onChange(of: model.filter.pageLowerBound) { _, new in
            if lower != new { lower = new }
        }
        .onChange(of: model.filter.pageUpperBound) { _, new in
            if upper != new { upper = new }
        }
        .sensoryFeedback(.warning, trigger: isInvalidRange) { _, invalid in invalid }
    }

    private func syncFromModel() {
        lower = model.filter.pageLowerBound
        upper = model.filter.pageUpperBound
    }

    private func commit() {
        let cleanLower = Self.sanitized(lower)
        let cleanUpper = Self.sanitized(upper)
        if lower != cleanLower { lower = cleanLower }
        if upper != cleanUpper { upper = cleanUpper }
        var next = model.filter
        guard next.pageLowerBound != cleanLower || next.pageUpperBound != cleanUpper else { return }
        next.pageLowerBound = cleanLower
        next.pageUpperBound = cleanUpper
        model.filter = next
    }

    private func commit(to range: FilterRange) {
        guard let filterStore else { return }
        let cleanLower = Self.sanitized(lower)
        let cleanUpper = Self.sanitized(upper)
        var next = filterStore[range]
        guard next.pageLowerBound != cleanLower || next.pageUpperBound != cleanUpper else { return }
        next.pageLowerBound = cleanLower
        next.pageUpperBound = cleanUpper
        filterStore[range] = next
    }

    private static func sanitized(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        return Int(trimmed).map(String.init) ?? ""
    }
}

private struct FiltersBoundField: View {
    @Binding var text: String
    let isInvalid: Bool
    let accessibilityLabel: String

    @Environment(\.look) private var look
    @Environment(\.isEnabled) private var isEnabled
    @ScaledMetric(relativeTo: .callout) private var width: CGFloat = 64
    @ScaledMetric(relativeTo: .callout) private var height: CGFloat = 34

    private static let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)

    var body: some View {
        TextField(text: $text) {
            Text(L10n.Localizable.FiltersView.Title.any)
        }
        .accessibilityLabel(accessibilityLabel)
        .font(.callout.weight(.semibold).monospacedDigit())
        .foregroundStyle(!isEnabled ? look.tertiaryLabel : isInvalid ? .red : look.label)
        .keyboardType(.numberPad)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .multilineTextAlignment(.center)
        .frame(width: width, height: height)
        .background(look.fill3, in: Self.shape)
        .overlay {
            if isEnabled, isInvalid {
                Self.shape.strokeBorder(.red, lineWidth: 1.5)
            }
        }
    }
}

private struct FiltersAdvancedLabel: View {
    let model: FiltersModel
    @Environment(\.look) private var look

    var body: some View {
        let changed = FilterSummary(model.filter).advancedOptionCount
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
