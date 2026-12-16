import SwiftUI

/// Wraps its subviews into lines, left to right, like words in a paragraph.
///
/// It measures once per layout pass from cached ideal sizes. Items within a line are centred
/// vertically. A subview wider than the container is offered the container's width, so a chip
/// with `lineLimit(1)` truncates instead of overflowing.
struct FlowLayout: Layout {
    let spacing: CGFloat
    /// `spacing` without a value.
    var lineSpacing: CGFloat?

    struct Cache {
        var idealSizes: [CGSize]
    }

    func makeCache(subviews: Subviews) -> Cache {
        Cache(idealSizes: subviews.map { $0.sizeThatFits(.unspecified) })
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        arrange(maxWidth: proposal.width ?? .infinity, subviews: subviews, cache: cache).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        let arrangement = arrange(maxWidth: bounds.width, subviews: subviews, cache: cache)
        for (subview, frame) in zip(subviews, arrangement.frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    private struct Arrangement {
        /// Relative to the layout's origin.
        var frames: [CGRect]
        var size: CGSize
    }

    private func arrange(maxWidth: CGFloat, subviews: Subviews, cache: Cache) -> Arrangement {
        var frames = [CGRect](repeating: .zero, count: subviews.count)
        var line: [(index: Int, size: CGSize, x: CGFloat)] = []
        var cursorX: CGFloat = 0
        var lineY: CGFloat = 0
        var lineHeight: CGFloat = 0
        var usedWidth: CGFloat = 0

        func commitLine() {
            for item in line {
                let y = lineY + (lineHeight - item.size.height) / 2
                frames[item.index] = CGRect(origin: CGPoint(x: item.x, y: y), size: item.size)
            }
        }

        for index in subviews.indices {
            var size = cache.idealSizes[index]
            if size.width > maxWidth {
                size = subviews[index].sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
                size.width = min(size.width, maxWidth)
            }
            if !line.isEmpty, cursorX + spacing + size.width > maxWidth {
                commitLine()
                line.removeAll(keepingCapacity: true)
                lineY += lineHeight + (lineSpacing ?? spacing)
                lineHeight = 0
            }
            let x = line.isEmpty ? 0 : cursorX + spacing
            line.append((index, size, x))
            cursorX = x + size.width
            lineHeight = max(lineHeight, size.height)
            usedWidth = max(usedWidth, cursorX)
        }
        commitLine()
        return Arrangement(frames: frames, size: CGSize(width: usedWidth, height: lineY + lineHeight))
    }
}
