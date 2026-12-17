import CoreGraphics
import EhModels
import Foundation

/// Stages 5 and 6 for one page: its stored text drawn into patches.
///
/// Drawing always starts from the page's text as stored (`PageTranslation`: boxes as
/// fractions, no masks), also right after the text was made, so a page drawn again later
/// comes out the same with no detector, reader or translator loaded.
public enum PageDrawer {
    /// The blocks of a stored page in pixels of `page`, as the renderer takes them. A balloon
    /// carries its box alone: the renderer finds its interior from the page's pixels.
    public static func blocks(of translation: PageTranslation, on page: PageBitmap) -> [TextBlock] {
        let width = CGFloat(page.width), height = CGFloat(page.height)
        func rect(_ fraction: FractionalRect) -> CGRect {
            CGRect(
                x: CGFloat(fraction.x) * width, y: CGFloat(fraction.y) * height,
                width: CGFloat(fraction.width) * width, height: CGFloat(fraction.height) * height
            )
        }
        return translation.regions.map { region in
            TextBlock(
                box: rect(region.box), kind: region.kind, isVertical: region.isVertical, score: Float(region.score),
                balloon: region.balloonBox.map { Balloon(box: rect($0)) }, source: region.source,
                translation: region.translation
            )
        }
    }

    /// Erases and letters the translated blocks of `translation` on `page`.
    ///
    /// Text on artwork is repainted by `inpainter` when one is given and filled otherwise.
    /// Runs off the caller's actor, checks for cancellation between blocks and between tiles,
    /// and throws only `CancellationError`. `onDrawn` is `PageRenderer.render`'s.
    public static func draw(
        _ translation: PageTranslation, on page: PageBitmap, inpainter: (any Inpainter)? = nil,
        renderer: PageRenderer = PageRenderer(), onDrawn: @Sendable ([Patch]) -> Void = { _ in }
    ) async throws -> PageDrawing {
        let render = try await renderer.render(
            page: page, blocks: blocks(of: translation, on: page), inpainter: inpainter, onDrawn: onDrawn
        )
        return PageDrawing(render)
    }
}

/// A page's patches with what drawing them took.
public struct PageDrawing: Sendable, Equatable {
    /// One patch for each block that was drawn, in the order of the page's regions. Patches
    /// can overlap (two blocks in one balloon), so the order matters when they are shown.
    public var patches: [Patch]
    public var timings: RenderTimings
    /// Blocks on artwork that the repaint model repainted.
    public var repaintedBlocks: Int
    /// Blocks on artwork that the repaint model failed on and the fill erased instead.
    public var failedRepaints: Int

    public init(
        patches: [Patch], timings: RenderTimings = RenderTimings(), repaintedBlocks: Int = 0,
        failedRepaints: Int = 0
    ) {
        self.patches = patches
        self.timings = timings
        self.repaintedBlocks = repaintedBlocks
        self.failedRepaints = failedRepaints
    }

    init(_ render: PageRender) {
        self.init(
            patches: render.patches, timings: render.timings,
            repaintedBlocks: render.blocks.filter(\.isRepainted).count, failedRepaints: render.failedRepaints
        )
    }
}
