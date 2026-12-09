import CoreGraphics
import CoreText
import Foundation

/// The page the device check translates: drawn here, from invented text, so where each piece
/// of text is and what it says are known by construction. The answer key (`items`) is the
/// drawing's own input.
///
/// Five balloons of vertical dialogue and one note on screentone, inside four panels, on a
/// page of 1000 × 1400 pixels. The note stands on artwork, so the repaint model loads and its
/// memory is part of what the check measures; the grade counts the balloons alone
/// (`CheckPageGrade`).
///
/// It is lettered in the app's own Noto Sans SC (`FontLibrary.BundledFont.dialogue`): its
/// GB2312 subset holds every hiragana and katakana, and the text uses kana only, whose forms
/// are the same in Japanese. Since the font is the app's own file and not a system font, every
/// device, every system version and the Mac's opt-in test draw the same page.
public struct CheckPage: Sendable {
    public let bitmap: PageBitmap
    public let items: [CheckPageItem]

    public static let width = 1000
    public static let height = 1400

    /// Draws the page off the caller's actor: a few milliseconds of Core Graphics and Core Text.
    @concurrent
    public static func draw() async throws -> CheckPage {
        try make()
    }

    /// Draws on the calling thread.
    static func make() throws -> CheckPage {
        guard let descriptor = FontLibrary.bundledDescriptor(.dialogue) else { throw CheckPageError.noFont }
        let lettering = CheckPageLayout.lettering(font: CTFontCreateWithFontDescriptor(descriptor, CheckPageLayout.fontSize, nil))
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bytesPerRow = width * 4
        var pixels = Data(count: bytesPerRow * height)
        let drawn = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(
                data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                space: space, bitmapInfo: PageBitmap.bitmapInfo.rawValue
            ) else { return false }
            // Drawn top down, as the key's boxes are measured.
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: 1, y: -1)
            CheckPageDrawing(context: context, items: lettering.items, outlines: lettering.outlines).drawPage()
            return true
        }
        guard drawn else { throw CheckPageError.noContext }
        let bitmap = try PageBitmap(
            width: width, height: height, originalWidth: width, originalHeight: height, pixels: pixels, colorSpace: space
        )
        return CheckPage(bitmap: bitmap, items: lettering.items)
    }
}

/// One piece of text on the check page, as drawn.
public struct CheckPageItem: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        /// Dialogue in a balloon.
        case balloon
        /// A note standing on the artwork, no balloon round it.
        case note
    }

    public var kind: Kind
    /// The text as it reads, columns right to left, each top to bottom.
    public var text: String
    /// The columns, right to left, as drawn.
    public var columns: [String]
    /// Every column's cells together, in page pixels, top left origin.
    public var textBox: CGRect
    /// Each column's ink, right to left: the box of its glyphs' outlines, in page pixels. A
    /// detector's boxes and the patches are measured against it: a detector that boxes each
    /// column tight to its ink has found the whole balloon, though it leaves the cells' margins
    /// and the gap between the columns.
    public var ink: [CGRect]
    /// The balloon's box for a balloon; the note's text box grown by its margin otherwise.
    /// A patch of this item lies inside it.
    public var area: CGRect
}

public enum CheckPageError: Error, Equatable {
    /// The bundled font could not be read.
    case noFont
    case noContext
}

/// Where everything on the check page is.
enum CheckPageLayout {
    /// The size of the lettering, in pixels: what a printed page scanned at this width has.
    static let fontSize: CGFloat = 30
    /// The height and width of one character's cell in a column.
    static let cell: CGFloat = 34
    /// The space between two columns.
    static let columnGap: CGFloat = 8
    /// What a balloon leaves round its text.
    static let balloonMargin = CGSize(width: 34, height: 42)
    /// What the note's area leaves round its text.
    static let noteMargin: CGFloat = 12

    /// The four panels: two above, two below.
    static let panels: [CGRect] = [
        CGRect(x: 40, y: 40, width: 450, height: 640),
        CGRect(x: 510, y: 40, width: 450, height: 640),
        CGRect(x: 40, y: 700, width: 360, height: 660),
        CGRect(x: 420, y: 700, width: 540, height: 660),
    ]

    /// The screentone the note stands on: the whole of the bottom left panel, so that it ends
    /// at the panel's border. A tone that ended inside a panel, against white, had its edge
    /// read as a column of text by v4s on the Mac's GPU.
    static let tone = panels[2]

    /// Each piece of text: its columns (right to left) and the top right corner of its first
    /// column. All of it invented for this page, kana only.
    static let pieces: [(kind: CheckPageItem.Kind, columns: [String], topRight: CGPoint)] = [
        (.balloon, ["きょうはいい", "てんきだね"], CGPoint(x: 900, y: 120)),
        (.balloon, ["あしたも", "あそぼうよ"], CGPoint(x: 400, y: 110)),
        (.balloon, ["そのほんを", "かしてくれる"], CGPoint(x: 640, y: 400)),
        (.balloon, ["ちょっとまって", "すぐいくから"], CGPoint(x: 880, y: 780)),
        (.balloon, ["ありがとう", "またあした"], CGPoint(x: 600, y: 990)),
        (.note, ["そのひのよる"], CGPoint(x: 250, y: 860)),
    ]

    /// The answer key and the outlines of every glyph, lettered in `font`: each column's ink is
    /// the box of the outlines drawn for it.
    static func lettering(font: CTFont) -> (items: [CheckPageItem], outlines: CGPath) {
        let outlines = CGMutablePath()
        let items = pieces.map { piece in
            let box = textBox(columns: piece.columns, topRight: piece.topRight)
            let area = switch piece.kind {
            case .balloon: balloon(around: box)
            case .note: box.insetBy(dx: -noteMargin, dy: -noteMargin)
            }
            let columns = piece.columns.enumerated().map { column, text in
                CheckPageLettering.outline(of: text, column: column, in: box, font: font)
            }
            for column in columns { outlines.addPath(column) }
            return CheckPageItem(
                kind: piece.kind, text: piece.columns.joined(), columns: piece.columns, textBox: box,
                ink: columns.map(\.boundingBoxOfPath), area: area
            )
        }
        return (items, outlines)
    }

    /// The box of the columns' cells: the first column's right edge at `topRight`.
    static func textBox(columns: [String], topRight: CGPoint) -> CGRect {
        let longest = columns.map(\.count).max() ?? 0
        let width = CGFloat(columns.count) * cell + CGFloat(max(0, columns.count - 1)) * columnGap
        return CGRect(x: topRight.x - width, y: topRight.y, width: width, height: CGFloat(longest) * cell)
    }

    /// The cell of the `index`-th character of column `column`.
    static func cell(column: Int, index: Int, in box: CGRect) -> CGRect {
        let x = box.maxX - CGFloat(column + 1) * cell - CGFloat(column) * columnGap
        return CGRect(x: x, y: box.minY + CGFloat(index) * cell, width: cell, height: cell)
    }

    /// The balloon round a text box: an ellipse round the box and its margin. Its radii are
    /// the margin's half sides times 1.2; with the margin, that holds the text's corners for
    /// every piece of this page (a test checks it), and the balloon still fits its panel.
    static func balloon(around box: CGRect) -> CGRect {
        let half = CGSize(width: box.width / 2 + balloonMargin.width, height: box.height / 2 + balloonMargin.height)
        let radii = CGSize(width: half.width * 1.2, height: half.height * 1.2)
        return CGRect(x: box.midX - radii.width, y: box.midY - radii.height, width: radii.width * 2, height: radii.height * 2)
    }
}

/// The drawing of the check page into a context whose origin is the top left.
private struct CheckPageDrawing {
    let context: CGContext
    let items: [CheckPageItem]
    let outlines: CGPath

    private typealias Layout = CheckPageLayout

    func drawPage() {
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: CheckPage.width, height: CheckPage.height))
        drawTone()
        context.setStrokeColor(gray: 0, alpha: 1)
        context.setLineWidth(4)
        for panel in Layout.panels { context.stroke(panel) }
        for item in items where item.kind == .balloon {
            context.setFillColor(gray: 1, alpha: 1)
            context.fillEllipse(in: item.area)
            context.setLineWidth(3)
            context.strokeEllipse(in: item.area)
        }
        context.setFillColor(gray: 0, alpha: 1)
        context.addPath(outlines)
        context.fillPath()
    }

    /// A screentone of grey dots with a soft shade across it: artwork that is not flat, so the
    /// note on it is repainted and not filled.
    private func drawTone() {
        let tone = Layout.tone
        context.saveGState()
        context.clip(to: tone)
        let colors = [CGColor(gray: 0.62, alpha: 1), CGColor(gray: 0.86, alpha: 1)] as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceGray(), colors: colors, locations: [0, 1]) {
            context.drawLinearGradient(
                gradient, start: CGPoint(x: tone.minX, y: tone.minY), end: CGPoint(x: tone.maxX, y: tone.maxY), options: []
            )
        }
        context.setFillColor(gray: 0.35, alpha: 1)
        var y = tone.minY
        var row = 0
        while y < tone.maxY {
            var x = tone.minX + (row.isMultiple(of: 2) ? 0 : 4)
            while x < tone.maxX {
                context.fillEllipse(in: CGRect(x: x, y: y, width: 3, height: 3))
                x += 8
            }
            y += 7
            row += 1
        }
        context.restoreGState()
    }
}

/// The glyphs of the check page's columns.
enum CheckPageLettering {
    private typealias Layout = CheckPageLayout

    /// The outlines of one column, in page pixels. Each character on its own in the font's
    /// vertical form, its em square centred in its cell: placed by the font's vertical
    /// translations, as the typesetter places a column's glyphs. Not through `CTLineDraw`,
    /// which turns vertical forms a quarter for a frame that turns them back.
    static func outline(of text: String, column: Int, in box: CGRect, font: CTFont) -> CGPath {
        let outlines = CGMutablePath()
        let attributes: [CFString: Any] = [kCTFontAttributeName: font, kCTVerticalFormsAttributeName: true]
        for (index, character) in text.enumerated() {
            let cell = Layout.cell(column: column, index: index, in: box)
            let top = cell.minY + (cell.height - Layout.fontSize) / 2
            guard let string = CFAttributedStringCreate(nil, String(character) as CFString, attributes as CFDictionary)
            else { continue }
            for run in Typesetter.runs(of: CTLineCreateWithAttributedString(string)) {
                let runFont = Typesetter.font(of: run, default: font)
                let count = CTRunGetGlyphCount(run)
                var glyphs = [CGGlyph](repeating: 0, count: count)
                CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
                var translations = [CGSize](repeating: .zero, count: count)
                CTFontGetVerticalTranslationsForGlyphs(runFont, glyphs, &translations, count)
                for (glyph, translation) in zip(glyphs, translations) {
                    // Glyph space is y up, the page y down: the vertical origin at the top of
                    // the cell's em square.
                    var transform = CGAffineTransform(
                        a: 1, b: 0, c: 0, d: -1, tx: cell.midX + translation.width, ty: top - translation.height
                    )
                    if let outline = CTFontCreatePathForGlyph(runFont, glyph, &transform) { outlines.addPath(outline) }
                }
            }
        }
        return outlines
    }
}
