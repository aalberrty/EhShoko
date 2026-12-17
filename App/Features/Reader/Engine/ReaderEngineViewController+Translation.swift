import EhCore
import EhFeatures
import UIKit

struct ReaderEngineTranslation {
    var display = ReaderTranslationDisplay.original
    /// Whether pages are asked for their overlays: from the first display that is not the
    /// original on. A reader in which Translate was never pressed asks for none.
    var asksForOverlays = false
    /// Pages whose overlay could not be shown, which the host has been told, until the host
    /// gives the page its translation again.
    var failedPages: Set<Int> = []
    var pagesOnScreen: [Int] = []
}

// The engine's side of page translation. A translated page keeps its image and gets an overlay
// above it (`ReaderTranslationOverlayView`). Nothing indexed by page changes for it, and the
// trailer is never asked about.
extension ReaderEngineViewController {
    // MARK: Commands

    /// What shows over the pages: applied to the page views that exist, and to new ones. It is not
    /// configuration: it rebuilds nothing, and from the second time on it only hides or shows the
    /// loaded overlays, so it can be sent while a finger moves.
    func setTranslationDisplay(_ display: ReaderTranslationDisplay) {
        guard display != translation.display else { return }
        translation.display = display
        // `.compare` shows the translation right of the wipe's line, which every page view
        // is given: a new place of the line is one conversion for each page view.
        let isDisplayed = display != .original
        if isDisplayed, !translation.asksForOverlays {
            translation.asksForOverlays = true
            content?.forEachPageView(configureTranslation(of:))
        } else {
            let wipe = translationWipe
            content?.forEachPageView {
                $0.setTranslationDisplayed(isDisplayed)
                $0.setTranslationWipe(wipe)
            }
        }
    }

    /// A page's translation changed: there is one now, another one, or none. A page without a view
    /// costs nothing; it is asked about when it gets one.
    func reloadTranslation(_ page: Int) {
        // What the host gives now is a new attempt: if it cannot be shown either, the host is told
        // again and decides.
        translation.failedPages.remove(page)
        guard translation.asksForOverlays, let pageView = content?.pageView(forPage: page) else { return }
        configureTranslation(of: pageView)
    }

    // MARK: Pages

    func configureTranslation(of pageView: ReaderPageView) {
        guard translation.asksForOverlays, pageView.page >= 1 else { return }
        pageView.setTranslation(
            dataSource?.translationOverlay(at: pageView.page), isDisplayed: translation.display != .original
        )
        pageView.setTranslationWipe(translationWipe)
    }

    /// The pages moved on screen: the wipe's line, fixed on the screen, falls elsewhere on them.
    func contentDidMove() {
        guard case .compare = translation.display else { return }
        content?.forEachPageView { $0.placeTranslationWipe() }
    }

    private var translationWipe: ReaderTranslationWipeLine? {
        guard case .compare(let fraction) = translation.display else { return nil }
        return ReaderTranslationWipeLine(fraction: fraction, space: view)
    }

    /// Tells the host which pages the reader is on, when they changed. On the trailer alone there
    /// is none, and the host keeps those of the last page's place.
    func reportPagesOnScreen() {
        let pages = content?.pagesOnScreen ?? []
        guard !pages.isEmpty, pages != translation.pagesOnScreen else { return }
        translation.pagesOnScreen = pages
        delegate?.readerDidChangePagesOnScreen(pages)
    }

    // MARK: ReaderPageViewDelegate

    func pageView(_ pageView: ReaderPageView, didFailToShowTranslation overlay: PageTranslationOverlay) {
        let page = pageView.page
        // Once for each translation the host gives the page: a page view made again for the same
        // file does not tell it twice.
        guard page >= 1, translation.failedPages.insert(page).inserted else { return }
        delegate?.readerDidFailToShowTranslation(page: page)
    }
}
