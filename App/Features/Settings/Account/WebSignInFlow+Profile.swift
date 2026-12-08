import EhCore
import EhFeatures
import Foundation
import WebKit

/// What the web sign-in asks of its web view, the same for `WebPage` (iOS 26) and `WKWebView`.
struct WebSignInWebView {
    let cookieStore: WKHTTPCookieStore
    /// Loads a page.
    let load: (URL) -> Void
    /// Runs a script's body in the page (`callAsyncJavaScript`), in the app's own script world
    /// so that the page's scripts cannot see or change it, and returns its result.
    let callJavaScript: (_ body: String, _ arguments: [String: Any]) async throws -> Any?
}

// MARK: Profile step

extension WebSignInFlow {
    /// Reads the name and picture in the web view, which has passed the forum's challenge
    /// (`WebSignInProfile` decides, stores and keeps to the time limit).
    func readProfile(in webView: WebSignInWebView) async {
        let cookies = await webView.cookieStore.allCookies().map(WebCookie.init)
        let page = WebSignInPage(
            openPage: { [weak self] url in
                guard let self else { throw CancellationError() }
                return try await self.open(url, in: webView)
            },
            fetchImage: { url in
                try await Self.fetchImage(url, in: webView)
            }
        )
        await WebSignInProfile.read(cookies: cookies, page: page)
    }

    func resumePendingLoad(with result: Result<URL, any Error>) {
        pendingLoad?.resume(with: result)
        pendingLoad = nil
    }

    /// Loads `url` and returns the page's HTML once a forum page has loaded.
    private func open(_ url: URL, in webView: WebSignInWebView) async throws -> String {
        let loaded = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                resumePendingLoad(with: .failure(CancellationError()))
                pendingLoad = continuation
                webView.load(url)
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.resumePendingLoad(with: .failure(CancellationError())) }
        }
        guard WebSignIn.isForum(loaded) else { throw URLError(.badServerResponse) }
        guard let html = try await webView.callJavaScript(Self.pageScript, [:]) as? String else {
            throw URLError(.cannotDecodeContentData)
        }
        return html
    }

    /// Fetches the picture from inside the page, on the forum's own origin only.
    private static func fetchImage(_ url: URL, in webView: WebSignInWebView) async throws -> WebImage? {
        guard url.scheme == "https", WebSignIn.isForum(url) else { return nil }
        let arguments: [String: Any] = [
            "address": url.absoluteString, "maximum": AccountPictureStore.maximumByteCount
        ]
        guard let answer = try await webView.callJavaScript(imageScript, arguments) as? [String: Any],
              let type = answer["type"] as? String, let data = answer["data"] as? String
        else { return nil }
        return WebImage(contentType: type, base64: data)
    }

    private static let pageScript = "return document.documentElement.outerHTML;"

    /// Answers `{ type, data }` (data in base64) for an image of at most `maximum` bytes, and
    /// `null` for anything else.
    private static let imageScript = """
        const response = await fetch(address, { credentials: "same-origin" });
        if (!response.ok) { return null; }
        const type = response.headers.get("content-type") || "";
        if (!type.toLowerCase().startsWith("image/")) { return null; }
        const buffer = await response.arrayBuffer();
        if (buffer.byteLength > maximum) { return null; }
        const bytes = new Uint8Array(buffer);
        let text = "";
        for (let start = 0; start < bytes.length; start += 32768) {
            text += String.fromCharCode.apply(null, bytes.subarray(start, start + 32768));
        }
        return { type: type, data: btoa(text) };
        """
}
