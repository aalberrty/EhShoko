import EhModels
import EhPageTranslation
import Foundation

/// This install of the app on this build of the system. A device check holds for one of each:
/// Core ML builds the models' programs again after either changes.
///
/// Any install of the app counts, also of the same build: an install over models that were
/// there makes their next load a first load (README section 12, measured four times on the
/// phone). The system gives each install of an app a new folder, so the folder's name tells
/// one install from the next.
public struct PageTranslationInstall: Codable, Sendable, Hashable {
    /// The app's version and build ("1.0 (42)").
    public var app: String
    /// The name of the folder the system installed the app in.
    public var folder: String
    /// The system's version and build ("18.5.0 (22F76)").
    public var system: String

    public init(app: String, folder: String, system: String) {
        self.app = app
        self.folder = folder
        self.system = system
    }

    /// The running app and system.
    public static var current: PageTranslationInstall {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        return PageTranslationInstall(
            app: "\(version) (\(build))", folder: Bundle.main.bundleURL.deletingLastPathComponent().lastPathComponent,
            system: systemVersion
        )
    }

    /// The system's version and its build, from values meant to be read by code: the version
    /// string `ProcessInfo` offers is localized and not for parsing.
    static var systemVersion: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion) (\(systemBuild ?? "?"))"
    }

    /// The build of the running system ("23D1"): `kern.osversion`.
    static var systemBuild: String? {
        var size = 0
        guard sysctlbyname("kern.osversion", nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var bytes = [CChar](repeating: 0, count: size)
        guard sysctlbyname("kern.osversion", &bytes, &size, nil, 0) == 0 else { return nil }
        let build = String(decoding: bytes.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        return build.isEmpty ? nil : build
    }
}

/// One way the device check found the device not able to translate pages, with what was
/// measured.
public enum PageTranslationCheckFailure: Codable, Sendable, Hashable {
    /// Balloons the detector did not find on the check page.
    case missedBalloons(found: Int, of: Int)
    /// Balloons whose text was not read as drawn.
    case misread(read: Int, of: Int)
    /// Balloons left without a translation.
    case untranslated(translated: Int, of: Int)
    /// Balloons whose patches are not where the balloon is.
    case misplaced(inPlace: Int, of: Int)
    /// The timed run took longer than `factor` times the iPhone's `reference`.
    case tooSlow(seconds: Double, reference: Double, factor: Int)
    /// The check added more memory than the budget.
    case tooMuchMemory(bytes: Int64, limit: Int64)
    /// The app ended while the check ran, most likely for memory: it was not run again.
    case interrupted
    /// The models did not load, or did not run.
    case modelsFailed
}

/// Why page translation is not offered on this device.
public enum PageTranslationDeviceRefusal: Sendable, Hashable {
    /// The chip is of the A12 generation or older (`PageTranslationDeviceChip`).
    case chip(String)
    /// The check failed; one entry for each part of it that did, never empty.
    case check([PageTranslationCheckFailure])

    /// The failure the reader's note names: the first.
    public var firstFailure: PageTranslationCheckFailure? {
        if case let .check(failures) = self { return failures.first }
        return nil
    }
}

/// What was measured in one check.
public struct PageTranslationCheckMeasurement: Codable, Sendable, Hashable {
    /// The timed run's grade against the page's answer key.
    public var grade: CheckPageGrade
    /// The first run, which loads and warms the models.
    public var warmUp: CheckPageTimes
    /// The second run, the timed one.
    public var timed: CheckPageTimes
    /// How long the models took to load, before the first run.
    public var loadSeconds: Double
    /// The footprint's highest reading over its reading before the models were loaded.
    public var memoryAdded: Int64
    /// Whether the translator is a language model, whose memory the budget does not cover.
    public var translatorIsLanguageModel: Bool

    public init(
        grade: CheckPageGrade, warmUp: CheckPageTimes, timed: CheckPageTimes, loadSeconds: Double, memoryAdded: Int64,
        translatorIsLanguageModel: Bool
    ) {
        self.grade = grade
        self.warmUp = warmUp
        self.timed = timed
        self.loadSeconds = loadSeconds
        self.memoryAdded = memoryAdded
        self.translatorIsLanguageModel = translatorIsLanguageModel
    }
}

/// The result of a device check, kept beside the models (`device-check.json`).
public struct PageTranslationDeviceCheckRecord: Codable, Sendable, Hashable {
    public var install: PageTranslationInstall
    /// What the check ran with: the model set's key and the repaint choice.
    public var modelSetKey: String
    public var repaint: RepaintChoice
    public var date: Date
    /// What was measured; `nil` when the check did not get that far.
    public var measurement: PageTranslationCheckMeasurement?
    /// The iPhone's time for the page with the same models, if every stage of it was measured.
    public var reference: Double?
    /// Empty when the device passed.
    public var failures: [PageTranslationCheckFailure]

    public init(
        install: PageTranslationInstall, modelSetKey: String, repaint: RepaintChoice, date: Date,
        measurement: PageTranslationCheckMeasurement?, reference: Double?, failures: [PageTranslationCheckFailure]
    ) {
        self.install = install
        self.modelSetKey = modelSetKey
        self.repaint = repaint
        self.date = date
        self.measurement = measurement
        self.reference = reference
        self.failures = failures
    }

    public var passed: Bool { failures.isEmpty }
}

/// Written when a check starts and removed when it ends: found at the next launch, it says the
/// app ended during the check.
public struct PageTranslationCheckStart: Codable, Sendable, Hashable {
    public var install: PageTranslationInstall
    public var modelSetKey: String
    public var repaint: RepaintChoice
    public var date: Date

    public init(install: PageTranslationInstall, modelSetKey: String, repaint: RepaintChoice, date: Date) {
        self.install = install
        self.modelSetKey = modelSetKey
        self.repaint = repaint
        self.date = date
    }
}
