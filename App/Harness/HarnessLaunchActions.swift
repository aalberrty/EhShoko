import SwiftUI
#if DEBUG || HARNESS
import Darwin
#endif

extension View {
    /// Launch actions for measuring runs (`-HarnessLink`, `-HarnessClearImageCache`, `-HarnessExitAfter`).
    @ViewBuilder
    func harnessLaunchActions(open: @escaping (URL) -> Void) -> some View {
        #if DEBUG || HARNESS
        modifier(HarnessLaunchActions(open: open))
        #else
        self
        #endif
    }
}

#if DEBUG || HARNESS
private struct HarnessLaunchActions: ViewModifier {
    let open: (URL) -> Void
    private static var hasRun = false

    func body(content: Content) -> some View {
        content.task {
            guard !Self.hasRun, let request = HarnessLaunchRequest.atLaunch else { return }
            Self.hasRun = true
            await request.perform(open: open)
        }
    }
}

nonisolated struct HarnessLaunchRequest: Sendable {
    var link: URL?
    var clearsImageCache = false
    var exitAfter: Double?

    static var atLaunch: HarnessLaunchRequest? {
        let defaults = UserDefaults.standard
        let link = defaults.string(forKey: "HarnessLink").flatMap(URL.init(string:))
        let clears = defaults.bool(forKey: "HarnessClearImageCache")
        let seconds = defaults.double(forKey: "HarnessExitAfter")
        let exitAfter = seconds > 0 ? seconds : nil
        return (link != nil || clears || exitAfter != nil)
            ? HarnessLaunchRequest(link: link, clearsImageCache: clears, exitAfter: exitAfter) : nil
    }

    @MainActor
    func perform(open: (URL) -> Void) async {
        await HarnessFootprint.removeLast()
        if clearsImageCache { await HarnessImageCache.empty() }
        if let link { open(link) }
        guard let exitAfter else { return }
        do { try await Task.sleep(for: .seconds(exitAfter)) } catch { return }
        await HarnessFootprint(MemoryFootprint.current()).write()
        exit(0)
    }
}

enum HarnessImageCache {
    static func empty() async { await ImagePipeline.shared.clearAll() }
}

/// Footprint written to `Library/Caches/ListHarness/footprint.json` for `measure.sh`.
nonisolated struct HarnessFootprint: Codable, Sendable {
    var footprintMB: Double
    var peakFootprintMB: Double

    init(_ footprint: MemoryFootprint?) {
        footprintMB = footprint?.megabytes ?? 0
        peakFootprintMB = footprint?.peakMegabytes ?? 0
    }

    static var fileURL: URL { URL.cachesDirectory.appending(path: "ListHarness/footprint.json") }
    @concurrent static func removeLast() async { try? FileManager.default.removeItem(at: fileURL) }

    @concurrent func write() async {
        guard let data = try? JSONEncoder().encode(self) else { return }
        HarnessFile.write(data, to: Self.fileURL)
    }
}

/// File I/O helpers shared by the harnesses.
nonisolated enum HarnessFile {
    /// Writes atomically, falling back to an in-place write when `measure.sh`'s pre-created marker
    /// lives in a root-owned directory on device where atomic rename is rejected.
    static func write(_ data: Data, to url: URL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            try? data.write(to: url)
        }
    }

    static func append(_ data: Data, to url: URL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: url)
        }
    }
}

/// Process memory footprint and VM ledgers from `TASK_VM_INFO`.
nonisolated struct MemoryFootprint: Equatable, Sendable {
    var current: UInt64
    var peak: UInt64
    var anonymous: UInt64 = 0
    var fileBacked: UInt64 = 0
    var compressed: UInt64 = 0
    var graphics: Int64 = 0

    static func current() -> MemoryFootprint? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return nil }
        return MemoryFootprint(
            current: info.phys_footprint, peak: UInt64(max(info.ledger_phys_footprint_peak, 0)),
            anonymous: info.internal, fileBacked: info.external, compressed: info.compressed,
            graphics: info.ledger_tag_graphics_footprint
        )
    }

    var megabytes: Double { Double(current) / 1_048_576 }
    var peakMegabytes: Double { Double(peak) / 1_048_576 }

    func ledgerChange(since earlier: MemoryFootprint) -> String {
        func delta(_ now: Double, _ prev: Double) -> Double { (now - prev) / 1_048_576 }
        let format = "footprint %+.1f MB (now %.1f), anonymous %+.1f, "
            + "file-backed %+.1f, compressed %+.1f, graphics %+.1f"
        return String(
            format: format, delta(Double(current), Double(earlier.current)), megabytes,
            delta(Double(anonymous), Double(earlier.anonymous)), delta(Double(fileBacked), Double(earlier.fileBacked)),
            delta(Double(compressed), Double(earlier.compressed)), delta(Double(graphics), Double(earlier.graphics))
        )
    }
}
#endif
