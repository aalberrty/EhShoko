import EhCore
import EhFeatures
import EhModels
import SwiftUI

// MARK: - iPad Sidebar Column

struct LedgerIndexColumn: View {
    let model: LedgerIndexModel
    let navigation: LedgerIndexNavigation
    let editQuickSearches: () -> Void

    var body: some View {
        List(selection: selection) {
            Section {
                LedgerTitle(L10n.Localizable.Shell.Place.index, isCompact: true)
                    .listRowSeparator(.hidden)
                LedgerIndexColumnContinue(navigation: navigation)
            }
            LedgerIndexColumnLists(model: model)
            LedgerIndexColumnFavorites(navigation: navigation)
            LedgerIndexColumnQuickSearches(model: model, navigation: navigation, edit: editQuickSearches)
        }
        .listStyle(.sidebar)
        .environment(\.defaultMinListRowHeight, 36)
        .refreshable { [weak model = model] in await model?.folderCounts.refresh() }
        .ledgerBarTitle(L10n.Localizable.Shell.Place.index)
    }

    private var selection: Binding<LedgerIndexPlace?> {
        Binding(
            get: { LedgerIndexPlace(base: navigation.stack.path.first) },
            set: { if let place = $0 { navigation.choose(place) } }
        )
    }
}

private struct LedgerIndexColumnContinue: View {
    let navigation: LedgerIndexNavigation
    @Environment(ContinueModel.self) private var continueModel
    @Environment(\.chrome) private var chrome

    var body: some View {
        if !chrome.continueIsInChrome, let item = continueModel.first {
            LedgerIndexContinueCard(item: item, isCompact: true) { navigation.continueReading(item) }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8))
        }
    }
}

private struct LedgerIndexColumnLists: View {
    let model: LedgerIndexModel
    @Environment(AccountSession.self) private var accountSession

    var body: some View {
        let items = LedgerIndexListItem.items(
            isSignedIn: accountSession.isLoggedIn, historyCount: model.historyCount
        )
        Section {
            ForEach(items) { item in
                LedgerLine(
                    mark: .symbol(item.kind.systemImage), title: item.kind.title,
                    value: item.value, showsChevron: false
                )
                .equatable()
                .tag(LedgerIndexPlace.list(item.kind))
            }
        } header: {
            LedgerIndexSectionHeader(title: L10n.Localizable.Start.Ledger.lists)
        }
    }
}

private struct LedgerIndexColumnFavorites: View {
    let navigation: LedgerIndexNavigation
    @Environment(UserStore.self) private var userStore
    @Environment(AccountSession.self) private var accountSession

    var body: some View {
        Section {
            if accountSession.isLoggedIn {
                LedgerLine(
                    mark: .allFolders, title: L10n.Localizable.Library.all,
                    value: userStore.favoriteTotalCount?.formatted(), showsChevron: false
                )
                .equatable()
                .tag(LedgerIndexPlace.folder(-1))
                ForEach(userStore.libraryFolders) { folder in
                    LedgerLine(
                        mark: .folder(folder.index), title: folder.name,
                        value: folder.count?.formatted(), showsChevron: false
                    )
                    .equatable()
                    .tag(LedgerIndexPlace.folder(folder.index))
                }
            } else {
                Button(action: navigation.signIn) {
                    LedgerLine(
                        mark: .symbol("person.crop.circle"),
                        title: L10n.Localizable.Start.Ledger.signInFavorites, showsChevron: false
                    )
                    .equatable()
                }
            }
        } header: {
            LedgerIndexSectionHeader(title: L10n.Localizable.Shell.Place.favorites)
        }
    }
}

private struct LedgerIndexColumnQuickSearches: View {
    let model: LedgerIndexModel
    let navigation: LedgerIndexNavigation
    let edit: () -> Void

    var body: some View {
        let words = model.quickSearches
        Section {
            if words.isEmpty {
                Button(action: edit) {
                    LedgerLine(
                        mark: .symbol("plus.circle"),
                        title: L10n.Localizable.QuickSearchView.Empty.action, showsChevron: false
                    )
                    .equatable()
                }
            } else {
                ForEach(words) { word in
                    Button { navigation.run(word.content) } label: {
                        LedgerLine(
                            mark: .symbol("magnifyingglass"), title: word.content,
                            value: word.name.isEmpty ? nil : word.name, isSyntax: true, showsChevron: false
                        )
                        .equatable()
                    }
                }
            }
        } header: {
            LedgerIndexSectionHeader(title: L10n.Localizable.Start.Ledger.quickSearches) {
                if words.isEmpty {
                    Button(L10n.Localizable.Common.add, action: edit)
                        .buttonStyle(.borderless)
                } else {
                    EditLink(action: edit)
                }
            }
        }
    }
}

// MARK: - Section Header & Continue Card

struct LedgerIndexSectionHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                heading
                control
            }
        } else {
            HStack(alignment: .firstTextBaseline) {
                heading
                Spacer(minLength: 8)
                control
            }
        }
    }

    private var heading: some View { Text(title).lookSectionHeader().lineLimit(1) }
    private var control: some View { trailing.font(.subheadline.weight(.medium)) }
}

extension LedgerIndexSectionHeader where Trailing == EmptyView {
    init(title: String) { self.init(title: title) { EmptyView() } }
}

struct LedgerIndexContinueCard: View {
    let item: ContinueItem
    let isCompact: Bool
    let open: () -> Void

    @State private var taps = 0
    @Environment(\.look) private var look
    @Environment(\.onTint) private var onTint
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: isCompact ? 14 : 18, style: .continuous)
        Button {
            taps += 1
            open()
        } label: {
            content
                .padding(.leading, 10)
                .padding(.trailing, 12)
                .padding(.vertical, isCompact ? 9 : 11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .readerSource(.continueCard(gid: item.gallery.gid))
                .background(look.raised, in: shape)
                .overlay(alignment: .bottom) { progressBar }
                .clipShape(shape)
                .overlay { shape.strokeBorder(look.separator, lineWidth: 0.5) }
                .contentShape(shape)
        }
        .buttonStyle(.cardPress)
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
        .accessibilityLabel(L10n.Localizable.Shell.Continue.reading)
        .accessibilityValue(item.spokenProgress)
    }

    private var content: some View {
        HStack(spacing: 12) {
            ListCoverImage(
                url: item.gallery.coverURL,
                size: isCompact ? CGSize(width: 34, height: 49) : CGSize(width: 40, height: 57),
                cornerRadius: 5,
                look: look
            )
            VStack(alignment: .leading, spacing: 2) {
                Text(isCompact ? L10n.Localizable.Shell.Continue.title : L10n.Localizable.Shell.Continue.reading)
                    .ledgerSmallCaps()
                Text(item.title.core)
                    .font(isCompact ? .subheadline.weight(.semibold) : .headline)
                    .lookTitleDesign()
                    .foregroundStyle(look.label)
                Text(item.pageText)
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(look.secondaryLabel)
            }
            .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
            Spacer(minLength: 0)
            if !isCompact, !typeSize.isAccessibilitySize {
                Image(systemName: "play.fill")
                    .font(.body)
                    .foregroundStyle(onTint)
                    .frame(width: 38, height: 38)
                    .background(.tint, in: .circle)
                    .accessibilityHidden(true)
            }
        }
    }

    private var progressBar: some View {
        ZStack(alignment: .leading) {
            Rectangle().fill(look.fill2)
            Rectangle()
                .fill(.tint)
                .scaleEffect(x: min(max(item.fraction, 0), 1), anchor: .leading)
                .flipsForRightToLeftLayoutDirection(true)
        }
        .frame(height: 3)
        .accessibilityHidden(true)
    }
}
