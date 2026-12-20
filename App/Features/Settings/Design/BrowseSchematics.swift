import EhModels
import SwiftUI

/// Browsing-flow schematics (navigation bars, start screens, lists, and galleries) drawn directly
/// into `SchematicCanvas` without instantiating feature views.
nonisolated extension SchematicCanvas {
    func draw(_ subject: DesignPreview.Subject) {
        switch subject {
        case .option(.bar, .bar(let bar)):
            drawBarBackground()
            drawBar(bar)
        case .option(.start, .style(let style)):
            drawStart(style)
        case .option(.list, .style(let style)):
            box(36, 6, 28, 3.6, .label)
            drawListRows(style, top: 15)
        case .option(.gallery, .style(let style)):
            drawGallery(style)
        case .option(.reader, .style(let style)):
            drawReaderBackground(style)
            drawReaderControls(style)
        case .option(.search, .style(let style)):
            drawSearch(style)
        case .option(.library, .style(let style)):
            drawLibrary(style)
        case .option(.look, .style):
            drawLook()
        case .firstScreen(let choices):
            let showsContinue = choices.bar != .tabs || choices.start == .shelf
            drawStart(choices.start, list: choices.list, showsContinue: showsContinue)
            drawBar(choices.bar)
        case .gallery(let choices):
            drawGallery(choices.gallery)
        case .reader(let choices):
            drawReaderBackground(choices.reader)
            drawReaderControls(choices.reader)
        default:
            break
        }
    }

    // MARK: - Navigation Bars

    private func drawBarBackground() {
        var y: CGFloat = 8
        while y < 150 {
            boxes([
                (6, y, 18, 24, .fill, 2.5),
                (29, y + 3, 50, 3.6, .fill, 1.2),
                (29, y + 9.5, 34, 3, .fill, 1.2),
                (29, y + 16, 22, 3, .fill, 1.2),
            ])
            y += 30
        }
    }

    /// `minimised` (tucked tabs) and `index` (Ledger's Index bar) are states shown in `PresetStage`.
    func drawBar(
        _ style: BarStyle, selected: Int = 0, place: Int = 0, minimised: Bool = false, index: Bool = false
    ) {
        fade(from: 112)
        switch style {
        case .tabs:
            drawTabsBar(selected: selected, minimised: minimised)
        case .command:
            drawCommandBar(place: place, index: index)
        }
    }

    private func drawTabsBar(selected: Int, minimised: Bool) {
        if minimised {
            // Minimised: the active tab stands alone with Continue inline beside it.
            chrome(6, 132, 18, 18, radius: 9)
            box(12.2, 138, 5.6, 5, .accent, radius: 1.5)
            chrome(27, 132, 48, 18, radius: 9)
            box(30.5, 135.5, 7, 10, .cover(1))
            box(40, 139.7, 20, 2.6, .label)
            ring(64, 136.5, 8.5, .accent, lineWidth: 1.3)
        } else {
            chrome(8, 117, 84, 11.5, radius: 5.8)
            box(11, 119.3, 5, 7, .cover(1), radius: 1)
            box(19, 120.2, 34, 2.6, .label)
            box(19, 124.6, 22, 2, .tertiary)
            ring(80.5, 118.8, 8, .accent, lineWidth: 1.3)
            chrome(8, 132, 66, 18, radius: 9)
            for item in 0..<4 {
                let x = 12 + CGFloat(item) * 15.3
                let isSelected = item == selected
                if isSelected {
                    box(x - 1.5, 134, 15, 14, .fill, radius: 7)
                }
                box(x + 3.2, 137, 5.6, 5, isSelected ? .accent : .label, radius: 1.5)
                box(x + 2, 144, 8, 1.6, isSelected ? .accent : .secondary)
            }
        }
        chrome(78, 132, 18, 18, radius: 9)
        ring(83.5, 137.5, 6, .label, lineWidth: 1.3)
    }

    private func drawCommandBar(place: Int, index: Bool) {
        if index {
            // On Ledger's Index, the field searches or pastes a link and the trailing button pastes.
            chrome(5, 132, 72, 18, radius: 9)
            ring(10, 138.2, 5.5, .secondary)
            box(18, 139.9, 34, 2.4, .tertiary)
            chrome(80, 132, 18, 18, radius: 9)
            box(86, 137, 6, 8, .label, radius: 1.5)
            return
        }
        chrome(5, 132, 31, 18, radius: 9)
        box(9, 138.5, 5, 5, .label, radius: place == 0 ? 1.5 : 2.5)
        box(16, 139.7, place == 0 ? 12 : 9, 2.6, .label)
        box(30, 140.2, 2.6, 1.6, .secondary)
        chrome(39, 132, 38, 18, radius: 9)
        ring(43, 138.2, 5.5, .secondary)
        box(51, 139.9, 19, 2.4, .tertiary)
        chrome(80, 132, 18, 18, radius: 9)
        boxes([
            (85, 138, 8, 1.4, .label, 1.2),
            (86.5, 141, 5, 1.4, .label, 1.2),
            (88, 144, 2, 1.4, .label, 1.2),
        ])
    }

    // MARK: - Start Screens

    func drawStart(_ style: DesignStyle, list: DesignStyle? = nil, showsContinue: Bool = true) {
        switch style {
        case .shelf:
            drawStartShelf(list: list ?? .shelf)
        case .wall:
            drawStartWall(list: list ?? .wall, showsContinue: showsContinue)
        case .ledger:
            drawStartLedger(showsContinue: showsContinue)
        }
    }

    private func drawStartShelf(list: DesignStyle) {
        circle(83, 10, 11, .fill)
        boxes([
            (6, 9, 24, 2.4, .tertiary, 1.2), (6, 14, 30, 7, .label, 1.5),
            (6, 27, 24, 4.5, .label, 1.2), (78, 28, 16, 3, .accent, 1.2),
            (6, 63, 30, 4.5, .label, 1.2), (78, 64, 16, 3, .accent, 1.2),
            (6, 113, 28, 4.5, .label, 1.2), (66, 112, 28, 7, .fill, 3.5), (70, 114.7, 18, 1.8, .accent, 1.2),
        ])
        for (offset, x) in [CGFloat(6), 58].enumerated() {
            boxes([
                (x, 35, 48, 22, .surface, 5),
                (x + 3, 38, 11, 16, .cover(offset + 1), 2),
                (x + 17, 39, 26, 3, .label, 1.2),
                (x + 17, 44, 18, 2.4, .tertiary, 1.2),
                (x + 17, 51, 24, 1.6, .fill, 1.2),
                (x + 17, 51, 10, 1.6, .accent, 1.2),
            ])
        }
        for item in 0..<5 {
            let x = 6 + CGFloat(item) * 23
            box(x, 71, 20, 28, .cover(item + 3), radius: 2.5)
            box(x, 101, 16, 2.4, .label)
            box(x, 105, 10, 2, .tertiary)
        }
        drawListRows(list, top: 123)
    }

    private func drawStartWall(list: DesignStyle, showsContinue: Bool) {
        if showsContinue {
            boxes([
                (4, 6, 92, 18, .surface, 6),
                (7, 9, 8.5, 12, .cover(1), 1.5),
                (19, 9.5, 14, 2, .tertiary, 1.2),
                (19, 13.5, 40, 3, .label, 1.2),
                (19, 19, 44, 1.6, .fill, 1.2),
                (19, 19, 18, 1.6, .accent, 1.2),
            ])
            circle(81, 9.5, 11, .accent)
        }
        drawListRows(list, top: showsContinue ? 28 : 6)
    }

    private func drawStartLedger(showsContinue: Bool) {
        box(6, 10, 26, 8, .label, radius: 1.5)
        circle(83, 9, 11, .fill)
        if showsContinue {
            card(5, 23, 90, 20, .raised, radius: 5)
            boxes([
                (8, 26.5, 9, 13, .cover(1), 1.5),
                (21, 27, 24, 2, .tertiary, 1.2),
                (21, 31, 44, 3.4, .label, 1.2),
                (21, 36.5, 26, 2.2, .tertiary, 1.2),
                (5, 41.6, 36, 1.4, .accent, 0),
            ])
            circle(80, 27.5, 11, .accent)
        }
        let top: CGFloat = showsContinue ? 48 : 23
        box(6, top, 12, 2.2, .tertiary)
        let sectionWidths: [CGFloat] = [26, 20, 23, 22, 19]
        for row in 0..<5 {
            let y = top + 5 + CGFloat(row) * 9
            box(7, y + 1.5, 4.5, 4.5, .accent)
            box(15, y + 2.2, sectionWidths[row], 3, .label)
            if row.isMultiple(of: 2) { box(74, y + 2.6, 14, 2.2, .tertiary) }
            rule(15, y + 8.5, 85)
        }
        box(6, top + 53, 20, 2.2, .tertiary)
        box(72, top + 53, 22, 2.2, .tertiary)
        drawFolderGrid(count: 4, top: top + 58, stepY: 12, cellHeight: 10, folderOffset: 1, nameWidths: [20])
        box(6, top + 85, 26, 2.2, .tertiary)
        box(78, top + 85, 10, 2.2, .accent)
        for row in 0..<2 {
            let y = top + 91 + CGFloat(row) * 9
            ring(7, y + 1, 4.5, .accent, lineWidth: 1.1)
            box(15, y + 2, row == 0 ? 46 : 58, 2.6, .secondary)
        }
    }

    // MARK: - Lists
}

nonisolated extension SchematicCanvas {
    func drawListRows(
        _ style: DesignStyle, top: CGFloat, first: Int = 0, folderFooter: Bool = false, columns: Int = 3
    ) {
        switch style {
        case .shelf: drawShelfRows(top: top, first: first, folderFooter: folderFooter)
        case .wall: drawWallRows(top: top, first: first, columns: columns)
        case .ledger: drawLedgerRows(top: top, first: first)
        }
    }

    private func drawShelfRows(top: CGFloat, first: Int, folderFooter: Bool) {
        var index = first
        var y = top
        while y < height {
            boxes([
                (6, y, 20, 28.5, .cover(index), 2.5),
                (31, y + 1, 56, 3.6, .label, 1.2),
                (31, y + 6.4, [38, 26, 44][index % 3], 3.6, .label, 1.2),
                (31, y + 12, 34, 2.6, .tertiary, 1.2),
                (31, y + 17, 15, 4.6, .categoryDim(index), 2.3),
                (48, y + 17, 8, 4.6, .fill, 2.3),
                (58, y + 17, 14, 4.6, .fill, 2.3),
            ])
            if folderFooter {
                circle(31, y + 24.3, 3, .folder(index + 1))
                box(36, y + 24.7, 30, 2.2, .tertiary)
            } else {
                box(31, y + 24.5, 17, 2.6, .star)
                box(51, y + 24.7, 26, 2.2, .tertiary)
            }
            rule(31, y + 31.3, 69)
            y += 34
            index += 1
        }
    }

    /// 7:10 cover columns: 2 columns (Large) show title + credit + facts; 3–4 (Medium) show title
    /// + facts; 5+ (Small) show borderless covers tightly packed.
    private func drawWallRows(top: CGFloat, first: Int, columns: Int) {
        let count = max(columns, 1)
        let width = (100 - 7 - CGFloat(count - 1) * 2.5) / CGFloat(count)
        let coverHeight = width * 10 / 7
        let isLarge = columns <= 2
        let hasCaption = columns < 5
        var index = first
        var y = top
        while y < height {
            for column in 0..<count {
                let x = 3.5 + CGFloat(column) * (width + 2.5)
                box(x, y, width, coverHeight, .cover(index), radius: 2.5)
                if hasCaption {
                    let titleWidth = width * [0.82, 0.68, 0.9][index % 3]
                    box(x, y + coverHeight + 1.8, titleWidth, isLarge ? 3.4 : 2.6, .label)
                    if isLarge { box(x, y + coverHeight + 7.2, width * 0.6, 2.4, .tertiary) }
                    box(x, y + coverHeight + (isLarge ? 11.5 : 5.9), 2.6, 2.6, .category(index), radius: 0.8)
                    box(x + 4, y + coverHeight + (isLarge ? 11.7 : 6.1), width * 0.55, 2, .tertiary)
                }
                index += 1
            }
            y += coverHeight + (hasCaption ? (isLarge ? 17.5 : 12.2) : 2.5)
        }
    }

    private func drawLedgerRows(top: CGFloat, first: Int) {
        box(6, top, 14, 2.2, .tertiary)
        var index = first
        var y = top + 5.5
        while y < height {
            boxes([
                (0, y, 1.3, 18.5, .category(index), 0),
                (4.5, y, 12.5, 17.8, .cover(index), 1.6),
                (21, y + 0.5, [30, 22, 36, 26][index % 4], 2.2, .tertiary, 1.2),
                (21, y + 4.6, [66, 58, 70, 52][index % 4], 3.4, .label, 1.2),
                (21, y + 14.2, 12, 2.4, .category(index), 1.2),
                (35, y + 14.3, 30, 2.2, .tertiary, 1.2),
            ])
            if index % 3 == 1 { box(21, y + 9.3, 34, 3.4, .label) }
            rule(21, y + 20, 79)
            y += 22.5
            index += 1
        }
    }

    // MARK: - Galleries

    func drawGallery(_ style: DesignStyle) {
        switch style {
        case .shelf: drawGalleryShelf()
        case .wall: drawGalleryWall()
        case .ledger: drawGalleryLedger()
        }
        drawGalleryDock(trailingDots: style == .wall)
    }

    private func drawGalleryShelf() {
        circle(6, 7, 11, .fill)
        boxes([
            (72, 7, 22, 11, .fill, 5.5),
            (6, 23, 30, 43, .cover(4), 3),
            (41, 24, 15, 4.6, .categoryDim(0), 2.3), (58, 24, 9, 4.6, .fill, 2.3),
            (41, 32, 50, 4.2, .label, 1.2), (41, 38.5, 38, 4.2, .label, 1.2),
            (41, 46, 40, 3, .accent, 1.2), (41, 61, 44, 2.4, .tertiary, 1.2),
            (6, 67.6, 82, 1.6, .tertiary, 1.2), (6, 70.2, 56, 1.6, .tertiary, 1.2),
            (6, 112, 22, 4.2, .label, 1.2),
        ])
        rule(0, 73, 100)
        rule(0, 90, 100)
        for figure in 0..<5 {
            let x = 5 + CGFloat(figure) * 19
            box(x + 3, 75, 10, 1.8, .tertiary)
            box(x + 2, 79, 12, 4.4, .label)
            box(x + 3.5, 85.5, 9, 1.8, .tertiary)
        }
        for tile in 0..<4 {
            let x = 5 + CGFloat(tile) * 23
            box(x, 94, 21, 13, .surface, radius: 4)
            box(x + 8, 96.5, 5, 4.5, .accent, radius: 1.5)
            box(x + 5, 103, 11, 1.8, .accent)
        }
        for page in 0..<6 { card(6 + CGFloat(page) * 17, 119, 15, 21, .paper, radius: 1.5) }
    }

    private func drawGalleryWall() {
        let colors = [SchematicPalette.wallBackdropCover, SchematicPalette.wallBackdropMid, palette.ground] as CFArray
        if let gradient = CGGradient(colorsSpace: SchematicPalette.srgb, colors: colors, locations: [0, 0.55, 1]) {
            context.saveGState()
            context.clip(to: CGRect(x: 0, y: 0, width: 100, height: 74))
            // A 160° gradient across the 100 × 74 backdrop runs between these two endpoints.
            context.drawLinearGradient(
                gradient, start: CGPoint(x: 32.3, y: -11.8), end: CGPoint(x: 67.7, y: 85.8),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
            context.restoreGState()
        }
        drop(CGRect(x: 32, y: 10, width: 36, height: 51), radius: 3, offsetY: 2.5, strength: 1.4)
        box(32, 10, 36, 51, .cover(4), radius: 3)
        chrome(5, 7, 12, 12, radius: 6)
        chrome(83, 7, 12, 12, radius: 6)
        boxes([
            (0, 64, 100, 96, .ground, 8), (44, 66.5, 12, 1.6, .tertiary, 1.2),
            (6, 72, 70, 4.6, .label, 1.2), (6, 78.8, 42, 4.6, .label, 1.2),
            (6, 86.5, 46, 3, .label, 1.2), (6, 92.3, 2.6, 2.6, .category(0), 0.8),
            (10.5, 92.4, 60, 2.4, .tertiary, 1.2), (6, 118, 12, 2.2, .tertiary, 1.2),
        ])
        for action in 0..<5 {
            let x = 7 + CGFloat(action) * 18
            circle(x, 99, 11, .surface)
            box(x + 1.5, 112, 8, 1.8, .tertiary)
        }
        var x: CGFloat = 6
        for (chip, width) in [CGFloat(22), 26, 17].enumerated() {
            box(x, 123, width, 6.5, .surface, radius: 3.3)
            circle(x + 2, 125.2, 2.2, .namespace(chip))
            box(x + 6, 125.4, width - 9.5, 1.8, .tertiary)
            x += width + 2.5
        }
        box(x, 123, 12, 6.5, .surface, radius: 3.3)
        box(x + 3, 125.4, 6, 1.8, .tertiary)
    }

    private func drawGalleryLedger() {
        circle(6, 7, 11, .fill)
        boxes([
            (72, 7, 22, 11, .fill, 5.5),
            (6, 23, 30, 2.2, .category(0), 1.2), (6, 28, 54, 5, .label, 1.2),
            (6, 35.5, 44, 5, .label, 1.2), (6, 44, 40, 3, .accent, 1.2),
            (6, 50, 56, 2.2, .tertiary, 1.2), (6, 54, 40, 2.2, .tertiary, 1.2),
        ])
        drop(CGRect(x: 70, y: 23, width: 24, height: 34), radius: 2, offsetY: 1)
        box(70, 23, 24, 34, .cover(4), radius: 2)
        let facts: [CGFloat] = [26, 20, 30, 24, 28, 22, 24, 18]
        for row in 0..<4 {
            let y = 62 + CGFloat(row) * 9.5
            rule(6, y, 88)
            for column in 0..<2 {
                let x: CGFloat = column == 0 ? 6 : 53
                box(x, y + 2, 12, 1.8, .tertiary)
                box(x, y + 5, facts[row * 2 + column], 3, .label)
            }
        }
        verticalRule(50, 62, 38)
        rule(6, 100, 88)
        box(6, 104, 16, 2.2, .tertiary)
        box(84, 104, 10, 2.2, .accent)
        let tagWidths: [CGFloat] = [62, 40, 66, 52]
        for line in 0..<4 {
            let y = 109.5 + CGFloat(line) * 8.6
            box(6, y + 0.5, 12, 2, .namespace(line))
            box(24, y, tagWidths[line], 2.8, .label)
            if line == 2 { box(24, y + 4.3, 44, 2.8, .label) }
            rule(6, y + (line == 2 ? 9.5 : 6), 88)
        }
    }

    private func drawGalleryDock(trailingDots: Bool) {
        fade(from: 124)
        chrome(6, 139, 15, 15, radius: 7.5)
        box(10.5, 144, 6, 5, .label, radius: 2.5)
        drop(CGRect(x: 24, y: 139, width: 52, height: 15), radius: 7.5, offsetY: 1.2)
        box(24, 139, 52, 15, .accent, radius: 7.5)
        box(36, 145.2, 28, 2.8, .onAccent)
        chrome(79, 139, 15, 15, radius: 7.5)
        if trailingDots {
            for dot in 0..<3 { circle(82.3 + CGFloat(dot) * 3.2, 145.5, 2, .label) }
        } else {
            box(83, 143.5, 7, 5.5, .label, radius: 1.8)
        }
    }
}
