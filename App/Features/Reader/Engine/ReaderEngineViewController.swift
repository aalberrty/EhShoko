import EhFeatures
import EhModels
import UIKit

/// Core UIKit reader engine coordinating reading modes, prefetching, translation overlays,
/// trailing closing page slot, gestures, and memory-warning cleanup.
final class ReaderEngineViewController: UIViewController {
    weak var dataSource: (any ReaderEngineDataSource)? {
        didSet { if dataSource !== oldValue { reloadData() } }
    }
    weak var delegate: (any ReaderEngineDelegate)?

    private(set) var configuration: ReaderConfiguration
    private(set) var currentPage: Int
    private(set) var content: (any ReaderContentView)?
    private(set) var hasTrailer = false

    private var pageCount = 0
    private var failedPageCount = 0
    private var registry = ReaderPageRegistry()
    private var viewportSize = CGSize.zero
    // Written once in `viewDidLoad` on MainActor and removed only in `deinit` once unreferenced.
    nonisolated(unsafe) private var memoryWarningObserver: (any NSObjectProtocol)?

    // Used by `ReaderEngineViewController+Features.swift`.
    var isTrailerCurrent = false
    var staysOnTrailer = false
    var trailer: ReaderTrailerView?
    var hasSettledFirstPage = false
    var translation = ReaderEngineTranslation()

    #if DEBUG || HARNESS
    var probe: ((ReaderEngineProbeEvent) -> Void)?
    #endif

    private let prefetcher = ReaderPrefetcher()
    private let gestures = ReaderGestureController()

    init(configuration: ReaderConfiguration, initialPage: Int = 1) {
        self.configuration = configuration
        currentPage = max(initialPage, 1)
        super.init(nibName: nil, bundle: nil)

        prefetcher.pageState = { [weak self] page in self?.dataSource?.pageState(at: page) ?? .pending }
        prefetcher.onNeedPages = { [weak self] pages in self?.delegate?.readerNeedsPages(pages) }
        prefetcher.onReleasePages = { [weak self] pages in self?.delegate?.readerNoLongerNeedsPages(pages) }
        prefetcher.onPixelSize = { [weak self] page, size in
            self?.setAspectRatio(size.width / size.height, forPage: page)
        }
        gestures.onSingleTap = { [weak self] point in self?.handleSingleTap(at: point) }
        gestures.onDoubleTap = { [weak self] point in self?.handleDoubleTap(at: point) }
        gestures.shouldHandleTap = { [weak self] point in self?.liveTextWantsTouch(at: point) != true }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    deinit {
        if let memoryWarningObserver {
            NotificationCenter.default.removeObserver(memoryWarningObserver)
        }
    }

    // MARK: Commands

    func apply(_ newConfiguration: ReaderConfiguration) {
        guard newConfiguration != configuration else { return }
        let liveTextChanged = newConfiguration.isLiveTextEnabled != configuration.isLiveTextEnabled
        configuration = newConfiguration
        updateContent()
        if liveTextChanged {
            content?.forEachPageView { $0.setLiveTextEnabled(newConfiguration.isLiveTextEnabled) }
        }
    }

    func reloadData() {
        pageCount = max(dataSource?.pageCount ?? 0, 0)
        hasTrailer = pageCount > 0 && dataSource?.hasTrailer == true
        if !hasTrailer { discardTrailer() }
        let dataSource = dataSource
        registry.reset(pageCount: pageCount) { dataSource?.aspectRatio(at: $0) }
        prefetcher.reset()
        failedPageCount = dataSource?.failedPageCount ?? 0
        translation.failedPages = []
        translation.pagesOnScreen = []
        trailer?.removeFromSuperview()
        content?.removeFromSuperview()
        content = nil
        if pageCount > 0, currentPage > pageCount {
            contentDidChangeCurrentPage(pageCount)
        }
        updateContent()
    }

    func reloadPage(_ page: Int) {
        guard page >= 1, page <= pageCount else { return }
        registry.clearFailedImage(forPage: page)
        setAspectRatio(dataSource?.aspectRatio(at: page), forPage: page)
        updateFailedPageCount()
        if let pageView = content?.pageView(forPage: page) {
            let shown = pageContent(for: page)
            pageView.setContent(shown)
            if shown.isResolutionFailure, page == currentPage {
                firstPageDidSettle()
            }
        }
        prefetcher.pageDidChange(page)
    }

    func scrollToPage(_ page: Int, animated: Bool) {
        let page = pageCount > 0 ? min(max(page, 1), pageCount) : max(page, 1)
        if let content, pageCount > 0 {
            content.scroll(toPage: page, animated: animated)
            contentDidChangeCurrentPage(content.currentPage)
            contentDidChangeTrailer(content.trailerState)
        } else {
            contentDidChangeCurrentPage(page)
        }
    }

    @discardableResult
    func advance(animated: Bool) -> Bool {
        content?.advance(by: 1, animated: animated) ?? false
    }

    override func preferredContentSizeDidChange(forChildContentContainer container: any UIContentContainer) {
        super.preferredContentSizeDidChange(forChildContentContainer: container)
        guard container === trailer?.controller else { return }
        (content as? ReaderStripView)?.trailerFittingHeightDidChange()
    }

    // MARK: View Lifecycle & Memory Pressure

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .readerBackground
        view.clipsToBounds = true
        gestures.install(on: view)
        memoryWarningObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleMemoryWarning() }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let size = view.bounds.size
        guard size != viewportSize, size.width > 0, size.height > 0 else { return }
        viewportSize = size
        updateContent()
    }

    private func handleMemoryWarning() {
        prefetcher.cancelPredecodes()
        content?.drainPools()
    }

    private var dualPageViewportSize: CGSize {
        // Check the unshrunken window bounds so opening Ledger's sheet on portrait phones
        // (which shrinks `viewportSize.height`) never flips into dual-page mode or busts cache.
        if let windowSize = view.window?.bounds.size, windowSize.width > 0, windowSize.height > 0 {
            return windowSize
        }
        return viewportSize
    }

    private func updateContent() {
        guard isViewLoaded, viewportSize.width > 0, viewportSize.height > 0 else { return }
        if configuration.direction.isPaged {
            let paged = (content as? ReaderPagedView) ?? install(ReaderPagedView(configuration: configuration))
            paged.apply(configuration)
            let spreads = ReaderSpreadLayout(
                pageCount: pageCount, isDualPage: configuration.usesDualPage(in: dualPageViewportSize),
                exceptCover: configuration.exceptCover, hasTrailer: hasTrailer
            )
            paged.setLayout(
                viewportSize: viewportSize, spreads: spreads,
                rightToLeft: configuration.direction == .rightToLeft, showing: currentPage,
                onTrailer: staysOnTrailer
            )
        } else {
            let strip = (content as? ReaderStripView) ?? install(
                ReaderStripView(
                    configuration: configuration, pageCount: pageCount, showing: currentPage,
                    hasTrailer: hasTrailer, onTrailer: staysOnTrailer
                )
            )
            strip.apply(configuration)
            strip.setViewportSize(viewportSize)
        }
        if let content {
            contentDidChangeCurrentPage(content.currentPage)
            contentDidChangeTrailer(content.trailerState)
        }
        updatePrefetch()
    }

    private func install<Content: ReaderContentView>(_ newContent: Content) -> Content {
        trailer?.removeFromSuperview()
        content?.removeFromSuperview()
        newContent.host = self
        view.insertSubview(newContent, at: 0)
        content = newContent
        return newContent
    }

    // MARK: Pages & Taps

    private func pageContent(for page: Int) -> ReaderPageContent {
        #if DEBUG || HARNESS
        probe?(.pageContent(page: page))
        #endif
        return switch dataSource?.pageState(at: page) ?? .pending {
        case .pending:
            .pending
        case .failed:
            .resolutionFailed(dataSource?.failureReason(at: page))
        case .image(let url):
            registry.imageFailure(page: page, url: url).map { ReaderPageContent.imageFailed($0.reason) } ?? .image(url)
        }
    }

    private func updateFailedPageCount() {
        let count = dataSource?.failedPageCount ?? 0
        guard count != failedPageCount else { return }
        failedPageCount = count
        content?.forEachPageView { $0.setFailedPageCount(count) }
    }

    private func setAspectRatio(_ ratio: CGFloat?, forPage page: Int) {
        if registry.setAspectRatio(ratio, forPage: page) {
            content?.aspectRatioDidChange(forPage: page)
        }
    }

    private func updatePrefetch() {
        #if DEBUG || HARNESS
        probe?(.prefetch(visible: content?.visiblePages, loaded: content?.loadedPages))
        #endif
        prefetcher.update(
            visible: content?.visiblePages, loaded: content?.loadedPages,
            pageCount: pageCount, limit: configuration.prefetchLimit,
            decodeTarget: content?.prefetchDecodeTarget, displayScale: traitCollection.displayScale
        )
    }

    private func handleSingleTap(at point: CGPoint) {
        switch ReaderTapZone.action(atX: point.x, width: view.bounds.width, direction: configuration.direction) {
        case .previousPage:
            if content?.advance(by: -1, animated: true) != true {
                delegate?.readerDidTapToTogglePanel()
            }
        case .nextPage:
            if content?.advance(by: 1, animated: true) != true {
                delegate?.readerDidTapToTogglePanel()
            }
        case .togglePanel:
            delegate?.readerDidTapToTogglePanel()
        }
    }

    private func handleDoubleTap(at point: CGPoint) {
        guard let content else { return }
        content.toggleZoom(at: content.convert(point, from: view))
    }

    private func liveTextWantsTouch(at point: CGPoint) -> Bool {
        guard configuration.isLiveTextEnabled else { return false }
        var candidate = view.hitTest(point, with: nil)
        while let current = candidate {
            if let pageView = current as? ReaderPageView {
                return pageView.liveTextWantsTouch(at: pageView.convert(point, from: view))
            }
            candidate = current.superview
        }
        return false
    }
}

// MARK: - ReaderContentHost

extension ReaderEngineViewController: ReaderContentHost {
    func aspectRatio(forPage page: Int) -> CGFloat? {
        registry.aspectRatio(forPage: page)
    }

    func configure(_ pageView: ReaderPageView, forPage page: Int, request: ReaderDecodeRequest) {
        #if DEBUG || HARNESS
        probe?(.configure(page: page, request: request))
        #endif
        pageView.delegate = self
        pageView.setFailedPageCount(failedPageCount)
        let shown = pageContent(for: page)
        if shown.isFailure, page == currentPage { hasSettledFirstPage = true }
        pageView.configure(
            page: page, content: shown, request: request, isLiveTextEnabled: configuration.isLiveTextEnabled
        )
        configureTranslation(of: pageView)
    }

    func contentDidChangeCurrentPage(_ page: Int) {
        reportPagesOnScreen()
        guard page != currentPage else { return }
        currentPage = page
        delegate?.readerDidChangeCurrentPage(page)
    }

    func contentDidChangeVisiblePages() {
        updatePrefetch()
        reportPagesOnScreen()
        reloadPurgedVisibleTranslations()
    }
}

// MARK: - ReaderPageViewDelegate

extension ReaderEngineViewController: ReaderPageViewDelegate {
    func pageView(_ pageView: ReaderPageView, didLoadImageWithPixelSize pixelSize: CGSize) {
        let page = pageView.page
        guard page >= 1, page <= pageCount, pixelSize.width > 0, pixelSize.height > 0 else { return }
        registry.clearFailedImage(forPage: page)
        setAspectRatio(pixelSize.width / pixelSize.height, forPage: page)
        if registry.shouldReport(pixelSize: pixelSize, forPage: page) {
            delegate?.readerDidLoadImage(page: page, pixelSize: pixelSize)
            updateFailedPageCount()
        }
        if page == currentPage { firstPageDidSettle() }
    }

    func pageView(_ pageView: ReaderPageView, didFailToLoadImageFor reason: ReaderImageFailure?) {
        let page = pageView.page
        guard page >= 1, page <= pageCount else { return }
        if case .image(let url) = dataSource?.pageState(at: page) {
            registry.setFailedImage(url, reason: reason, forPage: page)
        }
        delegate?.readerDidFailToLoadImage(page: page)
        updateFailedPageCount()
        if page == currentPage { firstPageDidSettle() }
    }

    func pageViewDidRequestRetry(_ pageView: ReaderPageView) {
        delegate?.readerDidRequestRetry(page: pageView.page)
    }

    func pageViewDidRequestRetryAllFailed(_ pageView: ReaderPageView) {
        delegate?.readerDidRequestRetryAllFailed()
    }

    func contextMenu(for pageView: ReaderPageView) -> UIMenu? {
        delegate?.readerContextMenu(for: pageView.page)
    }
}
