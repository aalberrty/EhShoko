#if DEBUG || HARNESS
import EhCore
import EhFeatures
import os
import QuartzCore
import UIKit

// The part `memory` of the harness's translation check, made for a recording of Instruments'
// Allocations taken from a terminal. Such a recording can be read for what is alive when it
// ends, with the time each block was made, and for nothing that was freed before. So this
// part ends the app while it still holds what is asked about, and marks two signpost
// intervals to cut the list by:
//
// - `TranslationOverlayHold`: the patches of twenty pages are read and prepared as a page
//   view's overlay holds them. What was made inside it and is alive at the end is what
//   overlays cost.
// - `TranslationCompareSweep`: Compare is chosen and the line moved 240 times over a reader
//   that shows its translations. What was made inside it and is alive at the end is what
//   comparing adds: a second bitmap of a page would be there.
//
// It also notes the task's own ledgers before and after each, for a device where the app's
// footprint does not move with these bitmaps. Run only when named: it tidies nothing up.
extension ReaderHarnessSession {
    func checkMemory(_ report: ReaderHarnessExpectations, _ translation: ReaderHarnessTranslation) async {
        report.section("Memory, for a recording of Allocations")
        let signposter = OSSignposter(subsystem: PerformanceSignposts.subsystem, category: PerformanceSignposts.category)
        await closeReader()
        try? await Task.sleep(for: .seconds(2))

        var ledger = ReaderHarnessMemoryLedger.current()
        var held: [PageTranslationPatches] = []
        let hold = signposter.beginInterval("TranslationOverlayHold")
        for page in 1...20 {
            guard let overlay = translation.overlay(at: page) else { continue }
            if let patches = try? await ReaderTranslationOverlayLoader.load(overlay) { held.append(patches) }
        }
        try? await Task.sleep(for: .milliseconds(500))
        signposter.endInterval("TranslationOverlayHold", hold)
        let images = held.flatMap(\.patches).map(\.image)
        let bytes = images.reduce(0) { $0 + $1.bytesPerRow * $1.height }
        report.note(String(
            format: "       %d pages held, prepared for display: %d patches, %.2f MB of patch bitmaps",
            held.count, images.count, Double(bytes) / 1_048_576
        ))
        report.note("       the task's ledgers over it: \(ReaderHarnessMemoryLedger.current().change(since: ledger))")

        let run = await open(
            ReaderHarnessSetup.scripted("memory-compare", direction: .leftToRight).with { $0.startPage = 2 },
            translation: translation
        )
        await run.settle()
        report.expect("the translations are shown", await run.waitForTranslations(), run.translationState)
        try? await Task.sleep(for: .seconds(1))
        let contents = Self.patchContents(run)
        ledger = ReaderHarnessMemoryLedger.current()
        run.model.proxy.setTranslationDisplay(.compare(fraction: 0.5))
        CATransaction.flush()
        let swept = await sweep(run)
        report.expect(
            "no bitmap was made: the same patch images, no new layer", Self.patchContents(run) == contents,
            "\(contents.count) patch layers"
        )
        report.note("       240 moves, main thread with the commit: \(Self.statistics(swept.costs)) ms; \(swept.frames.text)")
        report.note("       the task's ledgers over them: \(ReaderHarnessMemoryLedger.current().change(since: ledger))")
        report.note("       ended with the reader open, in Compare, and the \(held.count) pages' patches held")

        // The recording ends with the app: the reader and the patches must be alive then.
        if UserDefaults.standard.bool(forKey: "ReaderHarnessExitWhenDone") {
            report.finish()
            ReaderHarnessFiles.flush()
            withExtendedLifetime((held, run)) { exit(0) }
        }
    }
}

/// The task's memory as the kernel's ledgers count it, in megabytes.
nonisolated struct ReaderHarnessMemoryLedger {
    /// What the system holds against the app, and ends it for.
    var footprint = 0.0
    /// Anonymous memory: the heap and what was mapped without a file.
    var anonymous = 0.0
    /// Pages of mapped files. Not part of the footprint: the system can drop them.
    var fileBacked = 0.0
    var compressed = 0.0
    /// The part of the footprint the system counts as graphics.
    var graphics = 0.0

    static func current() -> ReaderHarnessMemoryLedger {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return ReaderHarnessMemoryLedger() }
        let megabyte = 1_048_576.0
        return ReaderHarnessMemoryLedger(
            footprint: Double(info.phys_footprint) / megabyte, anonymous: Double(info.internal) / megabyte,
            fileBacked: Double(info.external) / megabyte, compressed: Double(info.compressed) / megabyte,
            graphics: Double(info.ledger_tag_graphics_footprint) / megabyte
        )
    }

    func change(since earlier: ReaderHarnessMemoryLedger) -> String {
        String(
            format: "footprint %+.1f MB (now %.1f), anonymous %+.1f, file-backed %+.1f, compressed %+.1f, graphics %+.1f",
            footprint - earlier.footprint, footprint, anonymous - earlier.anonymous, fileBacked - earlier.fileBacked,
            compressed - earlier.compressed, graphics - earlier.graphics
        )
    }
}
#endif
