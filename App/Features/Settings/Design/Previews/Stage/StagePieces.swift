import SwiftUI

/// What each `StageDrawing` draws: the still previews' schematic functions, and the pieces
/// only the moving preview needs (`tools/schematics.py`, "pieces only the moving previews
/// use", and Shelf's Watched from `tools/anim.py`).
nonisolated enum StagePieces {
    static func draw(_ drawing: StageDrawing, in canvas: SchematicCanvas) {
        switch drawing {
        case .start(let style): StartSchematic.draw(canvas, style)
        case .watched: watched(canvas)
        case .list(let style, let top, let first, let columns):
            ListSchematic.rows(canvas, style, top: top, first: first, columns: columns)
        case .pushedList(let style): ListSchematic.alone(canvas, style)
        case .bar(let style, let selected, let place, let minimised, let index):
            BarSchematic.draw(canvas, style, selected: selected, place: place, minimised: minimised, index: index)
        case .gallery(let style): GallerySchematic.draw(canvas, style)
        case .readerPage(let style, let shrunk): ReaderSchematic.background(canvas, style, shrunk: shrunk)
        case .readerControls(let style): ReaderSchematic.controls(canvas, style)
        case .filmstrip: filmstrip(canvas)
        case .swipeActions(let y): swipeActions(canvas, y: y)
        case .openSheet: openSheet(canvas)
        }
    }

    /// Shelf's Watched after the tab is switched: a large title over rows with other covers.
    private static func watched(_ canvas: SchematicCanvas) {
        canvas.box(6, 12, 40, 7, canvas.palette.label, 1.5)
        ListSchematic.rows(canvas, .shelf, top: 26, first: 4)
    }

    /// Wall's filmstrip: eleven pages, the current one larger with a white edge.
    private static func filmstrip(_ canvas: SchematicCanvas) {
        var x: CGFloat = 4
        for page in 0..<11 {
            let isCurrent = page == 5
            let width: CGFloat = isCurrent ? 10 : 6.5
            let y: CGFloat = isCurrent ? 113 : 118
            if isCurrent {
                canvas.box(x - 1.1, y - 1.1, width + 2.2, width * 1.4 + 2.2, SchematicPalette.white, 2.1)
                canvas.box(x, y, width, width * 1.4, SchematicPalette.paper, 1)
            } else {
                canvas.box(x, y, width, width * 1.4, SchematicPalette.paper.opacity(0.85), 1)
            }
            x += width + 1.6
        }
    }

    /// Ledger's swipe actions on the row at `y`: Favourite in the tint, More in grey.
    private static func swipeActions(_ canvas: SchematicCanvas, y: CGFloat) {
        let palette = canvas.palette
        canvas.box(64, y, 18, 20.5, palette.accent, 0)
        canvas.box(70, y + 6, 6, 5, palette.onAccent, 2.5)
        canvas.box(68, y + 14, 10, 1.8, palette.onAccent)
        canvas.box(82, y, 18, 20.5, SchematicPalette.muted, 0)
        for dot in 0..<3 {
            canvas.circle(87.5 + CGFloat(dot) * 3, y + 7.5, 2, SchematicPalette.white)
        }
        canvas.box(86, y + 14, 10, 1.8, SchematicPalette.white)
    }

    /// Where Ledger's reader sheet pulled up starts: its height is the real open sheet's with
    /// the translation group (`LedgerSheetHeights(hasPages: true, showsTranslation: true)`, 504 pt
    /// at the default text size) and the safe area under it, 538 of an iPhone 17's 874 pt, so
    /// 98.5 of the stage's 160 units.
    static let openSheetTop: CGFloat = 61.5

    /// Ledger's reader sheet pulled up: its rows at the real sheet's proportions (one point is
    /// about 0.18 units): the page number, the slider, a strip, the translation group under its
    /// line, the reading group and four pills.
    private static func openSheet(_ canvas: SchematicCanvas) {
        let palette = canvas.palette
        let top = openSheetTop
        canvas.drop(0, top, 100, 160 - top, 9, dy: -1.5, strength: 1.2)
        canvas.box(0, top, 100, 160 - top, palette.surface, 9)
        canvas.box(44, top + 2.5, 12, 1.6, palette.tertiary)
        // The header, 22 to 66 pt from the top.
        canvas.box(8, top + 5.6, 26, 5, palette.label)
        canvas.box(70, top + 6.9, 22, 2.4, palette.tertiary)
        // The slider, to 102 pt; the strip, to 164 pt.
        ReaderSchematic.slider(canvas, x: 12, y: top + 14.5, width: 76)
        ReaderSchematic.strip(canvas, top: top + 20.3, count: 9, width: 5.5)
        // The translation group with its line, 164 to 286 pt.
        translationGroup(canvas, top: top + 30)
        // The reading group, 296 to 438 pt.
        openSheetGroup(canvas, top: top + 54.2)
        // The pills, 448 to 488 pt.
        for pill in 0..<4 {
            canvas.box(6 + CGFloat(pill) * 22.7, top + 82, 20, 7.3, palette.fill, 3.65)
        }
    }

    /// The open sheet's reading group, 142 pt tall: the reading direction as a segmented
    /// control, then Auto-play and Live Text, each with a symbol, its name and a switch.
    private static func openSheetGroup(_ canvas: SchematicCanvas, top: CGFloat) {
        let palette = canvas.palette
        canvas.card(6, top, 88, 26, palette.raised, 4)
        canvas.box(8.5, top + 1.6, 83, 5.9, palette.fill, 2.9)
        canvas.box(9, top + 2.1, 27.3, 4.9, palette.surface, 2.4)
        for (row, rowTop) in [top + 9.1, top + 17.5].enumerated() {
            canvas.rule(16, rowTop, 78)
            canvas.box(9.5, rowTop + 2.9, 3.4, 2.6, palette.secondary, 0.8)
            canvas.box(16, rowTop + 3.3, row == 0 ? 18 : 15, 1.8, palette.label)
            if row == 0 {
                canvas.box(66, rowTop + 3.3, 9, 1.8, palette.tertiary)
            }
            canvas.box(80, rowTop + 2.1, 10, 4.2, palette.fill, 2.1)
            canvas.circle(80.4, rowTop + 2.5, 3.4, SchematicPalette.white)
        }
    }

    /// The open sheet's translation group with Translate on, 122 pt tall: the group's name on
    /// a line of 26 pt, then one group holding "Translate to" with its symbol and switch (46 pt)
    /// and Original, Translated and Compare as a segmented control (50 pt), Translated chosen.
    private static func translationGroup(_ canvas: SchematicCanvas, top: CGFloat) {
        let palette = canvas.palette
        canvas.box(9, top + 1.6, 30, 1.6, palette.tertiary)
        let group = top + 4.8
        canvas.card(6, group, 88, 17.6, palette.raised, 4)
        canvas.box(9.5, group + 2.9, 3.4, 2.6, palette.secondary, 0.8)
        canvas.box(16, group + 3.3, 24, 1.8, palette.label)
        canvas.box(80, group + 2.1, 10, 4.2, palette.accent, 2.1)
        canvas.circle(86.2, group + 2.5, 3.4, SchematicPalette.white)
        let display = group + 8.4
        canvas.rule(16, display, 78)
        canvas.box(8.5, display + 1.6, 83, 5.9, palette.fill, 2.9)
        canvas.box(36.9, display + 2.1, 27.3, 4.9, palette.surface, 2.4)
    }

    /// The fingertip at its pose: a grey disc with a white edge, at the pose's strength. The
    /// generator's soft shadow under it is left out: previews draw no blur.
    static func fingertip(_ pose: LayerPose, in context: GraphicsContext) {
        guard pose.opacity > 0.001 else { return }
        let radius = Fingertip.diameter / 2 * pose.scale
        let disc = CGRect(x: pose.x - radius, y: pose.y - radius, width: radius * 2, height: radius * 2)
        let edge: CGFloat = 2 / 1.5
        context.fill(
            Path(ellipseIn: disc),
            with: .color(Color(.sRGB, red: 128 / 255, green: 128 / 255, blue: 134 / 255, opacity: 0.75 * pose.opacity))
        )
        // The edge lies outside the disc, as the generator's outer box shadow does, so the two
        // never overlap and need no layer to fade together.
        context.stroke(
            Path(ellipseIn: disc.insetBy(dx: -edge / 2, dy: -edge / 2)),
            with: .color(.white.opacity(0.75 * pose.opacity)),
            lineWidth: edge
        )
    }
}
