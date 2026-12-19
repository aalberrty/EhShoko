#if DEBUG || HARNESS
import os
import SwiftUI
import UIKit

/// Shared metrics for scripted (`ListHarnessScroller`) and hand (`ListHarnessObserver`) scrolls.
nonisolated struct HarnessScrollMetrics: Sendable {
    var duration: Double = 0
    var distance: Double = 0
    var frameDuration: Double = 0
    var hitchTime: Double = 0
    var worstHitch: Double = 0
    var mainThreadCPU: Double = 0
    var frames = 0
    var hitches = 0
    var longHitches = 0
    var cellBodies = 0
    var cellsAgain = 0
    var cellsAhead = 0
    var coversServed = 0
    var reachedEnd = false

    var hitchRatio: Double { duration > 0 ? hitchTime * 1_000 / duration : 0 }
}

/// Shared clock snapshot, display-link setup, and `HarnessScroll` signpost lifecycle.
@MainActor
private struct HarnessScrollMark {
    let cpu: UInt64
    let cells: Int
    let served: Int

    static let signposter = OSSignposter(subsystem: "app.ehshoko", category: "Harness")

    static var now: Self {
        Self(
            cpu: clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID),
            cells: ListHarnessCells.value,
            served: ListHarnessURLProtocol.servedCount.withLock { $0 }
        )
    }

    static func beginSignpost() -> OSSignpostIntervalState {
        signposter.beginInterval("HarnessScroll", id: signposter.makeSignpostID())
    }

    static func displayLink(target: Any, selector: Selector) -> CADisplayLink {
        let link = CADisplayLink(target: target, selector: selector)
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        return link
    }

    /// Populates CPU/cell metrics and ends the `HarnessScroll` interval.
    /// Format `"<body> <again> <ahead> <distance>"` is emitted as a single public string so
    /// Instruments does not group digits; `Scripts/measure_report.py` parses those four fields.
    static func apply(
        from start: Self, to end: Self, signpost: inout OSSignpostIntervalState?,
        into metrics: inout HarnessScrollMetrics
    ) {
        let bodies = end.cells - start.cells
        let tally = ListHarnessCells.tally(last: bodies)
        metrics.mainThreadCPU = Double(end.cpu - start.cpu) / 1e9
        metrics.cellBodies = bodies
        metrics.cellsAgain = tally.again
        metrics.cellsAhead = tally.ahead
        metrics.coversServed = end.served - start.served
        if let state = signpost {
            let count = "\(bodies) \(tally.again) \(tally.ahead) \(Int(metrics.distance))"
            signposter.endInterval("HarnessScroll", state, "\(count, privacy: .public)")
            signpost = nil
        }
    }
}

/// Scripted fixed-speed scroll driver over the list's underlying `UIScrollView`.
@MainActor
final class ListHarnessScroller: NSObject {
    typealias Result = HarnessScrollMetrics

    weak var anchor: UIView?

    private var link: CADisplayLink?
    private weak var scrollView: UIScrollView?
    private var continuation: CheckedContinuation<Result, Never>?
    private var signpost: OSSignpostIntervalState?
    private var speed = 0.0
    private var startOffset: CGFloat = 0
    private var previousTimestamp: CFTimeInterval = 0
    private var previousDuration: CFTimeInterval = 0
    private var startTime: CFTimeInterval?
    private var endReachedAt: CFTimeInterval?
    private var result = Result()
    private var firstMove: HarnessScrollMark?
    private var lastMove: HarnessScrollMark?

    var isRunning: Bool { link != nil }

    func cancel() { finish() }

    func run(speed: Double) async -> Result? {
        guard !isRunning, let scrollView = findScrollView() else { return nil }
        self.scrollView = scrollView
        self.speed = speed
        result = Result()
        startTime = nil
        endReachedAt = nil
        firstMove = nil
        lastMove = nil
        startOffset = -scrollView.adjustedContentInset.top
        scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: startOffset), animated: false)
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            link = HarnessScrollMark.displayLink(target: self, selector: #selector(tick(_:)))
        }
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard let scrollView else {
            finish()
            return
        }
        let now = link.timestamp
        if let startTime {
            noteFrame(at: now, scrollView: scrollView)
            if now - startTime > ListHarnessOptions.maximumDuration {
                finish()
                return
            }
        } else {
            startTime = now
            signpost = HarnessScrollMark.beginSignpost()
        }
        previousTimestamp = now
        previousDuration = link.targetTimestamp - link.timestamp
        result.frameDuration = previousDuration
        advance(scrollView, to: now)
    }

    private func noteFrame(at now: CFTimeInterval, scrollView: UIScrollView) {
        result.frames += 1
        let late = (now - previousTimestamp) - previousDuration
        guard previousDuration > 0, late > previousDuration * 0.5 else { return }
        result.hitches += 1
        result.hitchTime += late
        result.worstHitch = max(result.worstHitch, late)
        let pastFirstScreen = scrollView.contentOffset.y - startOffset > scrollView.bounds.height
        if pastFirstScreen, now - previousTimestamp >= previousDuration * 3 {
            result.longHitches += 1
        }
    }

    private func advance(_ scrollView: UIScrollView, to now: CFTimeInterval) {
        guard let startTime else { return }
        let inset = scrollView.adjustedContentInset
        let maximum = max(scrollView.contentSize.height + inset.bottom - scrollView.bounds.height, -inset.top)
        let target = min(startOffset + CGFloat(speed * (now - startTime)), maximum)
        if target != scrollView.contentOffset.y {
            let mark = HarnessScrollMark.now
            if firstMove == nil { firstMove = mark }
            lastMove = mark
        }
        scrollView.contentOffset.y = target
        result.distance = Double(target - startOffset)
        guard target >= maximum else {
            endReachedAt = nil
            return
        }
        // Lazy lists grow as they approach the bottom; hold briefly before declaring the end.
        let reached = endReachedAt ?? now
        endReachedAt = reached
        if now - reached >= ListHarnessOptions.endHold {
            result.reachedEnd = true
            finish()
        }
    }

    private func finish() {
        link?.invalidate()
        link = nil
        if let startTime {
            result.duration = previousTimestamp - startTime
        }
        if let firstMove, let lastMove {
            HarnessScrollMark.apply(from: firstMove, to: lastMove, signpost: &signpost, into: &result)
        } else if let state = signpost {
            let count = "0 0 0 \(Int(result.distance))"
            HarnessScrollMark.signposter.endInterval("HarnessScroll", state, "\(count, privacy: .public)")
            signpost = nil
        }
        continuation?.resume(returning: result)
        continuation = nil
    }

    func findScrollView() -> UIScrollView? {
        var container = anchor?.superview
        let width = (anchor?.bounds.width ?? 0) / 2
        while let view = container {
            if let found = tallestScrollView(in: view, atLeast: width > 0 ? width : view.bounds.width / 2) {
                return found
            }
            container = view.superview
        }
        return nil
    }

    private func tallestScrollView(in root: UIView, atLeast width: CGFloat) -> UIScrollView? {
        var best: UIScrollView?
        var pending = [root]
        while let view = pending.popLast() {
            if let scrollView = view as? UIScrollView, !scrollView.isHidden,
               scrollView.contentSize.height > scrollView.bounds.height,
               scrollView.bounds.width >= width,
               best.map({ scrollView.contentSize.height > $0.contentSize.height }) ?? true {
                best = scrollView
            }
            pending.append(contentsOf: view.subviews)
        }
        return best
    }
}

struct ListHarnessAnchor: UIViewRepresentable {
    let scroller: ListHarnessScroller

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        scroller.anchor = view
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) { scroller.anchor = uiView }
}

/// Observes hand-driven scrolls (`-HarnessObserve`), emitting one `HarnessScroll` interval per stretch.
@MainActor
final class ListHarnessObserver: NSObject {
    typealias Stretch = HarnessScrollMetrics

    private static let rest = 0.25

    private let scroller: ListHarnessScroller
    private let stretchEnded: (Stretch) -> Void
    private var link: CADisplayLink?
    private weak var scrollView: UIScrollView?
    private var signpost: OSSignpostIntervalState?
    private var start: (time: CFTimeInterval, frames: Int, mark: HarnessScrollMark)?
    private var lastOffset: CGFloat = 0
    private var distance: CGFloat = 0
    private var lastMove: CFTimeInterval = 0
    private var frameDuration: CFTimeInterval = 0
    private var frames = 0

    init(scroller: ListHarnessScroller, stretchEnded: @escaping (Stretch) -> Void) {
        self.scroller = scroller
        self.stretchEnded = stretchEnded
    }

    func begin() {
        guard link == nil else { return }
        link = HarnessScrollMark.displayLink(target: self, selector: #selector(tick(_:)))
    }

    func end() {
        link?.invalidate()
        link = nil
        endStretch()
    }

    @objc private func tick(_ link: CADisplayLink) {
        if scrollView == nil {
            scrollView = scroller.findScrollView()
            lastOffset = scrollView?.contentOffset.y ?? 0
        }
        guard let scrollView else { return }
        frames += 1
        frameDuration = link.targetTimestamp - link.timestamp
        let now = link.timestamp
        let offset = scrollView.contentOffset.y
        if abs(offset - lastOffset) > 0.5 {
            if start == nil {
                signpost = HarnessScrollMark.beginSignpost()
                distance = 0
                start = (time: now, frames: frames, mark: .now)
            }
            distance += abs(offset - lastOffset)
            lastOffset = offset
            lastMove = now
        } else if start != nil, now - lastMove > Self.rest {
            endStretch()
        }
    }

    private func endStretch() {
        guard let start else { return }
        self.start = nil
        var stretch = Stretch(
            duration: lastMove - start.time,
            distance: Double(distance),
            frameDuration: frameDuration,
            frames: frames - start.frames
        )
        HarnessScrollMark.apply(from: start.mark, to: .now, signpost: &signpost, into: &stretch)
        stretchEnded(stretch)
    }
}

/// Spins a high-priority thread during scrolling (`-HarnessCoresAwake YES`) to keep performance cores active.
nonisolated final class ListHarnessAwake: Sendable {
    private let isStopped = OSAllocatedUnfairLock(initialState: false)

    func start() {
        let thread = Thread { [isStopped] in
            var value: UInt64 = 1
            while !isStopped.withLock({ $0 }) {
                for _ in 0..<20_000 {
                    value = value &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                }
            }
            // Read once so the spin loop is not optimised away.
            if value == 0 { Thread.sleep(forTimeInterval: 0) }
        }
        thread.name = "ListHarnessAwake"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    func stop() { isStopped.withLock { $0 = true } }

    @MainActor
    static func during<T>(_ active: Bool, _ work: @MainActor () async -> T) async -> T {
        let awake = active ? ListHarnessAwake() : nil
        awake?.start()
        defer { awake?.stop() }
        return await work()
    }
}
#endif
