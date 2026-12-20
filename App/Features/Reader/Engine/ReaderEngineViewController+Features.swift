import EhCore
import EhFeatures
import UIKit

// MARK: - Engine Trailer Support

enum ReaderTrailerState: Equatable {
    case away
    case besideLastPage
    case alone
}

/// Hosts the closing page controller in the engine's trailing slot without participating in page pooling.
final class ReaderTrailerView: UIView {
    private(set) weak var controller: UIViewController?

    init(controller: UIViewController?) {
        self.controller = controller
        super.init(frame: .zero)
        backgroundColor = .readerBackground
        clipsToBounds = true
        guard let view = controller?.view else { return }
        view.frame = bounds
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(view)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func fittingHeight(forWidth width: CGFloat) -> CGFloat {
        guard let view = controller?.view, width > 0 else { return 0 }
        let height = view.sizeThatFits(CGSize(width: width, height: 0)).height
        return height.isFinite ? max(height, 0) : 0
    }
}

extension ReaderEngineViewController {
    /// Lazily instantiates the trailer after the first page settles (and while at rest unless on screen)
    /// so hosting the SwiftUI closing page never delays the opening page's first frame.
    func trailerView(isOnScreen: Bool, isMoving: Bool) -> ReaderTrailerView? {
        if let trailer { return trailer }
        guard hasTrailer else { return nil }
        let isTheMoment = hasSettledFirstPage ? isOnScreen || !isMoving : isOnScreen && isMoving
        guard isTheMoment else { return nil }
        let controller = dataSource?.makeTrailerViewController()
        if let controller {
            addChild(controller)
        }
        let view = ReaderTrailerView(controller: controller)
        controller?.didMove(toParent: self)
        trailer = view
        return view
    }

    func trailerFittingHeight(forWidth width: CGFloat) -> CGFloat {
        trailer?.fittingHeight(forWidth: width) ?? 0
    }

    func contentDidChangeTrailer(_ state: ReaderTrailerState) {
        switch state {
        case .alone: staysOnTrailer = true
        case .away: staysOnTrailer = false
        case .besideLastPage: break
        }
        let isCurrent = state != .away
        guard isCurrent != isTrailerCurrent else { return }
        isTrailerCurrent = isCurrent
        delegate?.readerDidChangeTrailerVisibility(isCurrent)
    }

    func firstPageDidSettle() {
        guard !hasSettledFirstPage else { return }
        hasSettledFirstPage = true
        guard hasTrailer, trailer == nil else { return }
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(16))
            self?.content?.placeTrailerIfNeeded()
        }
    }

    func discardTrailer() {
        contentDidChangeTrailer(.away)
        guard let trailer else { return }
        self.trailer = nil
        trailer.controller?.willMove(toParent: nil)
        trailer.removeFromSuperview()
        trailer.controller?.removeFromParent()
    }
}

// MARK: - Engine Translation Support

struct ReaderEngineTranslation {
    var display = ReaderTranslationDisplay.original
    /// Remains `false` until leaving `.original` so untouched readers never ask for or allocate overlays.
    var asksForOverlays = false
    var failedPages: Set<Int> = []
    var pagesOnScreen: [Int] = []
}

extension ReaderEngineViewController {
    func setTranslationDisplay(_ display: ReaderTranslationDisplay) {
        guard display != translation.display else { return }
        let wasCompare: Bool = if case .compare = translation.display { true } else { false }
        translation.display = display
        let isDisplayed = display != .original
        if isDisplayed, !translation.asksForOverlays {
            translation.asksForOverlays = true
            content?.forEachPageView(configureTranslation(of:))
        } else if wasCompare, case .compare = display {
            let wipe = translationWipe
            content?.forEachPageView { $0.updateTranslationWipeOnMove(wipe) }
        } else {
            let wipe = translationWipe
            content?.forEachPageView {
                $0.setTranslationDisplayed(isDisplayed)
                $0.setTranslationWipe(wipe)
            }
        }
    }

    func reloadTranslation(_ page: Int) {
        translation.failedPages.remove(page)
        guard translation.asksForOverlays, let pageView = content?.pageView(forPage: page) else { return }
        configureTranslation(of: pageView)
    }

    func configureTranslation(of pageView: ReaderPageView) {
        guard translation.asksForOverlays, pageView.page >= 1 else { return }
        pageView.translation.needsReload = false
        pageView.setTranslation(
            dataSource?.translationOverlay(at: pageView.page), isDisplayed: translation.display != .original
        )
        pageView.setTranslationWipe(translationWipe)
    }

    /// Restores overlays on visible pages whose offscreen patch bitmaps were purged by a memory warning.
    func reloadPurgedVisibleTranslations() {
        guard translation.asksForOverlays, let visible = content?.visiblePages else { return }
        for page in visible {
            if let pageView = content?.pageView(forPage: page), pageView.translation.needsReload {
                configureTranslation(of: pageView)
            }
        }
    }

    /// Scroll/zoom hot path: updates compare wipe clipping only for visible or unclipped overlays.
    func contentDidMove() {
        guard case .compare = translation.display else { return }
        content?.forEachPageView { $0.placeTranslationWipeOnMove() }
    }

    private var translationWipe: ReaderTranslationWipeLine? {
        guard case .compare(let fraction) = translation.display else { return nil }
        return ReaderTranslationWipeLine(fraction: fraction, space: view)
    }

    func reportPagesOnScreen() {
        let pages = content?.pagesOnScreen ?? []
        guard !pages.isEmpty, pages != translation.pagesOnScreen else { return }
        translation.pagesOnScreen = pages
        delegate?.readerDidChangePagesOnScreen(pages)
    }

    func pageView(_ pageView: ReaderPageView, didFailToShowTranslation overlay: PageTranslationOverlay) {
        let page = pageView.page
        // Report each overlay failure once per host reload so damaged files never loop.
        guard page >= 1, translation.failedPages.insert(page).inserted else { return }
        delegate?.readerDidFailToShowTranslation(page: page)
    }
}

// MARK: - ReaderGestureController

final class ReaderGestureController: NSObject, UIGestureRecognizerDelegate {
    var onSingleTap: ((CGPoint) -> Void)?
    var onDoubleTap: ((CGPoint) -> Void)?
    var shouldHandleTap: ((CGPoint) -> Bool)?

    private let singleTap = UITapGestureRecognizer()
    private let doubleTap = UITapGestureRecognizer()

    func install(on view: UIView) {
        doubleTap.numberOfTapsRequired = 2
        singleTap.require(toFail: doubleTap)
        for recognizer in [singleTap, doubleTap] {
            recognizer.delegate = self
            recognizer.addTarget(self, action: #selector(handleTap(_:)))
            view.addGestureRecognizer(recognizer)
        }
    }

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended, let view = recognizer.view else { return }
        let point = recognizer.location(in: view)
        if recognizer === doubleTap {
            onDoubleTap?(point)
        } else {
            onSingleTap?(point)
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        // Let embedded controls (such as failure card retry buttons) receive their own taps.
        !(touch.view is UIControl)
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let view = gestureRecognizer.view else { return true }
        return shouldHandleTap?(gestureRecognizer.location(in: view)) ?? true
    }
}
