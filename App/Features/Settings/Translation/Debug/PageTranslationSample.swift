#if DEBUG || HARNESS
import Dependencies
import EhCore
import EhFeatures
import EhModels
import Foundation

/// Settings › Translation on a store of its own, for screenshots and the scroll check: launch
/// a debug build with `-PageTranslationSample <state>` (and `-PageTranslationSampleToken <text>`
/// for a kept token).
///
/// The sample's catalog is the app's. Its folder is a temporary one, written afresh at each
/// launch with records of installed models (their sizes are the catalog's, their files are
/// empty), so nothing is downloaded or compiled. Its transport never reaches the network:
/// it serves zeros slowly, so a download shows its progress and ends with a checksum that
/// does not match. The settings are the app's own.
///
/// | State | Installed |
/// |---|---|
/// | `ready` | The default set and ogkalu v4-s |
/// | `partial` | The default set without its detector |
/// | `empty` | Nothing |
/// | `preparing` | The default set, each model loading once for 20 s |
/// | `paused` | The default set without its detector, whose download is paused a third of the way |
/// | `downloading` | The same, the detector's download going on from a third of the way |
/// | `offline` | The same with no network: the download waits for a connection |
/// | `noSpace` | The same on a full disk: the download stops at once for want of room |
/// | `failed` | The same with sources that answer 404: the download stops at once |
/// | `noSource` | Nothing, and no private source whatever the settings say: no detector can be had. The store and the Translation screen read settings of the sample's own, a copy of the app's with the address blank, so both show no source and an address typed there is the sample's |
/// | `publicStore` | Nothing, no private source as in `noSource`, and the public store: what someone who builds the app sees first |
/// | `built` | The public store's set, no private source: KoharuLayout 2XL is a choice that is built on the device, and asks first |
/// | `builtInstalled` | The same with KoharuLayout 2XL installed as a build leaves it, its notices beside it |
/// | `chip`, `missed`, `misread`, `untranslated`, `misplaced`, `slow`, `memory`, `interrupted`, `modelsFailed`, `checking`, `waitingHeat`, `waitingLowPower` | The device check's states (`PageTranslationSample+DeviceCheck.swift`) |
///
/// Only `publicStore` and the two built states have the public store; the other states have
/// none. Nothing is ever built: a download in the sample ends with a checksum that does not
/// match, before a build would start. The states that download need a private source for the
/// detector, which is private-only: launch them with
/// `-settings.pageTranslationSourceAddress https://models.example` unless the settings hold one.
enum PageTranslationSample: String {
    case ready, partial, empty, preparing, paused
    case downloading, offline, noSpace, failed, noSource, publicStore, built, builtInstalled
    case chip, missed, misread, untranslated, misplaced, slow, memory, interrupted, modelsFailed
    case checking, waitingHeat, waitingLowPower

    private var isPublicUser: Bool {
        self == .publicStore || self == .built || self == .builtInstalled
    }

    static let atLaunch = UserDefaults.standard.string(forKey: "PageTranslationSample").flatMap(Self.init)

    private static let root = URL.temporaryDirectory.appending(path: "PageTranslationSample", directoryHint: .isDirectory)
    private static var isPrepared = false

    /// The reader's download sheet shows it too.
    static var sampleStore: PageTranslationModelStore? { store }

    private static let store: PageTranslationModelStore? = atLaunch.map { state in
        let choices = ModelStoreChoices.settings(settings)
        let isOffline = state == .offline
        let environment = ModelStoreEnvironment(
            layout: ModelStoreLayout(root: root),
            transport: SampleTransport(refuses: state == .failed),
            compiler: ModelCompiler(
                compile: { $0 },
                prepare: { _, _ in try await Task.sleep(for: .seconds(atLaunch == .preparing ? 20 : 0)) }
            ),
            // Nothing is built in the sample, whatever a download gives.
            builder: ModelBuilder { _ in throw ModelBuildError.unreadableSource("the sample builds nothing") },
            tokens: .inMemory(UserDefaults.standard.string(forKey: "PageTranslationSampleToken")),
            publicStore: state.isPublicUser ? ModelCatalog.publicStoreAddress : nil,
            // Less than any download needs (`spaceNeeded` adds 200 MB to what is left).
            freeSpace: { _ in state == .noSpace ? 150_000_000 : 64_000_000_000 },
            connectivity: { AsyncStream { $0.yield(!isOffline) } },
            deviceCheck: state.deviceCheck
        )
        return PageTranslationModelStore(environment: environment, choices: choices)
    }

    /// `nil` without the argument.
    static func makeModel() -> PageTranslationSettingsModel? {
        guard let store else { return nil }
        return withDependencies {
            $0.pageTranslationModelStore = store
            $0.settings = settings
        } operation: {
            PageTranslationSettingsModel()
        }
    }

    /// The app's, or for `noSource` and the public user's states a copy with the address blank,
    /// kept apart from the app's so the sample does not wipe an address the app holds.
    private static let settings: SettingsStore = {
        @Dependency(\.settings) var appSettings
        let suite = "PageTranslationSample"
        guard let state = atLaunch, state == .noSource || state.isPublicUser,
              let defaults = UserDefaults(suiteName: suite)
        else { return appSettings }
        defaults.removePersistentDomain(forName: suite)
        var setting = appSettings.setting
        setting.pageTranslationSourceAddress = ""
        let settings = SettingsStore(defaults: defaults)
        settings.apply(setting)
        return settings
    }()

    static func prepare() async {
        guard let state = atLaunch, !isPrepared else { return }
        isPrepared = true
        let chosen = ChosenSet(settings)
        await write(state, catalog: .generated, root: root, chosen: chosen)
    }

    @concurrent
    private nonisolated static func write(_ state: Self, catalog: ModelCatalog, root: URL, chosen: ChosenSet) async {
        let files = FileManager()
        try? files.removeItem(at: root)
        let defaultSet: [ModelArtifactID] = [.k2xl, .cpt2, .jmtFast1, .lamaManga]
        let publicSet: [ModelArtifactID] = [.v4s, .cpt2, .jmtFast1, .lamaManga]
        writeDeviceCheck(state, chosen: chosen, root: root)
        let installed: [ModelArtifactID] = switch state {
        case .ready: defaultSet + [.v4s]
        case .partial, .paused, .downloading, .offline, .noSpace, .failed: [.cpt2, .jmtFast1, .lamaManga]
        case .empty, .noSource, .publicStore: []
        case .preparing: defaultSet
        case .built: publicSet
        case .builtInstalled: publicSet + [.k2xl]
        case .chip: []
        case .missed, .misread, .untranslated, .misplaced, .slow, .memory, .interrupted, .modelsFailed, .checking,
             .waitingHeat, .waitingLowPower:
            chosen.artifacts
        }
        switch state {
        case .paused: writeDownload(of: .k2xl, isPaused: true, catalog: catalog, root: root)
        case .downloading, .offline, .noSpace, .failed: writeDownload(of: .k2xl, isPaused: false, catalog: catalog, root: root)
        default: break
        }
        for id in installed {
            guard let artifact = catalog.artifact(id) else { continue }
            let folder = root.appending(path: id.rawValue, directoryHint: .isDirectory)
            try? files.createDirectory(at: folder, withIntermediateDirectories: true)
            let item = "Sample.mlmodelc"
            files.createFile(atPath: folder.appending(path: item).path(percentEncoded: false), contents: nil)
            if artifact.licenceFile != nil {
                let text = "The full text of \(artifact.credit.licence), as the file beside the model holds it."
                files.createFile(atPath: folder.appending(path: "LICENSE").path(percentEncoded: false), contents: Data(text.utf8))
            }
            var items: [[String: Any]] = [["path": item, "isCompiledModel": true]]
            var record: [String: Any] = [
                "catalogVersion": catalog.version, "artifact": id.rawValue, "version": artifact.version,
                "bytes": artifact.downloadSize, "isPrepared": state != .preparing
            ]
            // As a build leaves it: the notices that came with what it was built by, kept.
            if state == .builtInstalled, let plan = artifact.build {
                for notice in plan.notices {
                    let url = folder.appending(path: notice.path)
                    try? files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                    let text = "The notice \(notice.path), as the file kept beside the built model holds it."
                    files.createFile(atPath: url.path(percentEncoded: false), contents: Data(text.utf8))
                    items.append(["path": notice.path, "isCompiledModel": false])
                }
                record["builtOnDevice"] = true
            }
            record["items"] = items
            if let data = try? JSONSerialization.data(withJSONObject: record) {
                files.createFile(atPath: folder.appending(path: "installed.json").path(percentEncoded: false), contents: data)
            }
        }
    }

    /// What was asked for, and a sparse part of the first file, a third of it.
    private nonisolated static func writeDownload(of id: ModelArtifactID, isPaused: Bool, catalog: ModelCatalog, root: URL) {
        guard let file = catalog.artifact(id)?.files.first else { return }
        let files = FileManager()
        let part = root.appending(path: id.rawValue, directoryHint: .isDirectory).appending(path: file.path + ".part")
        try? files.createDirectory(at: part.deletingLastPathComponent(), withIntermediateDirectories: true)
        files.createFile(atPath: part.path(percentEncoded: false), contents: nil)
        if let handle = try? FileHandle(forWritingTo: part) {
            try? handle.truncate(atOffset: UInt64(file.size / 3))
            try? handle.close()
        }
        let intent: [String: Any] = ["artifacts": [id.rawValue], "isPaused": isPaused]
        if let data = try? JSONSerialization.data(withJSONObject: intent) {
            files.createFile(atPath: root.appending(path: "downloads.json").path(percentEncoded: false), contents: data)
        }
    }
}

/// Serves zeros at 256 KB/s for each range (`-PageTranslationSampleRate <KB/s>` changes it),
/// and no range in less than 45 s, so even a small file is under way long enough to be seen;
/// each range is written as a sparse file. A download moves on screen, writes nothing for a
/// while, and fails its checksum at the end. With `refuses` every range is answered with a
/// 404 at once.
nonisolated private struct SampleTransport: ModelTransport {
    var refuses = false

    private static let bytesPerSecond: Double = {
        let rate = UserDefaults.standard.integer(forKey: "PageTranslationSampleRate")
        return Double(rate > 0 ? rate : 256) * 1024
    }()
    private static let shortest = 45.0
    private static let stepsPerSecond = 8.0

    func fetch(
        _ request: ModelChunkRequest, received: @escaping @Sendable (Int64) -> Void
    ) async throws -> ModelChunkOutcome {
        if refuses { return .refused(status: 404, retryAfter: nil) }
        let count = Int64(request.range.count)
        let seconds = max(Double(count) / Self.bytesPerSecond, Self.shortest)
        let steps = Int(seconds * Self.stepsPerSecond)
        for step in 1...steps {
            try await Task.sleep(for: .seconds(1 / Self.stepsPerSecond))
            received(count * Int64(step) / Int64(steps))
        }
        let files = FileManager()
        try files.createDirectory(at: request.destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        files.createFile(atPath: request.destination.path(percentEncoded: false), contents: nil)
        let handle = try FileHandle(forWritingTo: request.destination)
        try handle.truncate(atOffset: UInt64(count))
        try handle.close()
        return .finished
    }
}
#endif
