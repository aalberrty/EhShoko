import EhFeatures
import UIKit

/// Horizontal paging reader view: tiles neighbouring spreads, preserves active pages across
/// rotation & dual-page transitions, shares one memory-cache decode target across sheet inset
/// animations, and drains pools on memory warnings.
final class ReaderPagedView: UIScrollView, ReaderContentView {
    weak var host: ReaderContentHost?

    private var configuration: ReaderConfiguration
    private(set) var spreads = ReaderSpreadLayout(pageCount: 0, isDualPage: false, exceptCover: false)
    private(set) var rightToLeft = false
    private(set) var viewportSize = CGSize.zero

    private var tiled: [Int: ReaderSpreadView] = [:]
    private var tiledSlots: ClosedRange<Int>?
    private var visibleSlots: ClosedRange<Int>?
    private var spreadPool: [ReaderSpreadView] = []
    private var pagePool: [ReaderPageView] = []
    private var trailer: ReaderTrailerView?

    private var currentSpread = 0
    private var targetSpread: Int?
    private var isAdjusting = false

    init(configuration: ReaderConfiguration) {
        self.configuration = configuration
        super.init(frame: .zero)
        delegate = self
        isPagingEnabled = true
        alwaysBounceHorizontal = true
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        scrollsToTop = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: ReaderContentView

    var currentPage: Int { spreads.reportedPage(forSlot: currentSpread) }

    var trailerState: ReaderTrailerState {
        switch spreads.trailerPlacement {
        case .none: .away
        case .besideLastPage(let spread): currentSpread == spread ? .besideLastPage : .away
        case .ownSlot: currentSpread == spreads.spreadCount ? .alone : .away
        }
    }

    var visiblePages: ClosedRange<Int>? { pages(inSlots: visibleSlots) }
    var loadedPages: ClosedRange<Int>? { pages(inSlots: tiledSlots) }

    var prefetchDecodeTarget: ImageDecodeTarget? {
        guard viewportSize.width > 0, viewportSize.height > 0 else { return nil }
        let cols = spreads.isDualPage ? 2 : 1
        return decodeRequest(columns: cols, zoomed: false).target
    }

    func apply(_ configuration: ReaderConfiguration) {
        self.configuration = configuration
        let maximum = configuration.sanitizedMaximumZoomScale
        for view in tiled.values {
            if view.zoomScale > maximum { view.resetZoom() }
            view.maximumZoomScale = maximum
        }
    }

    func scroll(toPage page: Int, animated: Bool) {
        scroll(toSpread: spreads.spreadIndex(forPage: page), animated: animated)
    }

    func advance(by offset: Int, animated: Bool) -> Bool {
        let index = (targetSpread ?? currentSpread) + offset
        guard index >= 0, index < spreads.slotCount else { return false }
        scroll(toSpread: index, animated: animated)
        return true
    }

    func pageView(forPage page: Int) -> ReaderPageView? {
        for view in tiled.values {
            if let match = view.pageViews.first(where: { $0.page == page }) { return match }
        }
        return nil
    }

    func forEachPageView(_ body: (ReaderPageView) -> Void) {
        for view in tiled.values { view.pageViews.forEach(body) }
    }

    func aspectRatioDidChange(forPage page: Int) {
        guard let view = tiled[spreads.spreadIndex(forPage: page)] else { return }
        UIView.performWithoutAnimation { layoutPages(in: view) }
    }

    func toggleZoom(at point: CGPoint) {
        guard let view = tiled.values.first(where: { $0.frame.contains(point) }) else { return }
        view.toggleZoom(at: convert(point, to: view), configuration: configuration)
    }

    func drainPools() {
        spreadPool.removeAll()
        pagePool.removeAll()
        for (index, view) in tiled where visibleSlots?.contains(slot(forSpread: index)) != true {
            view.pageViews.forEach { $0.dropTranslationForMemoryWarning() }
        }
    }

    // MARK: Layout & Rotation Preservation

    func setLayout(
        viewportSize size: CGSize, spreads newSpreads: ReaderSpreadLayout, rightToLeft newRightToLeft: Bool,
        showing page: Int, onTrailer: Bool
    ) {
        let pagesMoved = newSpreads != spreads || newRightToLeft != rightToLeft
        guard pagesMoved || size != viewportSize else { return }
        isAdjusting = true

        // Harvest active pages so matching pages survive rotation / dual-page switches with
        // their decoded images, translation overlays, and Live Text intact.
        var preserved: [Int: ReaderPageView] = [:]
        if pagesMoved {
            for (index, view) in tiled {
                tiled[index] = nil
                for pageView in view.removePageViews() {
                    if pageView.page > 0 {
                        preserved[pageView.page] = pageView
                    } else {
                        pageView.prepareForReuse()
                        pagePool.append(pageView)
                    }
                }
                view.removeFromSuperview()
                spreadPool.append(view)
            }
            tiledSlots = nil
            visibleSlots = nil
            placeTrailer()
        }

        spreads = newSpreads
        rightToLeft = newRightToLeft
        viewportSize = size
        currentSpread = spreads.spreadIndex(forPage: page)
        if onTrailer, let slot = spreads.trailerSlot { currentSpread = slot }
        targetSpread = nil

        frame = CGRect(origin: .zero, size: size)
        contentSize = CGSize(width: CGFloat(spreads.slotCount) * size.width, height: size.height)
        contentOffset = CGPoint(x: offsetX(forSpread: currentSpread), y: 0)
        for (index, view) in tiled {
            let previousSizes = view.pageViews.map(\.frame.size)
            view.frame = frame(forSpread: index)
            view.setViewportSize(view.frame.size)
            layoutPages(in: view)
            let request = decodeRequest(columns: columns(inSpread: index), zoomed: false)
            for (pageView, previousSize) in zip(view.pageViews, previousSizes) {
                pageView.setDecodeRequest(request)
                if pageView.frame.size == previousSize {
                    pageView.placeTranslationWipe()
                }
            }
        }
        if let trailer, let frame = trailerFrame { trailer.frame = frame }
        isAdjusting = false

        tile(reusing: &preserved)
        for unretained in preserved.values {
            unretained.prepareForReuse()
            pagePool.append(unretained)
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { syncOnScreenPages() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !isAdjusting else { return }
        var empty: [Int: ReaderPageView] = [:]
        tile(reusing: &empty)
    }

    private func tile(reusing preserved: inout [Int: ReaderPageView]) {
        guard let visible = slots(margin: 0), let wanted = slots(margin: 1) else {
            if !tiled.isEmpty {
                recycleAll()
                host?.contentDidChangeVisiblePages()
            }
            return
        }
        var changed = false
        if wanted != tiledSlots {
            tiledSlots = wanted
            changed = true
            UIView.performWithoutAnimation {
                for (index, view) in tiled where !wanted.contains(slot(forSpread: index)) {
                    recycle(view, at: index)
                }
                for slot in wanted {
                    let index = spread(forSlot: slot)
                    if index < spreads.spreadCount, tiled[index] == nil {
                        addSpreadView(for: index, reusing: &preserved)
                    }
                }
            }
        }
        if visible != visibleSlots {
            visibleSlots = visible
            changed = true
            for (index, view) in tiled where view.isZoomed && !visible.contains(slot(forSpread: index)) {
                view.resetZoom()
            }
        }
        if changed {
            syncOnScreenPages()
            host?.contentDidChangeVisiblePages()
            placeTrailer()
        }
    }

    private func syncOnScreenPages() {
        for (index, view) in tiled {
            let onScreen = visibleSlots?.contains(slot(forSpread: index)) == true
            view.pageViews.forEach { $0.setIsOnScreen(onScreen) }
        }
    }

    private func addSpreadView(for index: Int, reusing preserved: inout [Int: ReaderPageView]) {
        let view = spreadPool.popLast() ?? ReaderSpreadView()
        view.frame = frame(forSpread: index)
        view.maximumZoomScale = configuration.sanitizedMaximumZoomScale
        view.setViewportSize(view.frame.size)

        let pages = spreads.pagesOnScreen(inSpread: index, rightToLeft: rightToLeft)
        let request = decodeRequest(columns: columns(inSpread: index), zoomed: false)
        var reattached: [ReaderPageView] = []
        let pageViews = pages.map { page -> ReaderPageView in
            if let existing = preserved.removeValue(forKey: page) {
                existing.setDecodeRequest(request)
                existing.setLiveTextEnabled(configuration.isLiveTextEnabled)
                reattached.append(existing)
                return existing
            }
            let pageView = pagePool.popLast() ?? ReaderPageView()
            host?.configure(pageView, forPage: page, request: request)
            return pageView
        }
        view.setPageViews(pageViews, spreadIndex: index)
        layoutPages(in: view)
        view.onMove = { [weak self] in self?.host?.contentDidMove() }
        view.onZoomChange = { [weak self, weak view] zoomed in
            guard let self, let view else { return }
            let request = decodeRequest(columns: columns(inSpread: view.spreadIndex), zoomed: zoomed)
            view.pageViews.forEach { $0.setDecodeRequest(request) }
        }
        addSubview(view)
        // Place after `addSubview` so `window != nil` preserves compare-wipe clipping on rotation.
        reattached.forEach { $0.placeTranslation() }
        tiled[index] = view
    }

    private func recycle(_ view: ReaderSpreadView, at index: Int) {
        tiled[index] = nil
        for pageView in view.removePageViews() {
            pageView.prepareForReuse()
            pagePool.append(pageView)
        }
        view.removeFromSuperview()
        spreadPool.append(view)
    }

    private func recycleAll() {
        for (index, view) in tiled { recycle(view, at: index) }
        tiledSlots = nil
        visibleSlots = nil
        placeTrailer()
    }

    private func placeTrailer() {
        guard let tiledSlots, let index = spreads.trailerSlot, tiledSlots.contains(slot(forSpread: index)),
              let frame = trailerFrame
        else {
            if let trailer, trailer.superview === self { trailer.removeFromSuperview() }
            trailer = nil
            return
        }
        if trailer == nil {
            let isOnScreen = visibleSlots?.contains(slot(forSpread: index)) == true
            let isMoving = isDragging || isDecelerating || targetSpread != nil
            trailer = host?.trailerView(isOnScreen: isOnScreen, isMoving: isMoving)
        }
        guard let trailer else { return }
        UIView.performWithoutAnimation {
            if trailer.superview !== self { addSubview(trailer) }
            if trailer.frame != frame { trailer.frame = frame }
        }
    }

    func placeTrailerIfNeeded() { placeTrailer() }

    private func layoutPages(in view: ReaderSpreadView) {
        view.layoutPages(aspectRatios: view.pageViews.map { host?.aspectRatio(forPage: $0.page) })
    }

    /// Uses the unshrunken full-viewport height when only a bottom sheet inset reduces viewport
    /// height (matching window width), so rest <-> open sheet transitions share one memory cache entry
    /// and trigger zero re-decodes across the 24-frame sheet inset animation.
    private func decodeRequest(columns: Int, zoomed: Bool) -> ReaderDecodeRequest {
        var height = viewportSize.height
        if !zoomed, let windowSize = window?.bounds.size,
           abs(viewportSize.width - windowSize.width) < 1, windowSize.height > height {
            height = windowSize.height
        }
        let box = CGSize(width: viewportSize.width / CGFloat(max(columns, 1)), height: height)
        let zoom = zoomed ? min(configuration.sanitizedMaximumZoomScale, 3) : 1
        let target = ImageDecodeTarget(
            size: box, constrainsHeight: true, displayScale: traitCollection.displayScale, zoom: zoom
        )
        return ReaderDecodeRequest(target: target, keepsInMemory: !zoomed)
    }
}

// MARK: - Scrolling & UIScrollViewDelegate

extension ReaderPagedView: UIScrollViewDelegate {
    private func scroll(toSpread index: Int, animated: Bool) {
        guard spreads.slotCount > 0 else { return }
        let index = min(max(index, 0), spreads.slotCount - 1)
        guard viewportSize.width > 0 else {
            currentSpread = index
            return
        }
        let target = CGPoint(x: offsetX(forSpread: index), y: 0)
        let isMoving = abs(target.x - contentOffset.x) > 0.5
        guard animated, isMoving, window != nil, !UIAccessibility.isReduceMotionEnabled else {
            targetSpread = nil
            setContentOffset(target, animated: false)
            return
        }
        let origin = targetSpread ?? currentSpread
        if abs(index - origin) > 1 {
            let neighbour = index + (index > origin ? -1 : 1)
            setContentOffset(CGPoint(x: offsetX(forSpread: neighbour), y: 0), animated: false)
        }
        targetSpread = index
        setContentOffset(target, animated: true)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        host?.contentDidMove()
        guard !isAdjusting, viewportSize.width > 0, spreads.slotCount > 0 else { return }
        let slot = ReaderGeometry.nearestSlot(
            offsetX: contentOffset.x, pageWidth: viewportSize.width, slotCount: spreads.slotCount
        )
        let index = spread(forSlot: slot)
        guard index != currentSpread else { return }
        currentSpread = index
        host?.contentDidChangeCurrentPage(currentPage)
        host?.contentDidChangeTrailer(trailerState)
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) { targetSpread = nil }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        targetSpread = nil
        placeTrailer()
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { placeTrailer() }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { placeTrailer() }
    }
}

// MARK: - Paged Geometry

extension ReaderPagedView {
    func slots(margin: Int) -> ClosedRange<Int>? {
        ReaderGeometry.slots(
            fromX: bounds.minX, toX: bounds.maxX, pageWidth: viewportSize.width,
            slotCount: spreads.slotCount, margin: margin
        )
    }

    func slot(forSpread index: Int) -> Int {
        ReaderGeometry.slot(forSpread: index, spreadCount: spreads.slotCount, rightToLeft: rightToLeft)
    }

    func spread(forSlot slot: Int) -> Int {
        ReaderGeometry.spread(forSlot: slot, spreadCount: spreads.slotCount, rightToLeft: rightToLeft)
    }

    func offsetX(forSpread index: Int) -> CGFloat {
        CGFloat(slot(forSpread: index)) * viewportSize.width
    }

    func frame(forSpread index: Int) -> CGRect {
        var frame = CGRect(origin: CGPoint(x: offsetX(forSpread: index), y: 0), size: viewportSize)
        if spreads.trailerPlacement == .besideLastPage(spread: index) {
            frame.size.width = pageHalfWidth
            if rightToLeft { frame.origin.x += viewportSize.width - pageHalfWidth }
        }
        return frame
    }

    var trailerFrame: CGRect? {
        guard let index = spreads.trailerSlot else { return nil }
        var frame = CGRect(origin: CGPoint(x: offsetX(forSpread: index), y: 0), size: viewportSize)
        if spreads.trailerPlacement == .besideLastPage(spread: index) {
            frame.size.width -= pageHalfWidth
            if !rightToLeft { frame.origin.x += pageHalfWidth }
        }
        return frame
    }

    private var pageHalfWidth: CGFloat {
        let scale = max(traitCollection.displayScale, 1)
        return (viewportSize.width / 2 * scale).rounded() / scale
    }

    func columns(inSpread index: Int) -> Int {
        spreads.trailerPlacement == .besideLastPage(spread: index) ? 2 : spreads.pages(inSpread: index).count
    }

    var pagesOnScreen: [Int] {
        guard spreads.spreadCount > 0, trailerState != .alone else { return [] }
        return Array(spreads.pages(inSpread: spreads.spreadIndex(forPage: currentPage)))
    }

    func pages(inSlots slots: ClosedRange<Int>?) -> ClosedRange<Int>? {
        guard let slots, spreads.spreadCount > 0 else { return nil }
        let first = min(spread(forSlot: slots.lowerBound), spreads.spreadCount - 1)
        let last = min(spread(forSlot: slots.upperBound), spreads.spreadCount - 1)
        let lower = spreads.pages(inSpread: min(first, last)).lowerBound
        let upper = spreads.pages(inSpread: max(first, last)).upperBound
        return lower...upper
    }
}
