import EhCore
import EhFeatures
import EhModels
import UIKit

// MARK: - ReaderEngineBridge

/// Connects the UIKit reader engine to `ReaderModel`; kept alive by `ReaderScreen`.
final class ReaderEngineBridge: ReaderEngineDataSource, ReaderEngineDelegate {
    let proxy = ReaderEngineProxy()
    let hasTrailer = true
    private let model: ReaderModel
    private let viewport: ReaderViewport

    init(model: ReaderModel, viewport: ReaderViewport) {
        self.model = model
        self.viewport = viewport
        model.hasTrailer = hasTrailer
        let proxy = proxy
        model.engine = ReaderEngineCommands(
            reloadPage: { proxy.reloadPage($0) },
            reloadData: { proxy.reloadData() },
            scrollToPage: { proxy.scrollToPage($0) },
            advance: { proxy.advance() },
            reloadTranslation: { proxy.reloadTranslation($0) },
            setTranslationDisplay: { proxy.setTranslationDisplay($0) }
        )
        proxy.setTranslationDisplay(model.translationDisplay)
    }

    // MARK: ReaderEngineDataSource

    var pageCount: Int { model.pageCount }
    var failedPageCount: Int { model.pageSummary.failedPageCount }
    func pageState(at page: Int) -> ReaderPageState { model.pageState(at: page) }
    func aspectRatio(at page: Int) -> CGFloat? { model.aspectRatio(at: page) }
    func failureReason(at page: Int) -> AppError? { model.failureReason(at: page) }
    func translationOverlay(at page: Int) -> PageTranslationOverlay? { model.translationOverlay(at: page) }

    func makeTrailerViewController() -> UIViewController? {
        ReaderClosingPage.makeController(gallery: model.gallery, pageCount: model.pageCount, viewport: viewport)
    }

    // MARK: ReaderEngineDelegate

    func readerDidChangeCurrentPage(_ page: Int) { model.currentPageDidChange(page) }
    func readerNeedsPages(_ pages: [Int]) { model.pagesNeeded(pages) }
    func readerNoLongerNeedsPages(_ pages: [Int]) { model.pagesNoLongerNeeded(pages) }
    func readerDidRequestRetry(page: Int) { model.retry(page: page) }
    func readerDidRequestRetryAllFailed() { model.retryAllFailedImages() }
    func readerDidLoadImage(page: Int, pixelSize: CGSize) { model.imageDidLoad(page: page, pixelSize: pixelSize) }
    func readerDidFailToLoadImage(page: Int) { model.imageDidFail(page: page) }
    func readerDidTapToTogglePanel() { model.togglePanel() }
    func readerDidChangeTrailerVisibility(_ isCurrent: Bool) { model.trailerVisibilityDidChange(isCurrent) }
    func readerDidChangePagesOnScreen(_ pages: [Int]) { model.pagesOnScreenDidChange(pages) }
    func readerDidFailToShowTranslation(page: Int) { model.translationOverlayDidFail(page: page) }

    func readerContextMenu(for page: Int) -> UIMenu? {
        UIMenu(children: model.menuElements(for: model.imageActions(for: page), page: page))
    }
}

// MARK: - Reader Presentation Words & Symbols

extension ReaderAutoPlayPolicy {
    var localizedName: String {
        switch seconds {
        case nil: L10n.Localizable.Enum.AutoPlayPolicy.Value.off
        case 1?: L10n.Localizable.Common.Value.second("1")
        case let seconds?: L10n.Localizable.Common.Value.seconds("\(seconds)")
        }
    }

    var intervalName: String {
        seconds.map { L10n.Localizable.Reader.Autoplay.every($0) } ?? localizedName
    }
}

extension ReaderImageAction {
    var localizedName: String {
        typealias Strings = L10n.Localizable.ReadingView.ContextMenu.Button
        return switch self {
        case .reload: Strings.reload
        case .copy: Strings.copy
        case .save: Strings.save
        case .saveOriginal: Strings.saveOriginal
        case .share: Strings.share
        }
    }

    var symbolName: String {
        switch self {
        case .reload: "arrow.counterclockwise"
        case .copy: "doc.on.doc"
        case .save: "square.and.arrow.down"
        case .saveOriginal: "square.and.arrow.down.on.square"
        case .share: "square.and.arrow.up"
        }
    }
}

extension ReaderModel.Notice {
    var hud: HUDConfiguration {
        switch self {
        case .copiedToClipboard: .copiedToClipboard
        case .savedToPhotoLibrary: .savedToPhotoLibrary
        case .error: .error(caption: L10n.Localizable.Hud.Error.imageAction)
        }
    }
}
