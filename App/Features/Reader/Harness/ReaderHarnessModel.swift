#if DEBUG || HARNESS
import EhCore
import EhFeatures
import EhModels
import Foundation
import Observation
import QuartzCore
import UIKit

/// Synthetic reader host implementing `ReaderEngineDataSource` and `ReaderEngineDelegate`.
@Observable
final class ReaderHarnessModel: ReaderEngineDataSource, ReaderEngineDelegate {
    var configuration: ReaderConfiguration
    private(set) var galleryPageCount: Int
    private(set) var currentPage: Int
    private(set) var isAtEnd = false
    var isPanelVisible: Bool
    var latency: Double
    var knowsAspectRatios: Bool { didSet { if knowsAspectRatios != oldValue { proxy.reloadData() } } }
    var showsClosingSlot: Bool { didSet { if showsClosingSlot != oldValue { proxy.reloadData() } } }
    var isStandInTall = false
    private(set) var standInTaps: [String: Int] = [:]
    var look: Look?
    var translationMode = ReaderHarnessTranslationMode.off {
        didSet { if translationMode != oldValue { translationModeDidChange() } }
    }
    var autoAdvanceInterval = 0.0 { didSet { restartAutoAdvance() } }
    private(set) var events: [String] = []

    @ObservationIgnored let setup: ReaderHarnessSetup
    @ObservationIgnored let proxy = ReaderEngineProxy()
    @ObservationIgnored var recorder: ReaderHarnessRecorder?
    @ObservationIgnored var translation: ReaderHarnessTranslation?
    @ObservationIgnored var pagesOnScreen: [Int] = []
    @ObservationIgnored private(set) var firstPageDelay: Double?
    @ObservationIgnored private let createdAt = CACurrentMediaTime()
    @ObservationIgnored private var states: [Int: ReaderPageState] = [:]
    @ObservationIgnored private var resolving: [Int: Task<Void, Never>] = [:]
    @ObservationIgnored private var attempts: [Int: Int] = [:]
    @ObservationIgnored private var reported: Set<Int> = []
    @ObservationIgnored private var failedPages: Set<Int> = []
    @ObservationIgnored private var autoAdvance: Task<Void, Never>?
    @ObservationIgnored private let session = UUID().uuidString.prefix(8).lowercased()

    init(setup: ReaderHarnessSetup = ReaderHarnessSetup(), translation: ReaderHarnessTranslation? = nil) {
        self.setup = setup
        configuration = setup.configuration
        galleryPageCount = setup.pageCount
        currentPage = setup.startPage
        isPanelVisible = setup.showsPanel
        latency = setup.latency
        knowsAspectRatios = setup.knowsAspectRatios
        showsClosingSlot = setup.hasTrailer
        look = setup.look
        ReaderHarnessURLProtocol.install()
        if let translation {
            self.translation = translation
            translationMode = .translated
            proxy.setTranslationDisplay(.translated)
        }
    }

    func setPageCount(_ count: Int) {
        guard count != galleryPageCount else { return }
        galleryPageCount = count
        resetPages()
    }

    func resetPages() {
        resolving.values.forEach { $0.cancel() }
        resolving = [:]
        states = [:]
        attempts = [:]
        reported = []
        failedPages = []
        proxy.reloadData()
    }

    func clearImageCache() {
        ImagePipeline.cache.clearCache()
        log("image cache cleared")
    }

    func stop() {
        translation?.stop()
        autoAdvance?.cancel()
        resolving.values.forEach { $0.cancel() }
    }

    func standInWasTapped(_ control: String) {
        standInTaps[control, default: 0] += 1
        log("closing page: \(control)")
        ReaderHarnessFiles.log("\(setup.name): stand-in control \(control) tapped")
    }

    static func failsResolutionFirst(_ page: Int) -> Bool { page % 7 == 0 }
    static func failsImageFirst(_ page: Int) -> Bool { page % 11 == 0 }

    func isSettled(_ page: Int) -> Bool {
        switch states[page] ?? .pending {
        case .pending: resolving[page] == nil
        case .failed: true
        case .image: reported.contains(page)
        }
    }

    // MARK: ReaderEngineDataSource

    var pageCount: Int {
        recorder?.add("D pageCount")
        return galleryPageCount
    }

    func pageState(at page: Int) -> ReaderPageState {
        recorder?.add("D pageState \(page)")
        return states[page] ?? .pending
    }

    func aspectRatio(at page: Int) -> CGFloat? {
        recorder?.add("D aspect \(page)")
        return knowsAspectRatios ? ReaderHarnessImages.spec(forPage: page).aspectRatio : nil
    }

    var hasTrailer: Bool {
        recorder?.add("D hasTrailer")
        return showsClosingSlot
    }

    func failureReason(at page: Int) -> AppError? { states[page] == .failed ? .networkingFailed : nil }
    var failedPageCount: Int { failedPages.count }

    func makeTrailerViewController() -> UIViewController? {
        recorder?.add("D makeTrailer")
        let started = CACurrentMediaTime()
        let name = setup.name
        let controller = switch setup.slotContent {
        case .standIn: ReaderHarnessStandIn.makeController(model: self)
        case .closingPage:
            ReaderClosingHarness.makeController(pageCount: galleryPageCount) {
                ReaderHarnessFiles.log("\(name): \($0)")
            }
        }
        let elapsed = (CACurrentMediaTime() - started) * 1_000
        log(String(format: "closing page made in %.1f ms, on page %d", elapsed, currentPage))
        return controller
    }

    func translationOverlay(at page: Int) -> PageTranslationOverlay? {
        recorder?.add("D translationOverlay \(page)")
        return translation?.overlay(at: page)
    }

    // MARK: ReaderEngineDelegate

    func readerDidChangeCurrentPage(_ page: Int) {
        recorder?.add("E page \(page)")
        currentPage = page
    }

    func readerNeedsPages(_ pages: [Int]) {
        recorder?.add("E needs " + pages.map(String.init).joined(separator: ","))
        for page in pages where (states[page] ?? .pending) == .pending { resolve(page) }
    }

    func readerNoLongerNeedsPages(_ pages: [Int]) {
        recorder?.add("E release " + pages.map(String.init).joined(separator: ","))
        for page in pages { resolving.removeValue(forKey: page)?.cancel() }
    }

    func readerDidRequestRetry(page: Int) {
        recorder?.add("E retry \(page)")
        log("retry page \(page)")
        retry(page)
    }

    func readerDidRequestRetryAllFailed() {
        recorder?.add("E retry all failed")
        log("retry \(failedPages.count) failed pages")
        for page in failedPages.sorted() { retry(page) }
    }

    func readerDidLoadImage(page: Int, pixelSize: CGSize) {
        recorder?.add("E loaded \(page) \(Int(pixelSize.width))x\(Int(pixelSize.height))")
        reported.insert(page)
        failedPages.remove(page)
        if firstPageDelay == nil {
            let delay = CACurrentMediaTime() - createdAt
            firstPageDelay = delay
            let msg = String(format: "%@: first page shown after %.0f ms (page %d)", setup.name, delay * 1_000, page)
            ReaderHarnessFiles.log(msg)
        }
        log("loaded page \(page) at \(Int(pixelSize.width))×\(Int(pixelSize.height))")
    }

    func readerDidFailToLoadImage(page: Int) {
        recorder?.add("E failed \(page)")
        reported.insert(page)
        failedPages.insert(page)
        log("image of page \(page) failed")
    }

    func readerDidTapToTogglePanel() {
        recorder?.add("E panel")
        ReaderHarnessFiles.log("\(setup.name): panel toggled")
        isPanelVisible.toggle()
    }

    func readerContextMenu(for page: Int) -> UIMenu? {
        typealias Strings = L10n.Localizable.ReadingView.ContextMenu.Button
        var actions = [
            UIAction(title: Strings.reload, image: UIImage(systemName: "arrow.counterclockwise")) { [weak self] _ in
                self?.readerDidRequestRetry(page: page)
            }
        ]
        if case .image(let url) = states[page] {
            let items = [
                (Strings.copy, "plus.square.on.square"), (Strings.save, "square.and.arrow.down"),
                (Strings.saveOriginal, "square.and.arrow.down.on.square"), (Strings.share, "square.and.arrow.up")
            ]
            actions += items.map { title, symbol in
                UIAction(title: title, image: UIImage(systemName: symbol)) { [weak self] _ in
                    self?.reportOriginal(of: url, page: page, action: title)
                }
            }
        }
        return UIMenu(children: actions)
    }

    func readerDidChangeTrailerVisibility(_ isCurrent: Bool) {
        recorder?.add("E trailer \(isCurrent)")
        ReaderHarnessFiles.log("\(setup.name): closing page \(isCurrent ? "current" : "away"), page \(currentPage)")
        isAtEnd = isCurrent
    }

    func readerDidFailToShowTranslation(page: Int) {
        recorder?.add("E translationFailed \(page)")
        ReaderHarnessFiles.log("\(setup.name): the translation of page \(page) could not be shown")
        guard let translation else { return }
        let drawsAgain = translation.didFail(page: page)
        proxy.reloadTranslation(page)
        guard drawsAgain else { return }
        let proxy = proxy
        translation.startMaking(pages: [page]) { proxy.reloadTranslation($0) }
    }

    func readerDidChangePagesOnScreen(_ pages: [Int]) { pagesOnScreen = pages }

    // MARK: Private

    private func translationModeDidChange() {
        if translationMode != .off, translation == nil {
            let created = ReaderHarnessTranslation()
            translation = created
            let pages = Array(currentPage...max(galleryPageCount, currentPage)) + Array(1..<currentPage).reversed()
            let proxy = proxy
            created.startMaking(pages: pages) { proxy.reloadTranslation($0) }
        }
        proxy.setTranslationDisplay(translationMode == .translated ? .translated : .original)
    }

    private func retry(_ page: Int) {
        reported.remove(page)
        failedPages.remove(page)
        attempts[page, default: 0] += 1
        states[page] = .pending
        proxy.reloadPage(page)
        resolve(page)
    }

    private func resolve(_ page: Int) {
        guard resolving[page] == nil else { return }
        let delay = setup.hasFixedLatency ? latency : latency * Double.random(in: 0.5...1.5)
        resolving[page] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            resolving[page] = nil
            let attempt = attempts[page, default: 0]
            let failsRes = setup.failingPages.map { $0.resolution.contains(page) }
                ?? (Self.failsResolutionFirst(page) && attempt == 0)
            let failsImg = setup.failingPages.map { $0.image.contains(page) }
                ?? (Self.failsImageFirst(page) && attempt == 0)
            if failsRes {
                states[page] = .failed
            } else if let url = ReaderHarnessURLProtocol.url(
                forPage: page, session: session, attempt: attempt,
                latency: setup.downloadLatency ?? latency, fails: failsImg
            ) {
                states[page] = .image(url)
            } else {
                states[page] = .failed
            }
            if states[page] == .failed { failedPages.insert(page) }
            proxy.reloadPage(page)
        }
    }

    private func reportOriginal(of url: URL, page: Int, action: String) {
        Task { [weak self] in
            let bytes = await ImagePipeline.storedOriginalData(for: url)?.count
            self?.log("\(action) page \(page): original " + (bytes.map { "\($0 / 1_024) KB on disk" } ?? "missing"))
        }
    }

    private func restartAutoAdvance() {
        autoAdvance?.cancel()
        autoAdvance = nil
        let interval = autoAdvanceInterval
        guard interval > 0 else { return }
        autoAdvance = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(interval))
                guard !Task.isCancelled, let self else { return }
                if !proxy.advance() {
                    autoAdvanceInterval = 0
                    return
                }
            }
        }
    }

    private func log(_ event: String) {
        events.append(event)
        if events.count > 4 { events.removeFirst(events.count - 4) }
    }
}

/// Ordered engine call recorder (`D`, `E`, `T`, `M` lines).
final class ReaderHarnessRecorder {
    private(set) var lines: [String] = []
    func add(_ line: String) { lines.append(line) }

    func add(_ event: ReaderEngineProbeEvent) {
        switch event {
        case .prefetch(let visible, let loaded):
            add("T prefetch visible=\(Self.text(visible)) loaded=\(Self.text(loaded))")
        case .configure(let page, let request):
            let target = request.target
            add("T configure \(page) px=\(target.pixelWidth)x\(target.pixelHeight ?? 0) keeps=\(request.keepsInMemory)")
        case .pageContent(let page): add("T content \(page)")
        }
    }

    private static func text(_ range: ClosedRange<Int>?) -> String {
        range.map { "\($0.lowerBound)...\($0.upperBound)" } ?? "none"
    }
}

/// Off-main-thread writer for `Library/Caches/ReaderHarness/` (also cleared by `TranslationHarnessRun`).
nonisolated enum ReaderHarnessFiles {
    static let directory = URL.cachesDirectory.appending(path: "ReaderHarness", directoryHint: .isDirectory)
    private static let queue = DispatchQueue(label: "app.ehshoko.reader-harness.files", qos: .utility)
    private static let origin = CACurrentMediaTime()

    static func write(_ lines: [String], to name: String) {
        let data = Data((lines.joined(separator: "\n") + "\n").utf8)
        queue.async { HarnessFile.write(data, to: directory.appending(path: name)) }
    }

    static func append(_ lines: [String], to name: String) {
        let data = Data((lines.joined(separator: "\n") + "\n").utf8)
        queue.async { HarnessFile.append(data, to: directory.appending(path: name)) }
    }

    static func flush() { queue.sync {} }

    static func log(_ line: String) {
        append([String(format: "%9.3f ", CACurrentMediaTime() - origin) + line], to: "log.txt")
    }
}

/// Counts late main-thread frames between `start()` and `stop()`.
final class ReaderHarnessFrameMeter: NSObject {
    struct Result {
        var frames = 0
        var late = 0
        var worst = 0.0
        var text: String { String(format: "frames=%d late=%d worst=%.0fms", frames, late, worst * 1_000) }
    }

    private var link: CADisplayLink?
    private var previous: CFTimeInterval = 0
    private var result = Result()

    func start() {
        link?.invalidate()
        result = Result()
        previous = 0
        let created = CADisplayLink(target: self, selector: #selector(tick(_:)))
        created.add(to: .main, forMode: .common)
        link = created
    }

    func stop() -> Result {
        link?.invalidate()
        link = nil
        return result
    }

    @objc private func tick(_ link: CADisplayLink) {
        defer { previous = link.timestamp }
        guard previous > 0 else { return }
        let interval = link.timestamp - previous
        result.frames += 1
        result.worst = max(result.worst, interval)
        if interval > link.duration * 1.5 { result.late += 1 }
    }
}
#endif
