import Dependencies
import EhCore
import EhDatabase
import EhModels
import EhNetworking
import Foundation
import Observation

/// Commands `ReaderModel` sends to the reader engine.
public struct ReaderEngineCommands {
    public var reloadPage: (Int) -> Void
    public var reloadData: () -> Void
    public var scrollToPage: (Int) -> Void
    public var advance: () -> Bool
    public var reloadTranslation: (Int) -> Void
    public var setTranslationDisplay: (ReaderTranslationDisplay) -> Void

    public init(
        reloadPage: @escaping (Int) -> Void, reloadData: @escaping () -> Void,
        scrollToPage: @escaping (Int) -> Void, advance: @escaping () -> Bool,
        reloadTranslation: @escaping (Int) -> Void = { _ in },
        setTranslationDisplay: @escaping (ReaderTranslationDisplay) -> Void = { _ in }
    ) {
        self.reloadPage = reloadPage
        self.reloadData = reloadData
        self.scrollToPage = scrollToPage
        self.advance = advance
        self.reloadTranslation = reloadTranslation
        self.setTranslationDisplay = setTranslationDisplay
    }
}

/// Host model for reading one gallery: restores cached page metadata, drives `ReaderPageResolver`,
/// publishes control-panel state, and hosts `ReaderTranslationModel`.
@Observable
public final class ReaderModel {
    nonisolated public enum Destination: Identifiable, Hashable, Sendable {
        case settings
        case share(URL)
        case translationDownload
        case translationSettings

        public var id: Self { self }
    }

    nonisolated public enum Notice: Sendable, Equatable {
        case copiedToClipboard
        case savedToPhotoLibrary
        case error
    }

    public let gallery: Gallery
    public let pageCount: Int

    // MARK: Observable state

    public private(set) var isReady = false
    public private(set) var initialPage = 1
    public internal(set) var currentPage = 1
    public internal(set) var sliderPage = 1
    public var showsPanel = false
    public internal(set) var showsSliderPreview = false
    public internal(set) var autoPlay: ReaderAutoPlayPolicy = .off
    public var isLiveTextEnabled = false
    public var translationNote: PageTranslationDeviceRefusal?
    public var destination: Destination? {
        didSet {
            if destination != nil { setAutoPlay(.off) }
        }
    }
    public var notice: Notice?
    public internal(set) var previewURLs: [Int: URL] = [:]
    public var previewStripLength = 3
    public private(set) var timeToFirstPage: Duration?
    public internal(set) var isAtEnd = false
    public internal(set) var failedPageCount = 0
    public internal(set) var currentPageHasImage = false
    public internal(set) var parsedTitles: ReaderParsedTitles?
    var detail: GalleryDetail?
    public let translation: ReaderTranslationModel

    // MARK: Engine & internals

    @ObservationIgnored public var engine: ReaderEngineCommands?
    @ObservationIgnored public var hasTrailer = false

    @ObservationIgnored let resolver: ReaderPageResolver
    @ObservationIgnored let writer: ReaderPageWriter
    @ObservationIgnored let previews: ReaderPreviewLoader
    @ObservationIgnored private let requestedPage: Int?
    @ObservationIgnored var aspectRatios: [Int: CGFloat] = [:]
    @ObservationIgnored var sizedPages: Set<Int> = []
    @ObservationIgnored var staleCandidates: Set<Int> = []
    @ObservationIgnored var failedImagePages: Set<Int> = []
    /// Pages currently failed in `resolver`, maintained in O(1) to avoid O(N) scans.
    @ObservationIgnored var failedResolvedPages: Set<Int> = []
    @ObservationIgnored public internal(set) var pageSummary = ReaderPageSummary()
    @ObservationIgnored private var openedAt: ContinuousClock.Instant?
    @ObservationIgnored private var openSignpost: PerformanceInterval?
    @ObservationIgnored private(set) var isClosed = false
    @ObservationIgnored var autoPlayTask: Task<Void, Never>?
    @ObservationIgnored var previewDebounce: Task<Void, Never>?
    @ObservationIgnored var actionTasks: [Int: Task<Void, Never>] = [:]
    @ObservationIgnored var lastActionID = 0
    @ObservationIgnored var sharedFile: URL?

    @ObservationIgnored @Dependency(\.database) private var database
    @ObservationIgnored @Dependency(\.settings) private var settings
    @ObservationIgnored @Dependency(\.applicationClient) var application
    @ObservationIgnored @Dependency(\.clipboardClient) var clipboard
    @ObservationIgnored @Dependency(\.photoLibraryClient) var photoLibrary
    @ObservationIgnored @Dependency(\.imageCacheClient) var imageCache
    @ObservationIgnored @Dependency(\.continuousClock) var clock
    @ObservationIgnored @Dependency(\.appLogger) private var logger

    public init(gallery: Gallery, initialPage: Int? = nil, detail: GalleryDetail? = nil) {
        @Dependency(\.ehClient) var client
        @Dependency(\.database) var database
        @Dependency(\.continuousClock) var clock
        @Dependency(\.appLogger) var logger
        self.gallery = gallery
        self.detail = detail
        pageCount = max(gallery.pageCount, 0)
        requestedPage = initialPage
        let previews = ReaderPreviewLoader(galleryURL: gallery.galleryURL, client: client)
        self.previews = previews
        resolver = ReaderPageResolver(gallery: gallery, client: client) { [previews] number in
            try await previews.page(number)
        }
        writer = ReaderPageWriter(gid: gallery.gid, database: database, clock: clock, logger: logger)
        translation = ReaderTranslationModel(gid: gallery.gid, pageCount: pageCount)
        resolver.onEvent = { [weak self] in self?.handle($0) }
        previews.onLoad = { [weak self] in self?.previewPageDidLoad($0, previewPage: $1) }
        translation.host = self
    }

    // MARK: Lifecycle

    public func start() async {
        guard !isReady, !isClosed else { return }
        openedAt = .now
        openSignpost = PerformanceSignposts.begin(.readerOpen)
        if settings.enablesLandscape {
            application.setOrientationLock(.unlocked)
        }
        let database = database
        let gid = gallery.gid
        async let storedPages = database.pages(gid: gid)
        async let storedState = database.readingState(gid: gid)
        let pages = (try? await storedPages) ?? []
        let state = try? await storedState
        guard !isClosed, !isReady else { return }
        restore(pages: pages, state: state)
        isReady = true
        if detail == nil, let stored = try? await database.detail(gid: gid), !isClosed {
            detail = stored
        }
        await parseTitles()
    }

    public func close() {
        guard !isClosed else { return }
        isClosed = true
        openSignpost?.end("closed")
        setAutoPlay(.off)
        previewDebounce?.cancel()
        resolver.stop()
        previews.stop()
        translation.close()
        for task in actionTasks.values { task.cancel() }
        actionTasks = [:]
        writer.flush()
        removeSharedFile()
        if !application.isPad() {
            application.setOrientationLock(.portrait)
        }
    }

    public func enablesLandscapeDidChange(_ isEnabled: Bool) {
        guard !isClosed, !application.isPad() else { return }
        application.setOrientationLock(isEnabled ? .unlocked : .portrait)
    }

    public var showsLandscapeSetting: Bool { !application.isPad() }

    func waitUntilSaved() async {
        await writer.waitUntilWritten()
    }

    private func restore(pages: [GalleryPage], state: ReadingState?) {
        var links: [Int: URL] = [:]
        var images: [Int: PageImage] = [:]
        var restoredPreviews: [Int: URL] = [:]
        restoredPreviews.reserveCapacity(pages.count)
        for page in pages where page.index >= 1 && page.index <= pageCount {
            links[page.index] = page.pageURL
            if let imageURL = page.imageURL {
                images[page.index] = PageImage(
                    index: page.index, imageURL: imageURL, originalImageURL: page.originalImageURL
                )
            }
            if let width = page.imageWidth, let height = page.imageHeight, width > 0, height > 0 {
                aspectRatios[page.index] = CGFloat(width) / CGFloat(height)
                sizedPages.insert(page.index)
            }
            if let previewURL = page.previewURL {
                restoredPreviews[page.index] = previewURL
            }
        }
        if !restoredPreviews.isEmpty {
            previewURLs = restoredPreviews
        }
        staleCandidates = Set(images.keys)
        resolver.restore(previewConfig: state?.previewConfig, links: links, images: images)

        let savedProgress = state?.readingProgress ?? 0
        let page = min(max(requestedPage ?? savedProgress, 1), max(pageCount, 1))
        initialPage = page
        currentPage = page
        sliderPage = page
        resolver.setFocus(page)
        if requestedPage != nil, page != savedProgress {
            writer.setProgress(page)
        }
        refreshCurrentPageHasImage()
    }

    // MARK: Engine data source & events

    public func pageState(at page: Int) -> ReaderPageState { resolver.state(of: page) }
    public func aspectRatio(at page: Int) -> CGFloat? { aspectRatios[page] }

    public func currentPageDidChange(_ page: Int) {
        guard page != currentPage else { return }
        currentPage = page
        if !showsSliderPreview {
            sliderPage = page
        }
        resolver.setFocus(page)
        writer.setProgress(page)
        refreshCurrentPageHasImage()
        translation.currentPageDidChange()
        if autoPlay != .off, page >= pageCount, !hasTrailer {
            setAutoPlay(.off)
        }
    }

    public func pagesNeeded(_ pages: [Int]) { resolver.need(pages) }
    public func pagesNoLongerNeeded(_ pages: [Int]) { resolver.release(pages) }

    public func imageDidLoad(page: Int, pixelSize: CGSize) {
        if failedImagePages.remove(page) != nil {
            refreshFailedPageCount()
        }
        staleCandidates.remove(page)
        noteFirstPage()
        guard pixelSize.width > 0, pixelSize.height > 0 else { return }
        let ratio = pixelSize.width / pixelSize.height
        let known = aspectRatios[page]
        aspectRatios[page] = ratio
        if let known, sizedPages.contains(page), abs(known - ratio) <= known * 0.005 { return }
        sizedPages.insert(page)
        writer.add(GalleryPage(
            gid: gallery.gid, index: page,
            imageWidth: Int(pixelSize.width.rounded()), imageHeight: Int(pixelSize.height.rounded())
        ))
    }

    public func imageDidFail(page: Int) {
        if staleCandidates.remove(page) != nil {
            resolver.resolveAgain(page)
        } else {
            failedImagePages.insert(page)
            refreshFailedPageCount()
        }
    }

    public func retry(page: Int) {
        if failedImagePages.remove(page) != nil {
            resolver.refetch(page)
        } else {
            resolver.retry(page)
        }
        refreshFailedPageCount()
    }

    public func togglePanel() { showsPanel.toggle() }

    private func handle(_ event: ReaderPageResolver.Event) {
        switch event {
        case .resolved(let image):
            let wasFailed = failedImagePages.remove(image.index) != nil
            let wasResolvedFailed = failedResolvedPages.remove(image.index) != nil
            staleCandidates.remove(image.index)
            writer.add(GalleryPage(
                gid: gallery.gid, index: image.index,
                imageURL: image.imageURL, originalImageURL: image.originalImageURL
            ))
            if wasFailed || wasResolvedFailed {
                refreshFailedPageCount()
            }
            pageDidChange(image.index)
            engine?.reloadPage(image.index)
            translation.pageDidResolve(image.index)
        case .failed(let page, _):
            failedResolvedPages.insert(page)
            refreshFailedPageCount()
            pageDidChange(page)
            engine?.reloadPage(page)
        case .updated(let page):
            failedResolvedPages.remove(page)
            refreshFailedPageCount()
            pageDidChange(page)
            engine?.reloadPage(page)
        }
    }

    private func noteFirstPage() {
        guard timeToFirstPage == nil, let openedAt else { return }
        let elapsed = ContinuousClock.now - openedAt
        timeToFirstPage = elapsed
        openSignpost?.end()
        translationFirstPageDidShow()
        let milliseconds = Int(elapsed / .milliseconds(1))
        logger.info("First page shown after \(milliseconds) ms", category: "Reader")
    }
}

// MARK: - Page translation seam (ReaderTranslationHost)

extension ReaderModel: ReaderTranslationHost {
    public var translationAvailability: ReaderTranslationAvailability {
        translation.availability(isOtherLanguage: isMarkedOtherLanguage)
    }

    public func toggleTranslation() {
        switch translationAvailability {
        case .unavailable:
            return
        case .notCapable(let refusal) where !translation.isOn && translation.isRefusalSettled:
            translationNote = refusal
        case .needsModels, .installing, .ready, .notCapable:
            translation.press()
        }
    }

    public func retryTranslation() { translation.retryFailedPagesOnScreen() }
    public var translationDisplay: ReaderTranslationDisplay { translation.display }

    public func translationOverlay(at page: Int) -> PageTranslationOverlay? {
        translation.overlay(at: page)
    }

    public func translationOverlayDidFail(page: Int) {
        translation.overlayDidFail(page: page)
    }

    public func pagesOnScreenDidChange(_ pages: [Int]) {
        translation.pagesOnScreenDidChange(pages)
    }

    var isMarkedOtherLanguage: Bool {
        let titles = [parsedTitles?.title, parsedTitles?.japaneseTitle].compactMap(\.self)
        return ReaderTranslationLanguage.isOtherLanguage(site: detail?.language ?? gallery.language, titles: titles)
    }

    func translationFirstPageDidShow() {
        translation.firstPageDidShow(isOtherLanguage: isMarkedOtherLanguage)
    }

    func translationImageURL(of page: Int) -> URL? {
        if case .image(let url) = pageState(at: page) { return url }
        return nil
    }

    func translationNeedsModels() { destination = .translationDownload }

    func translationNotCapable(_ refusal: PageTranslationDeviceRefusal) {
        translationNote = refusal
    }
}
