import Foundation

/// How one run of the device check ended.
enum DeviceCheckOutcome {
    case measured(PageTranslationCheckMeasurement)
    /// The device's conditions changed during the run, or the app was suspended.
    case interrupted
    case cancelled
    case failed(any Error)
}

/// What the check does after each of its runs: the rules that look at no file and no model.
struct DeviceCheckAttempts {
    enum Next: Equatable {
        /// The run says nothing about the device: it runs again once the conditions allow.
        case runAgain
        /// The check ends with this result.
        case record(PageTranslationCheckMeasurement?, [PageTranslationCheckFailure])
    }

    /// The iPhone's time for the page with the check's models, if it was measured.
    let reference: Double?
    /// Runs cut short because the device turned hot.
    private(set) var hotRuns = 0
    /// Whether a run went over the memory limit and was run again.
    private(set) var ranAgainForMemory = false

    /// Each run loads every model and works for a minute or more: a device that turns hot in
    /// every run would do so without end. After this many the check ends as one that did not
    /// finish, which "Check again" runs anew.
    static let hotRunLimit = 3

    init(reference: Double?) {
        self.reference = reference
    }

    /// What follows a run that ended with `outcome`, the conditions then asking for `wait`.
    mutating func next(after outcome: DeviceCheckOutcome, wait: PageTranslationCheckWait?) -> Next {
        switch outcome {
        case .cancelled, .interrupted:
            return discarded(wait)
        case .failed:
            return .record(nil, [.modelsFailed])
        case .measured(let measurement):
            // A run that ended hot or in the background is not the device's.
            guard wait == nil else { return discarded(wait) }
            let failures = PageTranslationDeviceCheckRecord.failures(of: measurement, reference: reference)
            // The footprint is the whole app's: pages a reader decodes while the sheet offers
            // Keep Reading count too. A run over the limit is run again at once, and the second
            // run's figures are kept, whatever they say (the owner's decision, 2026-12-09).
            if !ranAgainForMemory, failures.contains(where: \.isTooMuchMemory) {
                ranAgainForMemory = true
                return .runAgain
            }
            return .record(measurement, failures)
        }
    }

    private mutating func discarded(_ wait: PageTranslationCheckWait?) -> Next {
        guard wait == .heat else { return .runAgain }
        hotRuns += 1
        return hotRuns < Self.hotRunLimit ? .runAgain : .record(nil, [.interrupted])
    }
}

extension PageTranslationCheckFailure {
    var isTooMuchMemory: Bool {
        if case .tooMuchMemory = self { true } else { false }
    }
}
