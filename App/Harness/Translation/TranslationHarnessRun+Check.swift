#if DEBUG || HARNESS
import EhCore
import EhModels
import EhPageTranslation
import Foundation

extension TranslationHarnessRun {
    /// The device check's page with the run's choices, as the app's check runs it: the models
    /// loaded, a run to warm them and a timed run, `-TranslationHarnessRounds` times. On the
    /// iPhone the timed run's stages are the references of
    /// `PageTranslationMeasurements.checkPageTime`.
    func runChecks() async throws {
        let store = try await waitForStore()
        let options = options
        let setup = try await MainActor.run { try TranslationHarnessEnvironment.setup(options, store: store) }
        result.setup = Self.record(of: setup, options: options)
        guard let pipeline = setup.pipeline else { throw TranslationHarnessError("no pipeline") }
        let input = PageTranslationCheckInput(
            pipeline: pipeline, repaintModel: setup.repaintModel, repaintUnits: setup.repaintUnits
        )
        let reference = PageTranslationMeasurements.checkPageReference(for: setup.modelSet, repaint: setup.repaint)
        var checks: [TranslationHarnessResult.Check] = []
        for round in 1...options.rounds {
            let thermal = ProcessInfo.processInfo.thermalState
            if thermal.rawValue >= options.stopAt.rawValue {
                result.stoppedBecause = "thermal state \(thermal.harnessName) before round \(round)"
                break
            }
            if isPastDeadline {
                result.stoppedBecause = "time limit (\(options.maxMinutes) min) before round \(round)"
                break
            }
            await say("the check page, round \(round) of \(options.rounds)")
            let start = secondsSinceStart
            let measurement = try await PageTranslationDeviceCheckEnvironment.measureOnDevice(input)
            checks.append(TranslationHarnessResult.Check(
                round: round, startedAtS: start, measurement: measurement,
                failures: PageTranslationDeviceCheckRecord.failures(of: measurement, reference: reference),
                reference: reference, thermalAtEnd: ProcessInfo.processInfo.thermalState.harnessName
            ))
            result.checks = checks
            await write()
        }
    }

    /// The app's own device check: the store starts it at its first look when no result holds
    /// for this install (after an update of the app or the system). It is waited for, so that
    /// it shares the device with no measurement, and what it found is kept.
    func waitForDeviceCheck(_ store: PageTranslationModelStore) async throws {
        let start = secondsSinceStart
        var ran = false
        // The required models' state as well: a model of the app's choices may still be
        // prepared after an update, and the check starts when it is done.
        while let pending = await MainActor.run(body: { Self.pendingCheck(of: store) }) {
            if pending.isRunning { ran = true }
            guard !isPastDeadline else { throw TranslationHarnessError("the device check did not end: \(pending.text)") }
            await say("the device check: \(pending.text)")
            try await Task.sleep(for: .milliseconds(500))
        }
        let (record, state) = await MainActor.run { (store.deviceCheckRecord, "\(store.requiredModelsState)") }
        result.deviceCheck = TranslationHarnessResult.DeviceCheck(
            ranInThisRun: ran, endedAtS: ran ? secondsSinceStart : nil, waitedS: secondsSinceStart - start,
            record: record, stateAfter: state
        )
    }

    /// What the app's own check is doing or waiting for; `nil` when it is neither running nor
    /// due (or held by this launch).
    @MainActor
    private static func pendingCheck(of store: PageTranslationModelStore) -> (text: String, isRunning: Bool)? {
        if let activity = store.deviceCheckActivity { return ("\(activity)", true) }
        switch store.requiredModelsState {
        case .preparing: return ("due once the models are prepared", false)
        case .checking where !store.holdsDeviceCheck: return ("due", false)
        default: return nil
        }
    }
}

extension TranslationHarnessResult {
    struct DeviceCheck: Codable, Sendable {
        /// Whether the check ran in this launch; otherwise the result is one kept from before.
        var ranInThisRun: Bool
        var endedAtS: Double?
        var waitedS: Double
        var record: PageTranslationDeviceCheckRecord?
        /// Where the store's required models stood after it.
        var stateAfter: String
    }

    struct Check: Codable, Sendable {
        var round: Int
        var startedAtS: Double
        var measurement: PageTranslationCheckMeasurement
        /// What the app's check would find with this measurement, against `reference`.
        var failures: [PageTranslationCheckFailure]
        /// The iPhone's time for the page with these choices, `nil` while a stage is not measured.
        var reference: Double?
        var thermalAtEnd: String
    }
}
#endif
