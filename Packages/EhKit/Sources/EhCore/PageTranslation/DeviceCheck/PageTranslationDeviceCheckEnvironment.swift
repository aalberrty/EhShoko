import CoreML
import EhModels
import EhPageTranslation
import Foundation

/// What the model store's device check is built from. Without one (`ModelStoreEnvironment`'s
/// default) the store checks nothing and installed models are ready: tests of everything
/// else, and the harnesses' own stores.
public struct PageTranslationDeviceCheckEnvironment: Sendable {
    /// This device's model identifier ("iPhone15,3"), which turns down the chips listed in
    /// `PageTranslationDeviceChip`.
    public var modelIdentifier: String
    /// This install of the app on this build of the system.
    public var install: PageTranslationInstall
    /// Whether the check may run now.
    public var conditions: @MainActor @Sendable () -> PageTranslationCheckConditions
    /// Yields each time one of the conditions may have changed.
    public var conditionChanges: @MainActor @Sendable () -> AsyncStream<Void>
    /// Loads the models, translates the check page twice and measures. Throws
    /// `CancellationError` when it was told to stop, `PageTranslationCheckInterruption` when
    /// the run says nothing about the device, and any other error when a model did not load
    /// or run.
    public var measure: @Sendable (PageTranslationCheckInput) async throws -> PageTranslationCheckMeasurement
    public var now: @Sendable () -> Date

    public init(
        modelIdentifier: String,
        install: PageTranslationInstall,
        conditions: @escaping @MainActor @Sendable () -> PageTranslationCheckConditions,
        conditionChanges: @escaping @MainActor @Sendable () -> AsyncStream<Void>,
        measure: @escaping @Sendable (PageTranslationCheckInput) async throws -> PageTranslationCheckMeasurement,
        now: @escaping @Sendable () -> Date
    ) {
        self.modelIdentifier = modelIdentifier
        self.install = install
        self.conditions = conditions
        self.conditionChanges = conditionChanges
        self.measure = measure
        self.now = now
    }

    /// The chip this device is turned down for, or `nil`.
    public var turnedDownChip: String? {
        PageTranslationDeviceChip.turnedDownChip(modelIdentifier: modelIdentifier)
    }
}

// MARK: - The app's

extension PageTranslationDeviceCheckEnvironment {
    /// The device's own: its model identifier, this install, the thermal state and Low Power
    /// Mode from the system, the foreground from `isInForeground` and `foregroundChanges` (the
    /// app's `ApplicationClient`), and the real models.
    public static func live(
        isInForeground: @escaping @MainActor @Sendable () -> Bool,
        foregroundChanges: @escaping @MainActor @Sendable () -> AsyncStream<Void>
    ) -> PageTranslationDeviceCheckEnvironment {
        PageTranslationDeviceCheckEnvironment(
            modelIdentifier: PageTranslationDeviceChip.currentModelIdentifier(),
            install: .current,
            conditions: {
                PageTranslationCheckConditions(
                    heat: PageTranslationHeat(ProcessInfo.processInfo.thermalState),
                    isLowPowerModeEnabled: ProcessInfo.processInfo.isLowPowerModeEnabled,
                    isInForeground: isInForeground()
                )
            },
            conditionChanges: { systemChanges(merging: foregroundChanges()) },
            measure: { try await measureOnDevice($0) },
            now: { .now }
        )
    }

    /// The thermal state's and Low Power Mode's notifications, and `foreground`'s changes, as
    /// one stream.
    static func systemChanges(merging foreground: AsyncStream<Void>) -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let center = NotificationCenter.default
            let names: [Notification.Name] = [
                ProcessInfo.thermalStateDidChangeNotification, .NSProcessInfoPowerStateDidChange,
            ]
            let observers = names.map { name in
                center.addObserver(forName: name, object: nil, queue: nil) { _ in continuation.yield() }
            }
            let forwarding = Task {
                for await _ in foreground { continuation.yield() }
            }
            let tokens = ObserverTokens(observers)
            continuation.onTermination = { _ in
                forwarding.cancel()
                tokens.remove(from: center)
            }
        }
    }

    /// Loads the set as a reader does, translates the check page once to warm the models and
    /// once more to time them, and reads the memory the whole of it added. Public for the
    /// translation harness, which runs it for the iPhone's reference times.
    @concurrent
    public static func measureOnDevice(_ input: PageTranslationCheckInput) async throws -> PageTranslationCheckMeasurement {
        let page = try await CheckPage.draw()
        let sampler = ProcessFootprintSampler()
        let runs: CheckRuns
        do {
            runs = try await translateTwice(page, input)
        } catch {
            _ = sampler.stop()
            PageTranslationEnvironment.returnFreedPages()
            throw error
        }
        let memory = sampler.stop()
        PageTranslationEnvironment.returnFreedPages()
        // A suspension shows as a long gap between two readings.
        if memory.longestGap > suspensionGap { throw PageTranslationCheckInterruption.suspended }
        return PageTranslationCheckMeasurement(
            grade: runs.timed.grade, warmUp: runs.warmUp.times, timed: runs.timed.times, loadSeconds: runs.loadSeconds,
            memoryAdded: max(0, memory.peak - memory.start), translatorIsLanguageModel: input.translatorIsLanguageModel
        )
    }

    private struct CheckRuns {
        var loadSeconds: Double
        var warmUp: CheckPageRun
        var timed: CheckPageRun
    }

    /// The models are let go when this returns.
    private static func translateTwice(_ page: CheckPage, _ input: PageTranslationCheckInput) async throws -> CheckRuns {
        let clock = ContinuousClock()
        let start = clock.now
        // Text only, whatever the switch for sound effects says: the page has none, and a
        // result holds for the models without the switch.
        let pipeline = try await PagePipeline.load(
            input.pipeline, languageModel: PageTranslationService.languageModelLoader,
            rules: PipelineRules(kindsRead: PipelineRules.textKinds)
        )
        // The longer inputs of the Core ML translator load behind its first answer; the check
        // waits for them, so the timed run does not share the device with their loading.
        try await pipeline.translator.finishLoading()
        var inpainter: (any Inpainter)?
        if let model = input.repaintModel {
            inpainter = try await LamaInpainter(compiledModel: model, computeUnits: input.repaintUnits)
        }
        let loaded = clock.now - start
        let distance = input.maximumEditDistance
        let warmUp = try await CheckPageRun.run(page, pipeline: pipeline, inpainter: inpainter, maximumEditDistance: distance)
        let timed = try await CheckPageRun.run(page, pipeline: pipeline, inpainter: inpainter, maximumEditDistance: distance)
        (pipeline.translator as? LanguageModelTranslator)?.stop()
        return CheckRuns(loadSeconds: loaded / .seconds(1), warmUp: warmUp, timed: timed)
    }

    /// A gap between two memory readings longer than this means the app was suspended.
    static let suspensionGap = 2.0
}

/// The notification centre's observers of one stream, removed when it ends.
private final class ObserverTokens: Sendable {
    // Each token is an object the centre made and only hands back to `removeObserver`; it is
    // never read or changed, so sharing the array across threads is safe.
    nonisolated(unsafe) private let tokens: [any NSObjectProtocol]

    init(_ tokens: [any NSObjectProtocol]) {
        self.tokens = tokens
    }

    func remove(from center: NotificationCenter) {
        for token in tokens { center.removeObserver(token) }
    }
}
