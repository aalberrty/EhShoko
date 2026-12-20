import EhFeatures
import SwiftUI
import UIKit

// MARK: - WallReaderScrubCapsule (Observation-Gated + Isolated 120Hz Needle)

/// Wall's scrub capsule with page indicator, static `Equatable` tick ruler, and isolated needle.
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

    @State private var scrub: WallReaderScrub?
    @State private var rulerWidth: CGFloat = 0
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
            WallReaderPageLabel(position: position).equatable()
            WallReaderRuler(
                fraction: scrub?.fraction ?? scale.fraction(forPage: shown.sliderPage),
                travel: WallReaderRuler.travel(in: rulerWidth),
                isReversed: isReversed, isScrubbing: scrub != nil, isShown: isShown
            )
            .opacity(scale.canScrub ? 1 : 0.4)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rulerWidth = $0 }
        }
        .padding(.horizontal, Tokens.Spacing.large)
        .frame(maxWidth: .infinity)
        .frame(height: WallReaderMetrics.clusterHeight)
        .contentShape(.capsule)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(position.long)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: model.setSliderPage(model.sliderPage + 1)
            case .decrement: model.setSliderPage(model.sliderPage - 1)
            @unknown default: break
            }
        }
        .gesture(WallReaderScrubGesture(isEnabled: scale.canScrub && isShown) { touch in
            handle(touch, scale: scale)
        })
        .onChange(of: isShown) { _, shown in
            guard !shown, scrub != nil else { return }
            scrub = nil
            model.cancelSliderEditing()
        }
        .glassSurface(in: .capsule, isInteractive: true)
    }

    private func handle(_ touch: WallReaderScrubGesture.Touch, scale: WallReaderScale) {
        switch touch {
        case .down(let x):
            scrub = WallReaderScrub(fraction: scale.fraction(forPage: model.sliderPage), x: x)
            model.sliderEditingChanged(true)
        case .moved(let x):
            guard var current = scrub else { return }
            current.move(to: x, travel: WallReaderRuler.travel(in: rulerWidth), isReversed: isReversed)
            let page = scale.page(at: current.fraction)
            current.didChoose = current.didChoose || page != model.sliderPage
            scrub = current
            model.setSliderPage(page)
        case .up:
            guard let current = scrub else { return }
            scrub = nil
            if current.didChoose { model.sliderEditingChanged(false) } else { model.cancelSliderEditing() }
        case .cancelled:
            guard scrub != nil else { return }
            scrub = nil
            model.cancelSliderEditing()
        }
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
    let fraction: CGFloat
    let travel: CGFloat
    let isReversed: Bool
    let isScrubbing: Bool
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
                    fraction: fraction, travel: travel, isReversed: isReversed,
                    isScrubbing: isScrubbing, isShown: isShown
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

/// Isolated needle subview; suppresses invisible spring animation when hidden and strips
/// inherited reveal transactions on re-appearance so the needle snaps directly to the current page.
private struct WallReaderNeedle: View {
    let fraction: CGFloat
    let travel: CGFloat
    let isReversed: Bool
    let isScrubbing: Bool
    let isShown: Bool

    @Environment(\.lookTint) private var tint
    @State private var animatesChanges = false

    var body: some View {
        let shouldAnimate = isShown && animatesChanges && !isScrubbing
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
