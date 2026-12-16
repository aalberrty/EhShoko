import EhFeatures
import SwiftUI

extension View {
    /// Hands a reader's model to the harness, which walks that reader when the launch asked
    /// for it (`-HarnessReaderWalk`, `HarnessReaderWalk`); nothing in a build without the
    /// harness. The reader's views and its model know nothing of the walk.
    @ViewBuilder
    func harnessReaderWalk(_ model: ReaderModel) -> some View {
        #if DEBUG || HARNESS
        modifier(HarnessReaderWalkHook(model: model))
        #else
        self
        #endif
    }
}

#if DEBUG || HARNESS
private struct HarnessReaderWalkHook: ViewModifier {
    let model: ReaderModel

    /// The reader's own way out: what Close calls.
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content.onAppear {
            HarnessReaderWalk.shared.readerAppeared(model) { dismiss() }
        }
    }
}

private extension UIView {
    /// The reader engine's view of `page` under this view, if it has one.
    func readerPageView(of page: Int) -> ReaderPageView? {
        if let view = self as? ReaderPageView {
            return view.page == page ? view : nil
        }
        for subview in subviews {
            if let view = subview.readerPageView(of: page) {
                return view
            }
        }
        return nil
    }
}

/// What a launch asks of the reader walk.
///
/// | Argument | Default | Meaning |
/// |---|---|---|
/// | `-HarnessReaderWalk plain\|translated` | none | `plain` reads without Translate; `translated` presses Translate on the first page and waits for each page's translation. |
/// | `-HarnessReaderWalkLink <url>` | none | A link to a page of the gallery, opened once the gallery's sheet (`-HarnessLink`) has lain still: the reader opens at that page. Without it the walk takes the first reader that opens, whoever opens it. |
/// | `-HarnessReaderWalkSettle <s>` | 15 | How long the gallery's sheet lies still before the reader is opened: the footprint before the reader. |
/// | `-HarnessReaderWalkSkip <n>` | 0 | Pages jumped over once the linked page showed, before the walk begins (and before Translate is pressed): pages of the same link that an earlier walk did not read. |
/// | `-HarnessReaderWalkPages <n>` | 6 | How many pages on the walk goes, one by one. |
/// | `-HarnessReaderWalkWait <s>` | 45 | How long the app stays open after the reader closed, before it quits. |
nonisolated struct HarnessReaderWalkPlan: Sendable {
    var translates: Bool
    var link: URL?
    var settle: Double
    var skip: Int
    var pages: Int
    var wait: Double

    static let atLaunch: HarnessReaderWalkPlan? = {
        let defaults = UserDefaults.standard
        guard let kind = defaults.string(forKey: "HarnessReaderWalk"), ["plain", "translated"].contains(kind) else {
            return nil
        }
        func number(_ key: String, fallback: Double) -> Double {
            defaults.object(forKey: key) == nil ? fallback : max(defaults.double(forKey: key), 0)
        }
        return HarnessReaderWalkPlan(
            translates: kind == "translated",
            link: defaults.string(forKey: "HarnessReaderWalkLink").flatMap(URL.init(string:)),
            settle: number("HarnessReaderWalkSettle", fallback: 15),
            skip: Int(number("HarnessReaderWalkSkip", fallback: 0)),
            pages: Int(number("HarnessReaderWalkPages", fallback: 6)),
            wait: number("HarnessReaderWalkWait", fallback: 45)
        )
    }()
}

/// Reads a gallery in the real reader with nobody at the device, for the memory the reader
/// holds while it is open and gives back after it closed: the real `ReaderScreen`,
/// `ReaderModel` and translation service, with pages from the site. Two launches of the same
/// link, `-HarnessReaderWalk plain` and then `translated`, so that what translation adds is
/// read like for like.
///
/// A walk: the gallery's sheet lies still, the reader opens at the linked page, the first
/// page shows (and, translated, Translate is pressed and the page's translation waited for),
/// the walk goes some pages on with a second's rest on each, closes the reader as Close does,
/// waits, and quits. Every step is a mark in the footprint log (`HarnessFootprintLog`),
/// which runs with every walk; the marks hold page numbers and nothing of a page. The link
/// is in no mark. Before it quits the walk empties the image cache.
///
/// What differs from a person: a page is reached by a jump (the slider's, as an accessibility
/// adjustment makes it) and not by a swipe, and nothing is zoomed or compared.
///
/// It starts only on Wi-Fi: the pages come from the site.
final class HarnessReaderWalk {
    static let shared = HarnessReaderWalk()

    let plan = HarnessReaderWalkPlan.atLaunch
    private var hasBegun = false
    private var walk: Task<Void, Never>?
    private let log = HarnessFootprintLog.shared

    /// From the root's launch actions: starts the log, opens the gallery's link, lets its
    /// sheet lie still and opens the page's link. Quits when no reader comes of it.
    func open(gallery: URL?, with openLink: (URL) -> Void) async {
        guard let plan else { return }
        await log.start()
        let path = await TranslationHarnessNetwork.path()
        guard path.isWiFi else {
            await log.mark("walk: not on Wi-Fi (\(path.summary)); nothing is opened")
            exit(0)
        }
        if let gallery {
            openLink(gallery)
        }
        guard let link = plan.link else { return }
        try? await Task.sleep(for: .seconds(plan.settle))
        await log.mark("walk: opening the reader")
        openLink(link)
        try? await Task.sleep(for: .seconds(60))
        if !hasBegun {
            await log.mark("walk: no reader came in 60 s")
            exit(0)
        }
    }

    /// A reader is on screen. The first one of a launch that asked for a walk is walked.
    func readerAppeared(_ model: ReaderModel, close: @escaping () -> Void) {
        guard let plan, !hasBegun else { return }
        hasBegun = true
        // Not the reader's task: the walk outlives the reader it closes.
        walk = Task { await self.walk(model, plan: plan, close: close) }
    }

    private func walk(_ model: ReaderModel, plan: HarnessReaderWalkPlan, close: () -> Void) async {
        await log.start()
        await log.mark("walk: a reader is there, \(plan.translates ? "translated" : "plain"), \(plan.pages) pages on")
        _ = await until(30) { model.isReady }
        var page = model.currentPage
        if plan.skip > 0 {
            await show(page, in: model)
            page = min(page + plan.skip, model.pageCount)
            model.setSliderPage(page)
            await log.mark("walk: \(plan.skip) pages on before the walk")
        }
        await show(page, in: model)
        let translates = plan.translates ? await pressTranslate(in: model) : false
        if translates {
            await translate(page, in: model)
        }
        await rest()
        for _ in 0..<plan.pages where page < model.pageCount {
            page += 1
            model.setSliderPage(page)
            await show(page, in: model)
            if translates {
                await translate(page, in: model)
            }
            await rest()
        }
        await log.mark("walk: closing the reader")
        close()
        // The cover takes about a second to go; the log marks when it has.
        try? await Task.sleep(for: .seconds(plan.wait + 2))
        // Nothing of a page stays behind in the cache; after the wait, so that no reading
        // of what the closed reader left is of an emptied cache.
        await HarnessImageCache.empty()
        await log.mark("walk: done")
        exit(0)
    }

    /// What a reader's eyes take: a page rests before the next one is asked for.
    private func rest() async {
        try? await Task.sleep(for: .seconds(1))
    }

    /// Waits for `page` to be the current page with its image on screen.
    private func show(_ page: Int, in model: ReaderModel) async {
        let isShown = await until(40) { model.currentPage == page && Self.showsImage(of: page) }
        await log.mark(isShown ? "walk: page \(page) shown" : "walk: page \(page) has no image after 40 s")
    }

    /// Whether the engine's view of `page` shows its bitmap. The model knows a page's address
    /// and not whether it has arrived, so the walk looks into the app's windows, from
    /// outside, as the footprint log does.
    private static func showsImage(of page: Int) -> Bool {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.flatMap(\.windows).contains { window in
            guard let view = window.readerPageView(of: page) else { return false }
            return !view.imageView.isHidden && view.imageView.image != nil
        }
    }

    /// Presses Translate; `false` when it did not turn on (no models here, or a gallery that
    /// is not offered it), and the walk goes on without.
    private func pressTranslate(in model: ReaderModel) async -> Bool {
        model.toggleTranslation()
        await log.mark("walk: Translate pressed")
        if await until(5, { model.translation.isOn }) { return true }
        // After an update the press meets the models getting ready (the device check): the
        // sheet says so, and Translate turns on by itself when they are.
        if model.translation.isWaitingForModels, model.translationAvailability == .installing(nil) {
            await log.mark("walk: Translate waits for the models to get ready")
            let isOn = await until(240) { model.translation.isOn }
            model.destination = nil
            if isOn {
                await log.mark("walk: Translate on")
                return true
            }
        }
        await log.mark("walk: Translate did not turn on (\(model.translationAvailability)); going on without")
        // A press without models opens the download sheet.
        model.destination = nil
        return false
    }

    /// Waits for what the service says of `page`: translated, nothing to translate, or failed.
    private func translate(_ page: Int, in model: ReaderModel) async {
        let translation = model.translation
        let isSettled = await until(90) {
            translation.overlay(at: page) != nil || translation.status == .nothingToDraw
                || translation.status == .failed(page: page)
        }
        let outcome = if translation.overlay(at: page) != nil {
            "translated"
        } else if !isSettled {
            "not translated after 90 s"
        } else if translation.status == .nothingToDraw {
            "has nothing to translate"
        } else {
            "failed"
        }
        await log.mark("walk: page \(page) \(outcome)")
    }

    /// Looks ten times a second until `condition` holds; `false` when `seconds` passed first.
    private func until(_ seconds: Double, _ condition: () -> Bool) async -> Bool {
        let end = ContinuousClock.now + .seconds(seconds)
        while !condition() {
            guard ContinuousClock.now < end, (try? await Task.sleep(for: .milliseconds(100))) != nil else {
                return condition()
            }
        }
        return true
    }
}
#endif
