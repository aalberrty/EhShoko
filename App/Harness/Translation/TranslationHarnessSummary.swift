#if DEBUG || HARNESS
import Foundation

/// A run's figures against the budgets of the translation README's section 12. Each check
/// says whether it is a budget figure at all: a debug build or a simulator never is.
nonisolated struct TranslationHarnessSummary: Codable, Sendable {
    struct Statistic: Codable, Sendable {
        var count: Int
        var meanMs: Double
        var medianMs: Double
        var maxMs: Double
    }

    struct AfterClose: Codable, Sendable {
        var round: Int
        var afterS: Double
        var aboveBaselineMB: Double
        var gpuMB: Double
    }

    struct Check: Codable, Sendable {
        var what: String
        var budget: String
        var measured: String
        var isWithin: Bool
    }

    var pages = 0
    var statuses: [String: Int] = [:]
    var sources: [String: Int] = [:]
    /// Stages 1 to 4 of the pages translated now.
    var neural: Statistic?
    var detectionAfterNetwork: Statistic?
    var drawing: Statistic?
    var drawingWithoutRepaintModel: Statistic?
    var writing: Statistic?
    var pageTotal: Statistic?
    /// Each repaint model call: one tile.
    var repaintTiles: Int = 0
    var repaintTileMeanMs: Double?
    var repaintTileMaxMs: Double?
    /// The first tile after each load of the repaint model, in the order of the loads: the
    /// system readies the GPU's program in it. The first is the launch's first.
    var repaintFirstTilesMs: [Double] = []
    /// The longest of the tiles that were not a load's first.
    var repaintLaterTileMaxMs: Double?
    /// On the page with a load's first tile: from the drawing asking for the repaint model
    /// to that tile's start, the longest of the run. It is the load when nothing started it
    /// ahead, and next to nothing when the load ran while the page was read.
    var repaintWaitBeforeFirstTileMaxMs: Double?
    /// What was left after each close, at each time asked for.
    var afterCloses: [AfterClose] = []
    var firstPageWaitingForModelsMs: Double?
    var peakAboveBaselineMB: Double?
    var gpuPeakMB: Double?
    var afterCloseAboveBaselineMB: Double?
    /// Files drawn more than once in the run, and how many of them came out different.
    var filesDrawnAgain = 0
    var filesDrawnDifferently = 0
    var cancelMsUntilIdleMax: Double?
    var isBudgetFigure: Bool
    var checks: [Check] = []

    init(_ result: TranslationHarnessResult) {
        isBudgetFigure = !result.device.isDebugBuild && !result.device.isSimulator
        pages = result.pages.count
        for page in result.pages {
            statuses[page.status.components(separatedBy: ":")[0], default: 0] += 1
            if let source = page.source { sources[source, default: 0] += 1 }
        }
        let computed = result.pages.filter { $0.source == "translated" }
        neural = Self.statistic(computed.compactMap(\.text?.totalMs))
        detectionAfterNetwork = Self.statistic(computed.compactMap(\.text?.afterNetworkMs))
        let drawn = result.pages.filter { $0.drawing != nil }
        drawing = Self.statistic(drawn.compactMap(\.drawing?.totalMs))
        drawingWithoutRepaintModel = Self.statistic(drawn.compactMap(\.drawing?.withoutRepaintModelMs))
        writing = Self.statistic(drawn.compactMap(\.writingMs))
        pageTotal = Self.statistic(result.pages.compactMap(\.totalMs))
        let firstTiles = result.pages.compactMap { $0.calls["firstRepaint"] }
        let laterTiles = result.pages.compactMap { $0.calls["repaint"] }
        let tiles = firstTiles + laterTiles
        repaintTiles = tiles.reduce(0) { $0 + $1.calls }
        if repaintTiles > 0 {
            repaintTileMeanMs = tiles.reduce(0) { $0 + $1.totalMs } / Double(repaintTiles)
            repaintTileMaxMs = tiles.map(\.longestMs).max()
        }
        repaintFirstTilesMs = firstTiles.map(\.longestMs)
        repaintLaterTileMaxMs = laterTiles.map(\.longestMs).max()
        // With the single window every call between two pages' ends is the later page's.
        repaintWaitBeforeFirstTileMaxMs = result.pages.compactMap { page -> Double? in
            guard let first = page.calls["firstRepaint"], let repainting = page.drawing?.repaintingMs else { return nil }
            return max(0, repainting - first.totalMs - (page.calls["repaint"]?.totalMs ?? 0))
        }.max()
        firstPageWaitingForModelsMs = computed.first?.waitingForModelsMs
        let megabyte = 1_048_576.0
        // Only a run through the service is the reader's memory; the load run holds one model at a time.
        if result.run != "load", result.run != "lines", let baseline = result.memory.baseline {
            if let run = result.memory.run {
                peakAboveBaselineMB = (Double(run.footprintPeak) - Double(baseline.footprint)) / megabyte
                gpuPeakMB = Double(run.gpuPeak) / megabyte
            }
            if let afterClose = result.memory.afterClose {
                afterCloseAboveBaselineMB = (Double(afterClose.footprint) - Double(baseline.footprint)) / megabyte
            }
            afterCloses = result.rounds.flatMap { round in
                round.afterClose.map { reading in
                    AfterClose(
                        round: round.round, afterS: reading.afterS,
                        aboveBaselineMB: (Double(reading.memory.footprint) - Double(baseline.footprint)) / megabyte,
                        gpuMB: Double(reading.memory.gpu) / megabyte
                    )
                }
            }
        }
        var hashes: [String: Set<String>] = [:]
        for page in result.pages {
            guard let hash = page.patchFileSHA256 else { continue }
            hashes[page.file, default: []].insert(hash)
        }
        let drawnAgain = Dictionary(grouping: result.pages.filter { $0.patchFileSHA256 != nil }, by: \.file)
            .filter { $0.value.count > 1 }
        filesDrawnAgain = drawnAgain.count
        filesDrawnDifferently = drawnAgain.keys.filter { (hashes[$0]?.count ?? 0) > 1 }.count
        cancelMsUntilIdleMax = result.cancels.map(\.msUntilIdle).max()
        checks = Self.checks(self, result: result)
    }

    private static func checks(_ summary: Self, result: TranslationHarnessResult) -> [Check] {
        var checks: [Check] = []
        func seconds(_ ms: Double) -> String { String(format: "%.2f s", ms / 1_000) }
        // A language model's time for a page and its memory are measured and shown, not
        // budgeted (README section 12), so the default translator's limits are not put to it.
        let isLanguageModel = result.setup?.translatorUnits == "llama.cpp"
        if let neural = summary.neural, !isLanguageModel {
            checks.append(Check(
                what: "Finding, reading and translating a page, mean", budget: "1.0 s",
                measured: seconds(neural.meanMs), isWithin: neural.meanMs <= 1_000
            ))
            checks.append(Check(
                what: "Finding, reading and translating the densest page", budget: "2.0 s",
                measured: seconds(neural.maxMs), isWithin: neural.maxMs <= 2_000
            ))
        }
        if let drawing = summary.drawingWithoutRepaintModel {
            checks.append(Check(
                what: "Repainting and drawing a page without the repaint model, worst", budget: "0.4 s",
                measured: seconds(drawing.maxMs), isWithin: drawing.maxMs <= 400
            ))
        }
        if let tile = summary.repaintTileMaxMs {
            checks.append(Check(
                what: "Each repaint model tile, worst", budget: "0.6 s", measured: seconds(tile), isWithin: tile <= 600
            ))
        }
        // The same budget, told apart: the first tile after a load has the system's work in it.
        if let first = summary.repaintFirstTilesMs.max() {
            checks.append(Check(
                what: "The first tile after the repaint model was loaded, worst", budget: "0.6 s",
                measured: seconds(first), isWithin: first <= 600
            ))
        }
        if let later = summary.repaintLaterTileMaxMs {
            checks.append(Check(
                what: "Every other repaint model tile, worst", budget: "0.6 s", measured: seconds(later),
                isWithin: later <= 600
            ))
        }
        if let waiting = summary.firstPageWaitingForModelsMs {
            checks.append(Check(
                what: "Getting ready: the first page's wait for the models (30 s after a cold start, 3 s otherwise)",
                budget: "30 s", measured: seconds(waiting), isWithin: waiting <= 30_000
            ))
        }
        if let peak = summary.peakAboveBaselineMB, !isLanguageModel {
            let withRepaint = result.loads.contains { $0.what == "repaint" && $0.failed == nil }
            let budget = withRepaint ? 420.0 : 150.0
            checks.append(Check(
                what: withRepaint ? "Memory with the repaint model loaded, above the baseline" : "Memory, above the baseline",
                budget: "\(Int(budget)) MB", measured: String(format: "%.0f MB", peak), isWithin: peak <= budget
            ))
        }
        if let after = summary.afterCloseAboveBaselineMB {
            checks.append(Check(
                what: "After the session closed, above the baseline", budget: "5 MB",
                measured: String(format: "%.1f MB", after), isWithin: after <= 5
            ))
        }
        let intervalArgument = result.arguments.firstIndex(of: "-TranslationHarnessInterval")
        let interval = intervalArgument.flatMap { result.arguments.dropFirst($0 + 1).first }.flatMap(Double.init) ?? 0
        if interval >= 10, result.pages.count >= 40 {
            let serious = result.thermal.firstPage["serious"] ?? result.thermal.firstPage["critical"]
            checks.append(Check(
                what: "Heat: the pages at one every ten seconds stay below serious", budget: "below serious",
                measured: serious.map { "serious at page \($0 + 1)" } ?? "never serious",
                isWithin: serious == nil
            ))
        }
        return checks
    }

    private static func statistic(_ values: [Double]) -> Statistic? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        let median = sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
        return Statistic(
            count: values.count, meanMs: values.reduce(0, +) / Double(values.count), medianMs: median,
            maxMs: sorted[sorted.count - 1]
        )
    }
}
#endif
