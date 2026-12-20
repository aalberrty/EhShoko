import EhCore
import EhFeatures
import EhModels
import SwiftUI
import UIKit

// MARK: - Engine DataSource & Delegate

/// Pull-based page provider for `ReaderEngineViewController` (1-based pages).
@MainActor
protocol ReaderEngineDataSource: AnyObject {
    var pageCount: Int { get }
    var failedPageCount: Int { get }
    var hasTrailer: Bool { get }
    func pageState(at page: Int) -> ReaderPageState
    func aspectRatio(at page: Int) -> CGFloat?
    func failureReason(at page: Int) -> AppError?
    func makeTrailerViewController() -> UIViewController?
    func translationOverlay(at page: Int) -> PageTranslationOverlay?
}

extension ReaderEngineDataSource {
    var failedPageCount: Int { 0 }
    var hasTrailer: Bool { false }
    func failureReason(at page: Int) -> AppError? { nil }
    func makeTrailerViewController() -> UIViewController? { nil }
    func translationOverlay(at page: Int) -> PageTranslationOverlay? { nil }
}

@MainActor
protocol ReaderEngineDelegate: AnyObject {
    func readerDidChangeCurrentPage(_ page: Int)
    func readerNeedsPages(_ pages: [Int])
    func readerNoLongerNeedsPages(_ pages: [Int])
    func readerDidRequestRetry(page: Int)
    func readerDidRequestRetryAllFailed()
    func readerDidLoadImage(page: Int, pixelSize: CGSize)
    func readerDidFailToLoadImage(page: Int)
    func readerDidTapToTogglePanel()
    func readerContextMenu(for page: Int) -> UIMenu?
    func readerDidChangeTrailerVisibility(_ isCurrent: Bool)
    func readerDidChangePagesOnScreen(_ pages: [Int])
    func readerDidFailToShowTranslation(page: Int)
}

extension ReaderEngineDelegate {
    func readerDidRequestRetryAllFailed() {}
    func readerDidChangePagesOnScreen(_ pages: [Int]) {}
    func readerDidFailToShowTranslation(page: Int) {}
    func readerDidChangeTrailerVisibility(_ isCurrent: Bool) {}
}

// MARK: - SwiftUI Bridge & Command Proxy

struct ReaderEngineView: UIViewControllerRepresentable {
    var configuration: ReaderConfiguration
    var initialPage = 1
    var proxy: ReaderEngineProxy
    var dataSource: any ReaderEngineDataSource
    var delegate: any ReaderEngineDelegate
    #if DEBUG || HARNESS
    var probe: ((ReaderEngineProbeEvent) -> Void)?
    #endif

    func makeUIViewController(context: Context) -> ReaderEngineViewController {
        let controller = ReaderEngineViewController(configuration: configuration, initialPage: initialPage)
        #if DEBUG || HARNESS
        controller.probe = probe
        #endif
        controller.delegate = delegate
        controller.dataSource = dataSource
        proxy.attach(to: controller)
        return controller
    }

    func updateUIViewController(_ controller: ReaderEngineViewController, context: Context) {
        controller.delegate = delegate
        controller.dataSource = dataSource
        controller.apply(configuration)
        proxy.attach(to: controller)
    }
}

final class ReaderEngineProxy {
    private weak var engine: ReaderEngineViewController?
    private var pendingPage: Int?
    private var translationDisplay = ReaderTranslationDisplay.original

    init() {}

    func scrollToPage(_ page: Int, animated: Bool = false) {
        guard let engine else {
            pendingPage = page
            return
        }
        engine.scrollToPage(page, animated: animated)
    }

    @discardableResult
    func advance(animated: Bool = true) -> Bool {
        engine?.advance(animated: animated) ?? false
    }

    func reloadPage(_ page: Int) { engine?.reloadPage(page) }
    func reloadData() { engine?.reloadData() }
    func reloadTranslation(_ page: Int) { engine?.reloadTranslation(page) }

    func setTranslationDisplay(_ display: ReaderTranslationDisplay) {
        translationDisplay = display
        engine?.setTranslationDisplay(display)
    }

    #if DEBUG || HARNESS
    var inspectedEngine: ReaderEngineViewController? { engine }
    #endif

    fileprivate func attach(to controller: ReaderEngineViewController) {
        guard engine !== controller else { return }
        engine = controller
        controller.setTranslationDisplay(translationDisplay)
        if let pendingPage {
            self.pendingPage = nil
            controller.scrollToPage(pendingPage, animated: false)
        }
    }
}

// MARK: - Content Host & View Protocols

struct ReaderDecodeRequest: Equatable {
    var target: ImageDecodeTarget
    var keepsInMemory: Bool
}

protocol ReaderContentHost: AnyObject {
    func aspectRatio(forPage page: Int) -> CGFloat?
    func configure(_ pageView: ReaderPageView, forPage page: Int, request: ReaderDecodeRequest)
    func contentDidChangeCurrentPage(_ page: Int)
    func contentDidChangeVisiblePages()
    func contentDidMove()
    func trailerView(isOnScreen: Bool, isMoving: Bool) -> ReaderTrailerView?
    func trailerFittingHeight(forWidth width: CGFloat) -> CGFloat
    func contentDidChangeTrailer(_ state: ReaderTrailerState)
}

protocol ReaderContentView: UIScrollView {
    var host: ReaderContentHost? { get set }
    var currentPage: Int { get }
    var trailerState: ReaderTrailerState { get }
    var visiblePages: ClosedRange<Int>? { get }
    var pagesOnScreen: [Int] { get }
    var loadedPages: ClosedRange<Int>? { get }
    var prefetchDecodeTarget: ImageDecodeTarget? { get }

    func apply(_ configuration: ReaderConfiguration)
    func scroll(toPage page: Int, animated: Bool)
    func advance(by offset: Int, animated: Bool) -> Bool
    func pageView(forPage page: Int) -> ReaderPageView?
    func forEachPageView(_ body: (ReaderPageView) -> Void)
    func placeTrailerIfNeeded()
    func aspectRatioDidChange(forPage page: Int)
    func toggleZoom(at point: CGPoint)
    func drainPools()
}

extension UIColor {
    static let readerBackground = UIColor { traits in
        traits.userInterfaceStyle == .dark ? .systemGray6 : .systemGray4
    }
}

// MARK: - Harness Inspection

#if DEBUG || HARNESS
enum ReaderEngineProbeEvent {
    case prefetch(visible: ClosedRange<Int>?, loaded: ClosedRange<Int>?)
    case configure(page: Int, request: ReaderDecodeRequest)
    case pageContent(page: Int)
}

struct ReaderEngineSnapshot {
    var currentPage: Int
    var isTrailerCurrent: Bool
    var isTrailerMade: Bool
    var trailerFrame: CGRect?
    var isPaged: Bool
    var viewSize: CGSize
    var contentOffset: CGPoint
    var contentSize: CGSize
    var zoomScales: [CGFloat]
    var loadedPages: ClosedRange<Int>?
}

extension ReaderEngineViewController {
    var snapshot: ReaderEngineSnapshot? {
        guard let content else { return nil }
        let spreads = content.subviews.compactMap { $0 as? ReaderSpreadView }.sorted { $0.frame.minX < $1.frame.minX }
        return ReaderEngineSnapshot(
            currentPage: currentPage,
            isTrailerCurrent: isTrailerCurrent,
            isTrailerMade: trailer != nil,
            trailerFrame: trailer.flatMap { $0.superview == nil ? nil : $0.convert($0.bounds, to: view) },
            isPaged: content is ReaderPagedView,
            viewSize: view.bounds.size,
            contentOffset: content.contentOffset,
            contentSize: content.contentSize,
            zoomScales: content is ReaderPagedView ? spreads.map(\.zoomScale) : [content.zoomScale],
            loadedPages: content.loadedPages
        )
    }

    func step(by offset: Int, animated: Bool) -> Bool {
        content?.advance(by: offset, animated: animated) ?? false
    }
}
#endif
