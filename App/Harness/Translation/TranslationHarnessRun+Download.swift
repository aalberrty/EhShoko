#if DEBUG || HARNESS
import EhCore
import EhModels
import Foundation

/// The `download` run: the model store fetches, checks, installs and prepares models over the
/// network, as it does when Download is pressed in Settings, and the run writes down what it
/// saw: every change of state, the bytes here once a second, every range asked of the
/// transport, and what is on disk afterwards.
///
/// It is also how a download is ended half-way and taken up again. With
/// `-TranslationHarnessEndAt 0.5` the app kills itself once half the bytes are here, the way
/// the system ends an app: the transfers it had handed over stay with the system. The next
/// `download` run first writes down what the launch before left on disk, and its list of
/// ranges then says, for each one asked, whether it was in place (`delivered`), still with the
/// system (`joined`) or asked of the source anew (`started`).
///
/// The run never keeps the screen awake to wait for a long download: with
/// `-TranslationHarnessLeaveAfter`, or at its time limit, it quits and leaves the transfers
/// to the system, which wakes the app when they are done (the app's own store then puts the
/// files together). A later `download` run of the same artifacts says what arrived.
extension TranslationHarnessRun {
    /// What the store said when the download was asked for.
    struct DownloadStart: Sendable {
        var ids: [ModelArtifactID]
        var unknown: [String]
        var artifacts: [TranslationHarnessResult.Download.Artifact]
        var totalBytes: Int64
        var bytesLeft: Int64
        var modelSetKey: String?
    }

    /// One look at the store.
    struct DownloadLook: Sendable {
        var states: [(id: String, state: String)]
        var bytesHere: Int64
        var isInstalled: Bool
        var failure: String?
    }

    func runDownload() async throws {
        var record = TranslationHarnessResult.Download()
        let path = await TranslationHarnessNetwork.path()
        record.network = path
        record.allowsMobileData = options.allowsAnyNetwork
        record.privateSourceHost = options.source.flatMap { URL(string: $0)?.host() }
        result.download = record
        guard options.allowsAnyNetwork || path.isWiFi else {
            result.stoppedBecause = "not started: the device is not on Wi-Fi (\(path.summary)); nothing was asked of any source"
            return
        }

        // What the launch before left, before this one asks for anything. Transfers that
        // ended while the app was gone are delivered when the session is made, so the look at
        // the disk comes after the session has said which are still under way.
        let store = TranslationHarnessStore.shared
        await TranslationHarnessStore.transport.collectEarlierTransfers()
        record.onDiskAtStart = await Self.partialFiles(catalog: store.catalog)

        await say("looking at the models")
        let begun = await Self.beginDownload(store, asked: options.artifacts)
        guard begun.unknown.isEmpty else {
            throw TranslationHarnessError("not in the catalog: \(begun.unknown.joined(separator: ", "))")
        }
        record.artifacts = begun.artifacts
        record.totalBytes = begun.totalBytes
        record.bytesLeftAtStart = begun.bytesLeft
        record.modelSetKey = begun.modelSetKey
        result.download = record

        guard try await watchDownload(begun, in: store) else { return }
        try await closeDownload(begun, in: store)
    }

    /// Looks at the store ten times a second until every artifact is installed (true), or
    /// the run leaves the download to the system (false). Ends the process itself for
    /// `-TranslationHarnessEndAt` and `-TranslationHarnessLeaveAfter`.
    private func watchDownload(_ begun: DownloadStart, in store: PageTranslationModelStore) async throws -> Bool {
        let total = Double(begun.totalBytes)
        // Ending itself is for a download that is under way, not for one found past the mark.
        let endAt = options.endAt.flatMap { Double(begun.totalBytes - begun.bytesLeft) < $0 * total ? $0 : nil }
        if options.endAt != nil, endAt == nil { result.notes.append("EndAt ignored: that much was here at the start") }
        var states: [String: String] = [:]
        var nextSample = 0.0
        var lastWrite = 0.0
        while true {
            let look = await Self.look(at: store, begun.ids)
            let now = secondsSinceStart
            var changed = false
            for (id, state) in look.states where states[id] != state {
                states[id] = state
                result.download?.timeline.append(.init(artifact: id, state: state, atS: now))
                changed = true
            }
            if now >= nextSample {
                let received = TranslationHarnessNetwork.received()
                result.download?.samples.append(.init(atS: now, bytesHere: look.bytesHere, received: received))
                nextSample = now + 1
            }
            if result.download?.downloadedAfterS == nil, look.bytesHere >= begun.totalBytes {
                result.download?.downloadedAfterS = now
            }
            result.download?.transfers = TranslationHarnessStore.transfers.all(since: start)
            result.download?.builds = TranslationHarnessStore.builds.all(since: start)

            let percent = total > 0 ? Int(Double(look.bytesHere) / total * 100) : 100
            if let failure = look.failure { throw TranslationHarnessError(failure) }
            if look.isInstalled { return true }
            if let endAt, Double(look.bytesHere) >= endAt * total {
                // Written first: nothing after the kill can be.
                await finish(because: "ended itself with \(percent) % of the download here (killed, as the system ends an app)")
                kill(getpid(), SIGKILL)
            }
            if let leaveAfter = options.leaveAfter, now >= leaveAfter {
                await finish(because: "left to the system after \(Int(now)) s with \(percent) % here")
                exit(0)
            }
            if isPastDeadline {
                result.stoppedBecause = "time limit (\(options.maxMinutes) min) with \(percent) % here: left to the system"
                return false
            }
            if changed || now - lastWrite >= 5 {
                lastWrite = now
                await write()
            }
            await say("\(percent) % of \(begun.totalBytes / 1_000_000) MB · \(Set(states.values).sorted().joined(separator: ", "))")
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    /// Everything is installed: the times, what each artifact takes, and the files hashed again.
    private func closeDownload(_ begun: DownloadStart, in store: PageTranslationModelStore) async throws {
        let now = secondsSinceStart
        let ends = await Self.ends(of: begun.ids, in: store)
        var record = result.download ?? TranslationHarnessResult.Download()
        record.installedAfterS = now
        record.samples.append(.init(atS: now, bytesHere: begun.totalBytes, received: TranslationHarnessNetwork.received()))
        // A speed only for a download begun from nothing: one taken up again also counts
        // what the system fetched while no launch was looking.
        if let downloaded = record.downloadedAfterS, downloaded > 0, begun.bytesLeft == begun.totalBytes {
            record.meanBytesPerSecond = Double(begun.totalBytes) / downloaded
        }
        for index in record.artifacts.indices {
            record.artifacts[index].stateAtEnd = ends[record.artifacts[index].id]?.state
            record.artifacts[index].bytesOnDisk = ends[record.artifacts[index].id]?.bytes
        }
        result.download = record
        await write()

        await say("checking the files against the catalog")
        let verified = await Self.verify(begun.ids, catalog: store.catalog)
        result.download?.verified = verified
        let wrong = verified.flatMap { entry in entry.mismatched.map { "\(entry.artifact)/\($0)" } }
        if !wrong.isEmpty { throw TranslationHarnessError("not the catalog's files: \(wrong.joined(separator: ", "))") }
    }

    // MARK: The store

    /// Reads the folder, which also takes up what an earlier launch asked for, and asks for
    /// the artifacts: those named, or what the store resolves the run's choices to.
    @MainActor
    private static func beginDownload(_ store: PageTranslationModelStore, asked: [String]) async -> DownloadStart {
        await store.refresh()
        let ids = asked.isEmpty ? store.requiredArtifacts : asked.map(ModelArtifactID.init(rawValue:))
        let known = ids.filter { store.catalog.artifact($0) != nil }
        // What this user downloads: for a package built on the device, what it is built from.
        let artifacts = known.compactMap(store.catalog.artifact).map { artifact in
            let size = store.downloadSize(of: artifact.id)
            return TranslationHarnessResult.Download.Artifact(
                id: artifact.id.rawValue, bytes: size, sharing: artifact.sharing.rawValue,
                stateAtStart: name(of: store.state(of: artifact.id)),
                bytesHereAtStart: size - store.bytesToDownload(for: [artifact.id])
            )
        }
        let start = DownloadStart(
            ids: known, unknown: ids.filter { store.catalog.artifact($0) == nil }.map(\.rawValue), artifacts: artifacts,
            totalBytes: artifacts.reduce(0) { $0 + $1.bytes }, bytesLeft: store.bytesToDownload(for: known),
            modelSetKey: asked.isEmpty ? store.resolvedModelSet?.key : nil
        )
        if start.unknown.isEmpty { store.download(known) }
        return start
    }

    @MainActor
    private static func look(at store: PageTranslationModelStore, _ ids: [ModelArtifactID]) -> DownloadLook {
        var look = DownloadLook(states: [], bytesHere: 0, isInstalled: true, failure: nil)
        for id in ids {
            let state = store.state(of: id)
            let size = store.downloadSize(of: id)
            look.states.append((id.rawValue, name(of: state)))
            if state != .installed { look.isInstalled = false }
            switch state {
            case .installed, .installing, .preparing: look.bytesHere += size
            case .downloading(let progress), .paused(let progress): look.bytesHere += progress.completedBytes
            case .missing, .waiting: look.bytesHere += size - store.bytesToDownload(for: [id])
            case .failed(let failure): look.failure = "\(id.rawValue) failed in the store: \(failure)"
            }
            // Files copied in that are not the catalog's are left unused, and nothing would follow.
            if store.uncheckedCopies.contains(id) {
                look.failure = "\(id.rawValue): the files found on disk are not the catalog's"
            }
        }
        return look
    }

    @MainActor
    private static func ends(
        of ids: [ModelArtifactID], in store: PageTranslationModelStore
    ) -> [String: (state: String, bytes: Int64)] {
        var ends: [String: (state: String, bytes: Int64)] = [:]
        for id in ids { ends[id.rawValue] = (name(of: store.state(of: id)), store.installedBytes(of: id)) }
        return ends
    }

    // MARK: The disk

    /// The catalog's files that a download left unfinished: the length of each one's part
    /// file and the ranges that wait beside it (`ModelStoreLayout` names them `<path>.part`
    /// and `<path>.chunk-<n>`).
    @concurrent
    nonisolated static func partialFiles(catalog: ModelCatalog) async -> [TranslationHarnessResult.Download.PartialFile] {
        let layout = ModelStoreLayout.applicationSupport
        let chunkSize = ModelStoreEnvironment.standardChunkSize
        var partial: [TranslationHarnessResult.Download.PartialFile] = []
        for artifact in catalog.artifacts {
            for file in artifact.files {
                let part = size(of: layout.url(ofPath: file.path + ".part", in: artifact.id)) ?? 0
                let count = Int((Int64(file.size) + chunkSize - 1) / chunkSize)
                let waiting = (0..<count).filter { index in
                    let expected = min(chunkSize, Int64(file.size) - Int64(index) * chunkSize)
                    return size(of: layout.url(ofPath: file.path + ".chunk-\(index)", in: artifact.id)).map(Int64.init) == expected
                }
                guard part > 0 || !waiting.isEmpty else { continue }
                partial.append(
                    .init(
                        artifact: artifact.id.rawValue, path: file.path, bytes: Int64(file.size), partBytes: Int64(part),
                        chunksWaiting: waiting
                    )
                )
            }
        }
        return partial
    }

    /// Hashes again every plain file of the artifacts that is on disk, and looks for the
    /// compiled model of every package. The store has checked each file before it installed;
    /// this is the harness's own word for the files it can still read.
    @concurrent
    nonisolated static func verify(
        _ ids: [ModelArtifactID], catalog: ModelCatalog
    ) async -> [TranslationHarnessResult.Download.Verified] {
        let layout = ModelStoreLayout.applicationSupport
        let clock = ContinuousClock()
        var verified: [TranslationHarnessResult.Download.Verified] = []
        for artifact in ids.compactMap(catalog.artifact) {
            let start = clock.now
            var entry = TranslationHarnessResult.Download.Verified(
                artifact: artifact.id.rawValue, filesHashed: 0, filesMatching: 0, mismatched: [],
                packageFiles: artifact.files.filter { $0.package != nil }.count, compiledModels: artifact.packages.count,
                compiledModelsPresent: 0, hashingMs: 0
            )
            for package in artifact.packages
            where FileManager.default.fileExists(atPath: layout.compiledURL(ofPackage: package, in: artifact.id).path) {
                entry.compiledModelsPresent += 1
            }
            for file in artifact.files where file.package == nil {
                let url = layout.url(of: file, in: artifact.id)
                guard size(of: url) == Int(file.size), let hash = await Self.sha256(of: url) else {
                    entry.mismatched.append(file.path)
                    continue
                }
                entry.filesHashed += 1
                if hash == file.sha256.lowercased() {
                    entry.filesMatching += 1
                } else {
                    entry.mismatched.append(file.path)
                }
            }
            entry.hashingMs = TranslationHarnessCalls.milliseconds(clock.now - start)
            verified.append(entry)
        }
        return verified
    }

    nonisolated static func size(of file: URL) -> Int? {
        (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
    }
}
#endif
