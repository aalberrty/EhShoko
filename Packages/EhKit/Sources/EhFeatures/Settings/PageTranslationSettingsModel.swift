import Dependencies
import EhCore
import EhModels
import Foundation
import Observation

/// Settings › Translation and the screens pushed from it: where the models of the current
/// choices stand, the four choices with what was measured for each, storage, the private
/// model source and the credits.
///
/// The model store owns downloads, files and the token; the settings own the four choices
/// and the address. This model decides what a tap means and turns both into values the
/// views lay out. Opening a screen reads nothing from disk on the main actor: `load()` asks
/// the store to look at its folder, which it does elsewhere, and the figures are a static
/// table.
///
/// Choosing a model that is installed applies at once. Choosing one that is not starts its
/// download while the current models keep working, and applies when its install finishes
/// (`pending`). When nothing works yet, there is nothing to keep working: the choice
/// applies at once and becomes part of the set the top card downloads. A pending choice is
/// kept in the settings too, so one whose install ends after the app was closed still applies
/// when the screen next loads (`restorePendingChoices()`).
@Observable
public final class PageTranslationSettingsModel {
    /// What the top card's button does.
    public enum TopAction: Hashable, Sendable {
        case download(bytes: Int64)
        case pause
        case resume
        case retry
    }

    /// A choice of each kind that waits for its install; the current one is used until then.
    /// Every change is written to the settings, so it is cleared there wherever it is here.
    public internal(set) var pending: [ModelRole: PageTranslationChoice] = [:] {
        didSet { persistPending(changedFrom: oldValue) }
    }

    @ObservationIgnored @Dependency(\.pageTranslationModelStore) var store
    @ObservationIgnored @Dependency(\.settings) var settings
    @ObservationIgnored @Dependency(\.appLogger) var logger
    // The page cache's two shared objects, read only when the translated pages are measured
    // or cleared; the first read makes them.
    @ObservationIgnored @Dependency(\.pageTranslationPatchStore) var patchStore
    @ObservationIgnored @Dependency(\.pageTranslationResultWriter) var resultWriter

    /// The private store's address as it is typed. `commitAddress()` writes it to the settings.
    public var addressDraft = ""
    /// The bytes the translated pages' patch files take, once measured. Their text rows are
    /// small and not counted.
    public internal(set) var translatedPagesBytes: Int64?
    public internal(set) var isClearingTranslatedPages = false
    /// A licence's full text, from the file beside its model, shown in a sheet.
    public var licence: LicenceText?
    /// A model that is built on this device, asked about before anything is downloaded.
    public var builtOffer: BuiltModelOffer?
    /// The notices of llama.cpp and the fonts, read when Models and licences first opens.
    public internal(set) var notices: [PageTranslationNotice] = []

    /// Keeps the model while a pending choice waits for its install (`watchPending()`).
    @ObservationIgnored private var pendingWatch: Task<Void, Never>?

    public init() {
        addressDraft = settings.pageTranslationSourceAddress
    }

    /// Looks at the store's folder (off the main actor, in the store), picks up a choice
    /// whose download was under way, and measures the translated pages. Called from the
    /// Translation screen's `task`.
    public func load() async {
        await store.refresh()
        restorePendingChoices()
        adoptDownloadsUnderWay()
        await measureTranslatedPages()
    }

    // MARK: The top card

    /// Where the models of the current choices stand together.
    public var setState: ModelSetState { store.requiredModelsState }

    /// Whether there is a network; a download waits for one by itself.
    public var isConnected: Bool { store.isConnected }

    /// What was measured for the current detector and reader together, as the switch for
    /// sound effects has them read.
    public var pair: MeasuredFigure {
        PageTranslationMeasurements.linesReadExactly(
            detector: detector, reader: reader, withSoundEffects: translatesSoundEffects && soundEffectsCanBeTranslated
        )
    }

    public var topAction: TopAction? {
        switch setState {
        case .missing(let bytes): .download(bytes: bytes)
        case .downloading, .waitingForConnection: .pause
        case .paused: .resume
        case .failed: .retry
        case .unavailable, .preparing, .checking, .notCapable, .ready: nil
        }
    }

    /// Whether the top card offers "Check again": the check found this device unable to
    /// translate pages. A chip that is turned down is not checked.
    public var canCheckAgain: Bool {
        if case .notCapable(.check) = setState { return true }
        return false
    }

    /// Runs the device check again with the installed models.
    public func checkAgain() {
        store.checkDeviceAgain()
    }

    public func performTopAction() {
        switch topAction {
        case .download, .retry: store.downloadRequiredModels()
        case .pause: store.pause()
        case .resume: store.resume()
        case nil: break
        }
    }

    // MARK: Drawn sound effects

    /// The switch "Translate drawn sound effects". On, every box the detector finds is read,
    /// translated, erased and lettered; pages translated before under the other rule are
    /// translated again when they are next read with Translate on.
    public var translatesSoundEffects: Bool {
        get { settings.pageTranslationTranslatesSoundEffects }
        set { settings.pageTranslationTranslatesSoundEffects = newValue }
    }

    /// Whether the switch changes anything: the detector pages are translated with tells
    /// sound effects from other text. ogkalu v4-s does not, and the row is disabled with it.
    public var soundEffectsCanBeTranslated: Bool { detector.labelsSoundEffects }

    // MARK: The current choices

    /// The detector pages are translated with: the chosen one, or the best one this user
    /// can have when the chosen one cannot be had.
    public var detector: TextDetectorChoice { store.resolvedDetector ?? settings.pageTranslationDetector }
    public var reader: TextReaderChoice { store.resolvedReader ?? settings.pageTranslationReader }
    public var translator: TranslatorChoice { store.resolvedTranslator ?? settings.pageTranslationTranslator }
    public var repaint: RepaintChoice { store.resolvedRepaint }

    /// The translator that keeps Repaint artwork off: it was measured not to fit in this
    /// device's memory beside the repaint model. `nil` with every other translator. While it
    /// is set, `repaint` is off, no repaint model can be chosen, and the setting keeps the
    /// one that was chosen for another translator.
    public var translatorKeepingRepaintOff: TranslatorChoice? { store.translatorWithoutRepaint }

    /// The choice of a kind pages are translated with now.
    public func current(_ role: ModelRole) -> PageTranslationChoice {
        switch role {
        case .detector: .detector(detector)
        case .reader: .reader(reader)
        case .translator: .translator(translator)
        case .repaint: .repaint(repaint)
        }
    }

    /// The cards of a selection screen: every choice of the kind that the catalog lists, and
    /// repaint off, which needs nothing.
    public func cards(for role: ModelRole) -> [PageTranslationChoiceCard] {
        let current = current(role)
        let defaultChoice = resolvedDefault(role)
        return PageTranslationChoice.all(for: role).filter(isListed).map { choice in
            PageTranslationChoiceCard(
                choice: choice,
                isSelected: choice == current,
                isDefault: choice == defaultChoice,
                isPending: pending[role] == choice,
                availability: availability(of: choice),
                isPrivateOnly: choice.artifact.flatMap { store.catalog.artifact($0)?.sharing } == .privateOnly,
                isBuiltOnDevice: choice.artifact.map(isBuiltOnDevice) ?? false,
                figureGroups: MeasuredFigureGroup.grouping(choice.figures)
            )
        }
    }

    /// Whether this user can choose it: it needs no model, or its model is installed,
    /// offered by one of the user's sources, or built on this device.
    public func canChoose(_ choice: PageTranslationChoice) -> Bool {
        guard heldOff(choice) == nil else { return false }
        // A device whose chip is turned down downloads nothing: only what is installed.
        if store.turnedDownChip != nil {
            return choice.artifact.map { store.state(of: $0) == .installed } ?? true
        }
        return choice.artifact.map { store.isAvailable($0) || store.isBuiltOnDevice($0) } ?? true
    }

    /// The translator that keeps this choice off: for a repaint model, while the translator
    /// leaves no room for one.
    private func heldOff(_ choice: PageTranslationChoice) -> TranslatorChoice? {
        guard case .repaint(let repaint) = choice, repaint != .off else { return nil }
        return translatorKeepingRepaintOff
    }

    private func isListed(_ choice: PageTranslationChoice) -> Bool {
        choice.artifact.map { store.catalog.artifact($0) != nil } ?? true
    }

    /// "Default" is the best model this user's sources offer (`README.md` section 15.4):
    /// the settings' default when it can be had, else the first of its kind that can. A
    /// model this user would build on the device is a choice and never the default, also
    /// once it is installed.
    private func resolvedDefault(_ role: ModelRole) -> PageTranslationChoice {
        let preferred = PageTranslationChoice.preferredDefault(for: role)
        if canBeDefault(preferred) { return preferred }
        let all = PageTranslationChoice.all(for: role).filter(isListed)
        return all.first { $0.artifact != nil && canBeDefault($0) } ?? all.first { $0.artifact == nil } ?? preferred
    }

    private func canBeDefault(_ choice: PageTranslationChoice) -> Bool {
        canChoose(choice) && choice.artifact.map(store.isBuiltOnDevice) != true
    }

    private func availability(of choice: PageTranslationChoice) -> PageTranslationChoiceCard.Availability {
        guard let id = choice.artifact else { return .noDownload }
        if let translator = heldOff(choice) { return .offForTranslator(translator) }
        let offered = store.isAvailable(id) || store.isBuiltOnDevice(id)
        switch store.state(of: id) {
        case .installed: return .installed
        case .waiting:
            let total = store.downloadSize(of: id)
            let left = store.bytesToDownload(for: [id])
            return .downloading(ModelTransferProgress(completedBytes: total - left, totalBytes: total))
        case .downloading(let progress): return .downloading(progress)
        case .paused(let progress): return .paused(progress)
        case .installing, .preparing: return .preparing
        case .failed(let failure): return offered ? .failed(failure) : .notOffered
        case .missing: return offered ? .needs(bytes: store.bytesToDownload(for: [id])) : .notOffered
        }
    }

    // MARK: Choosing

    /// Chooses a model of one kind. A choice that cannot be had does nothing; one that is
    /// built on this device is asked about first (`builtOffer`).
    public func choose(_ choice: PageTranslationChoice) async {
        guard canChoose(choice) else { return }
        if let offer = offer(forBuilding: choice) {
            builtOffer = offer
            return
        }
        await take(choice)
    }

    func take(_ choice: PageTranslationChoice) async {
        let role = choice.role
        // Off is not a choice while a translator keeps it off: taking it as one would
        // replace the repaint model the setting keeps for another translator.
        if role == .repaint, translatorKeepingRepaintOff != nil { return }
        let replaced = current(role)
        let wasDownloading = isSetDownloading
        // One download for each kind: a choice that was waiting is given up.
        if let superseded = pending.removeValue(forKey: role), superseded != choice {
            await cancelDownload(of: superseded)
        }
        if choice == replaced || choice.artifact.map({ store.state(of: $0) == .installed }) ?? true {
            apply(choice)
        } else if let id = choice.artifact, setWorks || store.isBuiltOnDevice(id) {
            // A model built on this device always waits for its install, also when nothing
            // works yet: until it is installed the set is the one without it.
            pending[role] = choice
            store.download([id])
            watchPending()
        } else if let id = choice.artifact {
            apply(choice)
            await cancelDownload(of: replaced)
            // The set was being downloaded: the new model joins it.
            if wasDownloading { store.download([id]) }
        }
        stopWatchingIfSettled()
    }

    /// Whether the current models are installed, so that they keep working while another
    /// one downloads.
    private var setWorks: Bool {
        switch store.requiredModelsState {
        case .ready, .preparing, .checking: true
        default: false
        }
    }

    private var isSetDownloading: Bool {
        switch store.requiredModelsState {
        case .downloading, .waitingForConnection: true
        default: false
        }
    }

    func apply(_ choice: PageTranslationChoice) {
        switch choice {
        case .detector(let detector): settings.pageTranslationDetector = detector
        case .reader(let reader): settings.pageTranslationReader = reader
        case .translator(let translator): settings.pageTranslationTranslator = translator
        case .repaint(let repaint): settings.pageTranslationRepaint = repaint
        }
        // A set whose models are all installed may be due its check.
        store.checkDeviceIfDue()
    }

    /// Stops the download of a choice nobody waits for any more and removes what it left.
    /// An installed model, or one the current choices need, is left alone.
    private func cancelDownload(of choice: PageTranslationChoice) async {
        guard let id = choice.artifact, isDownloading(id), !store.requiredArtifacts.contains(id) else { return }
        await store.delete([id])
    }

    private func isDownloading(_ id: ModelArtifactID) -> Bool {
        switch store.state(of: id) {
        case .waiting, .downloading, .paused: true
        default: false
        }
    }

    // MARK: Waiting for an install

    /// A download of a model that is not the current one of its kind was under way when the
    /// screen opened: it was chosen before, on a screen that has since closed. It is taken
    /// as that choice again, so it still applies when its install finishes.
    private func adoptDownloadsUnderWay() {
        for role in ModelRole.allCases where pending[role] == nil {
            let current = current(role)
            let underWay = PageTranslationChoice.all(for: role).first { choice in
                choice != current && choice.artifact.map(isDownloading) == true
            }
            if let underWay { pending[role] = underWay }
        }
        watchPending()
    }

    /// Watches the pending choices' models until each is installed (and applied) or its
    /// download ends without an install.
    ///
    /// The watch holds the model, on purpose: a choice still applies when its install
    /// finishes after the screen was closed. It ends, and lets the model go, once nothing is
    /// pending.
    func watchPending() {
        guard pendingWatch == nil, !pending.isEmpty else { return }
        pendingWatch = Task {
            await forEachObservedValue(of: { self.pendingStates }) { states in
                self.settle(states)
            }
        }
    }

    private var pendingStates: [ModelRole: ModelArtifactState] {
        pending.compactMapValues { choice in choice.artifact.map(store.state(of:)) }
    }

    private func settle(_ states: [ModelRole: ModelArtifactState]) {
        for (role, state) in states {
            guard let choice = pending[role] else { continue }
            switch state {
            case .installed:
                pending[role] = nil
                apply(choice)
            case .missing, .failed:
                // The download ended without an install; choosing it again tries again.
                pending[role] = nil
            case .waiting, .downloading, .paused, .installing, .preparing:
                break
            }
        }
        stopWatchingIfSettled()
    }

    private func stopWatchingIfSettled() {
        guard pending.isEmpty, let watch = pendingWatch else { return }
        watch.cancel()
        pendingWatch = nil
    }
}
