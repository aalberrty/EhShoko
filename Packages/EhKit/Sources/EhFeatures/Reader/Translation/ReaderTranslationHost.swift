import EhCore
import Foundation

/// What `ReaderTranslationModel` needs of the reader that owns it.
@MainActor
protocol ReaderTranslationHost: AnyObject {
    var engine: ReaderEngineCommands? { get }
    var currentPage: Int { get }
    /// Whether the closing page after the last page is current.
    var isAtEnd: Bool { get }
    /// The address the engine shows a page's image from, once the page is resolved.
    func translationImageURL(of page: Int) -> URL?
    /// Translate was pressed and the models are not installed: the download sheet opens.
    func translationNeedsModels()
    /// Translate was pressed on a device that cannot translate pages: a note says why.
    func translationNotCapable(_ refusal: PageTranslationDeviceRefusal)
}
