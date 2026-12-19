import Dependencies
import EhCore
import EhModels
import EhNetworking
import Foundation
import Observation

/// Resolves incoming gallery links (`ehshoko://`, share extension, clipboard) and presents them.
@Observable
public final class DeepLinkModel {
    public enum Progress: Equatable, Sendable {
        case loading
        case failed
    }

    public struct Request: Equatable, Sendable {
        let id: Int
        let url: URL
    }

    public var progress: Progress?
    public private(set) var request: Request?
    @ObservationIgnored var isAcceptingLinks = false

    private let router: AppRouter
    @ObservationIgnored private var requestCount = 0

    @ObservationIgnored @Dependency(\.ehClient) private var client
    @ObservationIgnored @Dependency(\.database) private var database
    @ObservationIgnored @Dependency(\.settings) private var settings
    @ObservationIgnored @Dependency(\.clipboardClient) private var clipboard
    @ObservationIgnored @Dependency(\.clipboardChangeCountStore) private var clipboardChangeCount
    @ObservationIgnored @Dependency(\.continuousClock) private var clock
    @ObservationIgnored @Dependency(\.appLogger) private var logger

    init(router: AppRouter) {
        self.router = router
    }

    public func open(_ url: URL) {
        requestCount += 1
        request = Request(id: requestCount, url: url)
    }

    public func handleRequest() async {
        guard isAcceptingLinks, let request else { return }
        await handle(request.url)
        if self.request == request {
            self.request = nil
        }
    }

    func checkClipboard() {
        guard settings.detectsLinksFromClipboard else { return }
        let changeCount = clipboard.changeCount()
        guard changeCount != clipboardChangeCount.load() else { return }
        clipboardChangeCount.save(changeCount)
        if let url = clipboard.url() {
            open(url)
        }
    }

    func handle(_ link: URL) async {
        let link = EhURL.resolvingAppScheme(link)
        guard EhURL.isHandleable(link), let gid = EhURL.galleryID(of: link) else { return }
        let url = LinkRedirection(settings: settings).redirect(link)
        async let found = resolve(url, gid: gid)
        if router.presentedGallery != nil {
            router.dismissPresentedGallery()
            do {
                try await clock.sleep(for: .seconds(1))
            } catch {
                return
            }
        }
        guard let gallery = await found else { return }

        let analysis = EhURL.analyze(url)
        if let page = analysis.pageIndex {
            do {
                try await database.updateReadingProgress(gid: gid, progress: page)
            } catch {
                logger.warning("Saving the linked page failed: \(error)", category: Self.logCategory)
            }
        }
        guard !Task.isCancelled else { return }
        let target: GalleryLinkTarget? = if let page = analysis.pageIndex {
            .page(page)
        } else if let commentID = analysis.commentID {
            .comment(commentID)
        } else {
            nil
        }
        router.present(gallery, target: target)
    }

    private func resolve(_ url: URL, gid: String) async -> Gallery? {
        if let stored = try? await database.gallery(gid: gid) {
            return LinkRedirection(settings: settings).redirect(stored)
        }
        guard !Task.isCancelled else { return nil }
        progress = .loading
        do {
            let gallery = try await client.gallery(from: url)
            progress = nil
            return gallery
        } catch is CancellationError {
            progress = nil
        } catch {
            logger.info("Opening a gallery link failed: \(error)", category: Self.logCategory)
            progress = .failed
        }
        return nil
    }

    nonisolated static let logCategory = "DeepLink"
}

/// Applies "Redirects links to the selected host" for in-app gallery links.
nonisolated struct LinkRedirection: Sendable {
    let host: GalleryHost?

    init(host: GalleryHost?) {
        self.host = host
    }

    @MainActor init(settings: SettingsStore) {
        host = settings.redirectsLinksToSelectedHost ? settings.galleryHost : nil
    }

    func redirect(_ url: URL) -> URL {
        guard let host, let linkHost = EhURL.galleryHost(of: url), linkHost != host else { return url }
        return EhURL.replacingHost(of: url, with: host) ?? url
    }

    func redirect(_ gallery: Gallery) -> Gallery {
        guard let galleryURL = gallery.galleryURL else { return gallery }
        let redirected = redirect(galleryURL)
        guard redirected != galleryURL else { return gallery }
        return gallery.moved(to: redirected)
    }
}
