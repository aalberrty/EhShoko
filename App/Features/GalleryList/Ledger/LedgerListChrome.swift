import EhCore
import EhFeatures
import EhModels
import SwiftUI

// MARK: - Chrome & Principal Title

struct LedgerListChrome: ViewModifier {
    let input: ListDesignInput
    let ownFolder: Int?
    @Binding var showsCovers: Bool

    @Environment(\.look) private var look
    @Environment(\.lookTint) private var tint
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let coversTitle = showsCovers ? L10n.Localizable.List.Covers.hide : L10n.Localizable.List.Covers.show
        let coversSymbol = showsCovers ? "eye.slash" : "eye"
        content
            .modifier(LedgerListTitleItems(input: input, ownFolder: ownFolder, isShown: input.context.drawsHeadingLine))
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button(action: toggleCovers) {
                        Label(coversTitle, systemImage: coversSymbol)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .tint(showsCovers ? look.label : tint)
                    ListMoreMenu(controls: input.controls.menu, perform: input.perform) {
                        Button(coversTitle, systemImage: coversSymbol, action: toggleCovers)
                    }
                    .tint(look.label)
                }
            }
            .sensoryFeedback(.selection, trigger: showsCovers)
            .listFindBar(input)
    }

    private func toggleCovers() {
        withAnimation(reduceMotion ? .none : .smooth(duration: 0.22)) {
            showsCovers.toggle()
        }
    }
}

private struct LedgerListTitleItems: ViewModifier {
    let input: ListDesignInput
    let ownFolder: Int?
    let isShown: Bool

    @Environment(\.chrome) private var chrome
    @Environment(UserStore.self) private var userStore

    func body(content: Content) -> some View {
        if isShown {
            content
                .navigationTitle(input.context.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        LedgerListTitle(
                            title: input.context.title, controls: input.controls, subtitle: subtitle,
                            ownFolder: ownFolder, barHoldsPrimaryControl: chrome.barHoldsPrimaryControl,
                            perform: input.perform
                        )
                    }
                }
        } else {
            content
        }
    }

    private var subtitle: String? {
        switch input.controls.primary {
        case .filter(let summary):
            return summary.isDefault ? nil : summary.longText
        case .sort(let sort):
            var parts: [String] = []
            if let count = folderCount {
                parts.append(count.formatted())
            } else if let found = emptySearchCount {
                parts.append(found)
            }
            if let order = Self.order(of: sort) { parts.append(order) }
            return parts.isEmpty ? nil : parts.joined(separator: " · ")
        case nil:
            return nil
        }
    }

    private var emptySearchCount: String? {
        switch input.context.kind {
        case .search, .scopedSearch: break
        case .place, .folder: return nil
        }
        guard input.feed.phase == .empty else { return nil }
        let count = input.feed.entries.count
        return count == 1 ? L10n.Localizable.List.gallery(count) : L10n.Localizable.List.galleries(count)
    }

    private var folderCount: Int? {
        guard case .folder(let folder) = input.context.kind else { return nil }
        return folder == -1 ? userStore.favoriteTotalCount : userStore.favoriteFolderCounts[folder]
    }

    private static func order(of sort: ListMenuPicker) -> String? {
        let orders = EhSetting.FavoritesSortOrder.allCases
        guard let selection = sort.selection, orders.indices.contains(selection) else { return nil }
        switch orders[selection] {
        case .favoritedTime: return L10n.Localizable.Library.Order.favorited
        case .lastUpdateTime: return L10n.Localizable.Library.Order.posted
        }
    }
}

private struct LedgerListTitle: View {
    let title: String
    let controls: ListControls
    let subtitle: String?
    let ownFolder: Int?
    let barHoldsPrimaryControl: Bool
    let perform: (ListMenuAction) -> Void
    @Environment(\.look) private var look
    @Environment(\.lookTint) private var tint

    var body: some View {
        VStack(spacing: 0) {
            titleLine
            subtitleLine.font(.caption).foregroundStyle(look.secondaryLabel)
        }
        .lineLimit(1)
        .multilineTextAlignment(.center)
    }

    @ViewBuilder
    private var titleLine: some View {
        if let period = controls.menu.period {
            Menu { ListPickerToggles(picker: period) { perform(.period($0)) } } label: {
                let text = period.selectedTitle.flatMap { $0 == title ? nil : title + " · " + $0 } ?? title
                menuTitleLabel(text)
            }
        } else if let ownFolder {
            Menu { ListFolderMenu(current: ownFolder) } label: { menuTitleLabel(title) }
        } else {
            Text(title)
                .font(.headline)
                .fontDesign(look.titleDesign)
                .foregroundStyle(look.label)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private func menuTitleLabel(_ text: String) -> some View {
        HStack(spacing: 4) {
            Text(text)
            Image(systemName: "chevron.down").font(.caption.weight(.bold)).foregroundStyle(look.secondaryLabel)
        }
        .font(.headline)
        .fontDesign(look.titleDesign)
        .foregroundStyle(look.label)
    }

    @ViewBuilder
    private var subtitleLine: some View {
        if let page = controls.menu.page {
            Menu { ListPageEntries(page: page, isTitled: false, perform: perform) } label: {
                HStack(spacing: 3) {
                    Text(L10n.Localizable.List.Page.divider(page.current))
                    Image(systemName: "chevron.down").font(.caption2.weight(.bold))
                }
            }
        } else if !barHoldsPrimaryControl, case .filter(let summary) = controls.primary {
            Button { perform(.filters) } label: {
                HStack(spacing: 3) {
                    Image(
                        systemName: summary.isDefault
                            ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill"
                    )
                    .font(.caption2.weight(.semibold))
                    Text(subtitle ?? L10n.Localizable.FiltersView.Title.filters)
                }
                .foregroundStyle(summary.isDefault ? look.secondaryLabel : tint)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.Localizable.FiltersView.Title.filters)
            .accessibilityValue(summary.isDefault ? "" : summary.longText)
        } else if !barHoldsPrimaryControl, case .sort(let sort) = controls.primary {
            Menu { ListPickerToggles(picker: sort) { perform(.sort($0)) } } label: {
                HStack(spacing: 3) {
                    Text(subtitle ?? sort.title)
                    Image(systemName: "chevron.down").font(.caption2.weight(.bold))
                }
            }
        } else if let subtitle {
            Text(subtitle)
        }
    }
}

// MARK: - Search Loosening & Inline States

struct LedgerLooseningState: View {
    let keyword: String
    let perform: (ListMenuAction) -> Void

    @State private var taps = 0
    @Environment(FilterStore.self) private var filterStore
    @Environment(StackRouter.self) private var stack
    @Environment(\.look) private var look
    @Environment(\.lookTint) private var tint
    @ScaledMetric(relativeTo: .largeTitle) private var circleSize: CGFloat = 72

    var body: some View {
        let filter = filterStore[.search]
        let terms = SearchTokens.split(keyword)
        ScrollView {
            VStack(spacing: 0) {
                chips(terms)
                Text(L10n.Localizable.List.Search.Empty.filters(FilterSummary(filter).longText))
                    .font(.footnote)
                    .foregroundStyle(look.secondaryLabel)
                    .multilineTextAlignment(.center)
                    .padding(.top, Tokens.Spacing.small)
                Image(systemName: "magnifyingglass")
                    .font(.system(size: circleSize * 0.4, weight: .medium))
                    .foregroundStyle(look.secondaryLabel)
                    .frame(width: circleSize, height: circleSize)
                    .background(look.fill3, in: .circle)
                    .padding(.top, Tokens.Spacing.xxLarge)
                    .accessibilityHidden(true)
                Text(L10n.Localizable.List.Search.Empty.title)
                    .font(.title2.bold())
                    .fontDesign(look.titleDesign)
                    .foregroundStyle(look.label)
                    .multilineTextAlignment(.center)
                    .padding(.top, Tokens.Spacing.large)
                    .accessibilityAddTraits(.isHeader)
                Text(L10n.Localizable.List.Search.Empty.body)
                    .font(.subheadline)
                    .foregroundStyle(look.secondaryLabel)
                    .multilineTextAlignment(.center)
                    .padding(.top, Tokens.Spacing.small)
                ways(SearchLoosening.actions(for: keyword, filter: filter))
                    .padding(.top, Tokens.Spacing.large)
            }
            .padding(.horizontal, Tokens.Spacing.large)
            .padding(.vertical, Tokens.Spacing.medium)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .background { look.background.ignoresSafeArea() }
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
    }

    @ViewBuilder
    private func chips(_ terms: SearchTokens) -> some View {
        let texts = terms.tokens.map(Self.chipText) + (terms.remainder.isEmpty ? [] : [terms.remainder])
        if !texts.isEmpty {
            FlowLayout(spacing: 6, lineSpacing: 6) {
                ForEach(Array(texts.enumerated()), id: \.offset) { _, text in
                    Text(verbatim: text)
                        .font(.footnote.weight(.medium))
                        .fontDesign(look.syntaxDesign)
                        .foregroundStyle(look.label)
                        .lineLimit(1)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 28)
                        .background(look.fill3, in: .capsule)
                }
            }
        }
    }

    private func ways(_ loosenings: [SearchLoosening]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(loosenings.enumerated()), id: \.element) { offset, loosening in
                wayRow(
                    symbol: Self.symbol(of: loosening),
                    title: Self.title(of: loosening),
                    showsTopSeparator: offset > 0
                ) {
                    apply(loosening)
                }
            }
            wayRow(
                symbol: "line.3.horizontal.decrease",
                title: L10n.Localizable.ToolbarItem.Button.filters,
                showsTopSeparator: !loosenings.isEmpty
            ) {
                taps += 1
                perform(.filters)
            }
        }
        .background(look.raised, in: .rect(cornerRadius: 20, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(look.separator, lineWidth: 0.5) }
    }

    private func wayRow(
        symbol: String, title: String, showsTopSeparator: Bool, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: Tokens.Spacing.medium) {
                Image(systemName: symbol).foregroundStyle(tint).frame(width: 24)
                Text(title)
                    .foregroundStyle(look.label)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(look.tertiaryLabel)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 46)
            .contentShape(.rect)
        }
        .buttonStyle(.cardPress)
        .overlay(alignment: .top) {
            if showsTopSeparator { look.separator.frame(height: 0.5).padding(.leading, 14) }
        }
    }

    private func apply(_ loosening: SearchLoosening) {
        taps += 1
        switch loosening.perform(on: keyword, filterStore: filterStore) {
        case .reload: perform(.reload)
        case .search(let keyword): stack.push(.search(keyword: keyword))
        }
    }

    private static func chipText(_ token: SearchToken) -> String {
        let tag = token.namespace.map { $0 + ": " + token.tag } ?? token.tag
        return token.isExcluded ? "-" + tag : tag
    }

    private static func title(of loosening: SearchLoosening) -> String {
        switch loosening {
        case .dropMinimumRating(let rating): L10n.Localizable.List.Search.Loosen.rating(rating)
        case .includeAllCategories: L10n.Localizable.List.Search.Loosen.categories(FilterSummary.categoryCount)
        case .dropTag(let token): L10n.Localizable.List.Search.Loosen.term(chipText(token))
        }
    }

    private static func symbol(of loosening: SearchLoosening) -> String {
        switch loosening {
        case .dropMinimumRating: "star.slash"
        case .includeAllCategories: "square.grid.2x2"
        case .dropTag: "tag.slash"
        }
    }
}

struct LedgerInlineState: View {
    let phase: ListFeed.Phase
    let feed: ListFeed
    let filters: (() -> Void)?

    @Environment(AppRouter.self) private var appRouter
    @Environment(\.look) private var look

    var body: some View {
        VStack(spacing: Tokens.Spacing.small) {
            Image(systemName: symbol)
                .font(.title.weight(.medium))
                .foregroundStyle(look.tertiaryLabel)
                .accessibilityHidden(true)
            Text(title)
                .font(.headline)
                .fontDesign(look.titleDesign)
                .foregroundStyle(look.label)
            if case .failed(let error) = phase, error.headline != nil {
                Text(error.alertText).font(.subheadline).foregroundStyle(look.secondaryLabel)
            }
            action.buttonStyle(.borderless).fontWeight(.semibold)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, Tokens.Spacing.xxLarge)
        .padding(.horizontal, Tokens.Spacing.large)
    }

    @ViewBuilder
    private var action: some View {
        switch phase {
        case .signedOut:
            Button(L10n.Localizable.NotLoginView.Button.login) { appRouter.presentSignIn() }
        case .failed(let error) where error.isRetryable:
            Button(L10n.Localizable.ErrorView.Button.retry) { feed.retry() }
        case .empty:
            if let filters { Button(L10n.Localizable.ToolbarItem.Button.filters, action: filters) }
        default:
            EmptyView()
        }
    }

    private var symbol: String {
        switch phase {
        case .signedOut(let kind): kind == .watched ? "eye" : "heart"
        case .failed(let error): error.symbol
        default: "square.stack.3d.up.slash"
        }
    }

    private var title: String {
        switch phase {
        case .signedOut(.watched): L10n.Localizable.List.Signin.Watched.title
        case .signedOut(.favorites): L10n.Localizable.List.Signin.Favorites.title
        case .failed(let error): error.headline ?? error.alertText
        default: L10n.Localizable.List.Empty.ledger
        }
    }
}
