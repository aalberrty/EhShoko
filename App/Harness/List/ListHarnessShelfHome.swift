#if DEBUG || HARNESS
import EhFeatures
import EhModels
import SwiftUI

/// Shelf's Home in the list harness (`shelf-home`): a list as the embedded Front Page, under
/// the header Home puts above it, built from the same pieces in the same order as
/// `ShelfHomeHeader` (the date and "Home", Continue with ten cards, Popular now with 25 covers,
/// the Front Page's heading). The shelves are filled from the harness's galleries instead of
/// the models Home reads, so a run measures what the header adds over `shelf`.
///
/// Three more launch arguments set up the header for checking its layout (`ShelfHomeHarnessOptions`).
struct ListHarnessShelfHome: View {
    let feed: ListHarnessFeed

    @State private var actions = GalleryActionsModel()
    @State private var continueItems: [ContinueItem]
    @State private var popular: [GalleryEntry]
    /// Whether Popular has "arrived": until then it shows its placeholders, as Home does
    /// during its first load.
    @State private var hasPopular: Bool
    private let options = ShelfHomeHarnessOptions.atLaunch
    @Environment(\.horizontalSizeClass) private var sizeClass

    init(feed: ListHarnessFeed) {
        self.feed = feed
        let entries = feed.feedEntries
        let options = ShelfHomeHarnessOptions.atLaunch
        _continueItems = State(initialValue: entries.prefix(10).map { entry in
            ContinueItem(gallery: entry.gallery, title: entry.title, page: 7, pageCount: max(entry.gallery.pageCount, 8))
        })
        _popular = State(initialValue: options.titles.retitle(Array(entries.dropFirst(10).prefix(25))))
        _hasPopular = State(initialValue: options.popularDelay <= 0)
    }

    var body: some View {
        let input = ListDesignInput(
            context: .place(.frontpage, embedsInStart: true), feed: ListFeed(feed),
            controls: ListControls(menu: ListMenuControls(find: true, reload: true)),
            perform: { _ in }, actions: actions
        )
        Group {
            switch options.list {
            case .shelf: ShelfListView(input: input) { header }
            case .wall: WallListView(input: input) { header }
            case .ledger: LedgerListView(input: input) { header }
            }
        }
        .task {
            guard !hasPopular else { return }
            try? await Task.sleep(for: .seconds(options.popularDelay))
            hasPopular = true
        }
    }

    private var header: some View {
        let margins = ShelfHomeMargins(sizeClass)
        return VStack(alignment: .leading, spacing: 0) {
            ShelfHomeTitle()
                .padding(.horizontal, margins.leading)
                .padding(.bottom, 8)
            ShelfHomeHeading(
                title: L10n.Localizable.Shell.Continue.title, link: L10n.Localizable.HistoryView.Title.history,
                margins: margins
            )
            ShelfContinueShelf(items: continueItems, margins: margins) { _ in }
            VStack(alignment: .leading, spacing: 0) {
                ShelfHomeHeading(
                    title: L10n.Localizable.Start.Shelf.popular, link: L10n.Localizable.Start.Shelf.seeAll,
                    margins: margins
                )
                if hasPopular {
                    ShelfPopularShelf(entries: popular, margins: margins) { _ in }
                } else {
                    ShelfPopularPlaceholders(margins: margins)
                }
            }
            .padding(.top, ShelfHomeHeading.spaceAbove)
            ShelfHomeHeading(title: GalleryListKind.frontpage.title, margins: margins)
                .padding(.top, ShelfHomeHeading.spaceAbove)
                .accessibilityIdentifier("shelf.home.frontPageHeading")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// How `shelf-home` sets up its header, from the launch arguments:
///
/// | Argument | Default | Meaning |
/// |---|---|---|
/// | `-HarnessHomeList <name>` | `shelf` | The list under the header: `shelf`, `wall` or `ledger`. |
/// | `-HarnessPopularTitles <name>` | `latin` | Popular's titles: the harness's (`latin`), or invented ones in `japanese`, `chinese` or `mixed` (the three in turn). |
/// | `-HarnessPopularDelay <s>` | 0 | Popular shows its placeholders for s seconds before its covers arrive. |
nonisolated struct ShelfHomeHarnessOptions: Sendable {
    enum Titles: String, Sendable {
        case latin, japanese, chinese, mixed

        /// Invented titles, never a real gallery's.
        private static let japaneseSamples = ["夏の終わりの小さな旅", "ねこと月夜の約束", "放課後の図書室で", "雨上がりの帰り道"]
        private static let chineseSamples = ["夏日海边的小旅行", "月光下的猫与约定", "放学后的图书馆里", "雨后回家的路上"]

        func retitle(_ entries: [GalleryEntry]) -> [GalleryEntry] {
            guard self != .latin else { return entries }
            return entries.enumerated().map { index, entry in
                var gallery = entry.gallery
                gallery.title = title(at: index, latin: gallery.title)
                return GalleryEntry(gallery: gallery, now: gallery.postedDate.addingTimeInterval(1_700))
            }
        }

        private func title(at index: Int, latin: String) -> String {
            let japanese = Self.japaneseSamples[index % Self.japaneseSamples.count]
            let chinese = Self.chineseSamples[index % Self.chineseSamples.count]
            switch self {
            case .latin: return latin
            case .japanese: return "[サークル (作家)] \(japanese)"
            case .chinese: return "[社团 (作者)] \(chinese) [中国翻訳]"
            case .mixed: return [latin, "[サークル (作家)] \(japanese)", "[社团 (作者)] \(chinese) [中国翻訳]"][index % 3]
            }
        }
    }

    var list = DesignStyle.shelf
    var titles = Titles.latin
    var popularDelay: Double = 0

    static var atLaunch: ShelfHomeHarnessOptions {
        let defaults = UserDefaults.standard
        var options = ShelfHomeHarnessOptions()
        options.list = defaults.string(forKey: "HarnessHomeList").flatMap(DesignStyle.init(rawValue:)) ?? .shelf
        options.titles = defaults.string(forKey: "HarnessPopularTitles").flatMap(Titles.init(rawValue:)) ?? .latin
        options.popularDelay = min(max(defaults.double(forKey: "HarnessPopularDelay"), 0), 60)
        return options
    }
}
#endif
