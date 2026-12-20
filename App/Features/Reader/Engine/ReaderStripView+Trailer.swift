import EhFeatures
import UIKit

// MARK: - Strip Scrolling & Commands

extension ReaderStripView {
    func scroll(toPage page: Int, animated: Bool) {
        guard pageCount > 0 else { return }
        let page = min(max(page, 1), pageCount)
        requestedPage = page
        isTrailerRequested = false
        guard viewportSize.width > 0 else {
            reportedPage = page
            return
        }
        scroll(toY: offsetY(forPage: page), animated: animated)
    }

    private func scrollToTrailer(animated: Bool) {
        guard let offset = layout.trailerOffset(viewportHeight: viewportHeight) else { return }
        requestedPage = nil
        isTrailerRequested = true
        scroll(toY: offset * zoomScale, animated: animated)
    }

    func scroll(toY y: CGFloat, animated: Bool) {
        let target = CGPoint(x: contentOffset.x, y: y)
        let distance = target.y - contentOffset.y
        guard animated, abs(distance) > 0.5, window != nil, !UIAccessibility.isReduceMotionEnabled else {
            isAnimatingScroll = false
            setContentOffset(target, animated: false)
            setNeedsLayout()
            return
        }
        let reach = bounds.height * 1.5
        if abs(distance) > reach {
            setContentOffset(CGPoint(x: target.x, y: target.y - (distance > 0 ? reach : -reach)), animated: false)
        }
        isAnimatingScroll = true
        setContentOffset(target, animated: true)
    }

    func advance(by offset: Int, animated: Bool) -> Bool {
        let isOnTrailer = isTrailerRequested || (requestedPage == nil && reportedTrailer)
        let page = (isOnTrailer ? pageCount + 1 : requestedPage ?? reportedPage) + offset
        if page == pageCount + 1, hasTrailer, !isOnTrailer {
            scrollToTrailer(animated: animated)
            return true
        }
        guard page >= 1, page <= pageCount else { return false }
        scroll(toPage: page, animated: animated)
        return true
    }

    func holdTrailer() -> Bool {
        guard reportedTrailer || isTrailerRequested else { return false }
        isTrailerRequested = true
        requestedPage = nil
        return true
    }
}

// MARK: - Strip Trailer Placement

extension ReaderStripView {
    func placeTrailer(fromY minY: CGFloat, toY maxY: CGFloat) {
        guard let frame = layout.trailerFrame, frame.maxY > minY, frame.minY < maxY else {
            if let trailer, trailer.superview === container { trailer.removeFromSuperview() }
            trailer = nil
            return
        }
        guard trailer == nil else { return }
        let isOnScreen = frame.maxY > viewportMinY && frame.minY < viewportMinY + viewportHeight
        let isMoving = isDragging || isDecelerating || isAnimatingScroll || isZooming
        guard let view = host?.trailerView(isOnScreen: isOnScreen, isMoving: isMoving) else { return }
        trailer = view
        UIView.performWithoutAnimation {
            container.addSubview(view)
            if applyTrailerHeight() { followRequestedTrailer() }
            view.frame = layout.trailerFrame ?? frame
        }
    }

    func placeTrailerIfNeeded() { setNeedsLayout() }

    var trailerHeight: CGFloat {
        guard hasTrailer, viewportSize.height > 0 else { return 0 }
        let scale = layout.displayScale
        let least = (viewportSize.height * 0.7 * scale).rounded() / scale
        let fitting = host?.trailerFittingHeight(forWidth: viewportSize.width) ?? 0
        return max(least, (fitting * scale).rounded(.up) / scale)
    }

    @discardableResult
    private func applyTrailerHeight() -> Bool {
        let height = trailerHeight
        guard height != layout.trailerHeight else { return false }
        layout.setTrailerHeight(height)
        let wasAdjusting = isAdjusting
        isAdjusting = true
        updateContentGeometry()
        if let trailer, let frame = layout.trailerFrame { trailer.frame = frame }
        clampOffsetIfIdle()
        isAdjusting = wasAdjusting
        return true
    }

    private func followRequestedTrailer() {
        guard isTrailerRequested, !isDragging, !isDecelerating,
              let offset = layout.trailerOffset(viewportHeight: viewportHeight)
        else { return }
        let target = CGPoint(x: contentOffset.x, y: offset * zoomScale)
        guard abs(target.y - contentOffset.y) > 0.5 else { return }
        if isAnimatingScroll { setContentOffset(target, animated: true) } else { contentOffset = target }
    }

    func trailerFittingHeightDidChange() {
        guard viewportSize.width > 0 else { return }
        let restingAtEnd = isRestingAtEndOnTrailer
        let before = contentOffset
        var changed = false
        UIView.performWithoutAnimation { changed = applyTrailerHeight() }
        if changed, restingAtEnd { stayAtEnd(from: before) }
        setNeedsLayout()
    }

    private var isRestingAtEndOnTrailer: Bool {
        guard reportedTrailer || isTrailerRequested,
              !isDragging, !isDecelerating, !isZooming, !isZoomBouncing, !isAnimatingScroll
        else { return false }
        return contentOffset.y >= max(contentSize.height - bounds.height, 0) - 0.5
    }

    private func stayAtEnd(from offset: CGPoint) {
        let target = CGPoint(x: contentOffset.x, y: max(contentSize.height - bounds.height, 0))
        guard abs(target.y - offset.y) > 0.5 else { return }
        contentOffset = CGPoint(x: contentOffset.x, y: offset.y)
        UIView.animate(springDuration: 0.35, bounce: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.contentOffset = target
        }
    }

    func isOnTrailer(_ point: CGPoint) -> Bool {
        layout.trailerFrame?.contains(point) == true
    }
}
