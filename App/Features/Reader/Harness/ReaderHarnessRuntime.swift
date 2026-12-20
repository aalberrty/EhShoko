#if DEBUG || HARNESS
import EhCore
import EhFeatures
import Foundation
import Observation
import QuartzCore
import UIKit

/// Owns the active reader in the harness and drives scripted checks and poses sequentially.
@Observable
final class ReaderHarnessSession {
    private(set) var model: ReaderHarnessModel?
    private(set) var readerID = 0
    var status: String?

    @ObservationIgnored var viewSize = CGSize.zero
    @ObservationIgnored let options = ReaderHarnessOptions.atLaunch
    @ObservationIgnored private var hasStarted = false

    init() {
        if options.check == nil, options.pose == nil {
            model = ReaderHarnessModel(setup: ReaderHarnessSetup().with { $0.look = options.look })
        }
    }

    func start() async {
        guard !hasStarted else { return }
        hasStarted = true
        AppDelegate.setOrientationLock(.unlocked)
        ReaderHarnessTranslation.removeAll()
        if let check = options.check {
            await run(check)
        } else if let setup = options.poseSetup() {
            await pose(setup)
        } else if let pose = options.pose, pose.hasPrefix("translated") {
            await poseTranslated(pose)
        }
    }

    func closeReader() async {
        model?.stop()
        model = nil
        readerID += 1
        ImagePipeline.cache.clearMemoryCache()
        try? await Task.sleep(for: .milliseconds(500))
    }

    func stop() {
        model?.stop()
        if UIDevice.current.userInterfaceIdiom != .pad {
            AppDelegate.setOrientationLock(.portrait)
        }
    }

    func open(_ setup: ReaderHarnessSetup, translation: ReaderHarnessTranslation? = nil) async -> ReaderHarnessRun {
        model?.stop()
        model = nil
        await turn(toLandscape: setup.isLandscape)
        ImagePipeline.cache.clearMemoryCache()
        try? await Task.sleep(for: .milliseconds(300))
        let created = ReaderHarnessModel(
            setup: setup.with { $0.look = $0.look ?? options.look }, translation: translation
        )
        let run = ReaderHarnessRun(model: created)
        model = created
        readerID += 1
        await run.waitForEngine()
        return run
    }

    var isLandscape: Bool { viewSize.width > viewSize.height }

    func turn(toLandscape landscape: Bool) async {
        guard isLandscape != landscape else { return }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let orientations: UIInterfaceOrientationMask = landscape ? .landscapeRight : .portrait
        for scene in scenes {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: orientations)) { error in
                ReaderHarnessFiles.log("! turning the screen failed: \(error.localizedDescription)")
            }
        }
        for _ in 0..<100 where isLandscape != landscape {
            try? await Task.sleep(for: .milliseconds(50))
        }
        try? await Task.sleep(for: .milliseconds(700))
    }

    private func pose(_ setup: ReaderHarnessSetup) async {
        let run = await open(setup)
        if options.posesPageStatus {
            // Stay where opened so slow-downloading and failed page cards remain visible.
            try? await Task.sleep(for: .seconds(2))
            ReaderHarnessFiles.log("\(setup.name): \(run.state), \(run.model.failedPageCount) pages failed")
            return
        }
        await run.settle()
        await run.jump(to: setup.pageCount)
        if !setup.isLandscape {
            await run.step(1, animated: false)
        }
        ReaderHarnessFiles.log("\(setup.name): \(run.state)")
    }
}

/// Scripted driver and state inspector around one `ReaderHarnessModel`.
final class ReaderHarnessRun {
    let model: ReaderHarnessModel
    let recorder = ReaderHarnessRecorder()
    private(set) var notes: [String] = []
    private let meter = ReaderHarnessFrameMeter()

    init(model: ReaderHarnessModel) {
        self.model = model
        // Attach before the engine exists so its first data-source call is recorded.
        model.recorder = recorder
    }

    var engine: ReaderEngineViewController? { model.proxy.inspectedEngine }

    func waitForEngine() async {
        for _ in 0..<200 where engine?.snapshot == nil {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    /// Standard route shared between slot-off and slot-on runs (`ReaderHarnessComparison`).
    func runRoute(animated: Bool, opensOnLastPage: Bool = false) async {
        await settle()
        mark("open")
        if !opensOnLastPage {
            await runTurns(animated: animated)
        }
        mark("last")
        let reached = await step(1, animated: animated)
        mark("end reached=\(reached)")
        let further = await step(1, animated: animated)
        mark("past end moved=\(further)")
        await step(-1, animated: animated)
        mark("back")
        await step(-1, animated: animated)
        await step(1, animated: animated)
        await step(1, animated: animated)
        mark("end again")
        await jump(to: 1)
        mark("done")
    }

    private func runTurns(animated: Bool) async {
        let count = model.galleryPageCount
        for _ in 0..<min(6, count - 1) {
            await step(1, animated: animated)
        }
        if count >= 7 {
            model.readerDidRequestRetry(page: 7)
            await settle()
            recorder.add("M retry")
        }
        if count >= 40 {
            await jump(to: 30)
            await step(1, animated: animated)
            await step(1, animated: animated)
            await step(-1, animated: animated)
            await jump(to: count - 3)
        }
        for _ in 0..<6 where model.currentPage < count {
            guard await step(1, animated: animated) else { break }
        }
    }

    func mark(_ label: String) {
        recorder.add("M \(label)")
        let megabytes = MemoryFootprint.current()?.megabytes ?? 0
        notes.append(String(
            format: "  mark %@: page=%d end=%@ footprint=%.1f MB",
            label, model.currentPage, "\(model.isAtEnd)", megabytes
        ))
    }

    @discardableResult
    func step(_ offset: Int, animated: Bool) async -> Bool {
        let before = engine?.snapshot
        meter.start()
        let moved = engine?.step(by: offset, animated: animated) ?? false
        await settle()
        let frames = meter.stop()
        let name = offset > 0 ? "advance" : "back"
        recorder.add("M \(name) moved=\(moved)")
        let made = before?.isTrailerMade == false && engine?.snapshot?.isTrailerMade == true
        notes.append(
            "  step \(name) from page \(before?.currentPage ?? 0): \(frames.text)"
                + (made ? "  <- the closing page was made in this step" : "")
        )
        return moved
    }

    func jump(to page: Int) async {
        model.proxy.scrollToPage(page)
        await settle()
        recorder.add("M jump \(page)")
    }

    /// Waits for loaded pages to settle and scroll offset + call log to remain quiet for 9 on-time polls.
    func settle(limit: Double = 90) async {
        let started = CACurrentMediaTime()
        var lastOffset = engine?.snapshot?.contentOffset
        var lastCount = recorder.lines.count
        var lastPoll = started
        var quietPolls = 0
        try? await Task.sleep(for: .milliseconds(250))
        while CACurrentMediaTime() - started < limit {
            let now = CACurrentMediaTime()
            let snapshot = engine?.snapshot
            let count = recorder.lines.count
            let settled = snapshot?.loadedPages?.allSatisfy(model.isSettled) ?? true
            if snapshot?.contentOffset == lastOffset, count == lastCount, now - lastPoll < 0.25, settled {
                quietPolls += 1
            } else {
                quietPolls = 0
            }
            lastOffset = snapshot?.contentOffset
            lastCount = count
            lastPoll = now
            if quietPolls >= 9 { return }
            try? await Task.sleep(for: .milliseconds(80))
        }
        notes.append("  ! no rest after \(Int(limit)) s")
    }

    var state: String {
        guard let snapshot = engine?.snapshot else { return "no engine" }
        let visible = slotOnScreen
        return String(
            format: "page=%d end=%@ made=%@ slot on screen=%.0f×%.0f view=%.0f×%.0f %@ offset=(%.0f,%.0f) zoom=%@",
            snapshot.currentPage, "\(snapshot.isTrailerCurrent)", "\(snapshot.isTrailerMade)",
            visible.width, visible.height, snapshot.viewSize.width, snapshot.viewSize.height,
            snapshot.isPaged ? "paged" : "strip", snapshot.contentOffset.x, snapshot.contentOffset.y,
            snapshot.zoomScales.map { String(format: "%.2f", $0) }.joined(separator: ",")
        )
    }

    var slotOnScreen: CGSize {
        guard let snapshot = engine?.snapshot, let frame = snapshot.trailerFrame else { return .zero }
        let visible = frame.intersection(CGRect(origin: .zero, size: snapshot.viewSize))
        return visible.isNull ? .zero : visible.size
    }

    var pageViews: [ReaderPageView] {
        var views: [ReaderPageView] = []
        engine?.content?.forEachPageView { views.append($0) }
        return views.sorted { $0.page < $1.page }
    }

    func pageView(_ page: Int) -> ReaderPageView? {
        engine?.content?.pageView(forPage: page)
    }

    var translationState: String {
        pageViews.map { view in
            let patches = view.translation.view?.layer.sublayers?.count ?? 0
            return "\(view.page):\(view.showsImage ? "image" : "no image"),\(patches) patches,"
                + (view.showsTranslation ? "shown" : "hidden")
        }.joined(separator: " ")
    }

    @discardableResult
    func waitForTranslations(limit: Double = 10) async -> Bool {
        let started = CACurrentMediaTime()
        while CACurrentMediaTime() - started < limit {
            let waiting = pageViews.filter {
                $0.showsImage && model.translation?.overlay(at: $0.page) != nil && !$0.showsTranslation
            }
            if waiting.isEmpty, pageViews.contains(where: \.showsTranslation) { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return false
    }

    func zoom(onPage page: Int, at fraction: CGPoint) async {
        guard let content = engine?.content, let pageView = pageView(page) else { return }
        let image = pageView.imageRect
        let point = CGPoint(x: image.minX + image.width * fraction.x, y: image.minY + image.height * fraction.y)
        content.toggleZoom(at: pageView.convert(point, to: content))
        try? await Task.sleep(for: .milliseconds(700))
        await settle()
        await waitForTranslations()
    }
}

/// Compares call transcripts of a reading mode with the closing slot off vs on.
struct ReaderHarnessComparison {
    enum Verdict: String {
        case identical = "every call identical up to the last page"
        case same = "same up to the last page (only the prefetcher's pageState passes differ)"
        case sameAtRest = "same at every step's rest up to the last page (the animated strip passed other tile states)"
        case sameButLastPageSize = "same up to the last page but for the last page's size (the slot is beside it)"
        case different = "DIFFERENT"
    }

    private(set) var report: [String] = []
    private(set) var verdict = Verdict.different
    private var matchesOnlyAtRest = false

    private static let pageEvents = ["E needs", "E release", "E page", "E retry"]
    private static let trace = ["T prefetch", "T configure"]
    private static let trailerCalls = ["D hasTrailer", "D makeTrailer", "E trailer"]

    init(off: [String], on: [String], lastPage: Int) {
        let (offHead, offTail) = Self.split(off)
        let (onHead, onTail) = Self.split(on)
        report.append(
            "off: \(off.count) lines, \(offHead.count) before 'last'   "
                + "on: \(on.count) lines, \(onHead.count) before 'last'"
        )
        report.append("Before the last page is reached (off / on):")
        let isSame = compareHeads(offHead, onHead, isReported: true)
        let isExact = Self.withoutTrailerCalls(offHead) == Self.withoutTrailerCalls(onHead)
        report.append("  \(isExact ? "SAME" : "DIFF")  every call in order, the slot's own calls set aside")
        let offPasses = Self.only(offHead, ["D pageState"]).count - Self.only(offHead, ["T content"]).count
        let onPasses = Self.only(onHead, ["D pageState"]).count - Self.only(onHead, ["T content"]).count
        report.append(
            "  pageState asked by the prefetcher's passes (varies with download timing): \(offPasses) / \(onPasses)"
        )
        let made = onHead.firstIndex(of: "D makeTrailer")
        let marks = made.map { Self.only(Array(onHead[..<$0]), ["M "]) } ?? []
        report.append(
            "  before the last page, with the slot: closing page "
                + (made == nil ? "not asked for" : "asked for after mark '\(marks.last ?? "none")'")
                + ", visibility calls \(Self.only(onHead, ["E trailer"]).count)"
        )
        compareTails(offTail, onTail)
        if isSame {
            verdict = isExact ? .identical : matchesOnlyAtRest ? .sameAtRest : .same
        } else {
            let size = ["T configure \(lastPage) ", "E loaded \(lastPage) "]
            let offRest = offHead.filter { !Self.has($0, size) }
            let onRest = onHead.filter { !Self.has($0, size) }
            if compareHeads(offRest, onRest, isReported: false) {
                verdict = .sameButLastPageSize
                report.append("  page \(lastPage) off: " + Self.only(offHead, size).joined(separator: " | "))
                report.append("  page \(lastPage) on:  " + Self.only(onHead, size).joined(separator: " | "))
            }
        }
        report.append("RESULT: \(verdict.rawValue)")
    }

    private mutating func compareHeads(_ off: [String], _ on: [String], isReported: Bool) -> Bool {
        var isSame = true
        func check(_ name: String, _ first: [String], _ second: [String]) {
            let matches = first == second
            isSame = isSame && matches
            guard isReported else { return }
            let detail = matches ? "" : "  <-- " + Self.firstDifference(first, second)
            report.append("  \(matches ? "SAME" : "DIFF")  \(name): \(first.count) / \(second.count)\(detail)")
        }
        check(
            "page events in order (needs, release, current page, retry)",
            Self.only(off, Self.pageEvents), Self.only(on, Self.pageEvents)
        )
        check("images failed, sorted", Self.only(off, ["E failed"]).sorted(), Self.only(on, ["E failed"]).sorted())
        let offTrace = Self.only(off, Self.trace)
        let onTrace = Self.only(on, Self.trace)
        if offTrace == onTrace {
            check("engine trace in order (prefetcher inputs, page views configured)", offTrace, onTrace)
        } else {
            if isReported {
                report.append(
                    "  DIFF  engine trace in order: \(offTrace.count) / \(onTrace.count)  <-- "
                        + Self.firstDifference(offTrace, onTrace)
                )
            }
            check(
                "engine trace per step (page views configured, and the state it rests in)",
                Self.restingStates(off), Self.restingStates(on)
            )
            matchesOnlyAtRest = true
        }
        check(
            "pageState asked by page views, sorted",
            Self.only(off, ["T content"]).sorted(), Self.only(on, ["T content"]).sorted()
        )
        check(
            "images loaded, as a set (page and decoded size)",
            Set(Self.only(off, ["E loaded"])).sorted(), Set(Self.only(on, ["E loaded"])).sorted()
        )
        check("aspectRatio calls, sorted", Self.only(off, ["D aspect"]).sorted(), Self.only(on, ["D aspect"]).sorted())
        check("marks (the script took the same steps)", Self.only(off, ["M "]), Self.only(on, ["M "]))
        return isSame
    }

    private mutating func compareTails(_ off: [String], _ on: [String]) {
        report.append("From the last page on (off / on):")
        for (offStep, onStep) in zip(Self.steps(off), Self.steps(on)) {
            let first = Self.counts(Self.withoutTrailerCalls(offStep.lines))
            let second = Self.counts(Self.withoutTrailerCalls(onStep.lines))
            let calls = Self.only(onStep.lines, Self.trailerCalls)
            var line = "  '\(offStep.mark)' / '\(onStep.mark)': "
            line += first == second ? "same page calls"
                : "only off \(Self.surplus(first, over: second)) only on \(Self.surplus(second, over: first))"
            if !calls.isEmpty { line += "; slot calls \(calls)" }
            report.append(line)
        }
    }

    private static func split(_ lines: [String]) -> (head: [String], tail: [String]) {
        guard let index = lines.firstIndex(where: { $0.hasPrefix("M last") }) else { return (lines, []) }
        return (Array(lines[..<index]), Array(lines[index...]))
    }

    private static func has(_ line: String, _ prefixes: [String]) -> Bool {
        prefixes.contains { line.hasPrefix($0) }
    }

    private static func only(_ lines: [String], _ prefixes: [String]) -> [String] {
        lines.filter { has($0, prefixes) }
    }

    private static func withoutTrailerCalls(_ lines: [String]) -> [String] {
        lines.filter { !has($0, trailerCalls) }
    }

    private static func steps(_ lines: [String]) -> [(mark: String, lines: [String])] {
        var groups: [(mark: String, lines: [String])] = []
        var current: [String] = []
        for line in lines {
            if line.hasPrefix("M ") {
                groups.append((String(line.dropFirst(2)), current))
                current = []
            } else {
                current.append(line)
            }
        }
        if !current.isEmpty {
            groups.append(("(after the last mark)", current))
        }
        return groups
    }

    private static func restingStates(_ lines: [String]) -> [String] {
        steps(lines).map { step in
            let configured = only(step.lines, ["T configure"]).sorted().joined(separator: ", ")
            return "\(step.mark): [\(configured)] \(only(step.lines, ["T prefetch"]).last ?? "")"
        }
    }

    private static func counts(_ lines: [String]) -> [String: Int] {
        lines.reduce(into: [:]) { $0[$1, default: 0] += 1 }
    }

    private static func surplus(_ first: [String: Int], over second: [String: Int]) -> String {
        let extra = first.compactMap { line, count -> String? in
            let more = count - (second[line] ?? 0)
            return more > 0 ? (more > 1 ? "\(more)× \(line)" : line) : nil
        }
        return "[" + extra.sorted().joined(separator: "; ") + "]"
    }

    private static func firstDifference(_ first: [String], _ second: [String]) -> String {
        for (index, pair) in zip(first, second).enumerated() where pair.0 != pair.1 {
            return "at \(index): off '\(pair.0)' / on '\(pair.1)'"
        }
        return "lengths \(first.count) / \(second.count)"
    }
}
#endif
