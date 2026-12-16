import EhModels
import Foundation

// Image URLs for the reader. An image page (`/s/…`) and the multi-page viewer (`/mpv/…`) are asked
// for by their address.
extension EhRequestBuilder {
    /// Refetching an image that failed to load takes two steps: the image page as it is, to read
    /// the skip-server identifier, then this, which reloads the page with `nl=<identifier>` so the
    /// site picks another server.
    public func galleryNormalImageURLRefetch(thumbnailURL: URL, skipServerIdentifier: String) -> URLRequest {
        RequestEncoding.get(thumbnailURL.appendingQueryItems([
            RequestEncoding.item(.skipServerIdentifier, skipServerIdentifier)
        ]))
    }

    /// The `imagedispatch` API call that resolves one MPV page to an image URL.
    ///
    /// - Parameters:
    ///   - index: The page number as the site counts it (1-based).
    ///   - skipServerIdentifier: The `s` value of a previous dispatch for this page; sending
    ///     it as `nl` asks for a different image server.
    public func galleryMPVImageURL(
        gid: Int, index: Int, mpvKey: String, mpvImageKey: String, skipServerIdentifier: String?
    ) -> URLRequest {
        RequestEncoding.postJSON(apiURL, body: MPVImageDispatchBody(
            method: "imagedispatch", gid: gid, page: index,
            imgkey: mpvImageKey, mpvkey: mpvKey, nl: skipServerIdentifier
        ))
    }
}

private struct MPVImageDispatchBody: Encodable {
    let method: String
    let gid: Int
    let page: Int
    let imgkey: String
    let mpvkey: String
    /// Omitted when `nil`.
    let nl: String?
}
