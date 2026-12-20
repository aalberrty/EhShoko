import EhFeatures
import SwiftUI
import WebKit

/// A site page in a web view: web login, tags management and the settings page.
///
/// The page loads with the app's cookies for its host. With `onLoginFinished`, the page is a
/// web sign-in (`WebSignInFlow`) and hands the web view's site cookies back.
///
/// Each web view has its own non-persistent data store, seeded from the app's cookies when it
/// opens. The app's cookie store stays the only record of the session, so after a logout no web
/// view can show the old account.
struct AccountWebView: View {
    let url: URL
    var onLoginFinished: (([WebCookie]) -> Void)?

    var body: some View {
        if #available(iOS 26, *) {
            WebPageAccountView(url: url, onLoginFinished: onLoginFinished)
        } else {
            LegacyAccountWebView(url: url, onLoginFinished: onLoginFinished)
        }
    }
}

@available(iOS 26, *)
private struct WebPageAccountView: View {
    let url: URL
    let onLoginFinished: (([WebCookie]) -> Void)?

    @State private var session = WebSession()
    @State private var signIn = WebSignInFlow()
    @Environment(\.dismiss) private var dismiss

    private var page: WebPage { session.page }
    private var cookieStore: WKHTTPCookieStore { session.dataStore.httpCookieStore }

    var body: some View {
        NavigationStack {
            WebView(page)
                .ignoresSafeArea(edges: .bottom)
                .overlay {
                    if signIn.coversPage(at: page.url, isLoading: page.isLoading) {
                        WebSignInCover()
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        SheetCloseButton { dismiss() }
                    }
                    ToolbarItem(placement: .principal) {
                        if page.isLoading {
                            ProgressView()
                        }
                    }
                }
                .navigationTitle(page.title)
                .navigationBarTitleDisplayMode(.inline)
        }
        .task { await load() }
        .onChange(of: page.isLoading) { _, isLoading in
            guard !isLoading, let url = page.url, let onLoginFinished else { return }
            signIn.loadDidEnd(at: url, in: signInWebView, finish: onLoginFinished)
        }
        .onDisappear {
            if let onLoginFinished {
                signIn.close(store: cookieStore, finish: onLoginFinished)
            }
        }
    }

    private var signInWebView: WebSignInWebView {
        WebSignInWebView(
            cookieStore: cookieStore,
            load: { [page] in _ = page.load(URLRequest(url: $0)) },
            callJavaScript: { [page] body, arguments in
                try await page.callJavaScript(body, arguments: arguments, contentWorld: .defaultClient)
            }
        )
    }

    private func load() async {
        for cookie in HTTPCookieStorage.shared.cookies(for: url) ?? [] {
            await cookieStore.setCookie(cookie)
        }
        page.load(URLRequest(url: url))
    }
}

@available(iOS 26, *)
@MainActor
private final class WebSession {
    let dataStore = WKWebsiteDataStore.nonPersistent()
    let page: WebPage

    init() {
        var configuration = WebPage.Configuration()
        configuration.websiteDataStore = dataStore
        page = WebPage(configuration: configuration)
    }
}
