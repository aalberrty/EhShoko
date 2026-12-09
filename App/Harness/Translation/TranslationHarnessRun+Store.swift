#if DEBUG || HARNESS
import Dependencies
import EhCore
import EhModels
import Foundation

/// Two runs on the app's own model store: `delete`, and `store`, the cost of a reader's
/// first look at it.
extension TranslationHarnessRun {
    // MARK: Delete

    /// The store deletes the artifacts named, as Settings deletes a model (`all`: Delete All).
    /// Nothing is removed from outside the app, and nothing but the store's own folders goes.
    /// With `-TranslationHarnessOnWiFi YES` it deletes only where a download can follow: a
    /// phone on mobile data keeps its models.
    func runDelete() async throws {
        guard !options.artifacts.isEmpty else {
            throw TranslationHarnessError("delete needs -TranslationHarnessArtifacts <id,id>, or all")
        }
        if options.deletesOnWiFiOnly {
            let path = await TranslationHarnessNetwork.path()
            guard path.isWiFi else {
                result.stoppedBecause = "not started: the device is not on Wi-Fi (\(path.summary)); nothing was deleted"
                return
            }
        }
        await say("deleting \(options.artifacts.joined(separator: ", "))")
        let deleted = try await Self.delete(options.artifacts)
        result.deleted = deleted
        let left = deleted.filter { !$0.folderIsGone }.map(\.id)
        if !left.isEmpty { throw TranslationHarnessError("still on disk: \(left.joined(separator: ", "))") }
    }

    @MainActor
    private static func delete(_ asked: [String]) async throws -> [TranslationHarnessResult.Deleted] {
        let store = PageTranslationModelStore.liveValue
        store.holdsDeviceCheck = true
        await store.refresh()
        let everything = asked == ["all"]
        let ids = everything ? store.catalog.artifacts.map(\.id) : asked.map(ModelArtifactID.init(rawValue:))
        let unknown = ids.filter { store.catalog.artifact($0) == nil }.map(\.rawValue)
        guard unknown.isEmpty else {
            throw TranslationHarnessError("not in the catalog: \(unknown.joined(separator: ", "))")
        }
        let before = ids.map { (id: $0, state: name(of: store.state(of: $0)), bytes: store.installedBytes(of: $0)) }
        if everything {
            await store.deleteAll()
        } else {
            await store.delete(ids)
        }
        let layout = ModelStoreLayout.applicationSupport
        return before.map { entry in
            TranslationHarnessResult.Deleted(
                id: entry.id.rawValue, stateBefore: entry.state, bytesBefore: entry.bytes,
                folderIsGone: !FileManager.default.fileExists(atPath: layout.folder(of: entry.id).path)
            )
        }
    }

    // MARK: The first look at the store

    /// A reader looks at the model store once, after its first page is on screen
    /// (`ReaderTranslationModel.readCount`): the first read of the dependency makes the app's
    /// store, which opens the background download session, on the main actor. This run does
    /// that read in a process that has not made the store, and times it. One figure a launch:
    /// the making happens once in a process.
    func runStoreStart() async throws {
        await say("waiting for the launch to settle")
        // A reader's first page is never inside the launch's own work.
        try await Task.sleep(for: .seconds(2))
        await say("the first look at the store")
        let lookedAt = secondsSinceStart
        var record = await Self.firstLook()
        record.lookedAtS = lookedAt
        result.storeStart = record
        await write()

        await say("reading the store's folder")
        let refreshed = await Self.refresh()
        result.storeStart?.refreshMs = refreshed.ms
        result.storeStart?.installedAfterRefresh = refreshed.installed
    }

    @MainActor
    private static func firstLook() -> TranslationHarnessResult.StoreStart {
        // The app has had these since its launch; their making is not the store's.
        @Dependency(\.settings) var settings
        @Dependency(\.appLogger) var logger
        _ = settings.pageTranslationSourceAddress
        _ = logger

        let clock = ContinuousClock()
        let cpuStart = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        let start = clock.now
        @Dependency(\.pageTranslationModelStore) var store
        let made = store
        let madeAt = clock.now
        let cpuEnd = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        let key = made.resolvedModelSet?.key
        let resolvedAt = clock.now
        _ = store.isLoaded
        let readAgainAt = clock.now

        let ms = TranslationHarnessCalls.milliseconds
        return TranslationHarnessResult.StoreStart(
            lookedAtS: 0, makingMs: ms(madeAt - start), makingCPUMs: Double(cpuEnd - cpuStart) / 1e6,
            resolvingMs: ms(resolvedAt - madeAt), modelSetKey: key, secondReadMs: ms(readAgainAt - resolvedAt),
            refreshMs: 0, installedAfterRefresh: []
        )
    }

    @MainActor
    private static func refresh() async -> (ms: Double, installed: [String]) {
        @Dependency(\.pageTranslationModelStore) var store
        // The device check is not this launch's to run: it would be cut short by the exit.
        store.holdsDeviceCheck = true
        let start = ContinuousClock.now
        await store.refresh()
        let ms = TranslationHarnessCalls.milliseconds(.now - start)
        let installed = store.catalog.artifacts.map(\.id).filter { store.state(of: $0) == .installed }
        return (ms, installed.map(\.rawValue))
    }
}
#endif
