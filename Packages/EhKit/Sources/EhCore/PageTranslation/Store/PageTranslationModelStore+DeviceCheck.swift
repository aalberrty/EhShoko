import EhModels
import EhPageTranslation
import Foundation

// Whether this device can translate pages: its chip, and the check that translates a page.
//
// The check is the last step of preparing. It runs when the current choices' models are all
// installed and no result holds for them on this install of the app on this build of the
// system: after a download, and after an update of either at the first look at the store (a
// press of Translate, Settings › Translation), never at launch. While it is due or running the
// models are not ready, so no reader translates beside it.

extension PageTranslationModelStore {
    /// The chip this device is turned down for. Nothing is downloaded on such a device.
    public var turnedDownChip: String? {
        environment.deviceCheck?.turnedDownChip
    }

    /// Where the check stands for the current choices, whose models are all installed.
    var deviceCheckSetState: ModelSetState {
        guard let check = environment.deviceCheck else { return .ready }
        if let activity = deviceCheckActivity { return .checking(activity) }
        guard let modelSet = resolvedModelSet, let record = deviceCheckRecord,
              record.holds(for: check.install, modelSetKey: Self.deviceCheckKey(modelSet), repaint: resolvedRepaint)
        else { return .checking(.running) }
        return record.passed ? .ready : .notCapable(.check(record.failures))
    }

    /// The refusal a kept result gives the current choices, known without the folder: a reader
    /// dims Translate by it after its first page, before anything is pressed. `nil` without a
    /// failed result that holds. It is held against the choices as made: what they resolve to,
    /// and whether the models are still installed, needs the folder (and the source's token).
    public var keptRefusal: PageTranslationDeviceRefusal? {
        guard let check = environment.deviceCheck, let record = deviceCheckRecord, !record.passed,
              record.holds(for: check.install, modelSetKey: Self.deviceCheckKey(choices.modelSet()), repaint: choices.repaint())
        else { return nil }
        return .check(record.failures)
    }

    /// Reads the kept result alone, one small file off the main actor, while the folder has not
    /// been read; reading the folder does the rest (a run the app did not survive, a new check).
    public func readKeptDeviceCheck() async {
        guard environment.deviceCheck != nil, !isLoaded, deviceCheckRecord == nil else { return }
        let kept = await installer.deviceCheckRecord()
        // The folder's read may have kept a newer one meanwhile.
        guard !isLoaded, deviceCheckRecord == nil else { return }
        deviceCheckRecord = kept
    }

    /// What a result is kept for: the three models. The switch for sound effects is not part
    /// of it, as the check page has none.
    public nonisolated static func deviceCheckKey(_ modelSet: PageTranslationModelSet) -> String {
        [modelSet.detector.key, modelSet.reader.key, modelSet.translator.key].joined(separator: ".")
    }

    // MARK: Starting

    /// Starts the check when it is due: the current choices' models are all installed and
    /// idle, and no result holds for them on this install.
    public func checkDeviceIfDue() {
        guard deviceCheckTask == nil, let check = environment.deviceCheck, let run = deviceCheckRun(check),
              deviceCheckRecord?.holds(for: check.install, modelSetKey: run.key, repaint: run.repaint) != true
        else { return }
        startDeviceCheck(check, run)
    }

    /// "Check again": runs the check now, whatever it found before.
    public func checkDeviceAgain() {
        guard deviceCheckTask == nil, let check = environment.deviceCheck, let run = deviceCheckRun(check) else { return }
        startDeviceCheck(check, run)
    }

    /// Stops a check that is running and waits until it has let go of the models. Its
    /// result stays what it was.
    func stopDeviceCheck() async {
        guard let task = deviceCheckTask else { return }
        task.cancel()
        await task.value
    }

    /// Ends when the device check is not running. Tests wait on it.
    func waitUntilDeviceCheckEnds() async {
        while let task = deviceCheckTask {
            await task.value
        }
    }

    private struct DeviceCheckRun {
        /// `nil` when the installed files make no pipeline: the check fails at once.
        var input: PageTranslationCheckInput?
        var key: String
        var modelSet: PageTranslationModelSet
        var repaint: RepaintChoice
        var artifacts: [ModelArtifactID]
    }

    /// What the check would run with now, or `nil` while it cannot run: the chip is turned
    /// down, the folder has not been read, the harness holds the check, or one of the models
    /// is not installed or has work under way. Installed files that do not make the chosen
    /// pipeline and repaint are a run without input, which fails: the state is never left at
    /// checking with nothing to run.
    ///
    /// A wake in the background does not hold it: a check started then waits for the
    /// foreground like any other, and runs when the app comes back, with no screen asking.
    private func deviceCheckRun(_ check: PageTranslationDeviceCheckEnvironment) -> DeviceCheckRun? {
        guard check.turnedDownChip == nil, isLoaded, !holdsDeviceCheck, let modelSet = resolvedModelSet
        else { return nil }
        let artifacts = requiredArtifacts
        guard artifacts.allSatisfy({ state(of: $0) == .installed && !isBusy($0) }) else { return nil }
        let repaint = resolvedRepaint
        let setup = PageTranslationSetup.resolve(modelSet: modelSet, repaint: repaint) { installedFiles(of: $0) }
        // Kept under the choices, which the state compares it with. A repaint model whose files
        // make no model leaves the setup drawing without it: that is a run without input too,
        // and not a passing check of another choice, which would never hold and run forever.
        let input = setup.repaint == repaint ? setup.pipeline.map {
            PageTranslationCheckInput(pipeline: $0, repaintModel: setup.repaintModel, repaintUnits: setup.repaintUnits)
        } : nil
        return DeviceCheckRun(
            input: input, key: Self.deviceCheckKey(modelSet), modelSet: modelSet, repaint: repaint, artifacts: artifacts
        )
    }

    private func startDeviceCheck(_ check: PageTranslationDeviceCheckEnvironment, _ run: DeviceCheckRun) {
        deviceCheckGeneration += 1
        let generation = deviceCheckGeneration
        deviceCheckActivity = .running
        deviceCheckArtifacts = run.artifacts
        deviceCheckTask = Task { [weak self] in
            await self?.runDeviceCheck(check, run)
            guard let self, self.deviceCheckGeneration == generation else { return }
            self.deviceCheckTask = nil
            self.deviceCheckActivity = nil
            self.deviceCheckArtifacts = nil
            // Choices made while it ran may want a check of their own.
            if !Task.isCancelled { self.checkDeviceIfDue() }
        }
    }

    // MARK: Running

    private func runDeviceCheck(_ check: PageTranslationDeviceCheckEnvironment, _ run: DeviceCheckRun) async {
        // Whoever has the models loaded lets go first, so the check measures them alone.
        await unloadBeforeDeleting?(run.artifacts)
        let start = PageTranslationCheckStart(
            install: check.install, modelSetKey: run.key, repaint: run.repaint, date: check.now()
        )
        guard let input = run.input else {
            environment.log("The device check's models make no pipeline: their installed files are incomplete.")
            await record(start, measurement: nil, reference: nil, failures: [.modelsFailed])
            return
        }
        var attempts = DeviceCheckAttempts(
            reference: PageTranslationMeasurements.checkPageReference(for: run.modelSet, repaint: run.repaint)
        )
        while !Task.isCancelled {
            if let wait = check.conditions().wait {
                deviceCheckActivity = .waiting(wait)
                await waitForConditions(check)
                continue
            }
            deviceCheckActivity = .running
            await installer.write(start)
            let outcome = await measure(check, input)
            await installer.removeDeviceCheckStart()
            guard !Task.isCancelled else { return }
            if case .failed(let error) = outcome { environment.log("The device check's models did not run: \(error)") }
            let wasOverMemory = attempts.ranAgainForMemory
            switch attempts.next(after: outcome, wait: check.conditions().wait) {
            case .runAgain:
                if attempts.ranAgainForMemory != wasOverMemory {
                    environment.log("The device check went over the memory limit: it runs once more at once.")
                }
            case .record(let measurement, let failures):
                if measurement == nil, failures == [.interrupted] {
                    environment.log("The device check was cut short by heat \(attempts.hotRuns) times: it ends unfinished.")
                }
                let reference = measurement == nil ? nil : attempts.reference
                await record(start, measurement: measurement, reference: reference, failures: failures)
                return
            }
        }
    }

    /// One run, stopped when the device's conditions turn against it.
    private func measure(
        _ check: PageTranslationDeviceCheckEnvironment, _ input: PageTranslationCheckInput
    ) async -> DeviceCheckOutcome {
        let changes = check.conditionChanges()
        let conditions = check.conditions
        let measure = check.measure
        return await withTaskGroup(of: DeviceCheckOutcome?.self) { group in
            group.addTask {
                do {
                    return .measured(try await measure(input))
                } catch is CancellationError {
                    return .cancelled
                } catch is PageTranslationCheckInterruption {
                    return .interrupted
                } catch {
                    return .failed(error)
                }
            }
            group.addTask {
                for await _ in changes {
                    if await conditions().wait != nil { return .interrupted }
                }
                // The changes end when the run is told to stop.
                return Task.isCancelled ? .cancelled : nil
            }
            var outcome = DeviceCheckOutcome.cancelled
            while let next = await group.next() {
                guard let next else { continue }
                outcome = next
                group.cancelAll()
                break
            }
            // A run that is discarded is not one the app may fail to survive: its mark goes at
            // once, not when the models have let go, which a load does only between two models
            // (58 of the 63 s after an update). The group waits for that after this.
            switch outcome {
            case .interrupted, .cancelled: await installer.removeDeviceCheckStart()
            case .measured, .failed: break
            }
            return outcome
        }
    }

    /// Returns once the conditions allow a run, or the check was stopped. A change that was
    /// not reported is found by looking again every `conditionRecheck`: a wait on the clock,
    /// not on the environment's `sleep`, which tests make return at once.
    private func waitForConditions(_ check: PageTranslationDeviceCheckEnvironment) async {
        let changes = check.conditionChanges()
        let conditions = check.conditions
        let recheck = Self.conditionRecheck
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                for await _ in changes {
                    if await conditions().wait == nil { return }
                }
                // No more changes will be told: only looking again is left.
                try? await Task.sleep(for: recheck)
            }
            group.addTask { try? await Task.sleep(for: recheck) }
            await group.next()
            group.cancelAll()
        }
    }

    static let conditionRecheck: Duration = .seconds(30)

    private func record(
        _ start: PageTranslationCheckStart, measurement: PageTranslationCheckMeasurement?, reference: Double?,
        failures: [PageTranslationCheckFailure]
    ) async {
        let record = PageTranslationDeviceCheckRecord(
            install: start.install, modelSetKey: start.modelSetKey, repaint: start.repaint, date: start.date,
            measurement: measurement, reference: reference, failures: failures
        )
        await installer.write(record)
        deviceCheckRecord = record
        environment.log(Self.summary(of: record))
    }

    /// The one line a check leaves in the log.
    static func summary(of record: PageTranslationDeviceCheckRecord) -> String {
        var line = "Device check of \(record.modelSetKey), repaint \(record.repaint): "
        line += record.passed ? "passed" : "failed (\(record.failures.map { "\($0)" }.joined(separator: ", ")))"
        if let measurement = record.measurement {
            line += String(
                format: "; timed run %.2f s, warm-up %.2f s, load %.2f s, %lld MB added",
                measurement.timed.total, measurement.warmUp.total, measurement.loadSeconds,
                measurement.memoryAdded / 1_048_576
            )
        }
        if let reference = record.reference { line += String(format: ", reference %.2f s", reference) }
        return line + "."
    }

    // MARK: Forgetting

    /// Removes the kept result when one of `artifacts` is a model it was measured with: it says
    /// nothing about the next download of that model, after which the check runs again (README
    /// 5.8), and a failure the user means to mend by downloading again does not outlive it.
    func forgetDeviceCheck(ofAny artifacts: [ModelArtifactID]) async {
        guard environment.deviceCheck != nil else { return }
        let kept = isLoaded ? deviceCheckRecord : await installer.deviceCheckRecord()
        guard let kept else { return }
        // A key the catalog's choices do not make is forgotten by any delete.
        if let measured = Self.artifacts(measuredBy: kept), Set(artifacts).isDisjoint(with: measured) { return }
        await installer.removeDeviceCheckRecord()
        deviceCheckRecord = nil
    }

    /// The models a result was measured with, or `nil` when no choices make its key.
    nonisolated static func artifacts(measuredBy record: PageTranslationDeviceCheckRecord) -> Set<ModelArtifactID>? {
        for detector in TextDetectorChoice.allCases {
            for reader in TextReaderChoice.allCases {
                for translator in TranslatorChoice.allCases {
                    let modelSet = PageTranslationModelSet(detector: detector, reader: reader, translator: translator)
                    guard deviceCheckKey(modelSet) == record.modelSetKey else { continue }
                    return Set(modelSet.artifacts + [record.repaint.artifact].compactMap { $0 })
                }
            }
        }
        return nil
    }

    // MARK: Reading

    /// Reads the stored result with the folder's first read. A mark that a check was running,
    /// left by a run of the app that ended during it, becomes a result: the system most likely
    /// ended the app for its memory, and the check is not run again by itself.
    ///
    /// Only the first read: no check starts before it ends (a run needs the folder read), so a
    /// mark found then is an earlier launch's. A later read could find the mark of a check that
    /// started during its awaits and take it for one the app did not survive.
    func readDeviceCheck() async {
        guard let check = environment.deviceCheck, !isLoaded else { return }
        deviceCheckRecord = await installer.deviceCheckRecord()
        guard let start = await installer.deviceCheckStart() else { return }
        await installer.removeDeviceCheckStart()
        guard start.install == check.install else { return }
        await record(start, measurement: nil, reference: nil, failures: [.interrupted])
    }
}
