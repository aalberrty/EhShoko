import Dependencies
import EhCore
import EhFeatures
import EhModels
import SwiftUI

// MARK: - List More Menu

nonisolated struct ListMenuControls: Equatable, Sendable {
    var filterSummary: FilterSummary?
    var sort: ListMenuPicker?
    var period: ListMenuPicker?
    var page: ListMenuPage?
    var quickSearch = false
    var find = false
    var clear: Bool?
    var reload = false

    init(
        filterSummary: FilterSummary? = nil, sort: ListMenuPicker? = nil, period: ListMenuPicker? = nil,
        page: ListMenuPage? = nil, quickSearch: Bool = false, find: Bool = false, clear: Bool? = nil,
        reload: Bool = false
    ) {
        self.filterSummary = filterSummary
        self.sort = sort
        self.period = period
        self.page = page
        self.quickSearch = quickSearch
        self.find = find
        self.clear = clear
        self.reload = reload
    }
}

nonisolated struct ListMenuPicker: Equatable, Sendable {
    struct Option: Equatable, Sendable, Identifiable {
        let id: Int
        let title: String
    }

    var title: String
    var systemImage: String
    var options: [Option]
    var selection: Int?

    var selectedTitle: String? { options.first { $0.id == selection }?.title }
}

nonisolated struct ListMenuPage: Equatable, Sendable {
    var title: String
    var current: Int
    var maximum: Int
}

nonisolated enum ListMenuAction: Hashable, Sendable {
    case filters, sort(Int), period(Int), nextPage, previousPage, jumpToPage, quickSearch, find, clear, reload
}

struct ListMoreMenu<Form: View>: View {
    let controls: ListMenuControls
    let perform: (ListMenuAction) -> Void
    @ViewBuilder let form: Form

    var body: some View {
        Menu {
            ListMoreMenuContent(controls: controls, perform: perform, form: form)
        } label: {
            Label(L10n.Localizable.List.Action.more, systemImage: "ellipsis")
        }
    }
}

struct ListPageEntries: View {
    let page: ListMenuPage
    var isTitled = true
    let perform: (ListMenuAction) -> Void

    var body: some View {
        if isTitled {
            Section(L10n.Localizable.List.Page.menu(page.title, page.current, page.maximum)) { entries }
        } else {
            entries
        }
    }

    @ViewBuilder
    private var entries: some View {
        Button(L10n.Localizable.List.Page.next, systemImage: "chevron.forward") { perform(.nextPage) }
            .disabled(page.current >= page.maximum)
        Button(L10n.Localizable.List.Page.previous, systemImage: "chevron.backward") { perform(.previousPage) }
            .disabled(page.current <= 1)
        Button(L10n.Localizable.List.Page.jump, systemImage: "arrowshape.bounce.forward") { perform(.jumpToPage) }
            .disabled(page.maximum <= 1)
    }
}

struct ListMoreMenuContent<Form: View>: View {
    let controls: ListMenuControls
    let perform: (ListMenuAction) -> Void
    let form: Form

    var body: some View {
        Section {
            if let summary = controls.filterSummary {
                Button { perform(.filters) } label: {
                    Text(L10n.Localizable.ToolbarItem.Button.filters)
                    if !summary.isDefault { Text(summary.shortText) }
                    Image(
                        systemName: summary.isDefault
                            ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill"
                    )
                }
            }
            if let sort = controls.sort { picker(sort) { perform(.sort($0)) } }
            if let period = controls.period { picker(period) { perform(.period($0)) } }
        }
        if let page = controls.page {
            ListPageEntries(page: page, perform: perform)
        }
        if Form.self != EmptyView.self {
            Section { form }
        }
        Section {
            if controls.quickSearch {
                Button(L10n.Localizable.ToolbarItem.Button.quickSearch, systemImage: "magnifyingglass") {
                    perform(.quickSearch)
                }
            }
            if controls.find {
                Button(L10n.Localizable.List.find, systemImage: "text.magnifyingglass") { perform(.find) }
            }
            if controls.reload {
                Button(L10n.Localizable.ReadingView.ContextMenu.Button.reload, systemImage: "arrow.clockwise") {
                    perform(.reload)
                }
            }
        }
        if let canClear = controls.clear {
            Section {
                Button(L10n.Localizable.ConfirmationDialog.Button.clear, systemImage: "trash", role: .destructive) {
                    perform(.clear)
                }
                .disabled(!canClear)
            }
        }
    }

    private func picker(_ picker: ListMenuPicker, choose: @escaping (Int) -> Void) -> some View {
        Menu {
            ListPickerToggles(picker: picker, choose: choose)
        } label: {
            Text(picker.title)
            if let selected = picker.selectedTitle { Text(selected) }
            Image(systemName: picker.systemImage)
        }
    }
}

extension ListMoreMenuContent where Form == EmptyView {
    init(controls: ListMenuControls, perform: @escaping (ListMenuAction) -> Void) {
        self.init(controls: controls, perform: perform, form: EmptyView())
    }
}

extension FilterSummary {
    var shortText: String {
        guard !isDefault else { return L10n.Localizable.FiltersView.Title.filters }
        return summaryParts(categories: L10n.Localizable.List.Filter.summary(categoriesShown, Self.categoryCount))
    }

    var longText: String {
        let categories = L10n.Localizable.List.Filter.Summary.categories(categoriesShown, Self.categoryCount)
        guard !isDefault else { return categories }
        return summaryParts(categories: categories)
    }

    private func summaryParts(categories: String) -> String {
        var parts: [String] = []
        if categoriesShown < Self.categoryCount { parts.append(categories) }
        if let minimumRating { parts.append(L10n.Localizable.List.Filter.minRating(minimumRating)) }
        switch (minimumPages, maximumPages) {
        case let (lower?, upper?): parts.append(L10n.Localizable.List.Filter.Pages.range(lower, upper))
        case let (lower?, nil): parts.append(L10n.Localizable.List.Filter.Pages.atLeast(lower))
        case let (nil, upper?): parts.append(L10n.Localizable.List.Filter.Pages.range(1, upper))
        case (nil, nil): break
        }
        if advancedOptionCount > 0 {
            parts.append(L10n.Localizable.FiltersView.Title.optionsOn(advancedOptionCount))
        }
        return parts.isEmpty ? categories : parts.joined(separator: " · ")
    }
}

// MARK: - Folder Menu & Find Bar

struct ListFolderMenu: View {
    let current: Int

    @Environment(UserStore.self) private var userStore: UserStore?
    @Environment(StackRouter.self) private var stack: StackRouter?

    var body: some View {
        ForEach(FavoritesModel.categories, id: \.self) { folder in
            Toggle(isOn: Binding(get: { folder == current }, set: { _ in choose(folder) })) {
                Text(userStore?.favoriteFolderName(folder) ?? "")
                if let count = folder == -1 ? userStore?.favoriteTotalCount : userStore?.favoriteFolderCounts[folder] {
                    Text(count.formatted())
                }
            }
        }
    }

    private func choose(_ folder: Int) {
        guard folder != current, let stack, case .favoritesFolder(let route)? = stack.path.last else { return }
        _ = route.library?.list(for: folder)
        stack.path[stack.path.count - 1] = .favoritesFolder(folder, library: route.library)
    }
}

extension ListDesignInput {
    func ownFolder(hasHeader: Bool) -> Int? {
        guard !hasHeader, context.showsTitle, case .folder(let folder) = context.kind else { return nil }
        return folder
    }
}

extension View {
    @ViewBuilder
    func listFolderTitleMenu(_ folder: Int?) -> some View {
        if let folder { toolbarTitleMenu { ListFolderMenu(current: folder) } } else { self }
    }

    func listFindBar(_ input: ListDesignInput) -> some View {
        topBar(isPresented: input.controls.isFinding, spacing: 0) {
            ListFindBar(
                text: Binding(get: { input.feed.findText }, set: { input.feed.findText = $0 }),
                matchCount: input.feed.entries.count
            ) {
                input.perform(.find)
            }
        }
    }

    /// Context menu attached directly to scrolling rows without any `@Environment` wrapper per cell.
    func galleryContextMenu(
        _ entry: GalleryEntry, actions: GalleryActionsModel, offersMove: Bool = false
    ) -> some View {
        contextMenu {
            GalleryContextMenu(entry: entry, actions: actions, offersMove: offersMove)
        } preview: {
            GalleryMenuPreview(entry: entry)
        }
    }

    func galleryActionsFeedback(_ actions: GalleryActionsModel) -> some View {
        modifier(GalleryActionsFeedback(actions: actions))
    }
}

private struct ListFindBar: View {
    @Binding var text: String
    let matchCount: Int
    let close: () -> Void

    @FocusState private var isFocused: Bool
    @State private var isShown = false
    @State private var taps = 0
    @Environment(\.look) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let height: CGFloat = 40

    var body: some View {
        GlassGroup(spacing: Tokens.Spacing.small) {
            HStack(spacing: Tokens.Spacing.small) {
                field
                Button {
                    taps += 1
                    close()
                } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.medium))
                        .foregroundStyle(look.label)
                        .frame(width: Self.height, height: Self.height)
                        .contentShape(.circle)
                }
                .buttonStyle(.glassPress)
                .glassSurface(in: .circle, isInteractive: true)
                .accessibilityLabel(L10n.Localizable.Common.close)
            }
        }
        .padding(.horizontal, Tokens.Spacing.large)
        .padding(.vertical, Tokens.Spacing.small)
        .opacity(isShown ? 1 : 0)
        .scaleEffect(isShown || reduceMotion ? 1 : 0.96, anchor: .top)
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
        .onAppear {
            isFocused = true
            withAnimation(reduceMotion ? .none : .smooth(duration: 0.25)) { isShown = true }
        }
    }

    private var field: some View {
        HStack(spacing: Tokens.Spacing.small) {
            Image(systemName: "magnifyingglass").foregroundStyle(look.secondaryLabel)
            TextField(text: $text, prompt: Text(L10n.Localizable.Searchable.Prompt.filter)) {
                Text(L10n.Localizable.List.find)
            }
            .focused($isFocused)
            .submitLabel(.search)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .onSubmit { isFocused = false }
            if !text.isEmpty {
                Text(verbatim: "\(matchCount)")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(matchCount == 0 ? look.tertiaryLabel : look.secondaryLabel)
                    .contentTransition(.numericText())
                    .accessibilityLabel(
                        matchCount == 1
                            ? L10n.Localizable.List.gallery(matchCount)
                            : L10n.Localizable.List.galleries(matchCount)
                    )
                Button {
                    taps += 1
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(look.tertiaryLabel)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.Localizable.ConfirmationDialog.Button.clear)
            }
        }
        .padding(.horizontal, Tokens.Spacing.medium)
        .frame(height: Self.height)
        .glassSurface(in: .capsule, isInteractive: true)
    }
}

// MARK: - Context Menu, Preview & Feedback

struct GalleryContextMenu: View {
    let entry: GalleryEntry
    let actions: GalleryActionsModel
    let offersMove: Bool

    @Environment(StackRouter.self) private var stack
    @Environment(UserStore.self) private var userStore

    var body: some View {
        let folder = actions.favoriteFolder(of: entry)
        let gallery = entry.gallery
        Section {
            Button(L10n.Localizable.List.Action.read, systemImage: "book") { actions.read(gallery) }
            if actions.isLoggedIn { favoriteEntries(folder: folder) }
        }
        let searches = GalleryCreditSearch.targets(for: entry)
        if !searches.isEmpty {
            Section {
                ForEach(searches) { target in
                    Button(L10n.Localizable.List.Action.searchArtist(target.name), systemImage: target.systemImage) {
                        stack.push(.search(keyword: target.keyword))
                    }
                }
            }
        }
        if let url = gallery.galleryURL {
            Section {
                ShareLink(item: url) {
                    Label(L10n.Localizable.DetailView.ToolbarItem.Button.share, systemImage: "square.and.arrow.up")
                }
            }
        }
    }

    @ViewBuilder
    private func favoriteEntries(folder: Int?) -> some View {
        let gallery = entry.gallery
        if let folder {
            if offersMove {
                Menu {
                    ForEach(Array(FavoriteReport.folders), id: \.self) { index in
                        let isSelected = Binding(
                            get: { index == folder },
                            set: { _ in actions.move(gallery, to: index) }
                        )
                        Toggle(isOn: isSelected) {
                            Text(userStore.favoriteFolderName(index))
                        }
                        .disabled(index == folder)
                    }
                } label: {
                    Label(L10n.Localizable.List.Action.move, systemImage: "folder")
                }
            }
            Button(L10n.Localizable.List.Action.unfavorite, systemImage: "heart.slash", role: .destructive) {
                actions.unfavorite(gallery)
            }
        } else {
            Button(L10n.Localizable.List.Action.favorite, systemImage: "heart") { actions.favorite(gallery) }
        }
    }
}

/// Hosted only when the long-press preview opens; reads optional environment or `@Dependency`
/// directly so scrolling cells carry zero environment subscriptions.
private struct GalleryMenuPreview: View {
    let entry: GalleryEntry

    @Environment(\.look) private var look
    @Environment(SettingsStore.self) private var envSettings: SettingsStore?
    @Environment(TagTranslationService.self) private var envTranslations: TagTranslationService?
    @Dependency(\.settings) private var defaultSettings
    @Dependency(\.tagTranslationService) private var defaultTranslations

    private static let coverSize = CGSize(width: 104, height: 149)

    var body: some View {
        let settings = envSettings ?? defaultSettings
        let translations = settings.translatesTags ? (envTranslations ?? defaultTranslations) : nil
        VStack(alignment: .leading, spacing: Tokens.Spacing.medium) {
            HStack(alignment: .top, spacing: Tokens.Spacing.medium) {
                CoverImage(url: entry.gallery.coverURL, size: Self.coverSize)
                VStack(alignment: .leading, spacing: Tokens.Spacing.xSmall) {
                    CategoryMark(entry.gallery.category, style: .capsule)
                    Text(entry.gallery.title)
                        .font(.headline)
                        .fontDesign(look.titleDesign)
                        .foregroundStyle(look.label)
                        .fixedSize(horizontal: false, vertical: true)
                    if let credit = entry.title.credit {
                        Text(credit).font(.subheadline).foregroundStyle(look.secondaryLabel)
                    }
                }
            }
            ForEach(entry.gallery.tags.prefix(6)) { tag in
                TagText(
                    namespace: tag.namespace?.localizedName ?? tag.rawNamespace,
                    color: tag.namespace?.markColor ?? look.secondaryLabel,
                    tags: tag.contents.map { content in
                        let translation = translations?.display(forKey: content.id)
                        return TagText.Tag(
                            content.chipText(translation: translation, showsImages: false), isWeak: content.isWeak
                        )
                    }
                )
            }
        }
        .padding(Tokens.Spacing.large)
        .frame(width: 340, alignment: .leading)
        .background(look.background)
    }
}

private struct GalleryActionsFeedback: ViewModifier {
    let actions: GalleryActionsModel
    @Environment(UserStore.self) private var userStore
    @State private var hud: HUDConfiguration?
    @State private var lastReportID: Int?

    func body(content: Content) -> some View {
        content
            .hud($hud)
            .onAppear { lastReportID = actions.favoriteReport?.id }
            .onChange(of: actions.feedback) { _, feedback in
                guard let feedback else { return }
                if feedback.isSuccess {
                    if let report = actions.favoriteReport, report.id != lastReportID {
                        lastReportID = report.id
                        let folder = userStore.favoriteFolderName(report.folder)
                        switch report.kind {
                        case .moved:
                            hud = .symbol("folder.fill", title: L10n.Localizable.List.Favorited.Moved.hud(folder))
                        case .quick, .chosen:
                            hud = .symbol("heart.fill", title: L10n.Localizable.List.Favorited.hud(folder))
                        }
                        FavoriteTip.record(report)
                    } else {
                        hud = .symbol("heart.slash", title: L10n.Localizable.List.Favorited.Removed.hud)
                    }
                } else {
                    hud = HUDConfiguration(kind: .error, title: L10n.Localizable.List.Favorited.Failed.hud)
                }
            }
            .sensoryFeedback(trigger: actions.feedback) { _, feedback in
                feedback?.isSuccess == true ? .success : nil
            }
    }
}
