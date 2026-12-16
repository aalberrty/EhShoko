import EhModels
import Foundation

// Requests that leave before the screen that needs them is built: building a screen keeps the
// main actor busy for tens of milliseconds, and the site needs hundreds to answer. The screen
// asks as if nothing had happened and gets the answer under way (`HeadStartTransport`), so each
// of these must ask for exactly what its screen does. A client on another transport does nothing.
extension EhClient {
    /// The first page of the Front Page, of Popular, or of both.
    public func requestListsAhead(frontpage: Bool, popular: Bool, filter: Filter) {
        let builder = EhRequestBuilder(host: host())
        var requests: [URLRequest] = []
        if frontpage { requests.append(builder.frontpageGalleries(filter: filter)) }
        if popular { requests.append(builder.popularGalleries(filter: filter)) }
        sendAhead(requests)
    }

    /// What `galleryDetail(gid:galleryURL:)` asks for first.
    public func requestGalleryDetailAhead(galleryURL: URL) {
        sendAhead([EhRequestBuilder(host: host()).galleryDetail(galleryURL: galleryURL)])
    }

    private func sendAhead(_ requests: [URLRequest]) {
        (transport as? HeadStartTransport)?.sendAhead(requests)
    }
}
