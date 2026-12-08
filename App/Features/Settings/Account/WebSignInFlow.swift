import EhFeatures
import SwiftUI
import WebKit

/// The steps of a web sign-in, the same in both web views (`WebSignIn` decides each one).
///
/// The forum's sign-in comes first. Once the forum has accepted it, the web view reads the
/// user's name and picture from the forum's profile page (`WebSignInProfile`, a few seconds at
/// most). ExHentai then signs the user in through the forum (`remoteapi.php`), so the web view
/// opens ExHentai and the cookies are
/// handed over as soon as ExHentai's `igneous` is in them, or when a page loads anywhere but
/// on the forum. A forum page that stops loading on the way is a check the user answers, so
/// the cover lifts for it. Closing the sheet on the way hands over what is there.
@Observable
@MainActor
final class WebSignInFlow {
    enum Phase: Equatable {
        case forum, profile, finishing, done
    }

    private(set) var phase = Phase.forum
    @ObservationIgnored private var watch: Task<Void, Never>?
    @ObservationIgnored var profileStep: Task<Void, Never>?
    /// The profile step waiting for the page it opened to load.
    @ObservationIgnored var pendingLoad: CheckedContinuation<URL, any Error>?

    /// A load ended at `url` in `webView`; `finish` takes the cookies.
    func loadDidEnd(at url: URL, in webView: WebSignInWebView, finish: @escaping ([WebCookie]) -> Void) {
        switch phase {
        case .forum:
            guard WebSignIn.isForumSignedIn(at: url) else { return }
            phase = .profile
            profileStep = Task { [weak self] in
                await self?.readProfile(in: webView)
                self?.goOnToExhentai(in: webView, finish: finish)
            }
        case .profile:
            resumePendingLoad(with: .success(url))
        case .finishing:
            if WebSignIn.endsAfterLoad(at: url) {
                Task { await hand(store: webView.cookieStore, to: finish) }
            }
        case .done:
            break
        }
    }

    /// The sheet is going away: a sign-in the forum accepted is handed over as it is.
    func close(store: WKHTTPCookieStore, finish: @escaping ([WebCookie]) -> Void) {
        watch?.cancel()
        profileStep?.cancel()
        resumePendingLoad(with: .failure(CancellationError()))
        guard phase == .profile || phase == .finishing else { return }
        Task { await hand(store: store, to: finish) }
    }

    /// Whether "Finishing sign-in…" covers the page: from the forum's sign-in on, except while
    /// a forum page waits for the user.
    func coversPage(at url: URL?, isLoading: Bool) -> Bool {
        switch phase {
        case .forum: false
        case .profile: true
        case .finishing: isLoading || !(url.map(WebSignIn.isForum) ?? false)
        case .done: true
        }
    }

    /// After the profile step: ExHentai, unless the sheet was closed meanwhile.
    private func goOnToExhentai(in webView: WebSignInWebView, finish: @escaping ([WebCookie]) -> Void) {
        guard phase == .profile, !(profileStep?.isCancelled ?? true) else { return }
        phase = .finishing
        webView.load(WebSignIn.exhentaiURL)
        watchForExhentai(in: webView.cookieStore, finish: finish)
    }

    /// The cookie store tells no one when a cookie arrives (`WKHTTPCookieStoreObserver` was not
    /// called for these in a web view of its own), so it is read twice a second.
    private func watchForExhentai(in store: WKHTTPCookieStore, finish: @escaping ([WebCookie]) -> Void) {
        watch = Task { [weak self] in
            while !Task.isCancelled, self?.phase == .finishing {
                let cookies = await store.allCookies().map(WebCookie.init)
                if WebSignIn.hasExhentaiCookie(cookies) {
                    self?.hand(cookies, to: finish)
                    return
                }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    private func hand(store: WKHTTPCookieStore, to finish: ([WebCookie]) -> Void) async {
        let cookies = await store.allCookies().map(WebCookie.init)
        hand(cookies, to: finish)
    }

    private func hand(_ cookies: [WebCookie], to finish: ([WebCookie]) -> Void) {
        guard phase != .done else { return }
        phase = .done
        watch?.cancel()
        profileStep?.cancel()
        finish(cookies)
    }
}

extension WebCookie {
    init(_ cookie: HTTPCookie) {
        self.init(name: cookie.name, value: cookie.value, domain: cookie.domain)
    }
}

/// What the web view shows while the sign-in finishes on ExHentai: the pages it passes through
/// are redirects and an empty page, not something to read.
struct WebSignInCover: View {
    @Environment(\.look) private var look

    var body: some View {
        ProgressView {
            Text(L10n.Localizable.LoginView.Web.finishing)
                .foregroundStyle(look.secondaryLabel)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(look.surface)
    }
}
