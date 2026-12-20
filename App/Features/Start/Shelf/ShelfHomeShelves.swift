import EhCore
import EhFeatures
import EhModels
import SwiftUI

// MARK: - Continue Shelf

struct ShelfContinueSection: View {
    let margins: ShelfHomeMargins
    let open: (ContinueItem) -> Void
    let openHistory: () -> Void
    @Environment(ContinueModel.self) private var model

    var body: some View {
        let items = model.items
        if !items.isEmpty || model.loadingState.isLoading {
            VStack(alignment: .leading, spacing: 0) {
                ShelfHomeHeading(
                    title: L10n.Localizable.Shell.Continue.title,
                    link: L10n.Localizable.HistoryView.Title.history, action: openHistory, margins: margins
                )
                if items.isEmpty {
                    ShelfContinuePlaceholders(margins: margins)
                } else {
                    ShelfContinueShelf(items: items, margins: margins, open: open)
                }
            }
        }
    }
}

struct ShelfContinueShelf: View {
    let items: [ContinueItem]
    let margins: ShelfHomeMargins
    let open: (ContinueItem) -> Void

    @State private var taps = 0
    @Environment(\.look) private var look

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: ShelfContinueCard.spacing) {
                ForEach(items) { item in
                    Button {
                        taps += 1
                        open(item)
                    } label: {
                        ShelfContinueCard(item: item, look: look).equatable()
                    }
                    .buttonStyle(.cardPress)
                    .accessibilityLabel(item.title.core)
                    .accessibilityValue(item.progressText)
                    .accessibilityHint(L10n.Localizable.Shell.Continue.reading)
                }
            }
            .scrollTargetLayout()
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.viewAligned)
        .contentMargins(.horizontal, margins.leading, for: .scrollContent)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 1)
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
    }
}

private struct ShelfContinueCard: View, Equatable {
    let item: ContinueItem
    let look: Look
    @ScaledMetric(relativeTo: .subheadline) private var height: CGFloat = 104

    static let width: CGFloat = 292
    static let spacing: CGFloat = 12
    static let cornerRadius: CGFloat = 20
    static let cover = CGSize(width: 62, height: 89)

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.item == rhs.item && lhs.look == rhs.look
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
        HStack(alignment: .top, spacing: 12) {
            ListCoverImage(url: item.gallery.coverURL, size: Self.cover, cornerRadius: 12, look: look)
                .readerSource(.continueCard(gid: item.id))
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title.core)
                    .font(.subheadline.weight(.semibold))
                    .lookTitleDesign()
                    .foregroundStyle(look.label)
                    .lineLimit(2)
                if let credit = item.title.dottedCredit {
                    Text(credit).font(.caption).foregroundStyle(look.secondaryLabel).lineLimit(1)
                }
                Spacer(minLength: 4)
                HStack(spacing: 8) {
                    ContinueProgressBar(fraction: item.fraction)
                    Text(L10n.Localizable.Gallery.Continue.short(item.page, item.pageCount))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(look.secondaryLabel)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .padding(.vertical, 3)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 14))
        .frame(width: Self.width, height: height, alignment: .topLeading)
        .background(look.surface, in: shape)
        .contentShape(shape)
    }
}

private struct ShelfContinuePlaceholders: View {
    let margins: ShelfHomeMargins
    @ScaledMetric(relativeTo: .subheadline) private var height: CGFloat = 104
    @Environment(\.look) private var look

    var body: some View {
        HStack(spacing: ShelfContinueCard.spacing) {
            ForEach(0..<3, id: \.self) { _ in
                RoundedRectangle(cornerRadius: ShelfContinueCard.cornerRadius, style: .continuous)
                    .fill(look.surface)
                    .overlay(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 12, style: .continuous).fill(look.fill2)
                            .frame(width: ShelfContinueCard.cover.width, height: ShelfContinueCard.cover.height)
                            .padding(8)
                    }
                    .frame(width: ShelfContinueCard.width, height: height)
            }
        }
        .padding(.leading, margins.leading)
        .padding(.top, 1)
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .clipped()
        .shimmering()
        .accessibilityHidden(true)
    }
}

// MARK: - Popular Shelf

struct ShelfPopularSection: View {
    let model: HomeModel
    let margins: ShelfHomeMargins
    let open: (Gallery) -> Void
    let showAll: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ShelfHomeHeading(
                title: L10n.Localizable.Start.Shelf.popular, link: L10n.Localizable.Start.Shelf.seeAll,
                action: showAll, margins: margins
            )
            ShelfPopularContent(model: model, margins: margins, open: open)
        }
        .padding(.top, ShelfHomeHeading.spaceAbove)
    }
}

private struct ShelfPopularContent: View {
    let model: HomeModel
    let margins: ShelfHomeMargins
    let open: (Gallery) -> Void

    @State private var hasAppeared = false
    @State private var showsFilters = false
    @Environment(FilterStore.self) private var filterStore: FilterStore?

    var body: some View {
        let entries = model.entries
        Group {
            if !entries.isEmpty {
                ShelfPopularShelf(entries: entries, margins: margins, open: open)
            } else if model.loadingState.isLoading || !hasAppeared {
                ShelfPopularPlaceholders(margins: margins)
            } else if model.loadingState.failed == .notFound, hasActiveGlobalFilters {
                ShelfPopularFailed(
                    margins: margins,
                    message: L10n.Localizable.List.empty,
                    actionTitle: L10n.Localizable.FiltersView.Title.filters,
                    action: { showsFilters = true }
                )
            } else {
                ShelfPopularFailed(
                    margins: margins,
                    message: L10n.Localizable.Start.Shelf.popularFailed,
                    actionTitle: L10n.Localizable.ErrorView.Button.retry,
                    action: model.reload
                )
            }
        }
        .onAppear {
            hasAppeared = true
            model.loadIfNeeded()
        }
        .sheet(isPresented: $showsFilters) {
            FiltersSheet(range: .global)
        }
        .onChange(of: filterStore?.globalFilter) { _, _ in
            model.reload()
        }
    }

    private var hasActiveGlobalFilters: Bool {
        filterStore.map { !FilterSummary($0.globalFilter).isDefault } ?? false
    }
}

struct ShelfPopularShelf: View {
    let entries: [GalleryEntry]
    let margins: ShelfHomeMargins
    let open: (Gallery) -> Void

    @State private var taps = 0
    @Environment(\.look) private var look
    @Environment(GalleryActionsModel.self) private var actions: GalleryActionsModel?

    var body: some View {
        ShelfPopularFrame {
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: ShelfPopularCell.spacing) {
                    ForEach(entries) { entry in
                        ShelfPopularItemButton(entry: entry, look: look, actions: actions) {
                            taps += 1
                            open(entry.gallery)
                        }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
            .contentMargins(.horizontal, margins.leading, for: .scrollContent)
            .accessibilityIdentifier("shelf.popular")
            .sensoryFeedback(.impact(weight: .light), trigger: taps)
        }
    }
}

private struct ShelfPopularItemButton: View {
    let entry: GalleryEntry
    let look: Look
    let actions: GalleryActionsModel?
    let open: () -> Void

    var body: some View {
        let button = Button(action: open) {
            ShelfPopularCell(entry: entry, look: look).equatable()
        }
        .buttonStyle(.cardPress)
        .accessibilityLabel(entry.title.core)
        .accessibilityValue(ShelfPopularCell.accessibilityValue(of: entry))

        if let actions {
            button.galleryContextMenu(entry, actions: actions)
        } else {
            button
        }
    }
}

private struct ShelfPopularFrame<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ShelfPopularCell.sizer.hidden()
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .topLeading) { content }
            .padding(.top, 1)
    }
}

private struct ShelfPopularCell: View, Equatable {
    let entry: GalleryEntry
    let look: Look

    static let cover = CGSize(width: 104, height: 149)
    static let spacing: CGFloat = 12

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.entry == rhs.entry && lhs.look == rhs.look
    }

    var body: some View {
        let gallery = entry.gallery
        VStack(alignment: .leading, spacing: 0) {
            ListCoverImage(url: gallery.coverURL, size: Self.cover, cornerRadius: 10, look: look)
                .galleryZoomSource(entry.id, from: .coverShelf)
            Self.titleLine(Text(entry.title.core)).foregroundStyle(look.label)
            Self.ratingLine(Text(Self.ratingText(rating: entry.ratingText, pages: gallery.pageCount)))
                .foregroundStyle(look.secondaryLabel)
        }
        .lineLimit(1)
        .frame(width: Self.cover.width, alignment: .leading)
        .contentShape(.rect)
    }

    private static func titleLine(_ text: Text) -> some View {
        text.font(.caption.weight(.semibold)).lookTitleDesign().padding(.top, 6)
    }

    private static func ratingLine(_ text: Text) -> some View {
        text.font(.caption2.monospacedDigit()).padding(.top, 1)
    }

    private static func ratingText(rating: String, pages: Int) -> LocalizedStringKey {
        "\(Image(systemName: "star.fill")) \(rating) · \(L10n.Localizable.List.Pages.short(pages))"
    }

    static var sizer: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(width: cover.width, height: cover.height)
            titleLine(Text(verbatim: "Ag 漢かな"))
            ratingLine(Text(ratingText(rating: "4.58", pages: 360)))
        }
        .lineLimit(1)
        .frame(width: cover.width, alignment: .leading)
        .accessibilityHidden(true)
    }

    static func accessibilityValue(of entry: GalleryEntry) -> String {
        "\(entry.ratingText)/5, \(L10n.Localizable.List.pages(entry.gallery.pageCount))"
    }
}

private struct ShelfPopularFailed: View {
    let margins: ShelfHomeMargins
    let message: String
    let actionTitle: String
    let action: () -> Void
    @State private var taps = 0
    @Environment(\.look) private var look
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let stacks = typeSize.isAccessibilitySize
        ShelfHomeHeading.layout(stacks: stacks) {
            Text(message)
                .font(.subheadline)
                .foregroundStyle(look.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
            if !stacks { Spacer(minLength: 0) }
            Button(actionTitle) {
                taps += 1
                action()
            }
            .font(.subheadline.weight(.medium))
            .frame(minHeight: 44)
            .contentShape(.rect)
            .buttonStyle(.borderless)
            .sensoryFeedback(.impact(weight: .light), trigger: taps)
        }
        .padding(.leading, margins.leading)
        .padding(.trailing, margins.trailing)
    }
}

struct ShelfPopularPlaceholders: View {
    let margins: ShelfHomeMargins
    @Environment(\.look) private var look

    var body: some View {
        ShelfPopularFrame {
            HStack(alignment: .top, spacing: ShelfPopularCell.spacing) {
                ForEach(0..<5, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 6) {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(look.fill2)
                            .frame(width: ShelfPopularCell.cover.width, height: ShelfPopularCell.cover.height)
                        Capsule().fill(look.fill2).frame(width: 84, height: 8)
                        Capsule().fill(look.fill3).frame(width: 56, height: 7)
                    }
                }
            }
            .padding(.leading, margins.leading)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .clipped()
            .shimmering()
            .accessibilityHidden(true)
        }
    }
}
