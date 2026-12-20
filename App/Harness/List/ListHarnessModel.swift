#if DEBUG || HARNESS
import Dependencies
import EhCore
import EhModels
import Foundation
import Observation

/// Launch arguments and defaults for `-Harness list`.
nonisolated struct ListHarnessOptions: Equatable, Sendable {
    var slot = ListHarnessSlot.shelf
    var galleryCount = 500
    var pageSize = 0
    var width = 0
    var runs = 1
    var showsTags = false
    var showsDock = false
    var showsBar = false
    var hasCoversReady = false
    var keepsCoresAwake = false
    var runsAutomatically = false
    var exitsWhenDone = false
    var speed: Double = 2_000
    var coverLatency: Double = 0.08
    var observedSeconds: Double = 0
    var look: DesignStyle?

    static let settleDelay = 2.0
    static let endHold = 0.5
    static let maximumDuration = 180.0
    static let `default` = ListHarnessOptions()

    static var atLaunch: ListHarnessOptions {
        let defaults = UserDefaults.standard
        let count = defaults.integer(forKey: "HarnessCount")
        let speed = defaults.double(forKey: "HarnessSpeed")
        return ListHarnessOptions(
            slot: defaults.string(forKey: "HarnessSlot").flatMap(ListHarnessSlot.init(rawValue:)) ?? .shelf,
            galleryCount: count > 0 ? min(count, 5_000) : 500,
            pageSize: min(max(defaults.integer(forKey: "HarnessPageSize"), 0), 5_000),
            width: max(defaults.integer(forKey: "HarnessWidth"), 0),
            runs: min(max(defaults.integer(forKey: "HarnessRuns"), 1), 30),
            showsTags: defaults.bool(forKey: "HarnessTags"),
            showsDock: defaults.bool(forKey: "HarnessDock"),
            showsBar: defaults.bool(forKey: "HarnessBar") || defaults.string(forKey: "HarnessBar") == "command",
            hasCoversReady: defaults.bool(forKey: "HarnessCoversReady"),
            keepsCoresAwake: defaults.bool(forKey: "HarnessCoresAwake"),
            runsAutomatically: defaults.bool(forKey: "HarnessAutoRun"),
            exitsWhenDone: defaults.bool(forKey: "HarnessExitWhenDone"),
            speed: speed > 0 ? speed : 2_000,
            coverLatency: defaults.object(forKey: "HarnessCoverLatency") != nil
                ? max(defaults.double(forKey: "HarnessCoverLatency"), 0) : 0.08,
            observedSeconds: min(max(defaults.double(forKey: "HarnessObserve"), 0), 600),
            look: defaults.string(forKey: "HarnessLook").flatMap(DesignStyle.init(rawValue:))
        )
    }
}

/// State and execution driver for the list harness (`Library/Caches/ListHarness/result.json`).
@Observable
final class ListHarnessModel {
    enum Phase: Equatable {
        case preparing, ready, observing, running
        case finished(ListHarnessResult)
        case failed(String)
    }

    var options: ListHarnessOptions { didSet { applyOptions(from: oldValue) } }
    private(set) var galleries: [Gallery] = []
    private(set) var phase = Phase.preparing
    private(set) var listID = 0

    @ObservationIgnored let settings: SettingsStore
    @ObservationIgnored let scroller = ListHarnessScroller()
    @ObservationIgnored private var session = ListHarnessModel.newSession()
    @ObservationIgnored private var coverDecodesAtStart = 0
    @ObservationIgnored private var coversServedAtStart = 0
    @ObservationIgnored private var results: [ListHarnessResult] = []
    @ObservationIgnored private var observer: ListHarnessObserver?
    @ObservationIgnored private var lastSave: Task<Void, Never>?
    @ObservationIgnored @Dependency(\.imageCacheClient) private var imageCache

    private static let settingsSuite = "app.ehshoko.list-harness"

    init(options: ListHarnessOptions) {
        self.options = options
        let defaults = UserDefaults(suiteName: Self.settingsSuite) ?? .standard
        defaults.removePersistentDomain(forName: Self.settingsSuite)
        settings = SettingsStore(defaults: defaults)
    }

    func start() async {
        guard phase == .preparing else { return }
        ListHarnessURLProtocol.install()
        await ListHarnessResult.removeLast()
        await imageCache.configure(.standard(physicalMemory: ProcessInfo.processInfo.physicalMemory))
        applySettings()
        await prepareGalleries()
        if options.observedSeconds > 0 {
            await observe()
        } else if options.runsAutomatically {
            for index in 1...options.runs {
                if index > 1 { await startOver() }
                if options.hasCoversReady { await loadCovers() }
                try? await Task.sleep(for: .seconds(ListHarnessOptions.settleDelay))
                guard !Task.isCancelled else { return }
                await run()
                guard case .finished = phase else { break }
            }
        } else {
            return
        }
        if options.exitsWhenDone {
            // Let trailing signposts flush into Instruments before terminating.
            try? await Task.sleep(for: .milliseconds(500))
            exit(0)
        }
    }

    func run() async {
        guard phase != .running, phase != .preparing, phase != .observing else { return }
        // Interactive re-runs skip `startOver()`; reset baseline counters so each run is isolated.
        if phase != .ready { resetCounters() }
        phase = .running
        let measured = await ListHarnessAwake.during(options.keepsCoresAwake) {
            await scroller.run(speed: options.speed)
        }
        guard let measured else {
            phase = .failed("No scroll view with room to scroll was found in the slot.")
            return
        }
        let result = ListHarnessResult(
            slot: options.slot.rawValue, options: options, galleryCount: galleries.count, metrics: measured,
            byHand: false, footprint: MemoryFootprint.current(),
            coversServed: ListHarnessURLProtocol.servedCount.withLock { $0 } - coversServedAtStart,
            coversDecoded: CoverDecodeCounter.value - coverDecodesAtStart
        )
        phase = .finished(result)
        results.append(result)
        await ListHarnessResult.write(results)
    }

    private func observe() async {
        phase = .observing
        await ListHarnessAwake.during(options.keepsCoresAwake) {
            let observer = ListHarnessObserver(scroller: scroller) { [weak self] stretch in
                guard let self else { return }
                results.append(ListHarnessResult(
                    slot: options.slot.rawValue, options: options, galleryCount: galleries.count,
                    metrics: stretch, byHand: true, footprint: MemoryFootprint.current()
                ))
                save()
            }
            self.observer = observer
            observer.begin()
            try? await Task.sleep(for: .seconds(options.observedSeconds))
            observer.end()
            self.observer = nil
        }
        save()
        await lastSave?.value
        phase = .ready
    }

    private func save() {
        let snapshot = results
        let previous = lastSave
        lastSave = Task {
            await previous?.value
            await ListHarnessResult.write(snapshot)
        }
    }

    private func loadCovers() async {
        let urls = galleries.compactMap(\.coverURL)
        await withTaskGroup(of: Void.self) { group in
            var next = urls.makeIterator()
            for _ in 0..<8 {
                guard let url = next.next() else { break }
                group.addTask { _ = await CoverLoads.shared.load(url) }
            }
            while await group.next() != nil {
                if let url = next.next() {
                    group.addTask { _ = await CoverLoads.shared.load(url) }
                }
            }
        }
    }

    private func startOver() async {
        phase = .preparing
        await HarnessImageCache.empty()
        session = Self.newSession()
        await prepareGalleries()
        listID += 1
    }

    private func prepareGalleries() async {
        coverDecodesAtStart = CoverDecodeCounter.value
        coversServedAtStart = ListHarnessURLProtocol.servedCount.withLock { $0 }
        galleries = await ListHarnessGalleries.make(
            count: options.galleryCount, session: session, coverLatency: options.coverLatency
        )
        ListHarnessCells.begin(galleries.map(\.gid))
        phase = .ready
    }

    private static func newSession() -> String { String(UUID().uuidString.prefix(8).lowercased()) }

    func stop() {
        scroller.cancel()
        observer?.end()
    }

    private func applyOptions(from old: ListHarnessOptions) {
        if options.showsTags != old.showsTags || options.slot != old.slot || options.showsBar != old.showsBar {
            applySettings()
        }
        if options.slot != old.slot, !galleries.isEmpty { resetCounters() }
    }

    private func resetCounters() {
        coverDecodesAtStart = CoverDecodeCounter.value
        coversServedAtStart = ListHarnessURLProtocol.servedCount.withLock { $0 }
        ListHarnessCells.begin(galleries.map(\.gid))
    }

    private func applySettings() {
        settings.showsTagsInList = options.showsTags
        settings.wallDensity = options.slot.wallDensity ?? .medium
        settings.ledgerShowsCovers = options.slot != .ledgerTitles
        if options.showsBar { settings.designStart = .wall }
    }
}

/// One measured scroll; JSON keys match `Scripts/measure_report.py`.
nonisolated struct ListHarnessResult: Equatable, Sendable, Codable {
    var slot: String
    var galleries: Int
    var tags: Bool
    var dock: Bool
    var speed: Double
    var duration: Double
    var frames: Int
    var distance: Double
    var reachedEnd: Bool
    var frameDurationMs: Double
    var byHand: Bool
    var coresAwake: Bool
    var coversReady: Bool
    var footprintMB: Double
    var peakFootprintMB: Double
    var coversServed: Int
    var coversDecoded: Int
    var mainThreadCPUMs: Double
    var cellsCreated: Int
    var cellsCounted: Bool
    var cellsBuiltAgain: Int
    var cellsBuiltAhead: Int
    var cpuPerCellMs: Double

    init(
        slot: String, options: ListHarnessOptions, galleryCount: Int, metrics: HarnessScrollMetrics,
        byHand: Bool, footprint: MemoryFootprint?, coversServed: Int? = nil, coversDecoded: Int = 0
    ) {
        self.slot = slot
        galleries = galleryCount
        tags = options.showsTags
        dock = options.showsDock
        speed = byHand ? (metrics.duration > 0 ? metrics.distance / metrics.duration : 0) : options.speed
        duration = metrics.duration
        frames = metrics.frames
        distance = metrics.distance
        reachedEnd = byHand ? false : metrics.reachedEnd
        frameDurationMs = metrics.frameDuration * 1_000
        self.byHand = byHand
        coresAwake = options.keepsCoresAwake
        coversReady = options.hasCoversReady
        footprintMB = footprint?.megabytes ?? 0
        peakFootprintMB = footprint?.peakMegabytes ?? 0
        self.coversServed = coversServed ?? metrics.coversServed
        self.coversDecoded = coversDecoded
        mainThreadCPUMs = metrics.mainThreadCPU * 1_000
        cellsCounted = metrics.cellBodies > 0
        cellsCreated = cellsCounted ? metrics.cellBodies : metrics.coversServed
        cellsBuiltAgain = metrics.cellsAgain
        cellsBuiltAhead = metrics.cellsAhead
        cpuPerCellMs = cellsCreated > 0 ? mainThreadCPUMs / Double(cellsCreated) : 0
    }

    static var fileURL: URL { URL.cachesDirectory.appending(path: "ListHarness/result.json") }

    var summary: String {
        String(
            format: "%@%@%@: %.1f s, %.0f pt, %d frames, footprint %.0f MB (peak %.0f MB), "
                + "covers served %d, decoded by CoverImage %d, main thread %.0f ms for %d cells "
                + "(%@; %d built before, %d built ahead), %.2f ms a cell%@",
            slot, dock ? " + dock" : "", byHand ? ", by hand" : "", duration, distance, frames, footprintMB,
            peakFootprintMB, coversServed, coversDecoded, mainThreadCPUMs, cellsCreated,
            cellsCounted ? "bodies" : "covers", cellsBuiltAgain, cellsBuiltAhead, cpuPerCellMs,
            coresAwake ? ", cores awake" : ""
        )
    }

    @concurrent static func removeLast() async { try? FileManager.default.removeItem(at: fileURL) }

    @concurrent static func write(_ results: [ListHarnessResult]) async {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(ListHarnessResults(runs: results)) else { return }
        HarnessFile.write(data, to: Self.fileURL)
        if let latest = results.last { print("ListHarness result \(results.count): \(latest.summary)") }
    }
}

nonisolated struct ListHarnessResults: Codable, Sendable {
    var runs: [ListHarnessResult]
}
#endif
