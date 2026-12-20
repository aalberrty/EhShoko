import EhFeatures
import EhModels
import SwiftUI

/// Ledger's search surface: title, copied-link card, filtered saved/recent/tag groups, and
/// keyboard-accessory namespace keys.
struct LedgerSearchView: View {
    let model: SearchSurfaceModel

    @State private var notice: HUDConfiguration?
    @Environment(\.look) private var look
    @Environment(\.searchFieldController) private var field
    @Environment(\.searchSurfacePresentation) private var presentation

    var body: some View {
        LedgerSearchList(model: model) {
            notice = HUDConfiguration(kind: .error, title: L10n.Localizable.Hud.Error.noLink)
        }
        .background(look.background)
        .toolbar {
            if presentation.canClose {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.Localizable.Common.cancel) { field.close() }
                }
            }
        }
        .searchSurfaceDrawsClose()
        .searchFieldBar {
            SearchFieldCapsule {
                SearchScopeMenu(model: model)
            } field: {
                TagSearchField(model: model, prompt: model.scope.localizedPrompt, tokenStyle: .tint) {
                    LedgerSearchKeys(model: model)
                }
            }
            SearchFiltersButton(model: model)
        }
        .hud($notice)
    }
}

// MARK: - List, Copied Link & Headings

private struct LedgerSearchList: View {
    let model: SearchSurfaceModel
    let onInvalidLink: () -> Void

    var body: some View {
        List {
            LedgerTitle(L10n.Localizable.SearchView.Title.search, size: 30)
                .frame(maxWidth: .infinity, alignment: .leading)
                .ledgerSearchRow(insets: EdgeInsets(top: 0, leading: 20, bottom: 2, trailing: 20))
            LedgerCopiedLinkCard(model: model, onInvalidLink: onInvalidLink)
            if model.isTyping {
                SearchTitlesButton(model: model)
                    .labelStyle(LedgerSearchTitlesLabelStyle())
                    .ledgerSearchRow(separator: .below)
            }
            LedgerTagSuggestions(model: model)
            LedgerSearchTypedGroups(model: model)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .ledgerBarTitle(L10n.Localizable.SearchView.Title.search, titleHeight: 36)
    }
}

private struct LedgerSearchTitlesLabelStyle: LabelStyle {
    @Environment(\.look) private var look

    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            configuration.icon.font(.subheadline).foregroundStyle(look.secondaryLabel)
            configuration.title.foregroundStyle(look.label)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(.rect)
    }
}

private struct LedgerCopiedLinkCard: View {
    let model: SearchSurfaceModel
    let onInvalidLink: () -> Void
    @Environment(\.searchFieldController) private var field

    var body: some View {
        if model.hasLinkOffer {
            Button { field.openCopiedLink(onFailure: onInvalidLink) } label: { LedgerCopiedLinkLabel() }
                .buttonStyle(.cardPress)
                .ledgerSearchRow(insets: EdgeInsets(top: 4, leading: 16, bottom: 6, trailing: 16))
        }
    }
}

private struct LedgerCopiedLinkLabel: View {
    @Environment(\.look) private var look
    @Environment(\.onTint) private var onTint
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        HStack(spacing: 12) {
            Image(systemName: "link").font(.title3).foregroundStyle(.tint).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(L10n.Localizable.Search.Link.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(look.label)
                Text(L10n.Localizable.Search.Link.body).font(.caption).foregroundStyle(look.secondaryLabel)
            }
            .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
            Spacer(minLength: 0)
            if !typeSize.isAccessibilitySize {
                Text(L10n.Localizable.Search.Link.open)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(onTint)
                    .padding(.horizontal, 15)
                    .frame(minHeight: 34)
                    .background(.tint, in: .capsule)
                    .accessibilityHidden(true)
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        .background(look.raised, in: shape)
        .overlay { shape.strokeBorder(look.separator, lineWidth: 0.5) }
        .contentShape(shape)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.Localizable.Search.Link.title)
        .accessibilityValue(L10n.Localizable.Search.Link.body)
        .accessibilityAddTraits(.isButton)
    }
}

private struct LedgerSearchHeading<Trailing: View>: View {
    let title: String
    @ViewBuilder var link: Trailing

    var body: some View {
        SearchHeadingLine {
            Text(title).ledgerSmallCaps()
        } link: {
            link.font(.subheadline.weight(.medium))
        }
        .padding(.bottom, 3)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .bottomLeading)
        .ledgerSearchRow()
    }
}

private extension LedgerSearchHeading where Trailing == EmptyView {
    init(title: String) { self.init(title: title) { EmptyView() } }
}

private extension View {
    func ledgerSearchRow(
        insets: EdgeInsets = EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20),
        separator: SearchRowSeparator = .none
    ) -> some View {
        modifier(LedgerSearchRow(insets: insets, separator: separator))
    }
}

private struct LedgerSearchRow: ViewModifier {
    let insets: EdgeInsets
    let separator: SearchRowSeparator
    @Environment(\.look) private var look

    func body(content: Content) -> some View {
        content.searchListRow(insets: insets, separator: separator).listRowSeparatorTint(look.separator)
    }
}

// MARK: - Groups & Rows

private struct LedgerTagSuggestions: View {
    let model: SearchSurfaceModel
    @State private var rowsCache = TagSuggestionRowsCache()
    @State private var accepts = 0
    @Environment(\.searchFieldController) private var field

    var body: some View {
        let rows = rowsCache.rows(for: model.suggestions.suggestions)
        if !rows.isEmpty {
            LedgerSearchHeading(title: L10n.Localizable.Search.Group.tags)
                .sensoryFeedback(.impact(weight: .light), trigger: accepts)
            ForEach(rows) { row in
                Button {
                    accepts += 1
                    field.accept(row.item)
                } label: {
                    LedgerTagSuggestionRow(row: row).equatable()
                }
                .ledgerSearchRow(separator: .row(isLast: row.id == rows.last?.id))
            }
        }
    }
}

private struct LedgerSearchTypedGroups: View {
    let model: SearchSurfaceModel
    @State private var cache = SearchWordGroupsCache()
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let typed = model.text.trimmingCharacters(in: .whitespaces)
        let saved = cache.saved(from: model.root.quickSearchKeywords, typed: typed)
        let limit = sizeClass == .regular ? 20 : 10
        let recent = cache.recent(from: model.root.historyKeywords, typed: typed, limit: limit)
        LedgerSavedSearches(model: model, words: saved, isTyping: !typed.isEmpty)
        LedgerRecentSearches(model: model, words: recent)
        if typed.isEmpty {
            let seen = model.root.recentGalleries
            LedgerRecentlySeen(galleries: seen)
            if saved.isEmpty, recent.isEmpty, seen.isEmpty {
                SearchHint().ledgerSearchRow()
            }
        }
    }
}

private struct LedgerSavedSearches: View {
    let model: SearchSurfaceModel
    let words: [SearchHighlightedWord]
    let isTyping: Bool
    @Environment(\.searchFieldController) private var field

    var body: some View {
        if !words.isEmpty || !isTyping {
            LedgerSearchHeading(title: L10n.Localizable.Search.Group.saved) {
                if model.root.quickSearchKeywords.isEmpty {
                    Button(L10n.Localizable.Common.add, action: model.root.showQuickSearch)
                } else {
                    EditLink(action: model.root.showQuickSearch)
                }
            }
        }
        ForEach(words) { word in
            Button { field.search(word.keyword) } label: {
                LedgerSearchWordRow(word: word, kind: .saved).equatable()
            }
            .ledgerSearchRow(separator: .row(isLast: word.id == words.last?.id))
        }
    }
}

private struct LedgerRecentSearches: View {
    let model: SearchSurfaceModel
    let words: [SearchHighlightedWord]
    @Environment(\.searchFieldController) private var field

    var body: some View {
        if !words.isEmpty {
            LedgerSearchHeading(title: L10n.Localizable.Search.Group.recent) {
                SearchRecentClearButton(model: model)
            }
            ForEach(words) { word in
                Button { field.search(word.keyword) } label: {
                    LedgerSearchWordRow(word: word, kind: .recent).equatable()
                }
                .ledgerSearchRow(separator: .row(isLast: word.id == words.last?.id))
            }
            .onDelete { offsets in
                let removed = offsets.map { words[$0].keyword }
                Task { for keyword in removed { await model.removeRecentSearch(keyword) } }
            }
        }
    }
}

private struct LedgerRecentlySeen: View {
    let galleries: [Gallery]
    @Environment(\.openGallery) private var openGallery

    var body: some View {
        if !galleries.isEmpty {
            LedgerSearchHeading(title: L10n.Localizable.SearchView.Section.Title.recentlySeen)
            ForEach(galleries) { gallery in
                Button { openGallery(gallery, from: .recentlySeen) } label: {
                    LedgerSeenGalleryRow(gallery: gallery)
                }
                .ledgerSearchRow(separator: .row(isLast: gallery.id == galleries.last?.id))
            }
        }
    }
}

private struct LedgerTagSuggestionRow: View, Equatable {
    let row: TagSuggestionRowContent
    @ScaledMetric(relativeTo: .caption2) private var column: CGFloat = 74
    @Environment(\.dynamicTypeSize) private var typeSize

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.row == rhs.row }

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) {
                    namespace
                    TagSuggestionWords(row: row).equatable()
                }
                .padding(.vertical, 6)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    namespace.frame(width: column, alignment: .leading)
                    TagSuggestionWords(row: row).equatable()
                }
            }
        }
        .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.accessibilityLabel)
    }

    private var namespace: some View {
        Text(verbatim: row.namespace.rawValue)
            .ledgerSmallCaps(row.namespace.markColor)
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }
}

private struct LedgerSearchWordRow: View, Equatable {
    enum Kind: Equatable { case saved, recent }

    let word: SearchHighlightedWord
    let kind: Kind
    @Environment(\.look) private var look
    @Environment(\.dynamicTypeSize) private var typeSize

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.word == rhs.word && lhs.kind == rhs.kind
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: kind == .saved ? "bookmark" : "clock.arrow.circlepath")
                .font(.subheadline)
                .foregroundStyle(look.secondaryLabel)
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                .accessibilityHidden(true)
            words.foregroundStyle(look.label).truncationMode(.middle)
            if let highlighted = word.highlightedName {
                Spacer(minLength: 8)
                Text(highlighted).font(.subheadline).foregroundStyle(look.secondaryLabel).layoutPriority(1)
            } else if let plain = word.plainName {
                Spacer(minLength: 8)
                Text(verbatim: plain).font(.subheadline).foregroundStyle(look.secondaryLabel).layoutPriority(1)
            }
        }
        .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var words: some View {
        let textView = word.highlightedText.map { Text($0) } ?? Text(verbatim: word.keyword)
        switch kind {
        case .saved: textView.font(.subheadline).lookSyntaxDesign()
        case .recent: textView
        }
    }
}

private struct LedgerSeenGalleryRow: View {
    let gallery: Gallery
    @Environment(\.look) private var look

    var body: some View {
        let category = gallery.category.localizedName
        let title = gallery.trimmedTitle
        HStack(spacing: 12) {
            CoverImage(url: gallery.coverURL, size: CGSize(width: 34, height: 49), cornerRadius: 5)
                .galleryZoomSource(gallery.gid, from: .recentlySeen)
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            VStack(alignment: .leading, spacing: 2) {
                Text(category).ledgerSmallCaps(gallery.category.markColor).lineLimit(1)
                Text(title).font(.subheadline.weight(.semibold)).lookTitleDesign()
                    .foregroundStyle(look.label).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(category)
    }
}

// MARK: - Keyboard Accessory Keys

private struct LedgerSearchKeys: View {
    let model: SearchSurfaceModel
    @Environment(\.searchFieldController) private var field

    var body: some View {
        ScrollView(.horizontal) {
            GlassGroup(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(LedgerSearchKey.allCases, id: \.self) { key in
                        LedgerSearchKeyButton(key: key) { field.insert(key.text) }
                            .disabled(key == .exact && model.isEmpty)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
        .scrollIndicators(.hidden)
        .frame(maxHeight: .infinity)
    }
}

private nonisolated enum LedgerSearchKey: CaseIterable, Hashable {
    case artist, female, male, parody, group, character, exclude, exact

    var text: String {
        if let namespace { namespace.rawValue + ":" } else if self == .exclude { "-" } else { "$" }
    }

    var namespace: TagNamespace? {
        switch self {
        case .artist: .artist
        case .female: .female
        case .male: .male
        case .parody: .parody
        case .group: .group
        case .character: .character
        case .exclude, .exact: nil
        }
    }

    @MainActor var spokenName: String {
        switch self {
        case .exclude: L10n.Localizable.Search.Key.exclude
        case .exact: L10n.Localizable.Search.Key.exact
        default: L10n.Localizable.Search.Key.insert(text)
        }
    }
}

private struct LedgerSearchKeyButton: View {
    let key: LedgerSearchKey
    let action: () -> Void
    @Environment(\.look) private var look
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Text(verbatim: key.text)
                .font(.subheadline)
                .lookSyntaxDesign()
                .foregroundStyle(isEnabled ? look.label : look.tertiaryLabel)
                .padding(.horizontal, 14)
                .frame(minWidth: 44, minHeight: 36)
                .contentShape(.capsule)
        }
        .buttonStyle(.glassPress)
        .glassSurface(in: .capsule, isInteractive: true)
        .opacity(isEnabled ? 1 : 0.6)
        .accessibilityLabel(key.spokenName)
    }
}
