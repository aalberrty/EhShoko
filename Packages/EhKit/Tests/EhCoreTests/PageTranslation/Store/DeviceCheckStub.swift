import EhModels
@testable import EhPageTranslation
import Foundation
@testable import EhCore

/// A device check that runs no model. The test sets the device's conditions and what each run
/// gives, in order; a run with nothing queued passes.
final class DeviceCheckStub: Sendable {
    enum Run: Sendable {
        case measures(PageTranslationCheckMeasurement)
        /// Runs until it is told to stop.
        case hangs
        /// A model did not load.
        case fails
        /// The app was suspended during the run.
        case isSuspended
        /// Runs until the test lets it go, told to stop or not, as a load goes on to the end
        /// of the model it is loading; then it was stopped.
        case unwindsLate
    }

    struct ModelsDidNotLoad: Error {}

    let conditions = Shared(PageTranslationCheckConditions(heat: .nominal, isLowPowerModeEnabled: false, isInForeground: true))
    let runs = Shared<[Run]>([])
    let inputs = Shared<[PageTranslationCheckInput]>([])
    private let listeners = Shared<[UUID: AsyncStream<Void>.Continuation]>([:])
    private let lateRun = Shared<CheckedContinuation<Void, Never>?>(nil)

    /// A run of `unwindsLate` is under way.
    var isHoldingLateRun: Bool { lateRun.get() != nil }

    /// Lets the run of `unwindsLate` end.
    func releaseLateRun() {
        lateRun.update { continuation in
            continuation?.resume()
            continuation = nil
        }
    }

    static let install = PageTranslationInstall(app: "1.0 (10)", folder: "A1B2", system: "Version 26.3 (Build 23D1)")

    var calls: Int { inputs.get().count }

    /// Changes the conditions and tells whoever listens.
    func change(_ change: (inout PageTranslationCheckConditions) -> Void) {
        conditions.update(change)
        for listener in listeners.get().values { listener.yield() }
    }

    func environment(
        modelIdentifier: String = "iPhone15,3", install: PageTranslationInstall = DeviceCheckStub.install
    ) -> PageTranslationDeviceCheckEnvironment {
        let conditions = conditions
        let runs = runs
        let inputs = inputs
        let listeners = listeners
        let lateRun = lateRun
        return PageTranslationDeviceCheckEnvironment(
            modelIdentifier: modelIdentifier,
            install: install,
            conditions: { conditions.get() },
            conditionChanges: {
                let id = UUID()
                let (stream, continuation) = AsyncStream<Void>.makeStream()
                listeners.update { $0[id] = continuation }
                continuation.onTermination = { _ in listeners.update { $0[id] = nil } }
                return stream
            },
            measure: { input in
                inputs.update { $0.append(input) }
                var run = Run.measures(.passing)
                runs.update { if !$0.isEmpty { run = $0.removeFirst() } }
                switch run {
                case .measures(let measurement):
                    return measurement
                case .hangs:
                    try await Task.sleep(for: .seconds(3600))
                    throw CancellationError()
                case .fails:
                    throw ModelsDidNotLoad()
                case .isSuspended:
                    throw PageTranslationCheckInterruption.suspended
                case .unwindsLate:
                    await withCheckedContinuation { lateRun.set($0) }
                    throw CancellationError()
                }
            },
            now: { Date(timeIntervalSinceReferenceDate: 800_000_000) }
        )
    }
}

extension DeviceCheckStub {
    /// A store over the default set's files, copied in, with this stub as its device check.
    @MainActor
    func harness(modelIdentifier: String = "iPhone15,3") throws -> StoreHarness {
        let harness = StoreHarness()
        for id in StoreSamples.defaultSet { try harness.copyIn(id) }
        harness.deviceCheck = environment(modelIdentifier: modelIdentifier)
        return harness
    }
}

extension StoreHarness {
    var hasCheckStart: Bool {
        FileManager.default.fileExists(atPath: layout.deviceCheckStartURL.path(percentEncoded: false))
    }

    var hasCheckRecord: Bool {
        FileManager.default.fileExists(atPath: layout.deviceCheckURL.path(percentEncoded: false))
    }
}

extension PageTranslationModelStore {
    /// Reads the folder, installs what is in it and waits until the device check has ended.
    func installAndCheck() async {
        await refresh()
        await waitUntilIdle()
        await waitUntilDeviceCheckEnds()
    }
}

extension CheckPageGrade {
    static let perfect = CheckPageGrade(total: 6, found: 6, read: 6, translated: 6, inPlace: 6, strayPatches: 0)
}

extension PageTranslationCheckMeasurement {
    static let passing = sample()

    static func sample(
        grade: CheckPageGrade = .perfect, seconds: Double = 1.5, memory: Int64 = 300 * 1_048_576,
        languageModel: Bool = false
    ) -> PageTranslationCheckMeasurement {
        let times = CheckPageTimes(
            total: seconds, detection: seconds * 0.2, reading: seconds * 0.3, translating: seconds * 0.3,
            drawing: seconds * 0.2
        )
        return PageTranslationCheckMeasurement(
            grade: grade, warmUp: times, timed: times, loadSeconds: 2, memoryAdded: memory,
            translatorIsLanguageModel: languageModel
        )
    }
}
