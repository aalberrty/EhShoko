import Dependencies
import EhCore
import EhDatabase
import EhModels
import EhNetworking
import EhParser
import Foundation
import Observation

/// Gallery detail screen model: loads stored snapshot, fetches fresh page, observes reading progress,
/// and performs gallery operations.
@Observable
public final class GalleryDetailModel {
    public internal(set) var gallery: Gallery

    // MARK: Content

    public private(set) var detail: GalleryDetail?
    public private(set) var titles: GalleryTitles
    public private(set) var tagRows: [DetailTagRow] = []
    public private(set) var isTranslated: Bool
    public private(set) var parodies: [String]
    public private(set) var totalTagCount = 0
    public private(set) var previews: [PreviewThumbnail] = []
    public private(set) var comments: [CommentItem] = []
    /// Comments ordered with the uploader's comment first, computed once whenever `comments` changes.
    public private(set) var commentsUploaderFirst: [CommentItem] = []
    public private(set) var loadingState: LoadingState = .idle

    @ObservationIgnored public private(set) var previewURLs: [Int: URL] = [:]
    @ObservationIgnored public private(set) var previewConfig: PreviewConfig?

    // MARK: Account & interaction

    public private(set) var isLoggedIn = false
    @ObservationIgnored public private(set) var apiKey = ""

    public var userRating = 0
    public internal(set) var showsRatingControl = false
    public internal(set) var ratingCommitCount = 0
    public internal(set) var isFavoriteInFlight = false
    public internal(set) var isRatingInFlight = false
    public internal(set) var unfavoriteCount = 0
    public internal(set) var operationError: AppError?
    public internal(set) var operationErrorCount = 0
    public var destination: DetailDestination?
    public internal(set) var readerOrigin: ReaderOrigin = .readButton
    public internal(set) var feedback: OperationFeedback?
    public private(set) var greetingToAnnounce: Greeting?
    public internal(set) var favoriteReport: FavoriteReport?
    public internal(set) var readingProgress: Int?
    var optimisticFavorite: Bool?

    // MARK: Plumbing

    @ObservationIgnored var tags: [GalleryTag] = []
    @ObservationIgnored var committedUserRating = 0
    @ObservationIgnored private var rawComments: [GalleryComment] = []
    @ObservationIgnored var feedbackCounter = FeedbackCounter()
    @ObservationIgnored var reportCounter = FavoriteReport.Counter()
    @ObservationIgnored var lastOperation: Task<Void, Never>?
    @ObservationIgnored let tasks = ModelTasks()
    @ObservationIgnored private var pendingIntent: DetailIntent?
    @ObservationIgnored private var initialLoad: Task<Void, Never>?
    @ObservationIgnored var recording: Task<Void, Never>?
    @ObservationIgnored private var persisting: Task<Void, Never>?
    @ObservationIgnored private var appliedFetches = 0
    @ObservationIgnored private var openSignpost: PerformanceInterval?
    static weak var tagDetailOwner: GalleryDetailModel?

    @ObservationIgnored @Dependency(\.ehClient) var client
    @ObservationIgnored @Dependency(\.accountSession) var accountSession
    @ObservationIgnored @Dependency(\.database) var database
    @ObservationIgnored @Dependency(\.settings) var settings
    @ObservationIgnored @Dependency(\.userStore) var userStore
    @ObservationIgnored @Dependency(\.continuousClock) var clock
    @ObservationIgnored @Dependency(\.tagTranslationService) private var tagTranslations
    @ObservationIgnored @Dependency(\.appLogger) private var logger

    public init(gallery: Gallery, intent: DetailIntent? = nil) {
        self.gallery = gallery
        titles = GalleryTitles(title: gallery.title)
        isTranslated = Self.checkTranslated(gallery.tags)
        parodies = Self.extractParodies(gallery.tags)
        pendingIntent = intent
    }

    // MARK: Derived

    public var uploader: String? { detail?.uploader ?? gallery.uploader }
    public var pageCount: Int { detail?.pageCount ?? gallery.pageCount }
    public var isMenuEnabled: Bool { detail != nil }
    public var canOpenArchives: Bool { isLoggedIn && detail?.archiveURL != nil }
    public var torrentCount: Int { detail?.torrentCount ?? 0 }
    public var isFavorited: Bool { optimisticFavorite ?? (detail?.isFavorited == true) }
    public var showsAllPreviews: Bool { pageCount > 20 }
    public var similarGalleryKeyword: String? { detail.map(DetailSearchKeyword.similar(to:)) }
    public var tagTranslationRevision: Int { tagTranslations.revision }

    public func translation(for chip: DetailTagChip) -> TagTranslationDisplay? {
        tagTranslations.display(forKey: chip.translationKey)
    }

    /// Returns the latest loaded tags without registering an `@Observable` dependency on `tagRows`.
    public func creditTags() -> [GalleryTag] {
        tags.isEmpty ? gallery.tags : tags
    }

    public static func tagDetailModel(for detail: TagDetail) -> GalleryDetailModel? {
        guard let owner = tagDetailOwner,
              owner.tagRows.contains(where: { $0.chips.contains { $0.detail == detail } })
        else { return nil }
        return owner
    }

    public func refreshAccountState() {
        let loggedIn = accountSession.isLoggedIn
        guard loggedIn != isLoggedIn else { return }
        isLoggedIn = loggedIn
        guard initialLoad != nil else { return }
        if loadingState.isLoading {
            tasks.cancel("fetch")
            loadingState = .idle
        }
        Task { [weak self] in self?.refetch() }
    }

    // MARK: Loading

    public func load() async {
        isLoggedIn = client.cookies.didLogin
        if initialLoad == nil {
            openSignpost = PerformanceSignposts.begin(.galleryOpen)
            if settings.translatesTags {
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
        let signpost = openSignpost
        return tasks.run("fetch") { [weak self] in
            let outcome = await Outcome.of {
                let request: @Sendable () async throws -> GalleryDetailResponse = {
                    try await client.galleryDetail(gid: gid, galleryURL: galleryURL)
                }
                guard let signpost else { return try await request() }
                return try await signpost.markingResponses(request)
            }
            await self?.finishFetch(outcome)
        }
    }

    private func finishFetch(_ outcome: Outcome<GalleryDetailResponse>) async {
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
            // Prepare titles & comments off-actor (skipping both when cached values match)
            // before committing observable state in a single main-actor turn.
            let responseJapanese = response.detail.jpnTitle.flatMap { $0.isEmpty ? nil : $0 }
            let needsTitles = response.detail.title != titles.title || responseJapanese != titles.japaneseTitle
            let needsComments = response.state.comments != rawComments
            let preparedTitles: GalleryTitles
            let preparedComments: [CommentItem]
            if needsTitles || needsComments {
                async let computedTitles = Self.prepareTitles(for: response.detail, needed: needsTitles)
                async let computedComments = Self.prepareComments(response.state.comments, needed: needsComments)
                let (newTitles, newComments) = await (computedTitles, computedComments)
                guard fetch == appliedFetches else { return }
                preparedTitles = newTitles ?? titles
                preparedComments = newComments ?? comments
            } else {
                preparedTitles = titles
                preparedComments = comments
            }
            commitFetch(response, titles: preparedTitles, comments: preparedComments)
            let saved = persist(response)
            handleGreeting(response.greeting)
            await setTags(response.state.tags)
            await saved.value
        }
    }

    private func commitFetch(
        _ response: GalleryDetailResponse, titles newTitles: GalleryTitles, comments newComments: [CommentItem]
    ) {
        follow(response.galleryURL)
        apiKey = response.apiKey
        userStore.updateAPIKey(response.apiKey)
        setDetail(response.detail, titles: newTitles)
        previewConfig = response.state.previewConfig ?? previewConfig
        setPreviewURLs(response.previewPage.previewURLs)
        rawComments = response.state.comments
        setComments(newComments)
        loadingState = .idle
        openSignpost?.end()
    }

    private func applyStored(_ stored: StoredDetail) async {
        if readingProgress == nil {
            readingProgress = stored.state?.readingProgress ?? 0
        }
        guard appliedFetches == 0 else { return }
        let storedComments = stored.state?.comments ?? []
        let storedTags = stored.state?.tags ?? []
        // Prepare comments and tag details concurrently off-actor so the cached view commits once.
        async let preparedComments = Self.prepareComments(storedComments, needed: !storedComments.isEmpty)
        async let tagDetails = prepareTagDetails(for: storedTags)
        let (commentItems, details) = await (preparedComments, tagDetails)
        guard appliedFetches == 0 else { return }
        if let detail = stored.detail, let titles = stored.titles {
            setDetail(detail, titles: titles)
            openSignpost?.event("Stored")
        }
        setPreviewURLs(stored.previewURLs)
        guard let state = stored.state else { return }
        previewConfig = state.previewConfig
        rawComments = storedComments
        setComments(commentItems ?? [])
        tags = storedTags
        updateTagRows(DetailTagRow.rows(for: storedTags, details: details))
    }

    private func prepareTagDetails(for tags: [GalleryTag]) async -> [String: TagDetail] {
        guard !tags.isEmpty else { return [:] }
        return await tagTranslations.details(forKeys: DetailTagRow.translationKeys(of: tags))
    }

    private nonisolated static func prepareTitles(for detail: GalleryDetail, needed: Bool) async -> GalleryTitles? {
        guard needed else { return nil }
        return await GalleryTitles.make(for: detail)
    }

    private nonisolated static func prepareComments(
        _ comments: [GalleryComment], needed: Bool
    ) async -> [CommentItem]? {
        guard needed else { return nil }
        return await CommentItem.make(from: comments)
    }

    // MARK: Assignments & side effects

    private func setDetail(_ newValue: GalleryDetail, titles newTitles: GalleryTitles) {
        if !isFavoriteInFlight { optimisticFavorite = nil }
        if detail != newValue { detail = newValue }
        if titles != newTitles { titles = newTitles }
        if !isRatingInFlight {
            let rating = Int((newValue.userRating * 2).rounded())
            committedUserRating = rating
            if userRating != rating { userRating = rating }
        }
    }

    private func setPreviewURLs(_ urls: [Int: URL]) {
        guard !urls.isEmpty || previewURLs.isEmpty else { return }
        previewURLs = urls
        let thumbnails = PreviewThumbnail.sorted(urls)
        if previews != thumbnails { previews = thumbnails }
    }

    private func setComments(_ items: [CommentItem]) {
        guard comments != items else { return }
        comments = items
        if let index = items.firstIndex(where: \.isUploaderComment), index > 0 {
            var reordered = items
            reordered.insert(reordered.remove(at: index), at: 0)
            commentsUploaderFirst = reordered
        } else {
            commentsUploaderFirst = items
        }
    }

    private func setTags(_ newTags: [GalleryTag]) async {
        guard newTags != tags else { return }
        tags = newTags
        let details = await tagTranslations.details(forKeys: DetailTagRow.translationKeys(of: newTags))
        guard tags == newTags else { return }
        updateTagRows(DetailTagRow.rows(for: newTags, details: details))
    }

    private func updateTagRows(_ rows: [DetailTagRow]) {
        if tagRows != rows { tagRows = rows }
        let source = tags.isEmpty ? gallery.tags : tags
        let translated = Self.checkTranslated(source)
        if isTranslated != translated { isTranslated = translated }
        let newParodies = Self.extractParodies(source)
        if parodies != newParodies { parodies = newParodies }
        let count = rows.reduce(0) { $0 + $1.chips.count }
        if totalTagCount != count { totalTagCount = count }
    }

    private static func checkTranslated(_ tags: [GalleryTag]) -> Bool {
        tags.contains { tag in
            tag.namespace == .language && tag.contents.contains { $0.text == "translated" }
        }
    }

    private static func extractParodies(_ tags: [GalleryTag]) -> [String] {
        tags.first { $0.namespace == .parody }?.contents.map(\.firstLetterCapitalizedText) ?? []
    }

    private func persist(_ response: GalleryDetailResponse) -> Task<Void, Never> {
        let previous = persisting
        let task = Task { [database, logger] in
            await previous?.value
            do {
                try await database.saveDetail(response.detail, state: response.state)
            } catch {
                logger.error("Could not store the detail of a gallery: \(error)", category: "Detail")
            }
        }
        persisting = task
        return task
    }

    private func handleGreeting(_ greeting: Greeting?) {
        guard let greeting else { return }
        userStore.updateGreeting(greeting)
        if !greeting.gainedNothing && settings.showsNewDawnGreeting {
            greetingToAnnounce = greeting
        }
    }

    public func greetingAnnounced() { greetingToAnnounce = nil }

    private func scheduleIntent() {
        guard let intent = pendingIntent else { return }
        pendingIntent = nil
        tasks.run("intent") { [weak self, clock] in
            try? await clock.sleep(for: .milliseconds(750))
            guard !Task.isCancelled, let self else { return }
            switch intent {
            case .read(let page):
                self.openReader(page: page, from: .readButton)
            case .comments(let commentID):
                self.destination = .comments(scrollTo: commentID)
            }
        }
    }
}

// MARK: - History & reading progress

extension GalleryDetailModel {
    func record(_ gallery: Gallery) {
        let previous = recording
        recording = Task { [database] in
            await previous?.value
            try? await database.recordOpened(gallery)
        }
    }

    func follow(_ galleryURL: URL?) {
        guard let galleryURL, galleryURL != gallery.galleryURL else { return }
        gallery = gallery.moved(to: galleryURL)
        record(gallery)
    }

    public var readingStatus: GalleryReadingStatus {
        GalleryReadingStatus(progress: readingProgress ?? 0, pageCount: pageCount)
    }

    public func read() {
        switch readingStatus {
        case .finished: openReader(page: 1, from: .readButton)
        case .unread, .inProgress: openReader(page: nil, from: .readButton)
        }
    }

    func followReadingProgress() {
        let progress = database.observeReadingProgress(gid: gallery.gid)
        tasks.run("readingProgress") { [weak self] in
            do {
                for try await value in progress {
                    guard let self else { return }
                    if readingProgress != value { readingProgress = value }
                }
            } catch {}
        }
    }
}

/// Reading progress status for the detail screen's Read button.
nonisolated public enum GalleryReadingStatus: Hashable, Sendable {
    case unread
    case inProgress(page: Int)
    case finished

    public init(progress: Int, pageCount: Int) {
        if progress <= 0 {
            self = .unread
        } else if pageCount > 0, progress >= pageCount {
            self = .finished
        } else {
            self = .inProgress(page: progress)
        }
    }
}

/// Snapshot of stored database fields for a gallery detail screen.
nonisolated struct StoredDetail: Sendable {
    var detail: GalleryDetail?
    var titles: GalleryTitles?
    var state: GalleryState?
    var previewURLs: [Int: URL]

    static func read(gid: String, from database: AppDatabase) async -> StoredDetail {
        async let detail = database.detail(gid: gid)
        async let state = database.state(gid: gid)
        async let previewURLs = database.previewURLs(gid: gid)
        let stored = (try? await detail) ?? nil
        var titles: GalleryTitles?
        if let stored {
            titles = await GalleryTitles.make(for: stored)
        }
        return StoredDetail(
            detail: stored, titles: titles, state: (try? await state) ?? nil,
            previewURLs: (try? await previewURLs) ?? [:]
        )
    }
}
