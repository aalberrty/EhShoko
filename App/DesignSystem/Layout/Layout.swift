import SwiftUI
import UIKit

// MARK: - FlowLayout

/// Wraps subviews left-to-right with cached `(lastWidth, frames, size)` and in-place line centering
/// so `placeSubviews` reuses `sizeThatFits`'s layout with zero extra array allocations.
struct FlowLayout: Layout {
    let spacing: CGFloat
    var lineSpacing: CGFloat?

    struct Cache {
        var idealSizes: [CGSize]
        var lastWidth: CGFloat = -1
        var frames: [CGRect] = []
        var size: CGSize = .zero
    }

    func makeCache(subviews: Subviews) -> Cache {
        Cache(idealSizes: subviews.map { $0.sizeThatFits(.unspecified) })
    }

    func updateCache(_ cache: inout Cache, subviews: Subviews) {
        cache.idealSizes = subviews.map { $0.sizeThatFits(.unspecified) }
        cache.lastWidth = -1
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        arrange(maxWidth: proposal.width ?? .infinity, subviews: subviews, cache: &cache)
        return cache.size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        arrange(maxWidth: bounds.width, subviews: subviews, cache: &cache)
        for index in subviews.indices {
            let frame = cache.frames[index]
            subviews[index].place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    private func arrange(maxWidth: CGFloat, subviews: Subviews, cache: inout Cache) {
        guard maxWidth != cache.lastWidth || cache.frames.count != subviews.count else { return }
        if cache.frames.count != subviews.count {
            cache.frames = Array(repeating: .zero, count: subviews.count)
        }
        let rowGap = lineSpacing ?? spacing
        var lineStart = 0
        var cursorX: CGFloat = 0
        var lineY: CGFloat = 0
        var lineHeight: CGFloat = 0
        var usedWidth: CGFloat = 0

        func centerLine(upTo end: Int) {
            for idx in lineStart..<end {
                cache.frames[idx].origin.y = lineY + (lineHeight - cache.frames[idx].height) / 2
            }
        }

        for index in subviews.indices {
            var itemSize = cache.idealSizes[index]
            if itemSize.width > maxWidth {
                itemSize = subviews[index].sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
                itemSize.width = min(itemSize.width, maxWidth)
            }
            if index > lineStart, cursorX + spacing + itemSize.width > maxWidth {
                centerLine(upTo: index)
                lineStart = index
                lineY += lineHeight + rowGap
                lineHeight = 0
            }
            let xPos = index == lineStart ? 0 : cursorX + spacing
            cache.frames[index] = CGRect(origin: CGPoint(x: xPos, y: lineY), size: itemSize)
            cursorX = xPos + itemSize.width
            lineHeight = max(lineHeight, itemSize.height)
            usedWidth = max(usedWidth, cursorX)
        }
        centerLine(upTo: subviews.count)
        cache.lastWidth = maxWidth
        cache.size = CGSize(width: usedWidth, height: lineY + lineHeight)
    }
}

// MARK: - ScrollViewPinch

/// Attaches a `UIPinchGestureRecognizer` to the enclosing `UIScrollView` for stepping grid density.
struct ScrollViewPinch: UIViewRepresentable {
    let onStep: (Int) -> Void

    static let apart: CGFloat = 1.3
    static let together: CGFloat = 0.77

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> AnchorView {
        context.coordinator.onStep = onStep
        let view = AnchorView()
        view.isUserInteractionEnabled = false
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ view: AnchorView, context: Context) { context.coordinator.onStep = onStep }
    static func dismantleUIView(_ view: AnchorView, coordinator: Coordinator) { coordinator.detach() }

    final class Coordinator: NSObject {
        var onStep: ((Int) -> Void)?
        private let recognizer = UIPinchGestureRecognizer()
        private var hasStepped = false

        override init() {
            super.init()
            recognizer.addTarget(self, action: #selector(pinched(_:)))
        }

        func attach(to scrollView: UIScrollView?) {
            guard recognizer.view !== scrollView else { return }
            detach()
            scrollView?.addGestureRecognizer(recognizer)
        }

        func detach() { recognizer.view?.removeGestureRecognizer(recognizer) }

        @objc private func pinched(_ recognizer: UIPinchGestureRecognizer) {
            switch recognizer.state {
            case .began:
                hasStepped = false
            case .changed where !hasStepped:
                if recognizer.scale >= ScrollViewPinch.apart {
                    hasStepped = true; onStep?(1)
                } else if recognizer.scale <= ScrollViewPinch.together {
                    hasStepped = true; onStep?(-1)
                }
            default:
                break
            }
        }
    }

    final class AnchorView: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { coordinator?.detach(); return }
            var ancestor = superview
            while let view = ancestor, !(view is UIScrollView) { ancestor = view.superview }
            coordinator?.attach(to: ancestor as? UIScrollView)
        }
    }
}

// MARK: - WaveForm, HitArea & HiddenBarTitle

struct WaveForm: View {
    let color: Color
    let amplitude: CGFloat
    var isReversed = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            Canvas { [color, amplitude, isReversed] context, size in
                let phase = timeline.date.timeIntervalSinceReferenceDate.remainder(dividingBy: 4)
                let offset = phase * size.width / 4
                let path = Self.wavePath(in: size, amplitude: amplitude)
                context.translateBy(x: isReversed ? -offset : offset, y: 0)
                context.fill(path, with: .color(color))
                context.translateBy(x: -size.width, y: 0)
                context.fill(path, with: .color(color))
                context.translateBy(x: size.width * 2, y: 0)
                context.fill(path, with: .color(color))
            }
        }
        .accessibilityHidden(true)
    }

    nonisolated private static func wavePath(in size: CGSize, amplitude: CGFloat) -> Path {
        Path { path in
            let mid = size.height / 2
            path.move(to: CGPoint(x: 0, y: mid))
            path.addCurve(
                to: CGPoint(x: size.width, y: mid),
                control1: CGPoint(x: size.width * 0.4, y: mid + amplitude),
                control2: CGPoint(x: size.width * 0.65, y: mid - amplitude)
            )
            path.addLine(to: CGPoint(x: size.width, y: size.height))
            path.addLine(to: CGPoint(x: 0, y: size.height))
        }
    }
}

nonisolated enum HitArea {
    static let inlineText = EdgeInsets(top: 15, leading: 0, bottom: 15, trailing: 0)
    static let shortWord = EdgeInsets(top: 15, leading: 8, bottom: 15, trailing: 8)
}

extension View {
    func hitAreaOutset(_ outset: EdgeInsets = HitArea.inlineText) -> some View {
        padding(outset).contentShape(.rect)
    }

    func hitAreaOutsetReturned(_ outset: EdgeInsets = HitArea.inlineText) -> some View {
        padding(EdgeInsets(
            top: -outset.top, leading: -outset.leading, bottom: -outset.bottom, trailing: -outset.trailing
        ))
    }

    func hiddenBarTitle(_ title: String) -> some View {
        navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Color.clear.frame(width: 1, height: 1).accessibilityHidden(true)
                }
            }
    }
}
