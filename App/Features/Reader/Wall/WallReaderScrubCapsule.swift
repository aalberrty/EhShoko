import EhFeatures
import Observation
import SwiftUI
import UIKit

// MARK: - WallReaderScrubCapsule (Observation-Gated + Isolated 120Hz Needle)

/// Wall's scrub capsule with page indicator, static `Equatable` tick ruler, and isolated needle.
/// Continuous 120Hz drag fractions live in `WallReaderScrubBox` and are observed only by
/// `WallReaderNeedle`, so `WallReaderScrubCapsule.body` re-evaluates only on discrete page changes.
struct WallReaderScrubCapsule: View {
    private struct Snapshot {
        var pageCount = 1
        var sliderPage = 1
        var isAtEnd = false
        var showsPreview = false
    }

    let model: ReaderModel
    let isReversed: Bool
    var isShown = true

    @State private var scrub = WallReaderScrubBox()
    @State private var rulerFrame: CGRect = .zero
    @State private var frozen = ReaderFrozenBox(Snapshot())

    var body: some View {
        let shown: Snapshot
        if isShown {
            let fresh = Snapshot(
                pageCount: model.pageCount, sliderPage: model.sliderPage,
                isAtEnd: model.isAtEnd, showsPreview: model.showsSliderPreview
            )
            frozen.value = fresh
            shown = fresh
        } else {
            shown = frozen.value
        }
        let scale = WallReaderScale(pageCount: shown.pageCount)
        let position = ReaderPagePosition(
            page: shown.sliderPage, pageCount: shown.pageCount, isAtEnd: shown.isAtEnd && !shown.showsPreview
        )
        return HStack(spacing: Tokens.Spacing.medium) {
            WallReaderPageLabel(position: position)
                .equatable()
                .frame(maxHeight: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(position.long)
            WallReaderRuler(
                scrub: scrub,
                restingFraction: scale.fraction(forPage: shown.sliderPage),
                travel: WallReaderRuler.travel(in: rulerFrame.width),
                isReversed: isReversed, isShown: isShown
            )
            .opacity(scale.canScrub ? 1 : 0.4)
            .frame(maxHeight: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L10n.Localizable.Gallery.Figure.pages)
            .accessibilityValue(position.long)
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: model.setSliderPage(model.sliderPage + 1)
                case .decrement: model.setSliderPage(model.sliderPage - 1)
                @unknown default: break
                }
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { rulerFrame = $0 }
        }
        .padding(.horizontal, Tokens.Spacing.large)
        .frame(maxWidth: .infinity)
        .frame(height: WallReaderMetrics.clusterHeight)
        .contentShape(.capsule)
        .gesture(WallReaderScrubGesture(isEnabled: scale.canScrub && isShown) { touch in
            scrub.handle(touch, model: model, scale: scale, rulerFrame: rulerFrame, isReversed: isReversed)
        })
        .onChange(of: isShown) { _, shown in
            if !shown { scrub.cancel(on: model) }
        }
        .glassSurface(in: .capsule, isInteractive: true)
    }
}

/// Holds 120Hz scrub needle state independently so only `WallReaderNeedle` invalidates during drags.
@Observable
final class WallReaderScrubBox {
    var fraction: CGFloat?
    var isScrubbing = false

    @ObservationIgnored private var drag: WallReaderScrub?
    @ObservationIgnored private var startX: CGFloat = 0
    @ObservationIgnored private var startTime: ContinuousClock.Instant = .now
    @ObservationIgnored private var didDrag = false
    @ObservationIgnored private let feedback = UISelectionFeedbackGenerator()

    private static let tapSlop: CGFloat = 4
    private static let tapDuration: Duration = .milliseconds(300)

    func handle(
        _ touch: WallReaderScrubGesture.Touch, model: ReaderModel, scale: WallReaderScale,
        rulerFrame: CGRect, isReversed: Bool
    ) {
        switch touch {
        case .down(let x):
            let initial = scale.fraction(forPage: model.sliderPage)
            drag = WallReaderScrub(fraction: initial, x: x)
            startX = x
            startTime = .now
            didDrag = false
            fraction = initial
            isScrubbing = true
            feedback.prepare()
            model.sliderEditingChanged(true)
        case .moved(let x):
            guard var current = drag else { return }
            if abs(x - startX) > Self.tapSlop { didDrag = true }
            current.move(to: x, travel: WallReaderRuler.travel(in: rulerFrame.width), isReversed: isReversed)
            let page = scale.page(at: current.fraction)
            if page != model.sliderPage {
                current.didChoose = true
                feedback.selectionChanged()
                feedback.prepare()
                model.setSliderPage(page)
            }
            drag = current
            fraction = current.fraction
        case .up:
            guard let current = drag else { return }
            endDrag()
            if current.didChoose {
                model.sliderEditingChanged(false)
            } else if !didDrag, ContinuousClock.now - startTime < Self.tapDuration,
                      rulerFrame.width > 0, startX >= rulerFrame.minX, startX <= rulerFrame.maxX {
                jumpToTap(atX: startX, model: model, scale: scale, rulerFrame: rulerFrame, isReversed: isReversed)
            } else {
                model.cancelSliderEditing()
            }
        case .cancelled:
            cancel(on: model)
        }
    }

    func cancel(on model: ReaderModel) {
        guard drag != nil else { return }
        endDrag()
        model.cancelSliderEditing()
    }

    private func jumpToTap(
        atX x: CGFloat, model: ReaderModel, scale: WallReaderScale, rulerFrame: CGRect, isReversed: Bool
    ) {
        let inset = WallReaderRuler.needleSize.width / 2 + WallReaderRuler.halo
        let travel = WallReaderRuler.travel(in: rulerFrame.width)
        let raw = (x - (rulerFrame.minX + inset)) / travel
        let clamped = min(max(raw, 0), 1)
        let targetPage = scale.page(at: isReversed ? 1 - clamped : clamped)
        if targetPage != model.sliderPage || model.isAtEnd {
            feedback.selectionChanged()
            model.setSliderPage(targetPage)
            model.sliderEditingChanged(false)
        } else {
            model.cancelSliderEditing()
        }
    }

    private func endDrag() {
        drag = nil
        fraction = nil
        isScrubbing = false
    }
}

nonisolated struct WallReaderScale {
    let pageCount: Int
    var canScrub: Bool { pageCount > 1 }

    func fraction(forPage page: Int) -> CGFloat {
        guard canScrub else { return 0 }
        return CGFloat(min(max(page, 1), pageCount) - 1) / CGFloat(pageCount - 1)
    }

    func page(at fraction: CGFloat) -> Int {
        guard canScrub else { return 1 }
        return 1 + Int((min(max(fraction, 0), 1) * CGFloat(pageCount - 1)).rounded())
    }
}

nonisolated struct WallReaderScrub {
    var fraction: CGFloat
    var x: CGFloat
    var didChoose = false

    mutating func move(to newX: CGFloat, travel: CGFloat, isReversed: Bool) {
        let step = (newX - x) / travel
        fraction = min(max(fraction + (isReversed ? -step : step), 0), 1)
        x = newX
    }
}

// MARK: - Scrub Gesture, Page Label & Isolated Ruler/Needle

struct WallReaderScrubGesture: UIGestureRecognizerRepresentable {
    enum Touch { case down(CGFloat), moved(CGFloat), up, cancelled }

    let isEnabled: Bool
    let onTouch: (Touch) -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = 0
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        if recognizer.isEnabled != isEnabled { recognizer.isEnabled = isEnabled }
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        let x = recognizer.location(in: nil).x
        switch recognizer.state {
        case .began: onTouch(.down(x))
        case .changed: onTouch(.moved(x))
        case .ended: onTouch(.up)
        case .cancelled, .failed: onTouch(.cancelled)
        default: break
        }
    }
}

private struct WallReaderPageLabel: View, Equatable {
    let position: ReaderPagePosition
    @Environment(\.look) private var look

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.position == rhs.position }

    var body: some View {
        ZStack(alignment: .leading) {
            pages(current: position.total).hidden()
            if position.isAtEnd { current(position.current) } else { pages(current: position.current) }
        }
        .lineLimit(1)
        .fixedSize()
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private func pages(current page: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            current(page)
            Text(verbatim: " / " + position.total)
                .font(.footnote.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(look.secondaryLabel)
        }
    }

    private func current(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.body.weight(.bold))
            .monospacedDigit()
            .foregroundStyle(look.label)
    }
}

private struct WallReaderRuler: View {
    let scrub: WallReaderScrubBox
    let restingFraction: CGFloat
    let travel: CGFloat
    let isReversed: Bool
    let isShown: Bool

    @Environment(\.look) private var look

    static let needleSize = CGSize(width: 4, height: 26)
    static let halo: CGFloat = 3

    static func travel(in width: CGFloat) -> CGFloat {
        max(width - needleSize.width - halo * 2, 1)
    }

    var body: some View {
        WallReaderTicksLayer(look: look)
            .equatable()
            .overlay(alignment: isReversed ? .trailing : .leading) {
                WallReaderNeedle(
                    scrub: scrub, restingFraction: restingFraction, travel: travel,
                    isReversed: isReversed, isShown: isShown
                )
            }
            // Keep ruler geometry in physical screen coordinates so RTL never inverts drag or `isReversed`.
            .environment(\.layoutDirection, .leftToRight)
    }
}

/// Static `Equatable` tick layer so 120Hz needle movement never redraws or diffs the tick path.
private struct WallReaderTicksLayer: View, Equatable {
    let look: Look

    var body: some View {
        WallReaderTicks()
            .fill(look.tertiaryLabel)
            .frame(maxWidth: .infinity)
            .frame(height: WallReaderRuler.needleSize.height + WallReaderRuler.halo * 2)
    }
}

/// Isolated needle subview; observes `scrub.fraction` / `scrub.isScrubbing` alone at 120Hz.
private struct WallReaderNeedle: View {
    let scrub: WallReaderScrubBox
    let restingFraction: CGFloat
    let travel: CGFloat
    let isReversed: Bool
    let isShown: Bool

    @Environment(\.lookTint) private var tint
    @State private var animatesChanges = false

    var body: some View {
        let fraction = scrub.fraction ?? restingFraction
        let shouldAnimate = isShown && animatesChanges && !scrub.isScrubbing
        RoundedRectangle(cornerRadius: WallReaderRuler.needleSize.width / 2, style: .continuous)
            .fill(tint)
            .frame(width: WallReaderRuler.needleSize.width, height: WallReaderRuler.needleSize.height)
            .padding(WallReaderRuler.halo)
            .background(
                tint.opacity(0.25),
                in: .rect(cornerRadius: WallReaderRuler.halo + WallReaderRuler.needleSize.width / 2, style: .continuous)
            )
            .offset(x: (isReversed ? -fraction : fraction) * travel)
            .transaction { transaction in
                if !shouldAnimate { transaction.animation = nil }
            }
            .animation(shouldAnimate ? .snappy(duration: 0.25) : nil, value: fraction)
            .onAppear { animatesChanges = isShown }
            .onChange(of: isShown) { _, shown in animatesChanges = shown }
    }
}

private nonisolated struct WallReaderTicks: Shape, Equatable {
    private static let size = CGSize(width: 1.5, height: 10)
    private static let pitch: CGFloat = 7

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard rect.width >= Self.size.width else { return path }
        let count = Int((rect.width - Self.size.width) / Self.pitch) + 1
        let span = CGFloat(count - 1) * Self.pitch + Self.size.width
        var x = rect.minX + (rect.width - span) / 2
        let y = rect.midY - Self.size.height / 2
        for _ in 0..<count {
            path.addRect(CGRect(x: x, y: y, width: Self.size.width, height: Self.size.height))
            x += Self.pitch
        }
        return path
    }
}
