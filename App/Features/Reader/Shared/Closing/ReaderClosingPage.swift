import Dependencies
import EhCore
import EhFeatures
import EhModels
import SwiftUI
import UIKit
#if DEBUG || HARNESS
import EhDatabase
import EhNetworking
import QuartzCore
import Synchronization
#endif

// MARK: - ReaderClosingPage

/// Closing page hosted in the engine's trailing slot after the last page.
struct ReaderClosingPage: View {
    let gallery: Gallery
    let pageCount: Int
    let sizeReporter: ReaderClosingSizeReporter
    let ownDetail: ReaderClosingOwnDetail
    let viewport: ReaderViewport?

    @Environment(\.readerClosingContext) private var context
    @Environment(\.readerPageStyle) private var style
    @Dependency(\.settings) private var settings
    @Dependency(\.userStore) private var userStore
    @State private var hud: HUDConfiguration?

    static let bottomReserve: CGFloat = 176

    static func bottomReserve(hasBottomInset: Bool, coveredBottom: CGFloat) -> CGFloat {
        hasBottomInset ? 0 : max(bottomReserve, coveredBottom)
    }

    static func makeController(
        gallery: Gallery, pageCount: Int, viewport: ReaderViewport? = nil,
        makeDetail: @escaping @MainActor (Gallery) -> GalleryDetailModel = { GalleryDetailModel(gallery: $0) }
    ) -> UIViewController {
        ReaderClosingProbe.asked()
        let reporter = ReaderClosingSizeReporter()
        let page = ReaderClosingPage(
            gallery: gallery, pageCount: pageCount, sizeReporter: reporter,
            ownDetail: ReaderClosingOwnDetail(make: makeDetail), viewport: viewport
        )
        let controller = UIHostingController(rootView: page)
        controller.view.backgroundColor = .clear
        reporter.controller = controller
        return controller
    }

    var body: some View {
        let detail = context?.detail ?? ownDetail.model
        let hasBottomInset = viewport?.hasBottomInset ?? false
        let reserve = Self.bottomReserve(
            hasBottomInset: hasBottomInset,
            coveredBottom: hasBottomInset ? 0 : (viewport?.coveredBottom ?? 0)
        )
        ReaderClosingSlotLayout {
            ScrollView(.vertical) {
                column(detail: detail)
                    .padding(.bottom, reserve)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                        sizeReporter.contentHeightDidChange(height)
                    }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background { Color(uiColor: .readerBackground).ignoresSafeArea() }
        .modifier(ReaderClosingFeedback(detail: detail, recordsTip: context?.detail == nil, hud: $hud))
        .hud($hud)
        .lookEnvironment(style.look, accent: style.accent ?? .systemBlue)
        .environment(userStore)
        .task { await loadDetail() }
    }

    @ViewBuilder
    private func column(detail: GalleryDetailModel?) -> some View {
        let view = ReaderClosingColumn(
            gallery: gallery, pageCount: pageCount, detail: detail,
            prefersJapaneseTitle: settings.displaysJapaneseTitle,
            leave: context.map { context in { context.leave(to: $0) } },
            onHUD: { hud = $0 }
        )
        #if DEBUG || HARNESS
        view.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
            ReaderClosingProbe.laidOut(height: height)
        }
        #else
        view
        #endif
    }

    private func loadDetail() async {
        guard context?.detail == nil else {
            ReaderClosingProbe.presenterModelShown()
            return
        }
        await ownDetail.model(for: gallery).load()
    }
}

@Observable
final class ReaderClosingOwnDetail {
    private(set) var model: GalleryDetailModel?
    @ObservationIgnored private let make: @MainActor (Gallery) -> GalleryDetailModel

    init(make: @escaping @MainActor (Gallery) -> GalleryDetailModel) { self.make = make }

    func model(for gallery: Gallery) -> GalleryDetailModel {
        if let model { return model }
        let made = make(gallery)
        model = made
        ReaderClosingProbe.detailMade()
        return made
    }
}

final class ReaderClosingSizeReporter {
    weak var controller: UIViewController?
    private var height: CGFloat = 0

    func contentHeightDidChange(_ newHeight: CGFloat) {
        guard abs(newHeight - height) >= 0.5, let controller else { return }
        height = newHeight
        controller.preferredContentSize = CGSize(width: controller.view.bounds.width, height: newHeight)
    }
}

private struct ReaderClosingFeedback: ViewModifier {
    let detail: GalleryDetailModel?
    let recordsTip: Bool
    @Binding var hud: HUDConfiguration?

    @Environment(UserStore.self) private var userStore

    func body(content: Content) -> some View {
        content
            .sensoryFeedback(trigger: detail?.feedback) { _, feedback in
                feedback.map { $0.isSuccess ? .success : .error }
            }
            .onChange(of: detail?.favoriteReport) { _, report in
                guard let report else { return }
                let folderName = userStore.favoriteFolderName(report.folder)
                hud = .symbol("heart.fill", title: L10n.Localizable.List.Favorited.hud(folderName))
                if recordsTip { FavoriteTip.record(report) }
            }
    }
}

// MARK: - ReaderClosingSlotLayout

struct ReaderClosingSlotLayout: Layout {
    struct Cache {
        var width: CGFloat?
        var height: CGFloat = 0
    }

    func makeCache(subviews: Subviews) -> Cache { Cache() }

    func updateCache(_ cache: inout Cache, subviews: Subviews) {
        cache.width = nil
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        guard let content = subviews.first else { return .zero }
        let width = proposal.width ?? content.sizeThatFits(.unspecified).width
        if let height = proposal.height, height > 0, height.isFinite {
            return CGSize(width: width, height: height)
        }
        return CGSize(width: width, height: contentHeight(content, width: width, cache: &cache))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        guard let content = subviews.first else { return }
        let height = contentHeight(content, width: bounds.width, cache: &cache)
        let frame = height <= bounds.height
            ? CGRect(x: bounds.minX, y: bounds.midY - height / 2, width: bounds.width, height: height)
            : bounds
        content.place(at: frame.origin, proposal: ProposedViewSize(frame.size))
    }

    private func contentHeight(_ content: LayoutSubview, width: CGFloat, cache: inout Cache) -> CGFloat {
        if cache.width == width { return cache.height }
        let height = content.sizeThatFits(ProposedViewSize(width: width, height: nil)).height.rounded(.up)
        cache.width = width
        cache.height = height
        return height
    }
}

// MARK: - ReaderClosingContext (Trait Bridge)

nonisolated final class ReaderClosingContext: Equatable, Sendable {
    let detail: GalleryDetailModel?
    private let exit: @MainActor (ReaderExit) -> Void

    init(detail: GalleryDetailModel?, exit: @escaping @MainActor (ReaderExit) -> Void) {
        self.detail = detail
        self.exit = exit
    }

    @MainActor
    func leave(to destination: ReaderExit) { exit(destination) }

    static func == (lhs: ReaderClosingContext, rhs: ReaderClosingContext) -> Bool { lhs === rhs }
}

extension View {
    func readerClosingContext(
        detail: GalleryDetailModel?, exit: @escaping @MainActor (ReaderExit) -> Void
    ) -> some View {
        modifier(ReaderClosingScope(detail: detail, exit: exit))
    }
}

private struct ReaderClosingScope: ViewModifier {
    @State private var context: ReaderClosingContext

    init(detail: GalleryDetailModel?, exit: @escaping @MainActor (ReaderExit) -> Void) {
        _context = State(initialValue: ReaderClosingContext(detail: detail, exit: exit))
    }

    func body(content: Content) -> some View {
        content.environment(\.readerClosingContext, context)
    }
}

nonisolated struct ReaderClosingContextTrait: UITraitDefinition {
    static let defaultValue: ReaderClosingContext? = nil
}

extension UITraitCollection {
    nonisolated var readerClosingContext: ReaderClosingContext? { self[ReaderClosingContextTrait.self] }
}

extension UIMutableTraits {
    nonisolated var readerClosingContext: ReaderClosingContext? {
        get { self[ReaderClosingContextTrait.self] }
        set { self[ReaderClosingContextTrait.self] = newValue }
    }
}

nonisolated private struct ReaderClosingContextKey: EnvironmentKey, UITraitBridgedEnvironmentKey {
    static let defaultValue: ReaderClosingContext? = nil
    static func read(from traitCollection: UITraitCollection) -> ReaderClosingContext? {
        traitCollection.readerClosingContext
    }
    static func write(to mutableTraits: inout UIMutableTraits, value: ReaderClosingContext?) {
        mutableTraits.readerClosingContext = value
    }
}

extension EnvironmentValues {
    nonisolated var readerClosingContext: ReaderClosingContext? {
        get { self[ReaderClosingContextKey.self] }
        set { self[ReaderClosingContextKey.self] = newValue }
    }
}

// MARK: - Probe & Harness Controller

enum ReaderClosingProbe {
    #if DEBUG || HARNESS
    private(set) static var pagesMade = 0
    private(set) static var detailModelsMade = 0
    private static var askedAt: Double?
    private static var presenterModelPage = 0
    #endif

    static func asked() {
        #if DEBUG || HARNESS
        pagesMade += 1
        askedAt = CACurrentMediaTime()
        record("asked for by the engine (page \(pagesMade) since launch)")
        #endif
    }

    static func laidOut(height: CGFloat) {
        #if DEBUG || HARNESS
        guard let askedAt else { return }
        self.askedAt = nil
        let milliseconds = (CACurrentMediaTime() - askedAt) * 1_000
        let tall = Int(height.rounded())
        let elapsed = Int(milliseconds.rounded())
        record("column laid out \(tall) pt tall, \(elapsed) ms after it was asked for")
        #endif
    }

    static func detailMade() {
        #if DEBUG || HARNESS
        detailModelsMade += 1
        record("own detail model made, loading (model \(detailModelsMade) since launch)")
        #endif
    }

    static func presenterModelShown() {
        #if DEBUG || HARNESS
        guard presenterModelPage != pagesMade else { return }
        presenterModelPage = pagesMade
        record("shown with the presenting gallery page's model, nothing made")
        #endif
    }

    private static func record(_ event: String) {
        #if DEBUG || HARNESS
        @Dependency(\.appLogger) var logger
        logger.info("Closing page: \(event)", category: "Reader")
        #endif
    }
}

#if DEBUG || HARNESS
enum ReaderClosingHarness {
    static func makeController(pageCount: Int, log: @escaping @Sendable (String) -> Void) -> UIViewController {
        log("closing page made (\(ReaderClosingProbe.pagesMade + 1) since launch)")
        let gallery = Gallery(
            gid: "1", token: "harness",
            title: "(C105) [Harness Circle (Mizu Artist)] The Closing Page of a Made-up Gallery [English]",
            rating: 4.5, tags: [], category: .doujinshi, uploader: "harness", pageCount: pageCount,
            postedDate: Date(timeIntervalSince1970: 1_760_000_000), coverURL: nil,
            galleryURL: URL(string: "https://e-hentai.org/g/1/harness/")
        )
        return ReaderClosingPage.makeController(gallery: gallery, pageCount: pageCount) { gallery in
            log("closing page: detail model made (\(ReaderClosingProbe.detailModelsMade + 1) since launch)")
            let requests = ReaderClosingHarnessRequests()
            return withDependencies {
                $0.ehClient = EhClient(
                    transport: ReaderClosingHarnessTransport { url in
                        log("closing page: detail request \(requests.next()) of this model, \(url)")
                    },
                    cookies: CookieStore(storage: HTTPCookieStorage()),
                    host: { .ehentai }
                )
                $0.database = inMemoryDatabase()
            } operation: {
                GalleryDetailModel(gallery: gallery)
            }
        }
    }

    private static func inMemoryDatabase() -> AppDatabase {
        do { return try AppDatabase.makeInMemory() } catch {
            fatalError("The harness could not create an in-memory database: \(error)")
        }
    }
}

nonisolated private final class ReaderClosingHarnessRequests: Sendable {
    private let count = Mutex(0)
    func next() -> Int { count.withLock { $0 += 1; return $0 } }
}

nonisolated private struct ReaderClosingHarnessTransport: HTTPTransport {
    let onRequest: @Sendable (String) -> Void
    func send(_ request: URLRequest) async throws -> HTTPResponse {
        onRequest(request.url?.absoluteString ?? "no URL")
        try await Task.sleep(for: .milliseconds(400))
        throw URLError(.notConnectedToInternet)
    }
}
#endif
