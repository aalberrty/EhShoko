import EhCore
import EhFeatures
import SwiftUI
import UIKit

private typealias Strings = L10n.Localizable.Reader.Translate

/// Compare wipe divider and handle between engine and controls.
/// Drag state lives locally so moving the handle updates only the wipe and the engine's scissor bounds.
struct ReaderTranslationWipe: View {
    let model: ReaderModel
    let viewport: ReaderViewport

    var body: some View {
        let translation = model.translation
        let isComparing = translation.isOn && translation.displayMode == .compare
            && !translation.isHoldingOriginal && !model.isAtEnd
        ZStack {
            if isComparing {
                ReaderTranslationWipeLayer(translation: translation, viewport: viewport)
                    .transition(.opacity)
            }
        }
        // Keep compare wipe in physical screen coordinates so RTL never inverts it against UIKit scissor bounds.
        .environment(\.layoutDirection, .leftToRight)
        .animation(.smooth(duration: 0.2), value: isComparing)
    }
}

private struct ReaderTranslationWipeLayer: View {
    let translation: ReaderTranslationModel
    let viewport: ReaderViewport

    @State private var fraction: CGFloat?
    @State private var grip: CGFloat?
    @GestureState private var isTaken = false
    @State private var isDividerTaken = false
    @State private var labelsVisible = true
    @State private var fadeTask: Task<Void, Never>?
    @State private var safeVertical: ClosedRange<CGFloat> = 0...0
    @State private var columnVertical: ClosedRange<CGFloat> = 0...0
    @State private var dragInterval: PerformanceInterval?
    @State private var midpointFeedback = UISelectionFeedbackGenerator()
    @State private var dividerState = ReaderWipeDividerState()
    @State private var track = ReaderCompareTrack(
        reach: ReaderTranslationWipeMetrics.handleSize / 2 + Tokens.Spacing.small
    )
    #if DEBUG || HARNESS
    @State private var probe = ReaderWipeProbe.atLaunch
    #endif

    var body: some View {
        withProbeReadout(wipe)
    }

    @ViewBuilder private var wipe: some View {
        let current = fraction ?? CGFloat(translation.compareFraction)
        let lineX = current * track.width
        let isDragging = isTaken || isDividerTaken
        let showsOriginal = lineX > track.leadingInset + ReaderTranslationWipeMetrics.labelRoom
        let showsTranslated = lineX < (track.width - track.trailingInset) - ReaderTranslationWipeMetrics.labelRoom
        ZStack {
            ReaderTranslationWipeLabels(
                showsOriginal: showsOriginal,
                showsTranslated: showsTranslated,
                isVisible: labelsVisible
            )
            .equatable()

            ZStack(alignment: .leading) {
                Color.clear.allowsHitTesting(false)
                probed(ReaderTranslationWipeColumn(handle: handle(current, isDragging: isDragging)))
                    .offset(x: lineX - ReaderTranslationWipeMetrics.handleSize / 2)
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                track.engine = frame.minX...max(frame.minX, frame.maxX)
                columnVertical = frame.minY...max(frame.minY, frame.maxY)
                keepHandleInside()
                syncDividerHitZone()
            }
            .padding(.bottom, viewport.coveredBottom)
            .padding(.bottom, viewport.bottomInset)
            .ignoresSafeArea()
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
            track.safeArea = frame.minX...max(frame.minX, frame.maxX)
            safeVertical = frame.minY...max(frame.minY, frame.maxY)
            keepHandleInside()
            syncDividerHitZone()
        }
        .onAppear {
            attachDividerState()
            showLabelsTemporarily()
        }
        .onDisappear {
            fadeTask?.cancel()
            fadeTask = nil
            if viewport.wipeDivider === dividerState { viewport.wipeDivider = nil }
        }
        .onChange(of: isTaken) { _, taken in
            if !taken, !isDividerTaken { release() }
        }
        .onChange(of: isDragging) { _, dragging in
            if dragging {
                fadeTask?.cancel()
                fadeTask = nil
                withAnimation(.easeOut(duration: 0.15)) { labelsVisible = true }
            } else {
                scheduleLabelFade()
            }
        }
        .sensoryFeedback(.impact(flexibility: .soft), trigger: isDragging)
    }

    private func handle(_ current: CGFloat, isDragging: Bool) -> some View {
        GlassGroup {
            ReaderTranslationWipeHandle(fraction: current, isTaken: isDragging) { newFraction in
                move(to: track.clamped(newFraction), checkMidpoint: false)
                showLabelsTemporarily()
            }
        }
        .contentShape(Rectangle().inset(by: -ReaderTranslationWipeMetrics.touchMargin))
        .gesture(drag)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($isTaken) { _, isTaken, _ in isTaken = true }
            .onChanged { value in
                let grip = grip ?? take(at: value.startLocation.x)
                applyDrag(toX: value.location.x - grip)
            }
    }

    private func applyDrag(toX targetX: CGFloat) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        let asked = track.fraction(atX: targetX)
        tellProbe(asked: asked)
        withTransaction(transaction) { move(to: asked, checkMidpoint: true) }
    }

    private func attachDividerState() {
        dividerState.onBegan = { startX in
            isDividerTaken = true
            _ = take(at: startX)
        }
        dividerState.onChanged = { currentX in
            let currentGrip = grip ?? take(at: currentX)
            applyDrag(toX: currentX - currentGrip)
        }
        dividerState.onEnded = {
            isDividerTaken = false
            release()
        }
        viewport.wipeDivider = dividerState
        syncDividerHitZone()
    }

    private func syncDividerHitZone() {
        let current = fraction ?? CGFloat(translation.compareFraction)
        dividerState.lineX = track.position(of: current)
        let handleMidY = (columnVertical.lowerBound + columnVertical.upperBound) / 2
        let handleHalf = ReaderTranslationWipeMetrics.handleSize / 2 + ReaderTranslationWipeMetrics.touchMargin
        dividerState.handleYRange = (handleMidY - handleHalf)...(handleMidY + handleHalf)
        let topChrome = safeVertical.lowerBound + ReaderMetrics.topInset
            + ReaderMetrics.closeSize + Tokens.Spacing.small
        let bottomChrome = min(columnVertical.upperBound - Tokens.Spacing.large, safeVertical.upperBound - 68)
        dividerState.verticalRange = topChrome < bottomChrome ? topChrome...bottomChrome : 0...0
    }

    private func take(at x: CGFloat) -> CGFloat {
        let grip = x - track.position(of: fraction ?? CGFloat(translation.compareFraction))
        self.grip = grip
        midpointFeedback.prepare()
        dragInterval = PerformanceSignposts.begin(.compareDrag)
        return grip
    }

    private func release() {
        grip = nil
        dragInterval?.end()
        dragInterval = nil
        tellProbeOfLift()
    }

    private func move(to newFraction: CGFloat?, checkMidpoint: Bool) {
        guard let newFraction, newFraction != fraction else { return }
        if checkMidpoint, let previous = fraction,
           (previous < 0.5 && newFraction >= 0.5) || (previous > 0.5 && newFraction <= 0.5) {
            midpointFeedback.selectionChanged()
            midpointFeedback.prepare()
        }
        fraction = newFraction
        translation.setCompareFraction(Double(newFraction))
        dividerState.lineX = track.position(of: newFraction)
    }

    private func showLabelsTemporarily() {
        labelsVisible = true
        scheduleLabelFade()
    }

    private func scheduleLabelFade() {
        fadeTask?.cancel()
        fadeTask = Task { @MainActor in
            try? await Task.sleep(for: ReaderTranslationWipeMetrics.labelFadeDelay)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.3)) { labelsVisible = false }
        }
    }

    @ViewBuilder
    private func probed(_ column: some View) -> some View {
        #if DEBUG || HARNESS
        column.wipeProbeHandle(probe)
        #else
        column
        #endif
    }

    @ViewBuilder
    private func withProbeReadout(_ wipe: some View) -> some View {
        #if DEBUG || HARNESS
        wipe.wipeProbeReadout(probe)
        #else
        wipe
        #endif
    }

    private func tellProbe(asked fraction: CGFloat?) {
        #if DEBUG || HARNESS
        if let probe, let fraction { probe.fingerAsked(for: track.position(of: fraction)) }
        #endif
    }

    private func tellProbeOfLift() {
        #if DEBUG || HARNESS
        probe?.lifted()
        #endif
    }

    private func keepHandleInside() {
        move(to: track.clamped(fraction ?? CGFloat(translation.compareFraction)), checkMidpoint: false)
    }
}

nonisolated enum ReaderTranslationWipeMetrics {
    static let handleSize: CGFloat = 44
    static let lineWidth: CGFloat = 3
    static let labelHeight: CGFloat = 26
    static let labelRoom: CGFloat = 76
    static let touchMargin: CGFloat = 8
    static let dividerHitWidth: CGFloat = 36
    static let takenScale: CGFloat = 1.08
    static let labelFadeDelay: Duration = .milliseconds(1500)
}

/// Horizontal-only pan recognizer attached to the reader engine frame so dragging anywhere along the
/// 36 pt vertical divider column moves the compare wipe without blocking taps, double-taps, or scrolls.
struct ReaderWipeDividerGesture: UIGestureRecognizerRepresentable {
    let viewport: ReaderViewport

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator(viewport: viewport)
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) {
        context.coordinator.viewport = viewport
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        guard let divider = viewport.wipeDivider else { return }
        let x = pan.location(in: nil).x
        switch pan.state {
        case .began: divider.onBegan?(x)
        case .changed: divider.onChanged?(x)
        case .ended, .cancelled, .failed: divider.onEnded?()
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var viewport: ReaderViewport

        init(viewport: ReaderViewport) { self.viewport = viewport }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let divider = viewport.wipeDivider, !(touch.view is UIControl) else { return false }
            let point = touch.location(in: nil)
            return divider.contains(point: point, halfWidth: ReaderTranslationWipeMetrics.dividerHitWidth / 2)
        }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y)
        }

        func gestureRecognizer(
            _ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
        ) -> Bool {
            other is UIPanGestureRecognizer && other.view is UIScrollView
        }
    }
}

private struct ReaderTranslationWipeColumn<Handle: View>: View {
    let handle: Handle

    var body: some View {
        VStack(spacing: 0) {
            segment
            handle
            segment
        }
        .frame(width: ReaderTranslationWipeMetrics.handleSize)
    }

    private var segment: some View {
        Rectangle()
            .fill(.white)
            .frame(width: ReaderTranslationWipeMetrics.lineWidth)
            .overlay { Rectangle().strokeBorder(.black.opacity(0.35), lineWidth: 0.5) }
            .frame(maxHeight: .infinity)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct ReaderTranslationWipeHandle: View {
    let fraction: CGFloat
    let isTaken: Bool
    let move: (CGFloat) -> Void
    @Environment(\.look) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: "arrow.left.and.right")
            .font(.body.weight(.semibold))
            .foregroundStyle(look.label)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(width: ReaderTranslationWipeMetrics.handleSize, height: ReaderTranslationWipeMetrics.handleSize)
            .glassSurface(in: .circle, isInteractive: true)
            .scaleEffect(isTaken && !reduceMotion ? ReaderTranslationWipeMetrics.takenScale : 1)
            .animation(reduceMotion ? nil : .snappy(duration: 0.16), value: isTaken)
            .accessibilityElement()
            .accessibilityLabel(Strings.A11y.wipe)
            .accessibilityValue(Double(fraction).formatted(.percent.precision(.fractionLength(0))))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: move(fraction + 0.1)
                case .decrement: move(fraction - 0.1)
                @unknown default: break
                }
            }
    }
}

/// Equatable side-label header separated from the moving handle's `GlassGroup` so 120Hz drags
/// never rebuild or re-merge the static labels.
private struct ReaderTranslationWipeLabels: View, Equatable {
    let showsOriginal: Bool
    let showsTranslated: Bool
    let isVisible: Bool

    var body: some View {
        GlassGroup {
            HStack {
                if showsOriginal {
                    ReaderTranslationWipeLabel(text: Strings.Wipe.original)
                        .walkIdentifier("reader.wipe.original")
                        .transition(.opacity)
                }
                Spacer(minLength: 0)
                if showsTranslated {
                    ReaderTranslationWipeLabel(text: Strings.Wipe.translated)
                        .walkIdentifier("reader.wipe.translated")
                        .transition(.opacity)
                }
            }
        }
        .opacity(isVisible ? 1 : 0)
        .animation(.easeOut(duration: 0.15), value: showsOriginal)
        .animation(.easeOut(duration: 0.15), value: showsTranslated)
        .transaction { $0.disablesAnimations = false }
        .padding(.horizontal, ReaderMetrics.edgeInset)
        .padding(.top, ReaderMetrics.topInset + ReaderMetrics.closeSize + Tokens.Spacing.small)
        .frame(maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct ReaderTranslationWipeLabel: View {
    let text: String
    @Environment(\.look) private var look

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(look.label)
            .lineLimit(1)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .padding(.horizontal, Tokens.Spacing.small + 2)
            .frame(height: ReaderTranslationWipeMetrics.labelHeight)
            .glassSurface(in: .capsule)
    }
}
