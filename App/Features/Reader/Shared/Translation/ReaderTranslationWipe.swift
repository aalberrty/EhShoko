import EhCore
import EhFeatures
import SwiftUI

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
    @State private var dragInterval: PerformanceInterval?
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
        GlassGroup {
            ZStack {
                ReaderTranslationWipeLabels(
                    lineX: lineX, leading: track.leadingInset, trailing: track.width - track.trailingInset
                )
                ZStack(alignment: .leading) {
                    Color.clear.allowsHitTesting(false)
                    probed(ReaderTranslationWipeColumn(handle: handle(current)))
                        .offset(x: lineX - ReaderTranslationWipeMetrics.handleSize / 2)
                }
                .onGeometryChange(for: ClosedRange<CGFloat>.self) { Self.sides(of: $0) } action: { sides in
                    track.engine = sides
                    keepHandleInside()
                }
                .padding(.bottom, viewport.coveredBottom)
                .padding(.bottom, viewport.bottomInset)
                .ignoresSafeArea()
            }
            .onGeometryChange(for: ClosedRange<CGFloat>.self) { Self.sides(of: $0) } action: { sides in
                track.safeArea = sides
                keepHandleInside()
            }
        }
        .onChange(of: isTaken) { _, isTaken in
            if !isTaken { release() }
        }
    }

    nonisolated private static func sides(of geometry: GeometryProxy) -> ClosedRange<CGFloat> {
        let frame = geometry.frame(in: .global)
        return frame.minX...max(frame.minX, frame.maxX)
    }

    private func handle(_ current: CGFloat) -> some View {
        ReaderTranslationWipeHandle(fraction: current) { newFraction in
            move(to: track.clamped(newFraction))
        }
        .contentShape(Rectangle().inset(by: -ReaderTranslationWipeMetrics.touchMargin))
        .gesture(drag)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($isTaken) { _, isTaken, _ in isTaken = true }
            .onChanged { value in
                let grip = grip ?? take(at: value.startLocation.x)
                var transaction = Transaction()
                transaction.disablesAnimations = true
                let asked = track.fraction(atX: value.location.x - grip)
                tellProbe(asked: asked)
                withTransaction(transaction) { move(to: asked) }
            }
    }

    private func take(at x: CGFloat) -> CGFloat {
        let grip = x - track.position(of: fraction ?? CGFloat(translation.compareFraction))
        self.grip = grip
        dragInterval = PerformanceSignposts.begin(.compareDrag)
        return grip
    }

    private func release() {
        grip = nil
        dragInterval?.end()
        dragInterval = nil
        tellProbeOfLift()
    }

    private func move(to newFraction: CGFloat?) {
        guard let newFraction, newFraction != fraction else { return }
        fraction = newFraction
        translation.setCompareFraction(Double(newFraction))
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
        move(to: track.clamped(fraction ?? CGFloat(translation.compareFraction)))
    }
}

nonisolated enum ReaderTranslationWipeMetrics {
    static let handleSize: CGFloat = 44
    static let lineWidth: CGFloat = 3
    static let labelHeight: CGFloat = 26
    static let touchMargin: CGFloat = 8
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
    let move: (CGFloat) -> Void
    @Environment(\.look) private var look

    var body: some View {
        Image(systemName: "arrow.left.and.right")
            .font(.body.weight(.semibold))
            .foregroundStyle(look.label)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(width: ReaderTranslationWipeMetrics.handleSize, height: ReaderTranslationWipeMetrics.handleSize)
            .glassSurface(in: .circle, isInteractive: true)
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

private struct ReaderTranslationWipeLabels: View {
    let lineX: CGFloat
    let leading: CGFloat
    let trailing: CGFloat

    private static let room: CGFloat = 76
    private var showsOriginal: Bool { lineX > leading + Self.room }
    private var showsTranslated: Bool { lineX < trailing - Self.room }

    var body: some View {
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
