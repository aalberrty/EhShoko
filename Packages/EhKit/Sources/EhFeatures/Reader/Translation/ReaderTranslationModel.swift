import Dependencies
import EhCore
import EhDatabase
import EhModels
import Foundation
import Observation

/// Page translation in one reader.
///
/// - **Off until pressed.** A new reader is off. It creates no service and loads nothing;
///   after the first page is on screen it reads once how many pages of the gallery were
///   translated before (`pagesTranslatedBefore`, the button's mark).
/// - **A press** turns Translate on for this reader only: a session is opened, the pages
///   around the current one are asked for, and the service shows the stored ones at once
///   while the models load. Without models the press opens the download sheet and is
///   remembered by this reader: if the install ends while it is open, Translate turns on.
/// - **On** lasts until the reader closes or Translate is pressed again. Nothing about it is
///   stored. Turning it off stops the work and keeps the models. The engine is given no
///   overlay while it is off, so the pages translated earlier let their patches go; turning
///   it on again gives them back at once. Holding the original keeps them.
///
/// The only observable values are what the controls draw. The statuses and overlays of the
/// pages are not: the engine is told page by page (`ReaderEngineCommands.reloadTranslation`).
@Observable
public final class ReaderTranslationModel {
    /// Whether Translate is on in this reader.
    public private(set) var isOn = false
    /// What shows while Translate is on. A press of Translate shows `.translated`.
    public private(set) var displayMode = ReaderTranslationDisplayMode.translated
    /// Whether the original is shown while a finger holds it (Shelf's Translate button).
    public private(set) var isHoldingOriginal = false
    /// The status for the design's capsule, toast or line: the current page's, or the
    /// failure of another page on screen while the current page has nothing to say
    /// (`ReaderTranslationPageStatuses.summary`).
    public private(set) var status: ReaderTranslationStatus?
    /// The pages on screen whose translation failed while Translate is on (both pages of a
    /// spread, any page of the strip that shows), nearest first: what Try again asks for, and
    /// what VoiceOver is told of once per failure.
    public private(set) var failedPagesOnScreen: [Int] = []
    /// How many pages of the gallery have a stored translation for the current models, read
    /// once after the first page: the mark on the Translate button.
    public private(set) var pagesTranslatedBefore = 0
    /// Translate was pressed without models; it turns on when they are installed, as long as
    /// this reader is open.
    public private(set) var isWaitingForModels = false
    /// The status is "Getting translation ready…" and the models have loaded for 5 s
    /// (`ReaderTranslationLongWait`): the controls say the first time after an update is long.
    public private(set) var isGettingReadyLong = false
    /// Whether the model store has been looked at: after the first page, or at a press.
    private var hasLookedAtStore = false

    @ObservationIgnored weak var host: ReaderTranslationHost?
    @ObservationIgnored private let gid: String
    @ObservationIgnored private let pageCount: Int
    @ObservationIgnored private var session: PageTranslationSession?
    /// The window last sent to the session.
    @ObservationIgnored private var sentWindow = PageTranslationWindow.empty
    /// The statuses of the pages in `sentWindow`, and the reader's own failures.
    @ObservationIgnored private var pageStatuses = ReaderTranslationPageStatuses()
    /// Every page translated in this reader, also those that left the window: the engine asks
    /// for a page's overlay when it makes the page's view. Kept while Translate is off, when
    /// the engine is given none of them.
    @ObservationIgnored private var overlays: [Int: PageTranslationOverlay] = [:]
    /// The pages the engine shows, nearest first: two in a spread, several in the strip.
    /// Empty until the engine has said.
    @ObservationIgnored private var pagesOnScreen: [Int] = []
    /// Where the compare wipe's line is across the reader, from 0 to 1. Kept when the display
    /// changes, so the wipe comes back where it was left. Not observable: it follows a finger.
    @ObservationIgnored public private(set) var compareFraction = 0.5
    /// What the engine was last told to show.
    @ObservationIgnored private var sentDisplay = ReaderTranslationDisplay.original
    @ObservationIgnored private var isClosed = false
    @ObservationIgnored private var countTask: Task<Void, Never>?
    @ObservationIgnored private var pressTask: Task<Void, Never>?
    @ObservationIgnored private var installWatch: Task<Void, Never>?
    @ObservationIgnored private var eventsTask: Task<Void, Never>?
    @ObservationIgnored let longWait = ReaderTranslationLongWait()

    // Each is made on its first read: the store after the first page, the service at a press.
    @ObservationIgnored @Dependency(\.pageTranslation) private var pageTranslation
    @ObservationIgnored @Dependency(\.pageTranslationModelStore) private var store
    @ObservationIgnored @Dependency(\.database) private var database

    /// Cheap: it reads nothing and creates nothing.
    init(gid: String, pageCount: Int) {
        self.gid = gid
        self.pageCount = pageCount
    }

    // MARK: What the controls read

    /// The availability for a gallery that is not marked as another language. The store is
    /// first looked at once the first page is shown. A chip that is turned down, and a failed
    /// check kept from before, are known then without the folder, so Translate is dimmed from
    /// the first page on. Until the store has read its folder, installed models cannot be told
    /// from missing ones; the reader then says `.ready`, and a press reads the folder before it
    /// decides.
    func availability(isOtherLanguage: Bool) -> ReaderTranslationAvailability {
        if isOtherLanguage { return .unavailable }
        guard hasLookedAtStore else { return .ready }
        if let chip = store.turnedDownChip { return .notCapable(.chip(chip)) }
        guard store.isLoaded else { return store.keptRefusal.map(ReaderTranslationAvailability.notCapable) ?? .ready }
        return ReaderTranslationAvailability(store.requiredModelsState)
    }

    /// Whether a press may show the note at once: a kept result is held against the folder
    /// first, as its models may have been deleted since.
    var isRefusalSettled: Bool {
        store.turnedDownChip != nil || store.isLoaded
    }

    /// What the engine shows over its pages now.
    public var display: ReaderTranslationDisplay {
        guard isOn, !isHoldingOriginal else { return .original }
        return switch displayMode {
        case .original: .original
        case .translated: .translated
        case .compare: .compare(fraction: compareFraction)
        }
    }

    /// The overlay of a translated page, or `nil`; `nil` for every page while Translate is
    /// off. The engine asks when it makes a page's view and when it is told that the page's
    /// translation changed.
    public func overlay(at page: Int) -> PageTranslationOverlay? {
        isOn ? overlays[page] : nil
    }

    // MARK: What the controls do

    /// Translate: on when it is off (or the download sheet when there are no models), off
    /// when it is on.
    func press() {
        guard !isClosed else { return }
        if isOn {
            turnOff()
            return
        }
        guard pressTask == nil else { return }
        pressTask = Task { [weak self] in
            await self?.pressed()
            self?.pressTask = nil
        }
    }

    public func setDisplayMode(_ mode: ReaderTranslationDisplayMode) {
        guard displayMode != mode else { return }
        displayMode = mode
        sendDisplay()
    }

    /// Shows the original while `isHeld` (Shelf: holding Translate).
    public func holdOriginal(_ isHeld: Bool) {
        guard isHoldingOriginal != isHeld else { return }
        isHoldingOriginal = isHeld
        sendDisplay()
    }

    /// Where the compare wipe is, from 0 to 1. Not observable: it follows a finger.
    public func setCompareFraction(_ fraction: Double) {
        compareFraction = min(max(fraction, 0), 1)
        sendDisplay()
    }

    /// The nearest failed page on screen, or `nil`: Ledger's warning mark on its resting
    /// Translate button, whose sheet shows the status only when pulled up.
    public var failedPageOnScreen: Int? {
        failedPagesOnScreen.first
    }

    /// Try again: every failed page on screen is asked for again.
    func retryFailedPagesOnScreen() {
        guard isOn, !failedPagesOnScreen.isEmpty else { return }
        for page in failedPagesOnScreen {
            pageStatuses.askAgain(page)
            session?.retry(page)
        }
        refreshStatus()
    }

    /// The engine could not read a page's patch file. The first time, the service draws it
    /// again. When the drawing again cannot be shown either, the page is marked failed: it
    /// shows the original, and so does its status, until Retry.
    func overlayDidFail(page: Int) {
        guard overlays.removeValue(forKey: page) != nil else { return }
        host?.engine?.reloadTranslation(page)
        if pageStatuses.overlayDidFail(page: page) {
            session?.retry(page)
        } else {
            refreshStatus()
        }
    }

    // MARK: What the reader forwards

    /// The first page is on screen: the one read of the mark's count. Not for a gallery in
    /// another language, which shows no Translate control.
    func firstPageDidShow(isOtherLanguage: Bool) {
        guard countTask == nil, !hasLookedAtStore, !isClosed, !isOtherLanguage else { return }
        countTask = Task { [weak self] in await self?.readCount() }
    }

    func currentPageDidChange() {
        sendWindow()
        refreshStatus()
    }

    /// The engine shows other pages: the other page of a spread, or another part of the
    /// strip. Nothing is asked while Translate is off.
    func pagesOnScreenDidChange(_ pages: [Int]) {
        guard pages != pagesOnScreen else { return }
        pagesOnScreen = pages
        defer { refreshStatus() }
        // Pages without the current page are those of a turn, and the engine names the new
        // current page next: the window is sent then, once, not twice.
        guard let host, pages.contains(host.currentPage) else { return }
        sendWindow()
    }

    /// A page's image address became known or changed.
    func pageDidResolve(_ page: Int) {
        guard isOn, window(at: host?.currentPage ?? 0).pages.contains(page) else { return }
        sendWindow()
    }

    /// The closing page became current or stopped being current. `currentPage` stays the last
    /// page meanwhile, so the window does not change: nothing more is asked for there.
    func atEndDidChange() {
        refreshStatus()
    }

    /// The reader closed: everything stops, and a press that waits for models is forgotten.
    func close() {
        guard !isClosed else { return }
        isClosed = true
        for task in [countTask, pressTask, installWatch, eventsTask] { task?.cancel() }
        longWait.stop()
        isGettingReadyLong = false
        isWaitingForModels = false
        session?.close()
        session = nil
    }

    // MARK: Turning on and off

    private func pressed() async {
        hasLookedAtStore = true
        let store = store
        if !store.isLoaded { await store.refresh() }
        guard !isClosed else { return }
        // Models chosen since the folder was read may be due a check.
        store.checkDeviceIfDue()
        let state = store.requiredModelsState
        if state == .ready {
            turnOn()
        } else if case .notCapable(let refusal) = state {
            host?.translationNotCapable(refusal)
        } else {
            isWaitingForModels = true
            watchInstall()
            host?.translationNeedsModels()
        }
    }

    /// Turns Translate on once the models are installed, if this reader is still open then.
    private func watchInstall() {
        guard installWatch == nil else { return }
        let store = store
        installWatch = Task { [weak self] in
            await forEachObservedValue(of: { store.requiredModelsState == .ready }) { isReady in
                guard isReady, let self, self.isWaitingForModels, !self.isClosed else { return }
                self.isWaitingForModels = false
                self.installWatch?.cancel()
                self.installWatch = nil
                self.turnOn()
            }
        }
    }

    private func turnOn() {
        guard !isClosed, !isOn else { return }
        isOn = true
        displayMode = .translated
        if session == nil { openSession() }
        sendWindow()
        sendDisplay()
        // The pages translated before Translate was last turned off show again at once.
        reloadOverlays()
        refreshStatus()
    }

    private func turnOff() {
        isOn = false
        isHoldingOriginal = false
        sentWindow = .empty
        pageStatuses.clear()
        session?.setWindow(.empty)
        sendDisplay()
        // The engine cannot tell off from the original chosen: it is given no overlay, so the
        // page views let their patches go.
        reloadOverlays()
        refreshStatus()
    }

    /// Asks the engine again for every page translated in this reader. A page without a view
    /// costs nothing.
    private func reloadOverlays() {
        guard let engine = host?.engine else { return }
        for page in overlays.keys.sorted() { engine.reloadTranslation(page) }
    }

    private func openSession() {
        let session = pageTranslation.openSession(gid)
        self.session = session
        // Only the events: a task that held the session would keep it open after the reader
        // was let go.
        let events = session.events
        eventsTask = Task { [weak self] in
            for await event in events {
                self?.handle(event)
            }
        }
    }

    // MARK: The service

    private func sendWindow() {
        guard isOn, let session, let host else { return }
        let window = window(at: host.currentPage).request(imageURL: host.translationImageURL(of:))
        guard window != sentWindow else { return }
        sentWindow = window
        let wanted = Set(window.pages.map(\.index))
        pageStatuses.keep(only: wanted)
        // A page that is no longer wanted is not finished: its patches are not kept in memory,
        // and its view, if it still has one, lets them go.
        let unfinished = overlays.filter { !wanted.contains($0.key) && $0.value.drawn != nil }.keys
        overlays = overlays.filter { !unfinished.contains($0.key) }
        for page in unfinished { host.engine?.reloadTranslation(page) }
        session.setWindow(window)
    }

    private func window(at page: Int) -> ReaderTranslationWindow {
        ReaderTranslationWindow(currentPage: page, pageCount: pageCount, shown: pagesOnScreen)
    }

    private func handle(_ event: PageTranslationEvent) {
        guard !isClosed else { return }
        let page = event.pageIndex
        let isWanted = sentWindow.pages.contains { $0.index == page }
        switch event.status {
        case .translated(let overlay):
            show(overlay, on: page)
        case .nothingToDraw, .skipped, .failed:
            if overlays.removeValue(forKey: page) != nil {
                host?.engine?.reloadTranslation(page)
            }
        case .loadingModels, .translating:
            // The balloons of a page whose notes are still being painted over, unless the page
            // has left the window, which gave its unfinished patches up.
            if let drawn = event.drawn, isWanted { show(drawn, on: page) }
        }
        // A late event of a page that left the window, or of a reader that turned it off.
        guard isOn, isWanted else { return }
        pageStatuses.record(event.status, of: page)
        if page == host?.currentPage || pagesOnScreen.contains(page) {
            refreshStatus()
        } else {
            refreshLongWait()
        }
    }

    private func show(_ overlay: PageTranslationOverlay, on page: Int) {
        guard overlays[page] != overlay else { return }
        overlays[page] = overlay
        // While off the engine is given nothing; turning on gives it every overlay.
        if isOn { host?.engine?.reloadTranslation(page) }
    }

    private func refreshStatus() {
        var new: ReaderTranslationStatus?
        var failed: [Int] = []
        if isOn, let host, !host.isAtEnd {
            (new, failed) = pageStatuses.summary(current: host.currentPage, onScreen: pagesOnScreen)
        }
        if status != new { status = new }
        if failedPagesOnScreen != failed { failedPagesOnScreen = failed }
        refreshLongWait()
    }

    /// The models load while a page in the window waits for them, whichever page the status
    /// speaks for, so a page turn does not count the 5 s again.
    private func refreshLongWait() {
        longWait.update(isLoading: isOn && pageStatuses.isLoadingModels) { [weak self] in
            self?.refreshLongWait()
        }
        let isLong = longWait.hasLasted && status == .gettingReady
        if isGettingReadyLong != isLong { isGettingReadyLong = isLong }
    }

    private func sendDisplay() {
        let display = display
        guard display != sentDisplay else { return }
        sentDisplay = display
        host?.engine?.setTranslationDisplay(display)
    }

    private func readCount() async {
        // The store is made here, not before. It reads no folder (which models the choices
        // resolve to needs none), only a kept check result.
        await withDependencies(from: self) { await Self.makeStore() }
        hasLookedAtStore = true
        await store.readKeptDeviceCheck()
        guard let key = store.resolvedModelSet?.key else { return }
        let count = (try? await database.pageTranslationCount(gid: gid, modelSetKey: key)) ?? 0
        guard !isClosed, count != pagesTranslatedBefore else { return }
        pagesTranslatedBefore = count
    }

    /// Makes the store off the main actor: opening its download session takes 16 to 27 ms on
    /// the phone, and the first page may already be moving under a finger.
    @concurrent
    nonisolated private static func makeStore() async {
        @Dependency(\.pageTranslationModelStore) var store
        _ = store
    }
}
