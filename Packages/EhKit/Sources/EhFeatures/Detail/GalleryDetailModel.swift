import Dependencies
import EhCore
import EhDatabase
import EhModels
import EhNetworking
import EhParser
import Foundation
import Observation

/// The gallery detail screen: what is stored about the gallery, then the fresh page, and every
/// operation the screen offers (see `GalleryDetailModel+Operations`).
///
/// Content properties are assigned only when their value changes, so a section that reads one
/// of them is not re-rendered by a refresh that left it as it was.
@Observable
public final class GalleryDetailModel {
    /// The gallery as opened, with the address its page was last loaded from: a gallery
    /// E-Hentai does not show moves to exhentai.org once the client found it there, and its
    /// reader, history and Continue follow.
    public internal(set) var gallery: Gallery

    // MARK: Content

    public private(set) var detail: GalleryDetail?
    /// The list's title until the page brings its own.
    public private(set) var titles: GalleryTitles
    public private(set) var tagRows: [DetailTagRow] = []
    public private(set) var previews: [PreviewThumbnail] = []
    public private(set) var comments: [CommentItem] = []
    public private(set) var loadingState: LoadingState = .idle

    /// Every preview URL known so far, by 1-based page.
    @ObservationIgnored public private(set) var previewURLs: [Int: URL] = [:]
    @ObservationIgnored public private(set) var previewConfig: PreviewConfig?

    // MARK: Account

    /// Read from the cookies each time the screen appears.
    public private(set) var isLoggedIn = false
    /// The API key of the last fetched page, needed by ratings and votes.
    @ObservationIgnored public private(set) var apiKey = ""

    // MARK: Interaction

    /// The user's rating in half stars, 1...10, or 0 when the user has not rated.
    public var userRating = 0
    public internal(set) var showsRatingControl = false
    /// Counts submitted ratings, for the view's haptic.
    public internal(set) var ratingCommitCount = 0
    public var destination: DetailDestination?
    /// What opened the reader last. Set with every `.reader` destination.
    public internal(set) var readerOrigin: ReaderOrigin = .readButton
    public internal(set) var feedback: OperationFeedback?
    /// A New Dawn greeting the shell should announce; cleared with `greetingAnnounced()`.
    public private(set) var greetingToAnnounce: Greeting?
    /// The last favourite made here, for the HUD that names its folder and the tip about the
    /// folder menu.
    public internal(set) var favoriteReport: FavoriteReport?

    // MARK: Reading

    /// The 1-based page last read, 0 for none; `nil` until read from the database. Followed while
    /// the screen exists, so it is current when the reader closes.
    public internal(set) var readingProgress: Int?

    // MARK: Plumbing

    @ObservationIgnored var tags: [GalleryTag] = []
    @ObservationIgnored var feedbackCounter = FeedbackCounter()
    @ObservationIgnored var reportCounter = FavoriteReport.Counter()
    /// The last server operation, kept so tests can wait for it.
    @ObservationIgnored var lastOperation: Task<Void, Never>?
    @ObservationIgnored let tasks = ModelTasks()
    /// What the opener asked for; run once, after the first load.
    @ObservationIgnored private var pendingIntent: DetailIntent?
    @ObservationIgnored private var initialLoad: Task<Void, Never>?
    /// The history's last write for this visit (`GalleryDetailModel+History`).
    @ObservationIgnored var recording: Task<Void, Never>?
    /// Counts the fetched pages that were applied. What is prepared off the main actor for a
    /// page (or for what is stored, which is older than any page) is dropped when a newer
    /// page has been applied meanwhile.
    @ObservationIgnored private var appliedFetches = 0
    /// `GalleryOpen`, from the first `load()` until the first fetched page is applied.
    @ObservationIgnored private var openSignpost: PerformanceInterval?

    @ObservationIgnored @Dependency(\.ehClient) var client
    @ObservationIgnored @Dependency(\.database) var database
    @ObservationIgnored @Dependency(\.settings) var settings
    @ObservationIgnored @Dependency(\.userStore) var userStore
    @ObservationIgnored @Dependency(\.continuousClock) var clock
    @ObservationIgnored @Dependency(\.tagTranslationService) private var tagTranslations
    @ObservationIgnored @Dependency(\.appLogger) private var logger

    /// Cheap: nothing is read or fetched until `load()`. The list's title is parsed here, so
    /// the page's first frame shows it parsed; one title takes a few microseconds.
    public init(gallery: Gallery, intent: DetailIntent? = nil) {
        self.gallery = gallery
        titles = GalleryTitles(title: gallery.title)
        pendingIntent = intent
    }

    // MARK: Derived

    public var uploader: String? {
        detail?.uploader ?? gallery.uploader
    }

    public var pageCount: Int {
        detail?.pageCount ?? gallery.pageCount
    }

    /// The toolbar menu is disabled until the page has loaded and while it reloads.
    public var isMenuEnabled: Bool {
        detail != nil && !loadingState.isLoading
    }

    public var canOpenArchives: Bool {
        isLoggedIn && detail?.archiveURL != nil
    }

    public var torrentCount: Int {
        detail?.torrentCount ?? 0
    }

    public var isFavorited: Bool {
        detail?.isFavorited == true
    }

    /// The detail page carries 20 previews; "Show all" is offered only past them.
    public var showsAllPreviews: Bool {
        pageCount > 20
    }

    /// The search "Similar gallery" opens, once the page has loaded.
    public var similarGalleryKeyword: String? {
        detail.map(DetailSearchKeyword.similar(to:))
    }

    /// A synchronous lookup that observes the service, so chips update when the dictionary changes.
    public func translation(for chip: DetailTagChip) -> TagTranslationDisplay? {
        tagTranslations.display(forKey: chip.translationKey)
    }

    // MARK: Loading

    /// Fetches the page, and meanwhile shows what is stored and records the visit in the
    /// history. The request goes out first: preparing stored comments and tags takes tens of
    /// milliseconds that the network round trip does not have to wait for.
    ///
    /// Call from the view's `.task`. The work runs once per screen and outlives the call, so
    /// pushing a child (which ends the view's task) does not abandon a fetch halfway; later
    /// calls only refresh the login state and wait for that first load.
    public func load() async {
        isLoggedIn = client.cookies.didLogin
        if initialLoad == nil {
            openSignpost = PerformanceSignposts.begin(.galleryOpen)
            if settings.translatesTags {
                // Reads the stored dictionary once per launch; later calls return at once.
                Task { [tagTranslations] in await tagTranslations.load() }
            }
            followReadingProgress()
            record(gallery)
            initialLoad = tasks.run("load") { [weak self, database, gallery] in
                let fetch = self?.fetch()
                let stored = await StoredDetail.read(gid: gallery.gid, from: database)
                await self?.applyStored(stored)
                self?.scheduleIntent()
                await fetch?.value
                await self?.recording?.value
            }
        }
        await initialLoad?.value
    }

    /// Does nothing while a fetch is running.
    public func refetch() {
        fetch()
    }

    @discardableResult
    func fetch() -> Task<Void, Never>? {
        guard !loadingState.isLoading else { return nil }
        guard let galleryURL = gallery.galleryURL else {
            loadingState = .failed(.notFound)
            return nil
        }
        loadingState = .loading
        let client = client
        let gid = gallery.gid
        // The first fetch is inside `GalleryOpen`; a later one finds the interval ended, and
        // its answers mark nothing.
        let signpost = openSignpost
        return tasks.run("fetch") { [weak self] in
            let outcome = await Outcome.of {
                let request: @Sendable () async throws -> GalleryDetailResponse = {
                    try await client.galleryDetail(gid: gid, galleryURL: galleryURL)
                }
                guard let signpost else { return try await request() }
                return try await signpost.markingResponses(request)
            }
            var titles: GalleryTitles?
            if case .success(let response) = outcome {
                titles = await GalleryTitles.make(for: response.detail)
            }
            await self?.finishFetch(outcome, titles: titles)
        }
    }

    private func finishFetch(_ outcome: Outcome<GalleryDetailResponse>, titles: GalleryTitles?) async {
        switch outcome {
        case .cancelled:
            loadingState = .idle
            openSignpost?.end("cancelled")
        case .failure(let error):
            loadingState = .failed(error)
            openSignpost?.end("failed")
        case .success(let response):
            appliedFetches += 1
            let fetch = appliedFetches
            follow(response.galleryURL)
            apiKey = response.apiKey
            userStore.updateAPIKey(response.apiKey)
            setDetail(response.detail, titles: titles ?? self.titles)
            previewConfig = response.state.previewConfig ?? previewConfig
            setPreviewURLs(response.previewPage.previewURLs)
            loadingState = .idle
            openSignpost?.end()
            let saved = persist(response)
            handleGreeting(response.greeting)
            let comments = await CommentItem.make(from: response.state.comments)
            // The page was fetched again meanwhile (after a vote, say) and that page's
            // comments may already be in place.
            if fetch == appliedFetches {
                setComments(comments)
            }
            await setTags(response.state.tags)
            // The reader and the previews grid start from what is stored, so a load that has
            // returned has stored it.
            await saved.value
        }
    }

    /// If the page got here first, what is stored is older and is not applied.
    private func applyStored(_ stored: StoredDetail) async {
        // The observation may have answered first; its value is as new or newer.
        if readingProgress == nil {
            readingProgress = stored.state?.readingProgress ?? 0
        }
        guard appliedFetches == 0 else { return }
        if let detail = stored.detail, let titles = stored.titles {
            setDetail(detail, titles: titles)
            openSignpost?.event("Stored")
        }
        setPreviewURLs(stored.previewURLs)
        guard let state = stored.state else { return }
        previewConfig = state.previewConfig
        let comments = await CommentItem.make(from: state.comments)
        guard appliedFetches == 0 else { return }
        setComments(comments)
        await setTags(state.tags)
    }

    // MARK: Assignments

    private func setDetail(_ newValue: GalleryDetail, titles newTitles: GalleryTitles) {
        if detail != newValue {
            detail = newValue
        }
        if titles != newTitles {
            titles = newTitles
        }
        let rating = Int((newValue.userRating * 2).rounded())
        if userRating != rating {
            userRating = rating
        }
    }

    private func setPreviewURLs(_ urls: [Int: URL]) {
        guard !urls.isEmpty || previewURLs.isEmpty else { return }
        previewURLs = urls
        let thumbnails = PreviewThumbnail.sorted(urls)
        if previews != thumbnails {
            previews = thumbnails
        }
    }

    private func setComments(_ items: [CommentItem]) {
        if comments != items {
            comments = items
        }
    }

    /// The rows carry each tag's translation detail, which needs Markdown rendering, so it is
    /// prepared once per tag list off the main actor instead of when a context menu opens.
    private func setTags(_ newTags: [GalleryTag]) async {
        tags = newTags
        let details = await tagTranslations.details(forKeys: DetailTagRow.translationKeys(of: newTags))
        // A newer list may have arrived meanwhile.
        guard tags == newTags else { return }
        let rows = DetailTagRow.rows(for: newTags, details: details)
        if tagRows != rows {
            tagRows = rows
        }
    }

    // MARK: Side effects

    /// Not tied to the screen: what was fetched is kept even if the screen closes meanwhile.
    /// The detail page is the gallery's first preview page, so its pages are stored with their
    /// viewer links too, and the reader starts at the viewer page.
    private func persist(_ response: GalleryDetailResponse) -> Task<Void, Never> {
        Task { [database, logger] in
            do {
                try await database.saveDetail(response.detail, state: response.state)
            } catch {
                logger.error("Could not store the detail of a gallery: \(error)", category: "Detail")
            }
        }
    }

    /// Every greeting is stored; it is announced when it brought something and the New Dawn
    /// setting is on.
    private func handleGreeting(_ greeting: Greeting?) {
        guard let greeting else { return }
        userStore.updateGreeting(greeting)
        if !greeting.gainedNothing && settings.showsNewDawnGreeting {
            greetingToAnnounce = greeting
        }
    }

    public func greetingAnnounced() {
        greetingToAnnounce = nil
    }

    /// Runs what the opener asked for, after the push animation.
    private func scheduleIntent() {
        guard let intent = pendingIntent else { return }
        pendingIntent = nil
        tasks.run("intent") { [weak self, clock] in
            try? await clock.sleep(for: .milliseconds(750))
            guard !Task.isCancelled, let self else { return }
            switch intent {
            case .read(let page):
                // A link names a page, but the dock's pill is what is on screen.
                self.openReader(page: page, from: .readButton)
            case .comments(let commentID):
                self.destination = .comments(scrollTo: commentID)
            }
        }
    }
}

/// What the database holds for one gallery.
nonisolated struct StoredDetail: Sendable {
    var detail: GalleryDetail?
    var titles: GalleryTitles?
    var state: GalleryState?
    var previewURLs: [Int: URL]

    static func read(gid: String, from database: AppDatabase) async -> StoredDetail {
        async let detail = database.detail(gid: gid)
        async let state = database.state(gid: gid)
        async let pages = database.pages(gid: gid)
        var previewURLs = [Int: URL]()
        for page in (try? await pages) ?? [] {
            previewURLs[page.index] = page.previewURL
        }
        let stored = (try? await detail) ?? nil
        var titles: GalleryTitles?
        if let stored {
            titles = await GalleryTitles.make(for: stored)
        }
        return StoredDetail(
            detail: stored, titles: titles, state: (try? await state) ?? nil, previewURLs: previewURLs
        )
    }
}
