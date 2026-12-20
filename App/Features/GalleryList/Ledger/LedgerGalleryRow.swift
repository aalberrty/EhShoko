import EhCore
import EhFeatures
import EhModels
import SwiftUI

// MARK: - Row & Placeholders

struct LedgerRowStyle: Equatable {
    var showsCover: Bool
    var look: Look
    var zoom: Namespace.ID
}

struct LedgerGalleryRow: View, Equatable {
    let entry: GalleryEntry
    let rank: Int?
    let ageKind: ListRowCache.AgeKind
    let isSpoken: Bool
    /// Non-nil only for titles-only rows in favorites lists; observed inside a leaf swatch view.
    let folderActions: GalleryActionsModel?
    let style: LedgerRowStyle
    let cache: ListRowCache
    let cacheRevision: Int

    static let coverSize = CGSize(width: 54, height: 77)
    static let coverLeading: CGFloat = 17
    static let textSpacing: CGFloat = 12
    static let squareSize: CGFloat = 10
    static let squareLeading: CGFloat = 20
    static let squareSpacing: CGFloat = 11
    nonisolated static let trailingInset: CGFloat = 16

    static let creditFont = Font.caption2.weight(.semibold)
    static let titleFont = Font.callout.weight(.semibold)
    static let factsFont = Font.caption.monospacedDigit()

    static func textInset(showsCover: Bool) -> CGFloat {
        showsCover ? coverLeading + coverSize.width + textSpacing : squareLeading + squareSize + squareSpacing
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.entry == rhs.entry && lhs.rank == rhs.rank && lhs.ageKind == rhs.ageKind
            && lhs.isSpoken == rhs.isSpoken && lhs.folderActions === rhs.folderActions
            && lhs.style == rhs.style && lhs.cache === rhs.cache && lhs.cacheRevision == rhs.cacheRevision
    }

    var body: some View {
        #if DEBUG || HARNESS
        let _ = ListHarnessCells.note(entry.id)
        #endif
        let facts = cache.factsLine(for: entry, ending: ageKind, rank: rank)
        let label = isSpoken
            ? cache.spokenLedgerLine(for: entry, ending: ageKind, rank: rank)
            : cache.compactLedgerLabel(for: entry, rank: rank)
        Group {
            if style.showsCover { withCover(facts: facts) } else { titlesOnly(facts: facts) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: label))
    }

    private func withCover(facts: AttributedString) -> some View {
        HStack(alignment: .top, spacing: Self.textSpacing) {
            ListCoverImage(url: entry.gallery.coverURL, size: Self.coverSize, cornerRadius: 5, look: style.look)
                .matchedTransitionSource(id: ReaderSourceID.row(gid: entry.id), in: style.zoom)
                .matchedTransitionSource(id: AnyHashable(entry.id), in: style.zoom)
            VStack(alignment: .leading, spacing: 0) {
                if let credit = entry.credit {
                    creditLabel(credit).padding(.bottom, 1)
                }
                title
                factsLine(facts).padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, Self.coverLeading)
        .background(alignment: .leading) { CategoryMark(entry.gallery.category, style: .bar) }
        .padding(.vertical, 8)
    }

    private func titlesOnly(facts: AttributedString) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Self.squareSpacing) {
            if let folderActions {
                LedgerFavoriteSquare(entry: entry, actions: folderActions)
            } else {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(entry.gallery.category.markColor)
                    .frame(width: Self.squareSize, height: Self.squareSize)
            }
            VStack(alignment: .leading, spacing: 0) {
                if let credit = entry.credit {
                    creditLabel(credit).padding(.bottom, 1)
                }
                title
                factsLine(facts).padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .matchedTransitionSource(id: ReaderSourceID.row(gid: entry.id), in: style.zoom)
            .matchedTransitionSource(id: AnyHashable(entry.id), in: style.zoom)
        }
        .padding(.leading, Self.squareLeading)
        .padding(.vertical, 9)
    }

    private func creditLabel(_ credit: String) -> some View {
        Text(credit)
            .font(Self.creditFont)
            .tracking(0.5)
            .textCase(.uppercase)
            .foregroundStyle(style.look.secondaryLabel)
            .lineLimit(1)
    }

    private var title: some View {
        Text(entry.title.core)
            .font(Self.titleFont)
            .fontDesign(style.look.titleDesign)
            .foregroundStyle(style.look.label)
            .lineLimit(2)
            .multilineTextAlignment(.leading)
    }

    private func factsLine(_ facts: AttributedString) -> some View {
        Text(facts)
            .font(Self.factsFont)
            .foregroundStyle(style.look.secondaryLabel)
            .lineLimit(1)
    }
}

/// Leaf view observing `actions.favoriteFolder(of:)` only for titles-only rows in favorites lists.
private struct LedgerFavoriteSquare: View {
    let entry: GalleryEntry
    let actions: GalleryActionsModel

    var body: some View {
        let folder = actions.favoriteFolder(of: entry)
        RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(folder.map(FolderColor.color(forFolder:)) ?? entry.gallery.category.markColor)
            .frame(width: LedgerGalleryRow.squareSize, height: LedgerGalleryRow.squareSize)
    }
}

struct LedgerSkeletonRow: View {
    let style: LedgerRowStyle

    var body: some View {
        HStack(
            alignment: .top,
            spacing: style.showsCover ? LedgerGalleryRow.textSpacing : LedgerGalleryRow.squareSpacing
        ) {
            RoundedRectangle(cornerRadius: style.showsCover ? 5 : 3, style: .continuous)
                .fill(style.look.fill3)
                .frame(
                    width: style.showsCover ? LedgerGalleryRow.coverSize.width : LedgerGalleryRow.squareSize,
                    height: style.showsCover ? LedgerGalleryRow.coverSize.height : LedgerGalleryRow.squareSize
                )
                .padding(.top, style.showsCover ? 0 : 5)
            VStack(alignment: .leading, spacing: 9) {
                bar(0.3)
                bar(0.68)
                bar(0.48)
            }
            .padding(.top, 3)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, style.showsCover ? LedgerGalleryRow.coverLeading : LedgerGalleryRow.squareLeading)
        .padding(.vertical, 8)
        .shimmering()
        .accessibilityHidden(true)
    }

    private func bar(_ fraction: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(style.look.fill3)
            .frame(height: 11)
            .containerRelativeFrame(.horizontal) { length, _ in length * fraction }
    }
}

struct LedgerHeadingRow: View {
    let title: String
    let look: Look

    var body: some View {
        Text(title)
            .font(.caption2.bold())
            .tracking(0.9)
            .textCase(.uppercase)
            .foregroundStyle(look.secondaryLabel)
            .lineLimit(1)
            .padding(.top, 14)
            .padding(.bottom, 4)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .bottomLeading)
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Swipe Actions & Row Dialogs

struct LedgerSwipeActions: View {
    nonisolated enum Form: Equatable { case ordinary, folder }

    let entry: GalleryEntry
    let actions: GalleryActionsModel
    let form: Form
    let present: (LedgerRowDialog) -> Void
    @Environment(\.lookTint) private var tint

    var body: some View {
        let folder = actions.favoriteFolder(of: entry)
        let gallery = entry.gallery
        switch form {
        case .ordinary:
            if actions.isLoggedIn {
                if folder == nil {
                    Button(L10n.Localizable.List.Action.favorite, systemImage: "heart") { actions.favorite(gallery) }
                        .tint(tint)
                } else {
                    Button(L10n.Localizable.List.Action.unfavorite, systemImage: "heart.slash") {
                        actions.unfavorite(gallery)
                    }
                    .tint(.red)
                }
            }
            more
        case .folder:
            if actions.isLoggedIn, folder != nil {
                Button(L10n.Localizable.List.Action.remove, systemImage: "heart.slash") { actions.unfavorite(gallery) }
                    .tint(.red)
                Button(L10n.Localizable.List.Action.move, systemImage: "folder") { present(.move(entry)) }
                    .tint(.gray)
            } else {
                more
            }
        }
    }

    private var more: some View {
        Button(L10n.Localizable.List.Action.more, systemImage: "ellipsis.circle") { present(.more(entry)) }
            .tint(.gray)
    }
}

enum LedgerRowDialog: Identifiable {
    case more(GalleryEntry)
    case move(GalleryEntry)

    var entry: GalleryEntry {
        switch self { case .more(let entry), .move(let entry): entry }
    }

    var id: String {
        switch self {
        case .more(let entry): "more-" + entry.id
        case .move(let entry): "move-" + entry.id
        }
    }
}

extension View {
    func ledgerRowDialogs(_ dialog: Binding<LedgerRowDialog?>, actions: GalleryActionsModel) -> some View {
        modifier(LedgerRowDialogs(dialog: dialog, actions: actions))
    }
}

private struct LedgerRowDialogs: ViewModifier {
    @Binding var dialog: LedgerRowDialog?
    let actions: GalleryActionsModel

    @State private var sharing: SharedLink?
    @Environment(StackRouter.self) private var stack
    @Environment(UserStore.self) private var userStore

    private struct SharedLink: Identifiable {
        let url: URL
        var id: URL { url }
    }

    func body(content: Content) -> some View {
        content
            .confirmationDialog(
                dialog?.entry.title.core ?? "",
                isPresented: Binding(get: { dialog != nil }, set: { if !$0 { dialog = nil } }),
                titleVisibility: .visible, presenting: dialog
            ) { dialog in
                switch dialog {
                case .more(let entry): moreEntries(entry)
                case .move(let entry): folders(entry)
                }
            }
            .sheet(item: $sharing) { link in
                ActivityView(items: [link.url]).presentationDetents([.medium, .large])
            }
    }

    @ViewBuilder
    private func moreEntries(_ entry: GalleryEntry) -> some View {
        let gallery = entry.gallery
        Button(L10n.Localizable.List.Action.read) { actions.read(gallery) }
        if actions.isLoggedIn {
            if actions.favoriteFolder(of: entry) == nil {
                Button(L10n.Localizable.List.Action.favorite) { actions.favorite(gallery) }
            } else {
                Button(L10n.Localizable.List.Action.unfavorite, role: .destructive) { actions.unfavorite(gallery) }
            }
        }
        ForEach(GalleryCreditSearch.targets(for: entry)) { target in
            Button(L10n.Localizable.List.Action.searchArtist(target.name)) {
                stack.push(.search(keyword: target.keyword))
            }
        }
        if let url = gallery.galleryURL {
            Button(L10n.Localizable.DetailView.ToolbarItem.Button.share) { sharing = SharedLink(url: url) }
        }
    }

    @ViewBuilder
    private func folders(_ entry: GalleryEntry) -> some View {
        let current = actions.favoriteFolder(of: entry)
        ForEach(Array(FavoriteReport.folders.filter { $0 != current }), id: \.self) { index in
            Button(userStore.favoriteFolderName(index)) { actions.move(entry.gallery, to: index) }
        }
    }
}
