#if DEBUG || HARNESS
import Darwin
import Dependencies
import EhCore
import EhDatabase
import EhModels
import Foundation
import ObjectiveC
import Synchronization

/// Walks malloc zones to count live per-design objects (`Documents/part-harness-heap*.txt`).
enum PartHarnessHeap {
    private static let prefixes = ["Shelf", "Wall", "Ledger", "TabsBar", "CommandBar"]

    static func report() -> String {
        let classes = candidates()
        guard !classes.isEmpty else { return "No class of a per-design type is loaded." }
        let lines = zip(classes, scan(for: classes.map(\.pointer)))
            .filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }.map { "\($0.1)\t\($0.0.name)" }
        return lines.isEmpty
            ? "No object of a per-design type is alive (\(classes.count) such classes are loaded)."
            : lines.joined(separator: "\n")
    }

    @discardableResult
    static func writeReport(named name: String = "part-harness-heap.txt") -> String {
        let text = report()
        if let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            try? text.write(to: folder.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        return text
    }

    private struct Candidate {
        let pointer: UInt
        let name: String
    }

    private static func candidates() -> [Candidate] {
        var count: UInt32 = 0
        guard let list = objc_copyClassList(&count) else { return [] }
        defer { free(UnsafeMutableRawPointer(list)) }
        let addresses = UnsafeRawPointer(list)
        var found: [Candidate] = []
        for index in 0..<Int(count) {
            let pointer = addresses.load(fromByteOffset: index * MemoryLayout<UInt>.stride, as: UInt.self)
            let type: AnyClass = unsafeBitCast(pointer, to: AnyClass.self)
            guard prefixes.contains(where: String(cString: class_getName(type)).contains) else { continue }
            let name = _typeName(type)
            let tokens = name.split { !($0.isLetter || $0.isNumber || $0 == "_") }
            guard tokens.contains(where: { token in
                prefixes.contains { token.hasPrefix($0) && token.dropFirst($0.count).first?.isUppercase == true }
            }) else { continue }
            found.append(Candidate(pointer: pointer, name: name))
        }
        return found.sorted { $0.pointer < $1.pointer }
    }

    private static func scan(for classes: [UInt]) -> [Int] {
        // Leading 0 word prevents this pointer table itself from matching `classes[0]` during enumeration.
        let block = UnsafeMutablePointer<UInt>.allocate(capacity: classes.count + 1)
        let counts = UnsafeMutablePointer<Int>.allocate(capacity: classes.count)
        defer {
            block.deallocate()
            counts.deallocate()
        }
        block.initialize(to: 0)
        let pointers = block + 1
        pointers.initialize(from: classes, count: classes.count)
        counts.initialize(repeating: 0, count: classes.count)
        var scan = HeapScan(pointers: pointers, counts: counts, count: classes.count)
        var zones: UnsafeMutablePointer<vm_address_t>?
        var zoneCount: UInt32 = 0
        guard malloc_get_all_zones(mach_task_self_, nil, &zones, &zoneCount) == KERN_SUCCESS, let zones else {
            return Array(repeating: 0, count: classes.count)
        }
        withUnsafeMutablePointer(to: &scan) { context in
            for index in 0..<Int(zoneCount) {
                guard let zone = UnsafeMutablePointer<malloc_zone_t>(bitPattern: zones[index]),
                      let introspect = zone.pointee.introspect,
                      let enumerate = introspect.pointee.enumerator else { continue }
                // Must not allocate between force_lock and force_unlock.
                introspect.pointee.force_lock?(zone)
                _ = enumerate(
                    mach_task_self_, context, UInt32(MALLOC_PTR_IN_USE_RANGE_TYPE), zones[index], nil, recordHeapRanges
                )
                introspect.pointee.force_unlock?(zone)
            }
        }
        return (0..<classes.count).map { counts[$0] }
    }
}

nonisolated private struct HeapScan {
    let pointers: UnsafeMutablePointer<UInt>
    let counts: UnsafeMutablePointer<Int>
    let count: Int
}

#if arch(x86_64)
nonisolated private let heapClassMask: UInt = 0x0000_7FFF_FFFF_FFF8
#elseif targetEnvironment(simulator)
nonisolated private let heapClassMask: UInt = 0x007F_FFFF_FFFF_FFF8
#else
nonisolated private let heapClassMask: UInt = 0x0000_000F_FFFF_FFF8
#endif

nonisolated private func recordHeapRanges(
    _ task: task_t, _ context: UnsafeMutableRawPointer?, _ type: UInt32,
    _ ranges: UnsafeMutablePointer<vm_range_t>?, _ rangeCount: UInt32
) {
    guard let context, let ranges else { return }
    let scan = context.assumingMemoryBound(to: HeapScan.self).pointee
    for index in 0..<Int(rangeCount) {
        let range = ranges[index]
        guard range.size >= 16, let block = UnsafeRawPointer(bitPattern: range.address) else { continue }
        let cls = block.load(as: UInt.self) & heapClassMask
        var low = 0
        var high = scan.count - 1
        while low <= high {
            let mid = (low + high) / 2
            let candidate = scan.pointers[mid]
            if candidate == cls {
                scan.counts[mid] += 1
                break
            }
            if candidate < cls { low = mid + 1 } else { high = mid - 1 }
        }
    }
}

/// Scripted page translation client for `-HarnessTranslation <script>`.
enum PartHarnessPageTranslation: String {
    case translates, working, preparing, preparesSlowly, fails, failsEven

    static let atLaunch = UserDefaults.standard.string(forKey: "HarnessTranslation").flatMap(Self.init)
    nonisolated static let storedPages = Array(100..<112)
    static var continueLanguage: Language { atLaunch == nil ? .english : .japanese }

    static func install(in values: inout DependencyValues) {
        guard let atLaunch else { return }
        if let store = PageTranslationSample.sampleStore { values.pageTranslationModelStore = store }
        values.pageTranslation = PartHarnessTranslationService(script: atLaunch).client
    }

    static func seed(_ gallery: Gallery) async {
        guard atLaunch != nil else { return }
        ReaderHarnessURLProtocol.install()
        await PageTranslationSample.prepare()
        @Dependency(\.database) var database
        let pages = (1...max(gallery.pageCount, 1)).map { page in
            EhDatabase.GalleryPage(
                gid: gallery.gid, index: page,
                imageURL: ReaderHarnessURLProtocol.url(
                    forPage: page, session: "part", attempt: 0, latency: 0.15, fails: false
                )
            )
        }
        try? await database.upsertPages(pages)
        guard let key = PageTranslationSample.sampleStore?.resolvedModelSet?.key else { return }
        try? await database.savePageTranslations(storedPages.map {
            PageTranslation(
                gid: gallery.gid, pageIndex: $0, modelSetKey: key, imageWidth: 1_280, imageHeight: 1_810,
                regions: [], createdAt: .now
            )
        })
    }
}

nonisolated private final class PartHarnessTranslationService: Sendable {
    private let script: PartHarnessPageTranslation
    private let folder = URL.temporaryDirectory.appending(
        path: "PartHarnessPageTranslation", directoryHint: .isDirectory
    )

    init(script: PartHarnessPageTranslation) { self.script = script }
    var client: PageTranslationClient { PageTranslationClient(openSession: { [self] _ in openSession() }) }

    private final class Session: Sendable {
        let events: AsyncStream<PageTranslationEvent>.Continuation
        let state = Mutex((started: Set<Int>(), tasks: [Task<Void, Never>]()))
        init(events: AsyncStream<PageTranslationEvent>.Continuation) { self.events = events }
    }

    private func openSession() -> PageTranslationSession {
        let (events, continuation) = AsyncStream.makeStream(of: PageTranslationEvent.self)
        let session = Session(events: continuation)
        return PageTranslationSession(
            events: events,
            setWindow: { [self] window in
                for page in window.pages.map(\.index)
                where session.state.withLock({ $0.started.insert(page).inserted }) {
                    work(on: page, in: session, isRetry: false)
                }
            },
            retry: { [self] page in work(on: page, in: session, isRetry: true) },
            close: {
                session.state.withLock { $0.tasks.forEach { $0.cancel() } }
                continuation.finish()
            }
        )
    }

    private func work(on page: Int, in session: Session, isRetry: Bool) {
        let step = script == .failsEven ? (page.isMultiple(of: 2) ? .fails : .translates) : script
        let isStored = PartHarnessPageTranslation.storedPages.contains(page) && !isRetry
        let folder = folder
        let task = Task {
            let yield: (PageTranslationStatus) -> Void = {
                session.events.yield(PageTranslationEvent(pageIndex: page, status: $0))
            }
            guard await Self.prepareStep(step, isStored: isStored, yield: yield), !Task.isCancelled else { return }
            let url = folder.appending(path: "\(page).patch")
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            if await ReaderHarnessPatches.write(page: page, to: url, isDamaged: false) {
                yield(.translated(PageTranslationOverlay(patchFile: url, variant: "part-harness")))
            } else {
                yield(.skipped)
            }
        }
        session.state.withLock { $0.tasks.append(task) }
    }

    private static func prepareStep(
        _ step: PartHarnessPageTranslation, isStored: Bool, yield: (PageTranslationStatus) -> Void
    ) async -> Bool {
        switch step {
        case .failsEven:
            return false
        case .preparing:
            yield(.loadingModels)
            return false
        case .preparesSlowly:
            yield(.loadingModels)
            try? await Task.sleep(for: .seconds(10))
            guard !Task.isCancelled else { return false }
            yield(.translating)
            try? await Task.sleep(for: .seconds(1))
            return true
        case .working:
            yield(.translating)
            return false
        case .fails:
            yield(.translating)
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { yield(.failed(.pipelineFailed)) }
            return false
        case .translates:
            if !isStored {
                yield(.translating)
                try? await Task.sleep(for: .seconds(1))
            }
            return true
        }
    }
}
#endif
