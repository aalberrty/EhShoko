import EhFeatures
import UIKit

/// Warms pages around the viewport: announces URL-resolution needs, downloads upcoming image data
/// to disk, reads pixel dimensions for strip geometry, and pre-decodes nearby pages (2 ahead, 1 behind)
/// at the active `ImageDecodeTarget` into memory so entering pages hit `cachedImage` on frame 0.
final class ReaderPrefetcher {
    private struct UpdateKey: Equatable {
        var visible: ClosedRange<Int>?
        var loaded: ClosedRange<Int>?
        var pageCount: Int
        var limit: Int
        var decodeTarget: ImageDecodeTarget?
        var displayScale: CGFloat
    }

    var pageState: (Int) -> ReaderPageState = { _ in .pending }
    var onNeedPages: ([Int]) -> Void = { _ in }
    var onReleasePages: ([Int]) -> Void = { _ in }
    var onPixelSize: (Int, CGSize) -> Void = { _, _ in }

    private static let maximumConcurrentDownloads = 3
    private static let predecodeAheadCount = 2
    private static let predecodeBehindCount = 1

    private var lastUpdate: UpdateKey?
    private var window: ClosedRange<Int>?
    private var queue: [Int] = []
    private var loadedPages: ClosedRange<Int>?
    private var predecodePages: Set<Int> = []
    private var decodeTarget: ImageDecodeTarget?
    private var displayScale: CGFloat = 1

    private var running: [Int: (url: URL, task: Task<Void, Never>)] = [:]
    private var predecoding: [Int: (url: URL, target: ImageDecodeTarget, task: Task<Void, Never>)] = [:]
    private var predecoded: [Int: (url: URL, target: ImageDecodeTarget)] = [:]
    private var finished: [Int: URL] = [:]

    deinit {
        for entry in running.values { entry.task.cancel() }
        for entry in predecoding.values { entry.task.cancel() }
    }

    func update(
        visible: ClosedRange<Int>?, loaded: ClosedRange<Int>?, pageCount: Int, limit: Int,
        decodeTarget: ImageDecodeTarget? = nil, displayScale: CGFloat = 1
    ) {
        let scale = max(displayScale, 1)
        let key = UpdateKey(
            visible: visible, loaded: loaded, pageCount: pageCount,
            limit: limit, decodeTarget: decodeTarget, displayScale: scale
        )
        // Skip redundant work when layout frames repeat unchanged inputs (e.g. Ledger sheet animation).
        guard key != lastUpdate else { return }
        lastUpdate = key

        loadedPages = loaded
        self.decodeTarget = decodeTarget
        self.displayScale = scale

        let newWindow = visible.flatMap {
            ReaderPrefetchWindow.range(visible: $0, pageCount: pageCount, limit: limit)
        }
        queue = if let newWindow, let visible {
            ReaderPrefetchWindow.prioritized(newWindow, around: visible)
        } else {
            []
        }

        var predecode: Set<Int> = []
        if let visible, let newWindow, pageCount > 0 {
            let aheadStart = (loaded?.upperBound ?? visible.upperBound) + 1
            let aheadEnd = min(aheadStart + Self.predecodeAheadCount - 1, newWindow.upperBound)
            if aheadStart <= aheadEnd { predecode.formUnion(aheadStart...aheadEnd) }
            let behindEnd = (loaded?.lowerBound ?? visible.lowerBound) - 1
            let behindStart = max(behindEnd - Self.predecodeBehindCount + 1, newWindow.lowerBound)
            if behindStart <= behindEnd { predecode.formUnion(behindStart...behindEnd) }
        }
        predecodePages = predecode

        if newWindow != window {
            let changes = ReaderPrefetchWindow.changes(from: window, to: newWindow)
            window = newWindow
            for page in changes.removed {
                cancel(page)
                finished[page] = nil
                predecoded[page] = nil
            }
            if !changes.removed.isEmpty { onReleasePages(changes.removed) }
            if !changes.added.isEmpty {
                let added = Set(changes.added)
                onNeedPages(queue.filter(added.contains))
            }
        }
        prunePredecodes()
        schedule()
    }

    func pageDidChange(_ page: Int) {
        var currentURL: URL?
        if case .image(let url) = pageState(page) { currentURL = url }
        if running[page]?.url != currentURL { cancelDownload(page) }
        if predecoding[page]?.url != currentURL { cancelPredecode(page) }
        if finished[page] != currentURL { finished[page] = nil }
        // Clear on URL change or explicit reload so retried pages may attempt predecode once more.
        predecoded[page] = nil
        schedule()
    }

    func reset() {
        for page in Array(running.keys) { cancelDownload(page) }
        cancelPredecodes()
        predecoded = [:]
        finished = [:]
        queue = []
        predecodePages = []
        lastUpdate = nil
        if let window {
            self.window = nil
            onReleasePages(Array(window))
        }
    }

    func cancelPredecodes() {
        for entry in predecoding.values { entry.task.cancel() }
        predecoding = [:]
    }

    // MARK: Scheduling

    private func prunePredecodes() {
        for (page, entry) in predecoding {
            if !predecodePages.contains(page) || entry.target != decodeTarget {
                entry.task.cancel()
                predecoding[page] = nil
            }
        }
        for (page, entry) in predecoded where entry.target != decodeTarget {
            predecoded[page] = nil
        }
    }

    private func schedule() {
        for page in queue where loadedPages?.contains(page) != true {
            schedulePage(page)
        }
    }

    private func schedulePage(_ page: Int) {
        let wantsPredecode = decodeTarget != nil && predecodePages.contains(page)
        let needsPredecode = wantsPredecode && predecoding[page] == nil
        let needsDownload = running.count < Self.maximumConcurrentDownloads && running[page] == nil
        guard needsPredecode || needsDownload, case .image(let url) = pageState(page) else { return }

        if needsPredecode, let target = decodeTarget {
            // Track completed attempts so failed or cache-evicted images never spin-loop predecoding.
            if predecoded[page]?.url == url, predecoded[page]?.target == target {
                return
            }
            // Cancel any in-flight raw disk download when upgrading this page to a predecode.
            cancelDownload(page)
            if ImagePipeline.cachedImage(for: url, target: target) == nil {
                startPredecode(page, url: url, target: target)
            } else {
                finished[page] = url
                predecoded[page] = (url, target)
            }
            return
        }
        if needsDownload, finished[page] != url, predecoding[page] == nil {
            startDownload(page, url: url)
        }
    }

    private func startDownload(_ page: Int, url: URL) {
        let task = Task(priority: .utility) { [weak self] in
            let pixelSize = try? await ImagePipeline.prefetch(url)
            guard !Task.isCancelled else { return }
            self?.finishDownload(page, url: url, pixelSize: pixelSize)
        }
        running[page] = (url, task)
    }

    private func finishDownload(_ page: Int, url: URL, pixelSize: CGSize?) {
        guard running[page]?.url == url else { return }
        running[page] = nil
        finished[page] = url
        if let pixelSize { onPixelSize(page, pixelSize) }
        schedule()
    }

    private func startPredecode(_ page: Int, url: URL, target: ImageDecodeTarget) {
        let scale = displayScale
        let task = Task(priority: .utility) { [weak self] in
            let image = try? await ImagePipeline.image(
                for: url, target: target, displayScale: scale, keepsInMemory: true
            )
            guard !Task.isCancelled else { return }
            self?.finishPredecode(page, url: url, target: target, image: image)
        }
        predecoding[page] = (url, target, task)
    }

    private func finishPredecode(_ page: Int, url: URL, target: ImageDecodeTarget, image: UIImage?) {
        guard predecoding[page]?.url == url, predecoding[page]?.target == target else { return }
        predecoding[page] = nil
        finished[page] = url
        predecoded[page] = (url, target)
        if let image { onPixelSize(page, image.pixelSize) }
        schedule()
    }

    private func cancel(_ page: Int) {
        cancelDownload(page)
        cancelPredecode(page)
    }

    private func cancelDownload(_ page: Int) {
        running.removeValue(forKey: page)?.task.cancel()
    }

    private func cancelPredecode(_ page: Int) {
        predecoding.removeValue(forKey: page)?.task.cancel()
    }
}
