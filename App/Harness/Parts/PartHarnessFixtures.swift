#if DEBUG || HARNESS
import Dependencies
import EhCore
import EhDatabase
import EhFeatures
import EhModels
import Foundation
import Observation

/// Stand-in list feed source in whichever state the part harness requests.
@Observable
final class PartHarnessList: ListFeedSource {
    var state: PartHarnessListState
    private let all: [GalleryEntry]
    private let isRanked: Bool
    private var loaded: Int
    var feedFindText = ""
    private static let pageSize = 25

    init(entries: [GalleryEntry], state: PartHarnessListState, isRanked: Bool) {
        all = entries
        self.state = state
        self.isRanked = isRanked
        loaded = min(Self.pageSize, entries.count)
    }

    private var showsRows: Bool {
        switch state {
        case .content, .stale, .nextLoading, .nextFailed, .end: true
        case .loading, .empty, .failed, .signedOut: false
        }
    }

    var feedEntries: [GalleryEntry] {
        guard showsRows else { return [] }
        let rows = all.prefix(state == .end ? Self.pageSize : loaded)
        return feedFindText.isEmpty
            ? Array(rows) : rows.filter { $0.gallery.title.localizedCaseInsensitiveContains(feedFindText) }
    }

    func feedPhase(signIn: ListSignInState.Kind?) -> ListFeed.Phase {
        switch state {
        case .loading: .loading
        case .empty: .empty
        case .failed: .failed(.networkingFailed)
        case .signedOut: .signedOut(signIn ?? .watched)
        case .content, .stale, .nextLoading, .nextFailed, .end: .content
        }
    }

    var feedStaleError: AppError? { state == .stale ? .networkingFailed : nil }

    var feedFooter: ListFeed.Footer {
        switch state {
        case .nextLoading: .loading
        case .nextFailed: .failed
        case .end: .end
        default: loaded < all.count ? .more : .end
        }
    }

    var feedPageStarts: [PageStart] {
        guard isRanked, showsRows, feedFindText.isEmpty else { return [] }
        return stride(from: 0, to: feedEntries.count, by: Self.pageSize).map {
            PageStart(page: $0 / Self.pageSize + 1, index: $0)
        }
    }

    var feedLoadTrigger: ListFeedTrigger { .count(0) }
    var feedNextPageTrigger: ListFeedTrigger { .count(loaded) }
    func feedLoad() async {}
    func feedLoadNextPage() {
        if state == .content, loaded < all.count { loaded = min(loaded + Self.pageSize, all.count) }
    }
    func feedRefresh() async { try? await Task.sleep(for: .milliseconds(600)) }
    func feedRetry() { state = .content }
    func feedRetryNextPage() { state = .content }
    func feedReload() { loaded = min(Self.pageSize, all.count) }
    func feedRefreshReadingProgress() async {}
}

/// Fixture provider serving synthetic entries across all list kinds.
final class PartHarnessFixtures: ListFixtureProvider {
    private(set) var entries: [GalleryEntry] = []
    var state = PartHarnessListState.content { didSet { lists.values.forEach { $0.state = state } } }
    private var lists: [ListKind: PartHarnessList] = [:]

    var gallery: Gallery? { entries.first?.gallery }

    func startOver() {
        lists = [:]
        ListHarnessCells.begin(entries.map(\.id))
    }

    func prepare() async {
        guard entries.isEmpty else { return }
        ListHarnessURLProtocol.install()
        entries = await Self.makeEntries(count: PartHarnessScroll.atLaunch?.galleryCount ?? 120)
        // Register entry order before the shell mounts so `measure.sh shell` tracks cell rebuilds/lookahead.
        ListHarnessCells.begin(entries.map(\.id))
    }

    @concurrent
    nonisolated private static func makeEntries(count: Int) async -> [GalleryEntry] {
        let galleries = await ListHarnessGalleries.make(count: count, session: "parts", coverLatency: 0.05)
        let now = Date()
        return galleries.enumerated().map { index, original in
            var gallery = original
            gallery.lastOpenDate = now.addingTimeInterval(-Double(index) * 5_400 - 600)
            return GalleryEntry(
                gallery: gallery,
                favorite: index % 7 == 3 ? FavoriteMark(folder: index % 10, favoritedDate: nil) : nil,
                readingProgress: index % 5 == 1 ? max(gallery.pageCount / 3, 1) : nil
            )
        }
    }

    func fixture(for context: ListContext) -> ListFixture {
        let list = lists[context.kind] ?? {
            let created = PartHarnessList(entries: entries, state: state, isRanked: context.kind == .place(.toplists))
            lists[context.kind] = created
            return created
        }()
        return ListFixture(source: list, menu: Self.menu(for: context), primary: Self.primary(for: context))
    }

    private static let sort = ListMenuPicker(
        title: "Sort", systemImage: "arrow.up.arrow.down",
        options: [
            ListMenuPicker.Option(id: 0, title: "Date posted"), ListMenuPicker.Option(id: 1, title: "Date favorited")
        ],
        selection: 1
    )

    private static func menu(for context: ListContext) -> ListMenuControls {
        let filter = FilterSummary(Filter())
        switch context.kind {
        case .place(.history): return ListMenuControls(find: true, clear: true)
        case .place(.toplists):
            let choices = context.rankedChoices
            let period = ListMenuPicker(
                title: context.title, systemImage: "calendar",
                options: choices.enumerated().map { ListMenuPicker.Option(id: $0.offset, title: $0.element.title) },
                selection: 0
            )
            return ListMenuControls(
                period: period, page: ListMenuPage(title: choices.first?.title ?? "", current: 1, maximum: 200),
                find: true, reload: true
            )
        case .folder: return ListMenuControls(sort: sort, quickSearch: true, reload: true)
        case .place(.watched), .search, .scopedSearch:
            return ListMenuControls(filterSummary: filter, quickSearch: true, reload: true)
        case .place: return ListMenuControls(filterSummary: filter, find: true, reload: true)
        }
    }

    private static func primary(for context: ListContext) -> ListPrimaryControl? {
        switch context.kind {
        case .place(.history), .place(.toplists): nil
        case .folder, .scopedSearch(.favorites, _): .sort(sort)
        default: .filter(FilterSummary(Filter()))
        }
    }
}

/// Isolated dependencies and in-memory database seeding for `-Harness part`.
enum PartHarnessDependencies {
    private(set) static var isInstalled = false
    private(set) static var settings: SettingsStore?
    static var loadsLists: Bool { isInstalled && PartHarnessAccount.atLaunch.loadsLists }

    static func install(in values: inout DependencyValues) {
        guard let database = try? AppDatabase.makeInMemory() else { return }
        values.database = database
        let settings = PartHarnessModel.makeSettings(for: .atLaunch, translatesTags: PartHarnessRichPage.isRequested)
        values.settings = settings
        self.settings = settings
        PartHarnessAccount.atLaunch.install(in: &values)
        PartHarnessPageTranslation.install(in: &values)
        isInstalled = true
    }

    static func seed(with entries: [GalleryEntry]) async {
        guard isInstalled else { return }
        await PartHarnessAccount.atLaunch.prepare()
        @Dependency(\.database) var database
        let now = Date()
        for (index, entry) in entries.prefix(40).enumerated().reversed() {
            try? await database.recordOpened(entry.gallery, at: now.addingTimeInterval(-Double(index) * 5_400))
        }
        for entry in entries.prefix(4).dropFirst() {
            try? await database.updateReadingProgress(gid: entry.id, progress: max(entry.gallery.pageCount / 2, 1))
        }
        guard let gallery = entries.first?.gallery else { return }
        if PartHarnessRichPage.isRequested {
            await PartHarnessRichPage.seed(gallery, covers: entries.compactMap(\.gallery.coverURL))
            return
        }
        let detail = GalleryDetail(
            gid: gallery.gid, title: gallery.title, jpnTitle: nil, isFavorited: false, visibility: .yes,
            rating: gallery.rating, userRating: 0, ratingCount: 318, category: gallery.category,
            language: PartHarnessPageTranslation.continueLanguage, uploader: gallery.uploader ?? "uploader",
            postedDate: gallery.postedDate, coverURL: gallery.coverURL, favoritedCount: 2_941,
            pageCount: gallery.pageCount, sizeCount: 86.4, sizeType: "MB", torrentCount: 3
        )
        let comment = GalleryComment(
            votedUp: false, votedDown: false, votable: true, editable: false, score: "+12",
            author: gallery.uploader ?? "uploader", contents: [], commentID: "1", commentDate: gallery.postedDate
        )
        try? await database.saveDetail(
            detail, state: GalleryState(gid: gallery.gid, tags: gallery.tags, comments: [comment])
        )
        try? await database.updateReadingProgress(gid: gallery.gid, progress: max(gallery.pageCount / 3, 1))
        await PartHarnessPageTranslation.seed(gallery)
    }
}

/// Fuller stored gallery page for `-HarnessRich YES`.
/// UI walks (`PushWalks`, `AccessibilityWalks`) assert `"hoshino kanae"` (untranslated artist),
/// `"眼镜"` (translated female tag with description), 48 default pages (`"All 48"`), and 3 torrents (`"Torrents · 3"`).
enum PartHarnessRichPage {
    static let isRequested = UserDefaults.standard.bool(forKey: "HarnessRich")

    private static let uploader = "lantern_scans"
    private static let title = "(C103) [Mizuiro Atelier (Hoshino Kanae)] "
        + "Yoake no Hakoniwa ~Garden at Daybreak~ (Original) [English] [Digital]"
    private static let japaneseTitle = "(C103) [水色アトリエ (星野かなえ)] 夜明けの箱庭 (オリジナル) [英訳] [DL版]"
    private static let longTitle = "(C103) [Mizuiro Atelier (Hoshino Kanae, Tsukishiro Mei)] Yoake no Hakoniwa "
        + "~The Little Garden We Kept at Daybreak, and the Promise Nobody Else Remembers~ Vol. 2 "
        + "(Original) [English] [Translated by Morning Glass Scans] [Digital] [Decensored]"
    private static let longJapaneseTitle = "(C103) [水色アトリエ (星野かなえ、月城めい)] 夜明けの箱庭 "
        + "～ふたりで見上げた、まだ名前のない朝の色と、誰も覚えていない約束のゆくえ～ 第二巻 (オリジナル) [英訳] [DL版] [無修正]"

    static func seed(_ gallery: Gallery, covers: [URL]) async {
        @Dependency(\.database) var database
        @Dependency(\.tagTranslationService) var translations
        let defaults = UserDefaults.standard
        let pages = defaults.integer(forKey: "HarnessPages") > 0 ? defaults.integer(forKey: "HarnessPages") : 48
        let progress = defaults.object(forKey: "HarnessProgress") == nil
            ? 23 : defaults.integer(forKey: "HarnessProgress")
        let useLong = defaults.bool(forKey: "HarnessLongTitles")
        let detail = GalleryDetail(
            gid: gallery.gid, title: useLong ? longTitle : title, jpnTitle: useLong ? longJapaneseTitle : japaneseTitle,
            isFavorited: defaults.bool(forKey: "HarnessFavorited"), visibility: .yes, rating: 4.72,
            userRating: Float(defaults.integer(forKey: "HarnessRated")) / 2, ratingCount: 318, category: .doujinshi,
            language: .english, uploader: uploader, postedDate: gallery.postedDate, coverURL: gallery.coverURL,
            archiveURL: URL(string: "https://e-hentai.org/archiver.php?gid=\(gallery.gid)"),
            favoritedCount: 2_941, pageCount: pages, sizeCount: 86.4, sizeType: "MB", torrentCount: 3
        )
        var previews: [Int: URL] = [:]
        for page in 1...min(pages, 40) where !covers.isEmpty { previews[page] = covers[(page * 7) % covers.count] }
        let state = GalleryState(
            gid: gallery.gid, tags: tags, previewURLs: previews, comments: comments(after: gallery.postedDate)
        )
        try? await database.saveDetail(detail, state: state)
        if progress > 0 { try? await database.updateReadingProgress(gid: gallery.gid, progress: progress) }
        try? await database.replaceTagTranslations(storedTranslations)
        await translations.load()
    }

    private static let tags: [GalleryTag] = {
        func group(_ namespace: String, _ texts: [String]) -> GalleryTag {
            GalleryTag(rawNamespace: namespace, contents: texts.enumerated().map { index, text in
                GalleryTag.Content(
                    rawNamespace: namespace, text: text, isVotedUp: namespace == "female" && index == 1,
                    isVotedDown: false, backgroundColor: nil, isWeak: namespace == "female" && index == 7
                )
            })
        }
        return [
            group("language", ["english", "translated"]), group("parody", ["original"]),
            group("character", ["reimu hakurei", "marisa kirisame", "shimakaze"]),
            group("group", ["mizuiro atelier"]), group("artist", ["hoshino kanae"]),
            group("female", [
                "sole female", "glasses", "kimono", "ponytail", "stockings", "twintails", "school uniform", "swimsuit",
                "maid", "nurse", "kemonomimi", "dark skin", "bunny girl", "pantyhose", "elf", "tomboy", "big breasts",
                "smell", "very long tag name that goes on and on", "hair bun", "mole", "freckles", "gyaru", "tanlines",
                "apron", "leotard", "thigh high boots", "garter belt", "choker", "eyepatch"
            ]),
            group("male", [
                "sole male", "glasses", "muscle", "bald", "tall man", "dark skin", "shotacon", "beard", "scar"
            ]),
            group("other", [
                "full color", "story arc", "multi-work series", "uncensored", "webtoon", "mosaic censorship",
                "anthology", "tankoubon", "variant set", "artbook", "rough translation"
            ])
        ]
    }()

    private static func comments(after posted: Date) -> [GalleryComment] {
        let rows: [(String, String, String?, String, Bool)] = [
            ("0", uploader, nil,
             "Scanned from my own copy at 600 dpi. The sequel is on the way: "
                + "https://e-hentai.org/g/3000017/abcdef0123/",
             false),
            ("1", "kagerou", "+42",
             "Wonderful line work again. The garden chapter is the best one in the whole series, "
                + "and the translation reads naturally.", false),
            ("2", "mmmmmmmmmmmmmmmmmmmm", "+7", "Thanks for the upload!", true),
            ("3", "zwarte", "-3", "Page 12 is out of order.", false),
            ("4", "tester", "+1", "A comment of my own, which I can edit.", false),
            ("5", "nekomimi", "+15", "次の巻が楽しみです。翻訳ありがとうございます。", false)
        ]
        return rows.map { id, author, score, text, votedUp in
            GalleryComment(
                votedUp: votedUp, votedDown: false, votable: id != "0", editable: id == "4", score: score,
                author: author, contents: [CommentContent(type: .plainText, text: text)], commentID: id,
                commentDate: posted.addingTimeInterval(Double(Int(id) ?? 0) * 4_200)
            )
        }
    }

    private static let storedTranslations: [StoredTagTranslation] = [
        (.female, "glasses", "眼镜", "Wearing spectacles of any shape. Sunglasses and goggles have their own tags."),
        (.female, "kimono", "和服", "A traditional Japanese garment."),
        (.female, "ponytail", "马尾", nil), (.female, "stockings", "长筒袜", nil), (.female, "twintails", "双马尾", nil),
        (.female, "sole female", "单女主", nil), (.male, "sole male", "单男主", nil),
        (.language, "english", "英语", nil), (.language, "translated", "翻译", nil),
        (.parody, "original", "原创", nil), (.other, "full color", "全彩", nil)
    ].map { namespace, key, value, description in
        StoredTagTranslation(
            key: namespace.rawValue + key,
            translation: TagTranslation(namespace: namespace, key: key, value: value, description: description),
            displayValue: value, valueImageURL: nil
        )
    }
}
#endif
