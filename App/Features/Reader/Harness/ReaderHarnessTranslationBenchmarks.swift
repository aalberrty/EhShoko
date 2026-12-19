#if DEBUG || HARNESS
import EhCore
import EhFeatures
import os
import QuartzCore
import UIKit

// Performance, compare-wipe, paging, and Allocations-trace checks for translation overlays.
extension ReaderHarnessSession {
    func checkCompare(_ report: ReaderHarnessExpectations, _ translation: ReaderHarnessTranslation) async {
        let cover: (inout ReaderHarnessSetup) -> Void = { $0.startPage = 2 }
        let setups = [
            ReaderHarnessSetup.scripted("compare-ltr", direction: .leftToRight).with(cover),
            ReaderHarnessSetup.scripted("compare-rtl", direction: .rightToLeft).with(cover),
            ReaderHarnessSetup.scripted("compare-vertical", direction: .vertical).with(cover),
            ReaderHarnessSetup.scripted(
                "compare-dual", direction: .leftToRight, isDualPage: true, exceptCover: true, isLandscape: true
            ).with(cover)
        ]
        for setup in setups {
            status = "translation: \(setup.name)"
            report.section(setup.name)
            let run = await open(setup, translation: translation)
            await run.settle()
            report.expect("the translations are shown", await run.waitForTranslations(), run.translationState)
            for fraction in [0.3, 0.5, 0.72] {
                run.model.proxy.setTranslationDisplay(.compare(fraction: fraction))
                report.expectCut(String(format: "line at %.2f, at rest", fraction), run, fraction: fraction)
            }
            await expectCutWhileTurning(report, run, fraction: 0.72)
            await run.zoom(onPage: run.model.currentPage, at: CGPoint(x: 0.5, y: 0.35))
            report.expectCut("zoomed in", run, fraction: 0.72)
            if setup.direction != .vertical,
               let spread = run.pageView(run.model.currentPage)?.superview?.superview as? UIScrollView {
                spread.setContentOffset(
                    CGPoint(x: spread.contentOffset.x + 60, y: spread.contentOffset.y), animated: false
                )
                report.expectCut("zoomed in and panned", run, fraction: 0.72)
            }
            run.model.proxy.setTranslationDisplay(.translated)
            let whole = run.pageViews.compactMap(\.translation.view)
                .allSatisfy { $0.visibleFromX == nil && !$0.clipsToBounds }
            report.expect("back on the translation: every overlay whole", whole, run.translationState)
            report.expectPlaced("and its patches in place", run)
        }
        await checkCompareCost(report, translation)
    }

    private func expectCutWhileTurning(
        _ report: ReaderHarnessExpectations, _ run: ReaderHarnessRun, fraction: Double
    ) async {
        _ = run.engine?.step(by: 1, animated: true)
        var worst = 0.0
        var samples = 0
        for _ in 0..<24 {
            try? await Task.sleep(for: .milliseconds(12))
            if let error = ReaderHarnessExpectations.cutError(run, fraction: fraction) {
                worst = max(worst, error.worst)
                samples += error.count
            }
        }
        report.expect(
            "while a page turns under the line", samples > 0 && worst < 0.1,
            String(format: "%d overlays sampled, furthest edge %.3f pt off", samples, worst)
        )
        await run.settle()
        await run.waitForTranslations()
        report.expectCut("after the turn", run, fraction: fraction)
    }

    private func checkCompareCost(_ report: ReaderHarnessExpectations, _ translation: ReaderHarnessTranslation) async {
        report.section("Dragging the line")
        let run = await openTranslated("compare-cost", translation)
        run.model.proxy.setTranslationDisplay(.compare(fraction: 0.5))
        CATransaction.flush()
        let loads = ReaderTranslationOverlayLoader.loadCount
        let asked = run.recorder.lines.count
        let contents = Self.patchContents(run)
        let before = Self.footprint()
        let (costs, frames) = await sweep(run)
        let endCut = ReaderHarnessExpectations.cutError(run, fraction: 0.08).map { $0.worst < 0.1 } ?? false
        report.expect("the line still cuts where it is", endCut, "")
        report.expect(
            "no patch file was read", ReaderTranslationOverlayLoader.loadCount == loads,
            "\(ReaderTranslationOverlayLoader.loadCount - loads) read"
        )
        let delta = run.recorder.lines.count - asked
        report.expect("the engine asked for nothing", delta == 0, "\(delta) calls")
        report.expect(
            "no bitmap was made: the same patch images, no new layer", Self.patchContents(run) == contents,
            "\(contents.count) patch layers"
        )
        report.note("       240 moves, main thread with the commit: \(Self.statistics(costs)) ms; \(frames.text)")
        report.note(String(
            format: "       footprint %.1f MB before the moves, %.1f MB after; load %.1f",
            before, Self.footprint(), Self.loadAverage()
        ))
        let overlays = run.pageViews.compactMap(\.translation.view).map { WeakBox($0) }
        await closeReader()
        try? await Task.sleep(for: .seconds(1))
        let left = overlays.count { $0.object != nil }
        report.expect("the reader closed: every overlay is gone", left == 0, "\(left) of \(overlays.count) left")
    }

    func checkCost(_ report: ReaderHarnessExpectations, _ translation: ReaderHarnessTranslation) async {
        report.section("What an overlay costs")
        let run = await openTranslated("translation-cost", translation, wait: false)
        guard let host = run.engine?.view else { return }
        for prepares in [true, false, true, false] {
            var loading: [Double] = []
            var showing: [Double] = []
            for page in [1, 2, 3, 4, 9, 10, 12, 13] {
                guard let overlay = translation.overlay(at: page) else { continue }
                var started = CACurrentMediaTime()
                guard let patches = await Self.loadPatches(overlay, prepared: prepares) else { continue }
                loading.append((CACurrentMediaTime() - started) * 1_000)
                CATransaction.flush()
                let view = ReaderTranslationOverlayView()
                host.addSubview(view)
                started = CACurrentMediaTime()
                view.show(patches)
                view.place(over: host.bounds, displayScale: host.traitCollection.displayScale)
                view.isHidden = false
                CATransaction.flush()
                showing.append((CACurrentMediaTime() - started) * 1_000)
                try? await Task.sleep(for: .milliseconds(100))
                view.removeFromSuperview()
            }
            let kind = prepares ? "prepared for display" : "the file's own bitmaps"
            report.note(
                "       \(kind): read off the main thread \(Self.statistics(loading)) ms; "
                    + "shown on the main thread, with the commit \(Self.statistics(showing)) ms"
            )
        }
        report.note(String(format: "       load average %.1f", Self.loadAverage()))
        for prepares in [true, false] {
            let before = Self.footprint()
            var held = await Self.holdPatches(pages: 1...20, translation: translation, prepared: prepares)
            try? await Task.sleep(for: .milliseconds(300))
            let bytes = held.flatMap(\.patches).reduce(0) { $0 + $1.image.bytesPerRow * $1.image.height }
            report.note(String(
                format: "       %d pages held, %@: footprint +%.1f MB for %.1f MB of patch bitmaps",
                held.count, prepares ? "prepared for display" : "the file's own bitmaps",
                Self.footprint() - before, Double(bytes) / 1_048_576
            ))
            held = []
            try? await Task.sleep(for: .milliseconds(300))
        }
    }

    /// Emits `TranslationPaging` signposts for Instruments; `-ReaderHarnessTranslationArm` runs one arm only.
    func checkPaging(_ report: ReaderHarnessExpectations, _ translation: ReaderHarnessTranslation) async {
        let turns = options.turnCount == 40 ? "Forty" : "\(options.turnCount)"
        report.section("\(turns) page turns, without and with the translation")
        report.note("       frames the main thread delivered, those more than half a frame late, and the longest")
        let signposter = Self.signposter
        let only = UserDefaults.standard.string(forKey: "ReaderHarnessTranslationArm")
        for direction in [ReaderDirection.leftToRight, .vertical] {
            let name = direction == .vertical ? "vertical" : "left to right"
            for round in 0..<min(options.repeatCount, 6) {
                for isTranslated in round.isMultiple(of: 2) ? [false, true] : [true, false]
                where only == nil || only == (isTranslated ? "translated" : "original") {
                    status = "translation: paging \(name) \(round + 1)"
                    let setup = ReaderHarnessSetup.scripted("translation-paging", direction: direction).with {
                        $0.failingPages = ReaderHarnessFailingPages()
                    }
                    let run = await open(setup, translation: isTranslated ? translation : nil)
                    await run.settle()
                    let loads = ReaderTranslationOverlayLoader.loadCount
                    var total = ReaderHarnessFrameMeter.Result()
                    let meter = ReaderHarnessFrameMeter()
                    let arm = isTranslated ? "translated" : "original"
                    let interval = signposter.beginInterval("TranslationPaging", "\(name), \(arm)")
                    for _ in 0..<options.turnCount {
                        meter.start()
                        _ = run.engine?.step(by: 1, animated: true)
                        await run.settle()
                        let frames = meter.stop()
                        total.frames += frames.frames
                        total.late += frames.late
                        total.worst = max(total.worst, frames.worst)
                    }
                    signposter.endInterval("TranslationPaging", interval)
                    report.note(String(
                        format: "       %@, %@: %@, %d patch files read, on page %d, load %.1f",
                        name, isTranslated ? "translated" : "original  ", total.text,
                        ReaderTranslationOverlayLoader.loadCount - loads, run.model.currentPage, Self.loadAverage()
                    ))
                }
            }
        }
    }

    /// Emits `TranslationOverlayHold` and `TranslationCompareSweep`, then exits while holding both for Allocations.
    func checkMemory(_ report: ReaderHarnessExpectations, _ translation: ReaderHarnessTranslation) async {
        report.section("Memory, for a recording of Allocations")
        let signposter = Self.signposter
        await closeReader()
        try? await Task.sleep(for: .seconds(2))
        var ledger = Self.ledger()
        let hold = signposter.beginInterval("TranslationOverlayHold")
        let held = await Self.holdPatches(pages: 1...20, translation: translation, prepared: true)
        try? await Task.sleep(for: .milliseconds(500))
        signposter.endInterval("TranslationOverlayHold", hold)
        let images = held.flatMap(\.patches).map(\.image)
        let bytes = images.reduce(0) { $0 + $1.bytesPerRow * $1.height }
        report.note(String(
            format: "       %d pages held, prepared for display: %d patches, %.2f MB of patch bitmaps",
            held.count, images.count, Double(bytes) / 1_048_576
        ))
        report.note("       the task's ledgers over it: \(Self.ledger().change(since: ledger))")

        let run = await openTranslated("memory-compare", translation, wait: false)
        report.expect("the translations are shown", await run.waitForTranslations(), run.translationState)
        try? await Task.sleep(for: .seconds(1))
        let contents = Self.patchContents(run)
        ledger = Self.ledger()
        run.model.proxy.setTranslationDisplay(.compare(fraction: 0.5))
        CATransaction.flush()
        let swept = await sweep(run)
        report.expect(
            "no bitmap was made: the same patch images, no new layer", Self.patchContents(run) == contents,
            "\(contents.count) patch layers"
        )
        report.note(
            "       240 moves, main thread with the commit: \(Self.statistics(swept.costs)) ms; \(swept.frames.text)"
        )
        report.note("       the task's ledgers over them: \(Self.ledger().change(since: ledger))")
        report.note("       ended with the reader open, in Compare, and the \(held.count) pages' patches held")
        if UserDefaults.standard.bool(forKey: "ReaderHarnessExitWhenDone") {
            report.finish()
            ReaderHarnessFiles.flush()
            withExtendedLifetime((held, run)) { exit(0) }
        }
    }

    private func sweep(_ run: ReaderHarnessRun) async -> (costs: [Double], frames: ReaderHarnessFrameMeter.Result) {
        let signposter = Self.signposter
        let meter = ReaderHarnessFrameMeter()
        var costs: [Double] = []
        let interval = signposter.beginInterval("TranslationCompareSweep")
        meter.start()
        for index in 0..<240 {
            let fraction = 0.5 - 0.42 * cos(Double(index) / 120 * .pi)
            let started = CACurrentMediaTime()
            run.model.proxy.setTranslationDisplay(.compare(fraction: fraction))
            CATransaction.flush()
            costs.append((CACurrentMediaTime() - started) * 1_000)
            try? await Task.sleep(for: .milliseconds(8))
        }
        let frames = meter.stop()
        signposter.endInterval("TranslationCompareSweep", interval)
        return (costs, frames)
    }

    private static let signposter = OSSignposter(
        subsystem: PerformanceSignposts.subsystem, category: PerformanceSignposts.category
    )

    private static func loadPatches(
        _ overlay: PageTranslationOverlay, prepared: Bool
    ) async -> PageTranslationPatches? {
        prepared ? (try? await ReaderTranslationOverlayLoader.load(overlay)) : (try? await overlay.patches())
    }

    private static func holdPatches(
        pages: ClosedRange<Int>, translation: ReaderHarnessTranslation, prepared: Bool
    ) async -> [PageTranslationPatches] {
        var held: [PageTranslationPatches] = []
        for page in pages {
            guard let overlay = translation.overlay(at: page),
                  let loaded = await loadPatches(overlay, prepared: prepared) else { continue }
            held.append(loaded)
        }
        return held
    }

    private static func patchContents(_ run: ReaderHarnessRun) -> [ObjectIdentifier] {
        run.pageViews.flatMap { $0.translation.view?.layer.sublayers ?? [] }.compactMap { layer in
            layer.contents.map { ObjectIdentifier($0 as AnyObject) }
        }
    }

    static func statistics(_ values: [Double]) -> String {
        let sorted = values.sorted()
        guard let most = sorted.last else { return "nothing" }
        return String(format: "median %.2f, most %.2f (n = %d)", sorted[sorted.count / 2], most, sorted.count)
    }

    static func footprint() -> Double { MemoryFootprint.current()?.megabytes ?? 0 }

    private static func ledger() -> MemoryFootprint {
        MemoryFootprint.current() ?? MemoryFootprint(current: 0, peak: 0)
    }

    private static func loadAverage() -> Double {
        var load = [Double](repeating: 0, count: 1)
        return getloadavg(&load, 1) == 1 ? load[0] : 0
    }
}

private extension MemoryFootprint {
    func change(since earlier: MemoryFootprint) -> String { ledgerChange(since: earlier) }
}
#endif
