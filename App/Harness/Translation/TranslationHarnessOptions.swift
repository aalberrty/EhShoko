#if DEBUG || HARNESS
import CoreML
import EhModels
import Foundation

/// How a translation harness run is set up (`-Harness translation`), read from the launch
/// arguments. Paths are relative to the app's container (its home folder), where
/// `devicectl device copy to --domain-type appDataContainer` puts files.
///
/// | Argument | Default | Meaning |
/// |---|---|---|
/// | `-TranslationHarnessRun <kind>` | `pages` | `pages`: the real service over the folder. `cancel`: each page is cancelled `-TranslationHarnessCancelAfter` seconds after it was asked for, and the time until the model call under way returns is kept. `load`: every model and each of the translator's input lengths loaded once, alone, with Core ML; with `-TranslationHarnessModelFile` the language model alone instead, twice (`TranslationHarnessRun+LanguageModel`). `lines`: the translator alone over a file of lines. `receive`: waits for the parts of `-TranslationHarnessModelFile` to be copied in and joins them (`TranslationHarnessRun+Receive`). `clean`: deletes the harness's folder (pages, results, received model files), its cache and the reader harness's reports (copy the results off first). `prepare`: makes the folders files are copied into (see `TranslationHarnessRun+Prepare`). `download`: the model store downloads, checks, installs and prepares models over the network, as it does for Settings (`TranslationHarnessRun+Download`). `delete`: the store deletes the artifacts named, as Settings deletes a model. `store`: what a reader's first look at the model store costs on the main actor in a fresh process (`TranslationHarnessRun+Store`). `check`: the device check's page with the run's choices, as the app's check runs it, `-TranslationHarnessRounds` times (`TranslationHarnessRun+Check`). Every run that looks at the store first waits for the app's own device check and keeps what it found. |
/// | `-TranslationHarnessArtifacts <id,id>` | the run's models | For `prepare`: the artifacts whose folders are made, emptied first; one the store has installed is left as it is. |
/// | | | For `download`: what is downloaded; without it, what the store resolves the run's choices to (with no private source: the public default set). For `delete`: what is deleted; `all` is every artifact of the catalog and whatever a download left. |
/// | `-TranslationHarnessSource <address>` | none | For `download`: a private store's address. Without it the run is someone who built the app: publishers and the public store only. No token is ever read or sent by this run. |
/// | `-TranslationHarnessEndAt <0…1>` | none | For `download`: the app kills itself (as the system would) once this share of the bytes is here, after writing its result. The transfers stay with the system; the next `download` run goes on. |
/// | `-TranslationHarnessLeaveAfter <s>` | none | For `download`: quits after this long, leaving the transfers to the system, so the screen is not kept awake for a long download. |
/// | `-TranslationHarnessAnyNetwork YES` | NO | For `download`: start although the device is not on Wi-Fi, and let transfers use mobile data. Otherwise the run refuses off Wi-Fi and its transfers wait for Wi-Fi. |
/// | `-TranslationHarnessOnWiFi YES` | NO | For `delete`: nothing is deleted unless the device is on Wi-Fi, for a delete that a download is to follow. |
/// | `-TranslationHarnessReinstall YES` | NO | For `prepare`: an installed artifact among those named is deleted first, through the store as Settings deletes it, so its files can be copied in again and the next run measures an install. |
/// | `-TranslationHarnessLabel <text>` | the run | Names the result file and is shown on screen. |
/// | `-TranslationHarnessPagesFolder <path>` | `Documents/TranslationHarness/Pages` | The pages, taken in the order of their file names. |
/// | `-TranslationHarnessPages <n>` | the folder's count | How many pages are asked for. More than the folder holds goes round it again; every page asked for has a number of its own, so none is found in the cache. |
/// | `-TranslationHarnessInterval <s>` | 0 | Seconds from one page being asked for to the next; 0 is back to back (the next once the page is done). |
/// | `-TranslationHarnessRounds <n>` | 1 | For `check`: how many times the page is loaded for, warmed and timed. For `pages`: the reader is opened, the pages run and the reader closed this many times in one launch. A later round loads every model again in a process that had them before, as a second gallery opened in one launch does, and what is left after its close tells memory kept once from memory that grows. |
/// | `-TranslationHarnessAfterClose <s,s>` | `3` | The seconds after each close at which memory is noted. |
/// | `-TranslationHarnessKeepFreedMemory YES` | NO | The service does not hand freed memory back to the system after the close, as before MT31: the figure to compare with. |
/// | `-TranslationHarnessWindow <single\|reader>` | `single` | `single`: only the page on screen is asked for, so every call is that page's. `reader`: the window a reader sends (the page, three ahead, the one before), trimmed by the service's policy. |
/// | `-TranslationHarnessDetector <choice>` | `k2xl` | `TextDetectorChoice`'s raw value. |
/// | `-TranslationHarnessReader <choice>` | `cpt2` | `TextReaderChoice`'s raw value. |
/// | `-TranslationHarnessTranslator <choice>` | `jmtFast1` | `TranslatorChoice`'s raw value. |
/// | `-TranslationHarnessSoundEffects YES` | NO | The switch "Translate drawn sound effects" (`translatesSoundEffects`): every box the detector finds is read, translated and drawn. Off, as in the app by default, a box called a sound effect is read only in a balloon. |
/// | `-TranslationHarnessModelFile <path>` | none | A language model's file in the container, used instead of the store's install of the translator (name the translator with `-TranslationHarnessTranslator`). For `receive`: where the joined file goes. |
/// | `-TranslationHarnessContext <n>` | the profile's | A language model's context length. |
/// | `-TranslationHarnessRepaint <choice>` | `lamaManga` | `RepaintChoice`'s raw value; `off` draws without the repaint model. |
/// | `-TranslationHarness{Detector,Reader,Translator,Repaint}Units <units>` | the catalog's | `cpuOnly`, `cpuAndGPU`, `cpuAndNeuralEngine` or `all`. |
/// | `-TranslationHarnessBallast <MB>` | 0 | Memory held, written to, for the whole run: a full image cache is 512. |
/// | `-TranslationHarnessStartWhenWarm YES` | NO | Start although the thermal state is above nominal. Otherwise the run refuses and says so. |
/// | `-TranslationHarnessStopAt <fair\|serious\|critical>` | `serious` | Stop when the thermal state reaches this. Serious is where the system starts to throttle, so a run that goes past it measures a phone in distress. |
/// | `-TranslationHarnessStopOnFailure YES` | NO | Stop at the first page that fails. |
/// | `-TranslationHarnessMaxMinutes <m>` | 14 | Stop after this long, whatever is left. |
/// | `-TranslationHarnessRecordText YES` | NO | Keep each page's blocks, readings and translations in the result. |
/// | `-TranslationHarnessKeepCache YES` | NO | Keep the harness's cache from the launch before, so its pages are found stored. |
/// | `-TranslationHarnessDropPatches YES` | NO | With `KeepCache`: delete the patch files and keep the text, so stored pages are drawn again. |
/// | `-TranslationHarnessCancelAfter <s,s>` | 0.3 | For `cancel`: the seconds before each cancel; several are taken in turn. |
/// | `-TranslationHarnessCancelStage <stage>` | none | For `cancel`: the seconds count from the first call of this stage (`detect`, `read`, `translate`, `repaint`), not from the page being asked for, so a cancel lands in the translator whatever the page's reading took. |
/// | `-TranslationHarnessCancelCold YES` | NO | For `cancel`: no whole page first, so the first cancel also meets the models' loading. For the simulator, whose detector finds text in its first call only. |
/// | `-TranslationHarnessLines <path>` | `Documents/TranslationHarness/lines.json` | For `lines`: `{"pages": [{"page": …, "lines": [{"ja": …}]}]}`, the shape of the translator's reference files. |
/// | `-TranslationHarnessExitWhenDone YES` | NO | Quit after writing the result. Otherwise the screen says it is done and the phone locks itself as usual. |
///
/// Results are written to `Documents/TranslationHarness/Results/<label>-<time>.json`, again
/// after every page, so a run that is cut short keeps what it measured.
nonisolated struct TranslationHarnessOptions: Sendable, Equatable {
    enum Run: String, Sendable, Codable {
        case pages, cancel, load, lines, receive, clean, prepare, download, delete, store, check
    }

    enum Window: String, Sendable, Codable {
        case single, reader
    }

    var run = Run.pages
    var label = ""
    var pagesFolder = "Documents/TranslationHarness/Pages"
    /// 0: one of each file in the folder.
    var pageCount = 0
    var interval: Double = 0
    var window = Window.single
    var modelSet = PageTranslationModelSet.default
    var modelFile: String?
    var contextLength: Int?
    var repaint = RepaintChoice.lamaManga
    var detectorUnits: MLComputeUnits?
    var readerUnits: MLComputeUnits?
    var translatorUnits: MLComputeUnits?
    var repaintUnits: MLComputeUnits?
    var ballastMB = 0
    var startsWhenWarm = false
    var stopAt = ProcessInfo.ThermalState.serious
    var stopsOnFailure = false
    var maxMinutes: Double = 14
    var recordsText = false
    var keepsCache = false
    var dropsPatches = false
    /// Taken in turn, one for each cancel.
    var cancelAfters: [Double] = [0.3]
    var cancelStage: TranslationHarnessCalls.Stage?
    var cancelWarmsUp = true
    var linesFile = "Documents/TranslationHarness/lines.json"
    var exitsWhenDone = false
    var artifacts: [String] = []
    var reinstalls = false
    var rounds = 1
    var afterCloseSeconds: [Double] = [3]
    var keepsFreedMemory = false
    var source: String?
    var endAt: Double?
    var leaveAfter: Double?
    var allowsAnyNetwork = false
    var deletesOnWiFiOnly = false

    static var atLaunch: TranslationHarnessOptions { TranslationHarnessOptions(defaults: .standard) }

    init() {}

    init(defaults: UserDefaults) {
        func string(_ key: String) -> String? {
            defaults.string(forKey: "TranslationHarness" + key).flatMap { $0.isEmpty ? nil : $0 }
        }
        func number(_ key: String) -> Double? { string(key).flatMap(Double.init) }
        func flag(_ key: String) -> Bool { defaults.bool(forKey: "TranslationHarness" + key) }

        run = string("Run").flatMap(Run.init(rawValue:)) ?? .pages
        label = string("Label") ?? run.rawValue
        pagesFolder = string("PagesFolder") ?? pagesFolder
        pageCount = max(0, Int(number("Pages") ?? 0))
        interval = max(0, number("Interval") ?? 0)
        window = string("Window").flatMap(Window.init(rawValue:)) ?? .single
        modelSet = PageTranslationModelSet(
            detector: string("Detector").flatMap(TextDetectorChoice.init(rawValue:)) ?? .default,
            reader: string("Reader").flatMap(TextReaderChoice.init(rawValue:)) ?? .default,
            translator: string("Translator").flatMap(TranslatorChoice.init(rawValue:)) ?? .default,
            translatesSoundEffects: flag("SoundEffects")
        )
        modelFile = string("ModelFile")
        contextLength = number("Context").map { Int($0) }
        repaint = string("Repaint").flatMap(RepaintChoice.init(rawValue:)) ?? .lamaManga
        detectorUnits = string("DetectorUnits").flatMap(Self.units)
        readerUnits = string("ReaderUnits").flatMap(Self.units)
        translatorUnits = string("TranslatorUnits").flatMap(Self.units)
        repaintUnits = string("RepaintUnits").flatMap(Self.units)
        ballastMB = min(max(0, Int(number("Ballast") ?? 0)), 4_096)
        startsWhenWarm = flag("StartWhenWarm")
        stopAt = string("StopAt").flatMap(Self.thermalState) ?? .serious
        stopsOnFailure = flag("StopOnFailure")
        maxMinutes = max(0.5, number("MaxMinutes") ?? 14)
        recordsText = flag("RecordText")
        keepsCache = flag("KeepCache")
        dropsPatches = flag("DropPatches")
        let afters = (string("CancelAfter") ?? "").split(separator: ",").compactMap { Double($0) }.filter { $0 >= 0 }
        if !afters.isEmpty { cancelAfters = afters }
        cancelStage = string("CancelStage").flatMap(TranslationHarnessCalls.Stage.init(rawValue:))
        cancelWarmsUp = !flag("CancelCold")
        linesFile = string("Lines") ?? linesFile
        exitsWhenDone = flag("ExitWhenDone")
        artifacts = (string("Artifacts") ?? "").split(separator: ",").map { String($0) }
        reinstalls = flag("Reinstall")
        rounds = min(max(1, Int(number("Rounds") ?? 1)), 20)
        let times = (string("AfterClose") ?? "").split(separator: ",").compactMap { Double($0) }.filter { $0 >= 0 }
        if !times.isEmpty { afterCloseSeconds = times.sorted() }
        keepsFreedMemory = flag("KeepFreedMemory")
        source = string("Source")
        endAt = number("EndAt").flatMap { $0 > 0 && $0 < 1 ? $0 : nil }
        leaveAfter = number("LeaveAfter").flatMap { $0 > 0 ? $0 : nil }
        allowsAnyNetwork = flag("AnyNetwork")
        deletesOnWiFiOnly = flag("OnWiFi")
    }

    /// A path of the container as a file URL; an absolute path is taken as it is.
    static func containerURL(_ path: String) -> URL {
        if path.hasPrefix("/") { return URL(filePath: path) }
        return URL.homeDirectory.appending(path: path)
    }

    static let folder = containerURL("Documents/TranslationHarness")

    static func units(_ name: String) -> MLComputeUnits? {
        switch name {
        case "cpuOnly": .cpuOnly
        case "cpuAndGPU": .cpuAndGPU
        case "cpuAndNeuralEngine": .cpuAndNeuralEngine
        case "all": .all
        default: nil
        }
    }

    static func thermalState(_ name: String) -> ProcessInfo.ThermalState? {
        switch name {
        case "nominal": .nominal
        case "fair": .fair
        case "serious": .serious
        case "critical": .critical
        default: nil
        }
    }
}

nonisolated extension MLComputeUnits {
    var harnessName: String {
        switch self {
        case .cpuOnly: "cpuOnly"
        case .cpuAndGPU: "cpuAndGPU"
        case .cpuAndNeuralEngine: "cpuAndNeuralEngine"
        case .all: "all"
        @unknown default: "unknown"
        }
    }
}

nonisolated extension ProcessInfo.ThermalState {
    var harnessName: String {
        switch self {
        case .nominal: "nominal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
        @unknown default: "unknown"
        }
    }
}
#endif
