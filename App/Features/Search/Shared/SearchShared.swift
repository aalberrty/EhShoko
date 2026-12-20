import EhFeatures
import EhModels
import SwiftUI

// MARK: - Presentations & Overlays

extension GalleryCreditSearch {
    var systemImage: String {
        switch kind {
        case .circle: "person.2"
        case .artist: "paintbrush.pointed"
        }
    }
}

extension SearchScope {
    var localizedName: String {
        switch self {
        case .everywhere: L10n.Localizable.Search.Scope.everywhere
        case .favorites: L10n.Localizable.Search.Scope.favorites
        case .watched: L10n.Localizable.Search.Scope.watched
        }
    }

    var localizedPrompt: String {
        switch self {
        case .everywhere: L10n.Localizable.Shell.Search.prompt
        case .favorites: L10n.Localizable.Shell.Search.Prompt.favorites
        case .watched: L10n.Localizable.Shell.Search.Prompt.watched
        }
    }

    var systemImage: String {
        switch self {
        case .everywhere: "globe"
        case .favorites: "heart"
        case .watched: "eye"
        }
    }
}

nonisolated enum SearchSurfacePresentation: Sendable {
    case tab
    case overlay(close: @MainActor @Sendable () -> Void)

    var canClose: Bool {
        if case .overlay = self { true } else { false }
    }

    @MainActor
    func close() {
        if case .overlay(let close) = self { close() }
    }
}

extension EnvironmentValues {
    @Entry var searchSurfacePresentation = SearchSurfacePresentation.tab
}

struct SearchSurfaceOverlay: View {
    let scope: SearchScope
    let router: StackRouter
    let close: @MainActor @Sendable () -> Void

    var body: some View {
        NavigationStack {
            SearchSurface(scope: scope, keyword: Self.keyword(of: router.path.last))
        }
        .environment(router)
        .pushesGalleries(on: router)
        .environment(\.searchSurfacePresentation, .overlay(close: close))
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { close() }
    }

    static func keyword(of route: Route?) -> String? {
        switch route {
        case .typedSearch(let keyword), .search(let keyword), .listSearch(_, let keyword):
            keyword.isEmpty ? nil : keyword
        default:
            nil
        }
    }
}

struct SearchSurfaceCover: ViewModifier {
    @Binding var scope: SearchScope?
    let router: StackRouter

    func body(content: Content) -> some View {
        content
            .overlay {
                // Scope animation strictly to the overlay so toggling search never animates content underneath.
                ZStack {
                    if let scope {
                        SearchSurfaceOverlay(scope: scope, router: router) { self.scope = nil }
                            .transition(.opacity)
                    }
                }
                .animation(.smooth(duration: 0.3), value: scope)
            }
            .onChange(of: router.path) { scope = nil }
    }
}

struct SearchSurfaceSheets: ViewModifier {
    @Bindable var root: SearchRootModel
    let scope: SearchScope
    let controller: TagSearchFieldController

    func body(content: Content) -> some View {
        content
            .sheet(item: $root.sheet, onDismiss: searchPending) { sheet in
                switch sheet {
                case .filters: FiltersSheet(range: scope.filterRange ?? .search)
                case .quickSearch: QuickSearchSheet(onSelect: root.selectQuickSearchWord)
                }
            }
            .sensoryFeedback(.impact(weight: .light), trigger: root.sheet) { _, new in new != nil }
    }

    private func searchPending() {
        guard let keyword = root.takePendingSearch() else { return }
        controller.search(keyword)
    }
}

// MARK: - Suggestion Rows & Headings

struct SearchHeadingLine<Label: View, Link: View>: View {
    @ViewBuilder let label: Label
    @ViewBuilder let link: Link
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                styledLabel
                styledLink
            }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                styledLabel
                Spacer(minLength: 0)
                styledLink
            }
        }
    }

    private var styledLabel: some View {
        label.lineLimit(typeSize.isAccessibilitySize ? 2 : 1).accessibilityAddTraits(.isHeader)
    }

    private var styledLink: some View { link.buttonStyle(.borderless) }
}

struct SearchColumns<Lead: View, Main: View>: View {
    private let lead: Lead
    private let main: Main
    @ScaledMetric private var leadWidth: CGFloat
    @Environment(\.dynamicTypeSize) private var typeSize

    init(leadWidth: CGFloat, @ViewBuilder lead: () -> Lead, @ViewBuilder main: () -> Main) {
        _leadWidth = ScaledMetric(wrappedValue: leadWidth, relativeTo: .caption)
        self.lead = lead()
        self.main = main()
    }

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) {
                    lead
                    separated
                }
                .padding(.vertical, 6)
            } else {
                HStack(spacing: 12) {
                    lead.frame(width: leadWidth, alignment: .trailing)
                    separated
                }
            }
        }
        .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
    }

    private var separated: some View {
        main.alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }
}

nonisolated struct TagSuggestionRowContent: Identifiable, Equatable, Sendable {
    let item: SearchTagSuggestion
    let namespace: TagNamespace
    let tag: AttributedString
    let translation: AttributedString
    let matchesNamespace: Bool
    let accessibilityLabel: String

    var id: String { item.id }

    @MainActor
    init(_ item: SearchTagSuggestion) {
        let suggestion = item.suggestion
        self.item = item
        namespace = suggestion.tag.namespace
        tag = Self.bolding(suggestion.tag.key, at: suggestion.keyRange)
        translation = Self.bolding(item.displayValue, at: suggestion.valueRange)
        matchesNamespace = suggestion.matchesNamespace
        let display = item.displayValue == suggestion.tag.key ? "" : item.displayValue
        accessibilityLabel = [suggestion.tag.namespace.localizedName, suggestion.tag.key, display]
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }

    @MainActor
    static func rows(for suggestions: [SearchTagSuggestion]) -> [TagSuggestionRowContent] {
        suggestions.map(TagSuggestionRowContent.init)
    }

    private static func bolding(_ string: String, at range: Range<String.Index>?) -> AttributedString {
        let parts = TagSuggestion.segments(of: string, around: range)
        var match = AttributedString(parts.match)
        match.inlinePresentationIntent = .stronglyEmphasized
        return AttributedString(parts.before) + match + AttributedString(parts.after)
    }
}

/// Memoizes `[TagSuggestionRowContent]` off-body so typing never rebuilds `AttributedString`s
/// when the suggestion list has not changed.
@MainActor
final class TagSuggestionRowsCache {
    private var source: [SearchTagSuggestion] = []
    private var cached: [TagSuggestionRowContent] = []

    func rows(for suggestions: [SearchTagSuggestion]) -> [TagSuggestionRowContent] {
        if suggestions.isEmpty {
            if !source.isEmpty {
                source = []
                cached = []
            }
            return []
        }
        if suggestions.count == source.count,
           Self.sameStorage(source, suggestions) || source == suggestions {
            return cached
        }
        source = suggestions
        cached = TagSuggestionRowContent.rows(for: suggestions)
        return cached
    }

    private static func sameStorage(_ lhs: [SearchTagSuggestion], _ rhs: [SearchTagSuggestion]) -> Bool {
        lhs.withUnsafeBufferPointer(\.baseAddress) == rhs.withUnsafeBufferPointer(\.baseAddress)
    }
}

struct TagSuggestionRow: View, Equatable {
    let row: TagSuggestionRowContent
    let leadWidth: CGFloat

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.row == rhs.row && lhs.leadWidth == rhs.leadWidth
    }

    var body: some View {
        SearchColumns(leadWidth: leadWidth) {
            Text(verbatim: row.namespace.rawValue)
                .font(.caption.weight(.semibold))
                .foregroundStyle(row.namespace.markColor)
        } main: {
            TagSuggestionWords(row: row).equatable()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.accessibilityLabel)
    }
}

struct TagSuggestionWords: View, Equatable {
    let row: TagSuggestionRowContent
    @Environment(\.look) private var look

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.row == rhs.row }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(row.tag).foregroundStyle(look.label).layoutPriority(1)
            Spacer(minLength: 0)
            if !row.translation.characters.elementsEqual(row.tag.characters) {
                Text(row.translation).font(.subheadline).foregroundStyle(look.secondaryLabel)
            }
        }
    }
}

struct SearchTitlesButton: View {
    let model: SearchSurfaceModel
    @Environment(\.searchFieldController) private var field

    var body: some View {
        let text = model.text.trimmingCharacters(in: .whitespaces)
        if !text.isEmpty {
            Button { field.submit() } label: {
                Label(L10n.Localizable.Search.titlesFor(text), systemImage: "text.magnifyingglass")
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
            }
        }
    }
}

nonisolated enum SearchRowSeparator {
    case none, below, last
    static func row(isLast: Bool) -> Self { isLast ? .last : .below }
}

struct SearchRecentClearButton: View {
    let model: SearchSurfaceModel
    @State private var isConfirming = false
    @State private var clears = 0

    var body: some View {
        Button(L10n.Localizable.ConfirmationDialog.Button.clear) { isConfirming = true }
            .confirmationDialog(
                L10n.Localizable.ConfirmationDialog.Title.clear,
                isPresented: $isConfirming, titleVisibility: .visible
            ) {
                Button(L10n.Localizable.ConfirmationDialog.Button.clear, role: .destructive) {
                    clears += 1
                    Task { await model.clearRecentSearches() }
                }
            }
            .sensoryFeedback(.impact(flexibility: .soft), trigger: clears)
    }
}

nonisolated struct SearchHighlightedWord: Identifiable, Equatable, Sendable {
    let word: SearchKeyword
    let highlightedText: AttributedString?
    let highlightedName: AttributedString?

    var id: SearchKeyword { word }
    var keyword: String { word.keyword }
    var plainName: String? { word.title == word.keyword ? nil : word.title }

    init(saved word: SearchKeyword, typed: String) {
        self.word = word
        highlightedText = typed.isEmpty ? nil : Self.bolding(word.keyword, typed)
        highlightedName = typed.isEmpty || word.title == word.keyword ? nil : Self.bolding(word.title, typed)
    }

    init(recent keyword: String, typed: String) {
        word = SearchKeyword(keyword: keyword, title: keyword)
        highlightedText = typed.isEmpty ? nil : Self.bolding(keyword, typed)
        highlightedName = nil
    }

    private static func bolding(_ string: String, _ typed: String) -> AttributedString {
        var text = AttributedString(string)
        if let range = text.range(of: typed, options: [.caseInsensitive, .diacriticInsensitive]) {
            text[range].inlinePresentationIntent = .stronglyEmphasized
        }
        return text
    }
}

@MainActor
final class SearchWordGroupsCache {
    private var savedKey: (typed: String, source: [SearchKeyword]) = ("", [])
    private var savedRows: [SearchHighlightedWord] = []
    private var recentKey: (typed: String, limit: Int, source: [String]) = ("", 0, [])
    private var recentRows: [SearchHighlightedWord] = []

    func saved(from source: [SearchKeyword], typed: String) -> [SearchHighlightedWord] {
        guard typed != savedKey.typed || source != savedKey.source else { return savedRows }
        savedKey = (typed, source)
        let matched = typed.isEmpty ? source : source.filter {
            $0.keyword.localizedCaseInsensitiveContains(typed) || $0.title.localizedCaseInsensitiveContains(typed)
        }
        savedRows = matched.map { SearchHighlightedWord(saved: $0, typed: typed) }
        return savedRows
    }

    func recent(from source: [String], typed: String, limit: Int) -> [SearchHighlightedWord] {
        guard typed != recentKey.typed || limit != recentKey.limit || source != recentKey.source else {
            return recentRows
        }
        recentKey = (typed, limit, source)
        let matched = typed.isEmpty ? source : source.filter { $0.localizedCaseInsensitiveContains(typed) }
        recentRows = matched.prefix(limit).map { SearchHighlightedWord(recent: $0, typed: typed) }
        return recentRows
    }
}
