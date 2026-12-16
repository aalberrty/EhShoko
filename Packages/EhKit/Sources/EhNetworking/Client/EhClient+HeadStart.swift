import Foundation

extension EhClient {
    /// Sends requests before the screen that needs them is built: building a screen keeps the
    /// main actor busy for tens of milliseconds, and the site needs hundreds to answer. The
    /// screen asks as if nothing had happened and gets the answer under way
    /// (`HeadStartTransport`), so each of these must be exactly what its screen asks for.
    /// A client on another transport does nothing.
    public func sendAhead(_ requests: (EhRequestBuilder) -> [URLRequest]) {
        (transport as? HeadStartTransport)?.sendAhead(requests(EhRequestBuilder(host: host())))
    }
}
