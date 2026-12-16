import CoreML
import EhModels
import EhPageTranslation
import Foundation

/// The limits of the device check. Each one is the owner's or a measured figure; where it
/// comes from is said beside it.
public enum PageTranslationDeviceCheckLimits {
    /// The timed run may take at most this many times the iPhone 14 Pro Max's time for the
    /// same page with the same models (`PageTranslationMeasurements.checkPageReference`).
    /// Chosen by the owner on 2026-12-06 (MT36): the A12X iPad they judged unusable took
    /// about nine times the iPhone's time a page (README section 12).
    public static let speedFactor = 3

    /// What the check may add to the app's memory: the budget for reading with translation on
    /// while the repaint model is loaded, 480 MB above reading without it (README section 12,
    /// "Memory while reading with translation on"; accepted by the owner on 2026-12-05 after
    /// 446 to 458 MB on the iPhone 14 Pro Max). A megabyte is 1,048,576 bytes, as in the
    /// harnesses that measured it.
    public static let memory: Int64 = 480 * 1_048_576

    /// How many characters a balloon's reading may differ from the text drawn in it (insertions,
    /// deletions and substitutions, after width forms are made one and whitespace is left out)
    /// and still count as read.
    ///
    /// The balloons hold 9 to 13 characters of plain kana in the app's own font, which every
    /// reader reads exactly on this Mac (`CheckPagePrivateTests`), so a reading that is off by
    /// more than one is a reader that is not working; a little room is left for a long vowel
    /// or a small kana read as its large form.
    public static let maximumEditDistance = 1
}

/// What the check waits for before it runs, and while it waits.
public enum PageTranslationCheckWait: Sendable, Hashable {
    /// The thermal state is serious or critical: a hot device is slowed down by the system,
    /// and a slow page then would say nothing about the device.
    case heat
    /// Low Power Mode slows the processors down on purpose.
    case lowPower
    /// The app is not in the foreground, where it may not use the GPU or the Neural Engine.
    case background
}

/// What the check is doing, while it is not done.
public enum PageTranslationCheckActivity: Sendable, Hashable {
    case running
    case waiting(PageTranslationCheckWait)
}

/// The device's state that decides whether the check may run now.
public struct PageTranslationCheckConditions: Sendable, Hashable {
    public var heat: PageTranslationHeat
    public var isLowPowerModeEnabled: Bool
    public var isInForeground: Bool

    public init(heat: PageTranslationHeat, isLowPowerModeEnabled: Bool, isInForeground: Bool) {
        self.heat = heat
        self.isLowPowerModeEnabled = isLowPowerModeEnabled
        self.isInForeground = isInForeground
    }

    /// What the check has to wait for, or `nil` when it may run.
    public var wait: PageTranslationCheckWait? {
        if !isInForeground { return .background }
        if heat >= .serious { return .heat }
        if isLowPowerModeEnabled { return .lowPower }
        return nil
    }
}

/// What the check runs with: the installed files of the chosen models.
public struct PageTranslationCheckInput: Sendable, Equatable {
    public var pipeline: PipelineConfiguration
    /// The repaint model's compiled file, or `nil` when no repaint model is used.
    public var repaintModel: URL?
    public var repaintUnits: MLComputeUnits
    public var maximumEditDistance: Int

    public init(
        pipeline: PipelineConfiguration, repaintModel: URL?, repaintUnits: MLComputeUnits,
        maximumEditDistance: Int = PageTranslationDeviceCheckLimits.maximumEditDistance
    ) {
        self.pipeline = pipeline
        self.repaintModel = repaintModel
        self.repaintUnits = repaintUnits
        self.maximumEditDistance = maximumEditDistance
    }

    /// Whether the translator is a language model, whose memory no budget covers.
    public var translatorIsLanguageModel: Bool {
        pipeline.modelSet.translator.engine == .languageModel
    }
}

/// Why a run of the check ended without a measurement that can be judged, and is started again.
public enum PageTranslationCheckInterruption: Error, Sendable, Equatable {
    /// The app was suspended during the run: the time and the memory are not the device's.
    case suspended
}

// MARK: - Judging

extension PageTranslationDeviceCheckRecord {
    /// What failed in a measurement, in the order the screens name them; empty when the device
    /// can translate pages.
    ///
    /// - Parameter reference: the iPhone's time for the page with the same models; `nil` when
    ///   one of its stages has not been measured, and the speed is then not judged.
    public static func failures(
        of measurement: PageTranslationCheckMeasurement, reference: Double?
    ) -> [PageTranslationCheckFailure] {
        var failures: [PageTranslationCheckFailure] = []
        let grade = measurement.grade
        if grade.found < grade.total { failures.append(.missedBalloons(found: grade.found, of: grade.total)) }
        if grade.read < grade.total { failures.append(.misread(read: grade.read, of: grade.total)) }
        if grade.translated < grade.total {
            failures.append(.untranslated(translated: grade.translated, of: grade.total))
        }
        if grade.inPlace < grade.total { failures.append(.misplaced(inPlace: grade.inPlace, of: grade.total)) }
        let factor = PageTranslationDeviceCheckLimits.speedFactor
        if let reference, measurement.timed.total > reference * Double(factor) {
            failures.append(.tooSlow(seconds: measurement.timed.total, reference: reference, factor: factor))
        }
        let limit = PageTranslationDeviceCheckLimits.memory
        if !measurement.translatorIsLanguageModel, measurement.memoryAdded > limit {
            failures.append(.tooMuchMemory(bytes: measurement.memoryAdded, limit: limit))
        }
        return failures
    }

    /// Whether the record answers for this install and these models.
    func holds(for install: PageTranslationInstall, modelSetKey: String, repaint: RepaintChoice) -> Bool {
        self.install == install && self.modelSetKey == modelSetKey && self.repaint == repaint
    }
}

extension PageTranslationCheckStart {
    func holds(for install: PageTranslationInstall, modelSetKey: String, repaint: RepaintChoice) -> Bool {
        self.install == install && self.modelSetKey == modelSetKey && self.repaint == repaint
    }
}
