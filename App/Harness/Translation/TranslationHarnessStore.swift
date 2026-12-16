#if DEBUG || HARNESS
import Dependencies
import EhCore
import EhModels
import Foundation
import Synchronization

/// The model store of a `download` run: the app's store class over the app's own folder and
/// its own background session, with three differences.
///
/// - Its choices are the run's, and it has no private source unless the run names one, so by
///   default it downloads what someone who built the app gets: publishers and the public
///   store. Its token store is an empty one in memory, so no token is read or sent.
/// - Its transfers are kept off mobile data unless the run says otherwise: a download begun on
///   someone's phone goes on after the app is gone, wherever the phone is carried.
/// - Its transport counts: every range asked of it is kept with how it was met, which is what
///   shows that a download taken up again fetches no finished range a second time.
/// - Its builder counts too: a package built on the device from its author's file is timed, and
///   its files are hashed once more before the store compiles the package and deletes it.
///
/// It stands in for the app's store for the whole process (`install`, called from `MainApp`
/// before anything reads a dependency): a process can have one session of a background
/// identifier, and the app delegate's wake-up for that session must reach this store too.
nonisolated enum TranslationHarnessStore {
    static let transfers = TranslationHarnessTransferLog()
    static let builds = TranslationHarnessBuildLog()

    /// The app's background session behind the counting transport.
    static let transport: TranslationHarnessTransport = {
        let root = ModelStoreLayout.applicationSupport.root
        let session = URLSessionModelTransport.background(
            identifier: PageTranslationModelStore.backgroundSessionIdentifier, root: root,
            allowsCellularAccess: TranslationHarnessOptions.atLaunch.allowsAnyNetwork,
            observer: { request, start in transfers.met(request, start, root: root) }
        )
        return TranslationHarnessTransport(inner: session, log: transfers, root: root)
    }()

    static let shared: PageTranslationModelStore = {
        let options = TranslationHarnessOptions.atLaunch
        @Dependency(\.appLogger) var logger
        let environment = ModelStoreEnvironment(
            layout: .applicationSupport,
            transport: transport,
            compiler: .coreML,
            builder: ModelBuilder { try await builds.timing($0) },
            tokens: .inMemory(),
            freeSpace: ModelStoreEnvironment.volumeFreeSpace,
            connectivity: ModelStoreEnvironment.networkPath,
            log: { logger.info($0, category: "PageTranslationModels") }
        )
        let choices = ModelStoreChoices(
            modelSet: { options.modelSet }, repaint: { options.repaint }, sourceAddress: { options.source ?? "" }
        )
        return PageTranslationModelStore(environment: environment, choices: choices)
    }()

    /// Only a `download` run replaces the app's store: every other run measures the app's own.
    static func install(in values: inout DependencyValues) {
        guard TranslationHarnessOptions.atLaunch.run == .download else { return }
        values.pageTranslationModelStore = shared
    }
}

/// The app's transport with every range counted.
nonisolated struct TranslationHarnessTransport: ModelTransport {
    let inner: URLSessionModelTransport
    let log: TranslationHarnessTransferLog
    let root: URL

    func fetch(
        _ request: ModelChunkRequest, received: @escaping @Sendable (Int64) -> Void
    ) async throws -> ModelChunkOutcome {
        let key = log.asked(request, root: root)
        do {
            let outcome = try await inner.fetch(request) { bytes in
                log.received(key, bytes: bytes)
                received(bytes)
            }
            switch outcome {
            case .finished: log.ended(key, outcome: "finished")
            case .refused(let status, _): log.ended(key, outcome: "refused \(status)")
            }
            return outcome
        } catch {
            log.ended(key, outcome: error is CancellationError ? "cancelled" : "error: \(error)")
            throw error
        }
    }

    func collectEarlierTransfers() async {
        await inner.collectEarlierTransfers()
    }

    func handleBackgroundEvents(identifier: String, delivered: @escaping @Sendable () -> Void) -> Bool {
        inner.handleBackgroundEvents(identifier: identifier, delivered: delivered)
    }
}

/// Every range a launch asked of the transport. A range is named by where its bytes go, so a
/// second request for the same range (after a refusal, from the next source) is a second entry.
nonisolated final class TranslationHarnessTransferLog: Sendable {
    private struct Entry {
        var file: String
        var chunk: Int
        var firstByte: Int64
        var bytes: Int64
        var host: String
        var met: ModelTransferStart?
        var asked: ContinuousClock.Instant
        var firstBytesSeen: Int64?
        var ended: ContinuousClock.Instant?
        var outcome: String?
    }

    private let entries = Mutex<[Entry]>([])

    /// The destination of a range relative to the store's folder, without its `.chunk-<n>`.
    private static func name(of request: ModelChunkRequest, root: URL) -> (file: String, chunk: Int) {
        let rootPath = root.standardizedFileURL.path(percentEncoded: false)
        var path = request.destination.standardizedFileURL.path(percentEncoded: false)
        if path.hasPrefix(rootPath) { path = String(path.dropFirst(rootPath.count)) }
        if path.hasPrefix("/") { path.removeFirst() }
        guard let marker = path.range(of: ".chunk-", options: .backwards), let chunk = Int(path[marker.upperBound...])
        else { return (path, 0) }
        return (String(path[..<marker.lowerBound]), chunk)
    }

    /// Returns the entry's place, which names it to `received` and `ended`.
    func asked(_ request: ModelChunkRequest, root: URL) -> Int {
        let name = Self.name(of: request, root: root)
        return entries.withLock { entries in
            entries.append(
                Entry(
                    file: name.file, chunk: name.chunk, firstByte: request.range.lowerBound,
                    bytes: Int64(request.range.count), host: request.url.host() ?? "?", asked: .now
                )
            )
            return entries.count - 1
        }
    }

    /// From the session: the newest entry of that range that has not been met yet.
    func met(_ request: ModelChunkRequest, _ start: ModelTransferStart, root: URL) {
        let name = Self.name(of: request, root: root)
        entries.withLock { entries in
            guard let index = entries.lastIndex(where: { $0.file == name.file && $0.chunk == name.chunk && $0.met == nil })
            else { return }
            entries[index].met = start
        }
    }

    func received(_ key: Int, bytes: Int64) {
        entries.withLock { entries in
            if entries[key].firstBytesSeen == nil { entries[key].firstBytesSeen = bytes }
        }
    }

    func ended(_ key: Int, outcome: String) {
        entries.withLock { entries in
            entries[key].ended = .now
            entries[key].outcome = outcome
        }
    }

    func all(since start: ContinuousClock.Instant) -> [TranslationHarnessResult.Download.Transfer] {
        func seconds(_ instant: ContinuousClock.Instant) -> Double {
            TranslationHarnessCalls.milliseconds(instant - start) / 1_000
        }
        return entries.withLock { entries in
            entries.map { entry in
                TranslationHarnessResult.Download.Transfer(
                    file: entry.file, chunk: entry.chunk, firstByte: entry.firstByte, bytes: entry.bytes,
                    host: entry.host, met: entry.met?.rawValue, askedAtS: seconds(entry.asked),
                    firstBytesSeen: entry.firstBytesSeen, endedAtS: entry.ended.map(seconds), outcome: entry.outcome
                )
            }
        }
    }
}

/// Every package a launch built on the device: how long the app's builder took, what the
/// process's highest footprint was before and after, and the checksum of each file it wrote.
nonisolated final class TranslationHarnessBuildLog: Sendable {
    private struct Entry {
        var record: TranslationHarnessResult.Download.Build
        var started: ContinuousClock.Instant
    }

    private let entries = Mutex<[Entry]>([])

    /// Runs the app's builder for `request` and keeps what it took. The package is the
    /// builder's, untouched; an error is the builder's too.
    func timing(_ request: ModelBuildRequest) async throws -> URL {
        typealias Build = TranslationHarnessResult.Download.Build
        let started = ContinuousClock.now
        var record = Build(
            artifact: request.recipe.artifact, startedAtS: 0, seconds: 0,
            lifetimeFootprintPeakBefore: TranslationHarnessSampler.lifetimePeak, lifetimeFootprintPeakAfter: 0,
            files: [], outcome: "built"
        )
        defer { entries.withLock { $0.append(Entry(record: record, started: started)) } }
        do {
            let package = try await ModelBuilder.recipes.build(request)
            record.seconds = TranslationHarnessCalls.milliseconds(ContinuousClock.now - started) / 1_000
            record.lifetimeFootprintPeakAfter = TranslationHarnessSampler.lifetimePeak
            for file in request.files {
                // The catalog's path starts with the package's name; the built one has its own.
                let inside = file.package.map { String(file.path.dropFirst($0.count + 1)) } ?? file.path
                let hash = try? await TranslationHarnessRun.sha256(ofLargeFile: package.appending(path: inside))
                record.files.append(
                    Build.File(path: file.path, bytes: file.size, sha256: hash, isTheCatalogs: hash == file.sha256.lowercased())
                )
            }
            return package
        } catch {
            record.seconds = TranslationHarnessCalls.milliseconds(ContinuousClock.now - started) / 1_000
            record.lifetimeFootprintPeakAfter = TranslationHarnessSampler.lifetimePeak
            record.outcome = error is CancellationError ? "cancelled" : "error: \(error)"
            throw error
        }
    }

    func all(since start: ContinuousClock.Instant) -> [TranslationHarnessResult.Download.Build] {
        entries.withLock { entries in
            entries.map { entry in
                var record = entry.record
                record.startedAtS = TranslationHarnessCalls.milliseconds(entry.started - start) / 1_000
                return record
            }
        }
    }
}
#endif
