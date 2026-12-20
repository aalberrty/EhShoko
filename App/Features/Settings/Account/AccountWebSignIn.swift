import EhCore
import EhFeatures
import SwiftUI
import WebKit

/// Unified `WKWebView` screen for the web sign-in, tags management and site settings on iOS 18 and 26:
/// a sheet of its own for the site's pages, the full-height step of `SignInSheet` for the sign-in.
/// Calls JavaScript only via ObjC `__callAsyncJavaScript` so binaries never link `libswiftWebKit.dylib`.
struct AccountWebView: View {
    let url: URL
    var onLoginFinished: (([WebCookie]) -> Void)?

    @State private var session = AccountWebSession()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.look) private var look

    /// A sign-in's bar says whose page asks for the password; the site's other pages show their title.
    private var isSignIn: Bool { onLoginFinished != nil }

    var body: some View {
        NavigationStack {
            WKWebViewContainer(url: url, session: session, onLoginFinished: onLoginFinished)
                .ignoresSafeArea(edges: .bottom)
                .overlay {
                    if session.coversPage {
                        WebSignInCover()
                    } else if let error = session.loadError {
                        ErrorStateView(
                            title: L10n.Localizable.ErrorView.Headline.networkingFailed,
                            message: error.localizedDescription,
                            systemImage: "wifi.exclamationmark"
                        ) { session.reload() }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(look.surface)
                    }
                }
                .overlay(alignment: .top) {
                    if isSignIn, session.isLoading, !session.coversPage { WebLoadingBar(progress: session.progress) }
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { SheetCloseButton { dismiss() } }
                    ToolbarItem(placement: .principal) {
                        if isSignIn { WebAddress(url: session.url ?? url) } else if session.isLoading { ProgressView() }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { session.reload() } label: {
                            Label(
                                L10n.Localizable.ReadingView.ContextMenu.Button.reload,
                                systemImage: "arrow.clockwise"
                            )
                        }
                        .disabled(session.coversPage || session.isLoading)
                    }
                }
                .navigationTitle(isSignIn ? "" : session.title).navigationBarTitleDisplayMode(.inline)
        }
        .onDisappear { session.close(finish: onLoginFinished) }
    }
}

/// The page's host, with a lock when the connection is HTTPS.
private struct WebAddress: View {
    let url: URL
    @Environment(\.look) private var look

    var body: some View {
        HStack(spacing: Tokens.Spacing.xSmall) {
            if url.scheme == "https" {
                Image(systemName: "lock.fill").font(.caption2).foregroundStyle(look.secondaryLabel)
                    .accessibilityHidden(true)
            }
            Text(verbatim: url.host() ?? "").font(.subheadline.weight(.semibold)).foregroundStyle(look.label)
                .lineLimit(1)
        }
    }
}

/// How far the page has loaded, as a line under the bar.
private struct WebLoadingBar: View {
    let progress: Double

    var body: some View {
        Rectangle().fill(.tint).frame(height: 2)
            .scaleEffect(x: max(0.05, progress), anchor: .leading)
            .animation(.linear(duration: 0.2), value: progress)
            .accessibilityHidden(true)
    }
}

/// Covers the pages loaded after the forum's sign-in, while the profile and ExHentai's cookie
/// are read. It shows the forum's name and picture as soon as the profile has given them.
private struct WebSignInCover: View {
    @Environment(UserStore.self) private var user
    @Environment(\.look) private var look

    var body: some View {
        VStack(spacing: Tokens.Spacing.medium) {
            if let name = user.knownName {
                AccountPortrait(pictureFile: user.pictureFile, size: 84).accessibilityHidden(true)
                Text(name).font(.title2.weight(.semibold)).fontDesign(look.titleDesign).foregroundStyle(look.label)
            }
            HStack(spacing: Tokens.Spacing.small) {
                ProgressView()
                Text(L10n.Localizable.LoginView.Web.finishing).foregroundStyle(look.secondaryLabel)
            }
        }
        .multilineTextAlignment(.center).padding(.horizontal, Tokens.Spacing.xLarge)
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(look.surface)
        .animation(.default, value: user.knownName)
        .accessibilityElement(children: .combine)
    }
}

@Observable
@MainActor
private final class AccountWebSession {
    enum Phase { case forum, profile, finishing, done }

    var isLoading = false
    var title = ""
    var url: URL?
    var loadError: (any Error)?
    private(set) var progress = 0.0
    private(set) var phase = Phase.forum

    @ObservationIgnored let dataStore = WKWebsiteDataStore.nonPersistent()
    @ObservationIgnored private weak var webView: WKWebView?
    @ObservationIgnored private var initialURL: URL?
    @ObservationIgnored private var hasLoadedOnce = false
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var watchTask: Task<Void, Never>?
    @ObservationIgnored private var profileTask: Task<Void, Never>?
    @ObservationIgnored private var pendingLoad: CheckedContinuation<URL, any Error>?

    private static let finishingTimeout = Duration.seconds(8)

    var coversPage: Bool {
        switch phase {
        case .forum: false
        case .profile, .done: true
        case .finishing: isLoading || !(url.map(WebSignIn.isForum) ?? false)
        }
    }

    func start(webView: WKWebView, url: URL) {
        loadTask?.cancel()
        observations.forEach { $0.invalidate() }
        self.webView = webView
        initialURL = url
        hasLoadedOnce = false
        loadError = nil
        // Omit `.initial` so `makeUIView` never mutates `@Observable` state during a SwiftUI view update.
        observations = [
            webView.observe(\.isLoading, options: [.new]) { [weak self] view, _ in
                MainActor.assumeIsolated {
                    if self?.isLoading != view.isLoading { self?.isLoading = view.isLoading }
                }
            },
            webView.observe(\.title, options: [.new]) { [weak self] view, _ in
                MainActor.assumeIsolated {
                    let next = view.title ?? ""
                    if self?.title != next { self?.title = next }
                }
            },
            webView.observe(\.url, options: [.new]) { [weak self] view, _ in
                MainActor.assumeIsolated {
                    if self?.url != view.url { self?.url = view.url }
                }
            },
            webView.observe(\.estimatedProgress, options: [.new]) { [weak self] view, _ in
                MainActor.assumeIsolated { self?.note(progress: view.estimatedProgress) }
            }
        ]
        loadTask = Task { [weak webView, dataStore] in
            let store = dataStore.httpCookieStore
            for cookie in HTTPCookieStorage.shared.cookies(for: url) ?? [] { await store.setCookie(cookie) }
            guard !Task.isCancelled else { return }
            webView?.load(URLRequest(url: url))
        }
    }

    /// WebKit reports progress in many small steps; the bar needs only the visible ones.
    private func note(progress next: Double) {
        if next < progress || next - progress >= 0.04 || next >= 1 { progress = next }
    }

    func reload() {
        loadError = nil
        guard let webView else { return }
        if webView.url != nil {
            webView.reload()
        } else if let initialURL {
            webView.load(URLRequest(url: initialURL))
        }
    }

    func navigationDidStart() {
        loadError = nil
    }

    func loadDidEnd(at loadedURL: URL?, finish: (([WebCookie]) -> Void)?) {
        loadError = nil
        hasLoadedOnce = true
        guard let loadedURL, let finish else { return }
        switch phase {
        case .forum:
            guard WebSignIn.isForumSignedIn(at: loadedURL) else { return }
            phase = .profile
            profileTask = Task { [weak self] in await self?.readProfile(); self?.goOnToExhentai(finish: finish) }
        case .profile:
            resumeLoad(.success(loadedURL))
        case .finishing:
            if WebSignIn.endsAfterLoad(at: loadedURL) { Task { self.hand(await self.allCookies(), to: finish) } }
        case .done: break
        }
    }

    func loadDidFail(_ error: any Error, finish: (([WebCookie]) -> Void)?) {
        let nsError = error as NSError
        guard !(nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled) else { return }
        switch phase {
        case .forum:
            if !hasLoadedOnce { loadError = error }
        case .done:
            break
        case .profile:
            resumeLoad(.failure(error))
        case .finishing:
            guard let finish else { return }
            // ExHentai navigation failed; complete login with the E-Hentai cookies already captured.
            Task { self.hand(await self.allCookies(), to: finish) }
        }
    }

    func close(finish: (([WebCookie]) -> Void)?) {
        loadTask?.cancel(); watchTask?.cancel(); profileTask?.cancel()
        observations.forEach { $0.invalidate() }; observations = []
        resumeLoad(.failure(CancellationError()))
        guard let finish, phase == .profile || phase == .finishing else { return }
        Task { hand(await allCookies(), to: finish) }
    }

    private func readProfile() async {
        let page = WebSignInPage(
            openPage: { [weak self] targetURL in
                guard let self else { throw CancellationError() }
                return try await self.openPage(targetURL)
            },
            fetchImage: { [weak self] imageURL in try await self?.fetchImage(imageURL) }
        )
        await WebSignInProfile.read(cookies: await allCookies(), page: page)
    }

    private func openPage(_ targetURL: URL) async throws -> String {
        try Task.checkCancellation()
        guard let webView else { throw CancellationError() }
        let loaded = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                resumeLoad(.failure(CancellationError()))
                pendingLoad = continuation
                webView.load(URLRequest(url: targetURL))
            }
        } onCancel: { Task { @MainActor [weak self] in self?.resumeLoad(.failure(CancellationError())) } }
        guard WebSignIn.isForum(loaded) else { throw URLError(.badServerResponse) }
        guard let html = try await webView.callClientJavaScript("return document.documentElement.outerHTML;") as? String
        else { throw URLError(.cannotDecodeContentData) }
        return html
    }

    private func fetchImage(_ imageURL: URL) async throws -> WebImage? {
        guard imageURL.scheme == "https", WebSignIn.isForum(imageURL), let webView else { return nil }
        let args: [String: Any] = ["address": imageURL.absoluteString, "maximum": AccountPictureStore.maximumByteCount]
        guard let answer = try await webView.callClientJavaScript(Self.imageScript, arguments: args) as? [String: Any],
              let type = answer["type"] as? String, let data = answer["data"] as? String
        else { return nil }
        return WebImage(contentType: type, base64: data)
    }

    private func goOnToExhentai(finish: @escaping ([WebCookie]) -> Void) {
        guard phase == .profile, !(profileTask?.isCancelled ?? true) else { return }
        phase = .finishing
        webView?.load(URLRequest(url: WebSignIn.exhentaiURL))
        watchTask = Task { [weak self] in
            let deadline = ContinuousClock.now + Self.finishingTimeout
            while !Task.isCancelled, let self, self.phase == .finishing {
                let cookies = await self.allCookies()
                guard !Task.isCancelled else { return }
                if WebSignIn.hasExhentaiCookie(cookies) || ContinuousClock.now >= deadline {
                    self.hand(cookies, to: finish)
                    return
                }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    private func allCookies() async -> [WebCookie] {
        await dataStore.httpCookieStore.allCookies().map(WebCookie.init)
    }

    private func hand(_ cookies: [WebCookie], to finish: ([WebCookie]) -> Void) {
        guard phase != .done else { return }
        phase = .done; watchTask?.cancel(); profileTask?.cancel()
        finish(cookies)
    }

    private func resumeLoad(_ result: Result<URL, any Error>) { pendingLoad?.resume(with: result); pendingLoad = nil }

    private static let imageScript = """
        const res = await fetch(address, { credentials: "same-origin" });
        if (!res.ok) return null;
        const type = res.headers.get("content-type") || "";
        if (!type.toLowerCase().startsWith("image/")) return null;
        const buf = await res.arrayBuffer();
        if (buf.byteLength > maximum) return null;
        const bytes = new Uint8Array(buf); let text = "";
        for (let idx = 0; idx < bytes.length; idx += 32768) {
            text += String.fromCharCode.apply(null, bytes.subarray(idx, idx + 32768));
        }
        return { type, data: btoa(text) };
        """
}

private struct WKWebViewContainer: UIViewRepresentable {
    let url: URL
    let session: AccountWebSession
    let onLoginFinished: (([WebCookie]) -> Void)?

    func makeCoordinator() -> Coordinator { Coordinator(session: session, onLoginFinished: onLoginFinished) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = session.dataStore
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.allowsBackForwardNavigationGestures = true
        webView.navigationDelegate = context.coordinator
        session.start(webView: webView, url: url)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.onLoginFinished = onLoginFinished
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.navigationDelegate = nil
        webView.stopLoading()
    }

    /// Drives login state transitions directly from WebKit navigation callbacks so fast `isLoading`
    /// coalescing or ExHentai load failures can never strand the `.finishing` overlay.
    final class Coordinator: NSObject, WKNavigationDelegate {
        let session: AccountWebSession
        var onLoginFinished: (([WebCookie]) -> Void)?

        init(session: AccountWebSession, onLoginFinished: (([WebCookie]) -> Void)?) {
            self.session = session
            self.onLoginFinished = onLoginFinished
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            session.navigationDidStart()
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            session.loadDidEnd(at: webView.url, finish: onLoginFinished)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
            session.loadDidFail(error, finish: onLoginFinished)
        }

        func webView(
            _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error
        ) {
            session.loadDidFail(error, finish: onLoginFinished)
        }
    }
}

private extension WKWebView {
    func callClientJavaScript(_ body: String, arguments: [String: Any] = [:]) async throws -> Any? {
        let answer: ScriptAnswer = try await withCheckedThrowingContinuation { continuation in
            __callAsyncJavaScript(body, arguments: arguments, inFrame: nil, in: .defaultClient) { result, error in
                if let error { continuation.resume(throwing: error) } else {
                    continuation.resume(returning: ScriptAnswer(value: result))
                }
            }
        }
        return answer.value
    }
}

private nonisolated struct ScriptAnswer: @unchecked Sendable { let value: Any? }

private extension WebCookie {
    nonisolated init(_ cookie: HTTPCookie) { self.init(name: cookie.name, value: cookie.value, domain: cookie.domain) }
}
