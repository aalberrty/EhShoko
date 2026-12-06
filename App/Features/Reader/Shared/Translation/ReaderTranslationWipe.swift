import EhCore
import EhFeatures
import SwiftUI

private typealias Strings = L10n.Localizable.Reader.Translate

/// Compare (`README` 7.4; `wall.md` and `ledger.md`, section 5): a vertical line over the
/// pages, with the original on its left and the translation on its right, and a handle that
/// drags it across. The 原文 and 译文 labels name the two sides, at the top, below Close.
///
/// `ReaderScreen` places it between the engine and the controls, so it stays while the
/// controls hide, and it is the same whichever design drives the display: Wall's pill and
/// Ledger's Compare only choose `.compare`. It is in the hierarchy only while the reader
/// compares, not on the closing page, which is not a page.
///
/// **What a drag costs.** The line's place is `@State` of the wipe alone, and the model's
/// `setCompareFraction(_:)` hands it straight to the engine, where each page view narrows its
/// overlay's bounds (`ReaderTranslationOverlayView.showOnly(fromX:)`). Nothing observable
/// changes, so a drag re-renders the wipe's few shapes and nothing else, and no bitmap is
/// made: the original is the page's own image, the translation its overlay.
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
        .animation(.smooth(duration: 0.2), value: isComparing)
    }
}

/// The line, its handle and the two labels, over the engine's own frame.
private struct ReaderTranslationWipeLayer: View {
    let translation: ReaderTranslationModel
    let viewport: ReaderViewport

    /// The line's place across the engine's width, from 0 to 1; read from the model the first
    /// time, so the wipe comes back where it was left.
    @State private var fraction: CGFloat?
    /// While a finger is on the handle: how far from the line it came down, on the screen. The
    /// line keeps that distance from the finger, so taking the handle does not move it.
    @State private var grip: CGFloat?
    /// Whether a finger is on the handle. The system sets it back when the finger lifts and
    /// also when it takes the touch away (a turn of the screen, a system gesture), which ends
    /// no drag by itself: a grip left from such a drag would move the line at the next touch.
    @GestureState private var isTaken = false
    /// The drag as a signpost interval, so that a recording of Instruments' hitches can be
    /// read for the time a finger moved the line and for no other.
    @State private var dragInterval: PerformanceInterval?
    /// The engine's frame and the safe area's, on the screen, and the line's limits between
    /// them: in landscape the sensor housing lies between the two.
    @State private var track = ReaderCompareTrack(
        reach: ReaderTranslationWipeMetrics.handleSize / 2 + Tokens.Spacing.small
    )
    #if DEBUG || HARNESS
    /// For the walks that drag the handle (`ReaderWipeProbe`); `nil` unless the launch asks.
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
                    Color.clear
                        .allowsHitTesting(false)
                    probed(ReaderTranslationWipeColumn(handle: handle(current)))
                        .offset(x: lineX - ReaderTranslationWipeMetrics.handleSize / 2)
                }
                .onGeometryChange(for: ClosedRange<CGFloat>.self) { Self.sides(of: $0) } action: { sides in
                    track.engine = sides
                    keepHandleInside()
                }
                // The engine's own frame (`ReaderEngineFrame`), so the line's fraction is the
                // engine's. The covered bottom (Ledger's open sheet over the strip) only
                // moves the handle up into the part that shows.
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
        // A finger takes the handle anywhere in a square around the circle, not only on it.
        .contentShape(Rectangle().inset(by: -ReaderTranslationWipeMetrics.touchMargin))
        .gesture(drag)
    }

    /// The finger's place is read on the screen. The handle moves with the line, so in the
    /// handle's own space (a gesture's default) a finger that moves with it stands still: a
    /// drag measured there gave the line only what it still lacked, on alternate touches.
    private var drag: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($isTaken) { _, isTaken, _ in isTaken = true }
            .onChanged { value in
                let grip = grip ?? take(at: value.startLocation.x)
                // Whatever animation is in flight around it, the line is under the finger in
                // this frame.
                var transaction = Transaction()
                transaction.disablesAnimations = true
                let asked = track.fraction(atX: value.location.x - grip)
                tellProbe(asked: asked)
                withTransaction(transaction) {
                    move(to: asked)
                }
            }
    }

    /// A finger came down at `x` on the screen: how far from the line.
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

    /// Moves the line and tells the model, which tells the engine. `nil` (the frame is not
    /// laid out, or has no room for the handle) moves nothing.
    private func move(to newFraction: CGFloat?) {
        guard let newFraction, newFraction != fraction else { return }
        fraction = newFraction
        translation.setCompareFraction(Double(newFraction))
    }

    // MARK: The walks' probe

    /// The column with the probe's reading of where it is laid out; the column itself in a
    /// build without the harness, and without a probe.
    @ViewBuilder
    private func probed(_ column: some View) -> some View {
        #if DEBUG || HARNESS
        column.wipeProbeHandle(probe)
        #else
        column
        #endif
    }

    /// The wipe with the element the walks read the probe from.
    @ViewBuilder
    private func withProbeReadout(_ wipe: some View) -> some View {
        #if DEBUG || HARNESS
        wipe.wipeProbeReadout(probe)
        #else
        wipe
        #endif
    }

    /// The finger asked for the line at `fraction`.
    private func tellProbe(asked fraction: CGFloat?) {
        #if DEBUG || HARNESS
        if let probe, let fraction {
            probe.fingerAsked(for: track.position(of: fraction))
        }
        #endif
    }

    private func tellProbeOfLift() {
        #if DEBUG || HARNESS
        probe?.lifted()
        #endif
    }

    /// After a turn or a resize, the line keeps its fraction unless the handle would leave the
    /// room the track allows: whole on the screen and clear of the sensor housing (8 pt inside
    /// the safe area's side).
    private func keepHandleInside() {
        move(to: track.clamped(fraction ?? CGFloat(translation.compareFraction)))
    }
}

enum ReaderTranslationWipeMetrics {
    /// The handle's diameter (the mockup's 45, on the 44 pt grid of the reader's controls).
    static let handleSize: CGFloat = 44
    /// The line's width.
    static let lineWidth: CGFloat = 3
    /// The labels' height.
    static let labelHeight: CGFloat = 26
    /// How far around the handle a finger still takes it: a square of 60 pt.
    static let touchMargin: CGFloat = 8
}

/// The line from the top of the engine's frame to its bottom, interrupted by the handle in the
/// middle. The line is the page's divider, not a control: white with a dark hairline on both
/// sides, which shows on white paper and on black panels alike, and takes no touches.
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
            .overlay {
                Rectangle().strokeBorder(.black.opacity(0.35), lineWidth: 0.5)
            }
            .frame(maxHeight: .infinity)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The handle: a glass circle with a left-and-right arrow, which the finger drags. VoiceOver
/// reads it as an adjustable control: swiping up or down moves the line by a tenth.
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

/// 原文 at the leading edge and 译文 at the trailing edge, at the top below Close: the original
/// is left of the line and the translation right of it, as drawn (`recommended/02`), whatever
/// the reading direction. A label the line reaches fades, so it never names the wrong side.
/// The labels are in the same words in every language, as Wall's pill is.
private struct ReaderTranslationWipeLabels: View {
    /// The line, across the engine's frame.
    let lineX: CGFloat
    /// The safe area's sides across the same frame: the labels are laid out inside them,
    /// which on a phone on its side is 62 pt from the frame's.
    let leading: CGFloat
    let trailing: CGFloat

    /// The room a label needs beside the line: its width and the edge inset.
    private static let room: CGFloat = 76

    private var showsOriginal: Bool { lineX > leading + Self.room }
    private var showsTranslated: Bool { lineX < trailing - Self.room }

    var body: some View {
        // A label that does not show is not there: a glass shape is taken out of its group,
        // not made transparent in it.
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
        // A drag moves the line with animations off; a label still fades.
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
