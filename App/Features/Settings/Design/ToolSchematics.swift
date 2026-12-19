import EhModels
import SwiftUI

/// Reader, search, library, and look schematics drawn directly into `SchematicCanvas`.
nonisolated extension SchematicCanvas {
    // MARK: - Readers

    /// `shrunk` fits the page above Ledger's pulled-up reader sheet (`StagePieces.openSheetTop`).
    func drawReaderBackground(_ style: DesignStyle, shrunk: Bool = false) {
        box(0, 0, 100, 160, .readerBackground, radius: 0)
        let pageRect: CGRect = switch style {
        case .shelf: CGRect(x: 8, y: 22, width: 84, height: 112)
        case .wall: CGRect(x: 8, y: 24, width: 84, height: 112)
        case .ledger:
            shrunk ? CGRect(x: 30.3, y: 10, width: 39.4, height: 47.5)
                : CGRect(x: 8, y: 18, width: 84, height: 100)
        }
        let (x, y, width, pageHeight) = (pageRect.minX, pageRect.minY, pageRect.width, pageRect.height)
        box(x, y, width, pageHeight, .paper, radius: 0)
        let panels = [
            CGRect(x: x + 3, y: y + 3, width: width - 6, height: pageHeight * 0.32),
            CGRect(x: x + 3, y: y + 5 + pageHeight * 0.32, width: width * 0.42, height: pageHeight * 0.28),
            CGRect(
                x: x + 5 + width * 0.42, y: y + 5 + pageHeight * 0.32,
                width: width * 0.58 - 8, height: pageHeight * 0.28
            ),
            CGRect(x: x + 3, y: y + 7 + pageHeight * 0.6, width: width - 6, height: pageHeight * 0.4 - 10),
        ]
        for (index, panel) in panels.enumerated() {
            box(panel.minX, panel.minY, panel.width, panel.height, .panel(index), radius: 0)
            outline(panel, radius: 0, .ink, lineWidth: 0.7)
        }
        circle(x + width * 0.68, y + 8, 12, .white)
        ring(x + width * 0.68, y + 8, 12, .ink, lineWidth: 0.7)
        circle(x + width * 0.2, y + pageHeight * 0.68, 11, .white)
        ring(x + width * 0.2, y + pageHeight * 0.68, 11, .ink, lineWidth: 0.7)
    }

    func drawReaderControls(_ style: DesignStyle) {
        chrome(6, 7, 11, 11, radius: 5.5)
        switch style {
        case .shelf:
            chrome(20, 7, 50, 11, radius: 5.5)
            box(31, 9.8, 28, 2.4, .label)
            box(37, 13.6, 16, 1.8, .tertiary)
            chrome(73, 7, 21, 11, radius: 5.5)
            chrome(5, 111, 90, 43, radius: 9)
            readerStrip(top: 115, count: 9)
            readerSlider(x: 14, y: 131, width: 72)
            for button in 0..<4 {
                let x = 12 + CGFloat(button) * 20.5
                box(x + 4, 138, 6, 5.5, .label, radius: 1.5)
                box(x, 146, 14, 1.8, .secondary)
            }
        case .wall:
            chrome(6, 138, 16, 16, radius: 8)
            box(9.6, 141.6, 5.6, 5.2, .label)
            box(12.8, 144.8, 5.6, 5.2, .tertiary)
            chrome(25, 138, 51, 16, radius: 8)
            box(29.5, 143.5, 7, 4.5, .label)
            box(38, 144.8, 6, 2.6, .tertiary)
            for tick in 0..<8 { box(48 + CGFloat(tick) * 3, 144, 0.7, 4, .tertiary, radius: 0) }
            box(59, 141.5, 1.6, 9, .accent, radius: 0.8)
            chrome(79, 138, 16, 16, radius: 8)
            for dot in 0..<3 { circle(82.8 + CGFloat(dot) * 3.2, 145, 2, .label) }
        case .ledger:
            drop(CGRect(x: 3, y: 121, width: 94, height: 37), radius: 9, offsetY: -1.5, strength: 1.2)
            boxes([
                (3, 121, 94, 37, .surface, 9),
                (44, 123.5, 12, 1.6, .tertiary, 1.2),
                (9, 141, 12, 6, .label, 1.2),
                (22.5, 143, 9, 3, .tertiary, 1.2),
            ])
            readerSlider(x: 12, y: 131, width: 76)
            circle(52, 138.5, 11.5, .fill)
            box(54.6, 141.2, 3.8, 3.4, .label, radius: 1)
            box(57.3, 144, 3.8, 3.4, .label, radius: 1)
            for button in 0..<2 {
                let x = 66 + CGFloat(button) * 14
                circle(x, 138.5, 11.5, .fill)
                box(x + 3.5, 142.3, 4.5, 4, .label)
            }
        }
    }

    func readerStrip(top: CGFloat, count: Int = 7, width: CGFloat = 6) {
        var x = (100 - (CGFloat(count) * (width + 1.5) + 3)) / 2
        for item in 0..<count {
            let isCurrent = item == count / 2
            let itemWidth = isCurrent ? width + 3 : width
            let y = top - (isCurrent ? 1.5 : 0)
            if isCurrent {
                box(x - 1.1, y - 1.1, itemWidth + 2.2, itemWidth * 1.4 + 2.2, .accent, radius: 2.1)
            }
            box(x, y, itemWidth, itemWidth * 1.4, isCurrent ? .paper : .paper75, radius: 1)
            x += itemWidth + 1.5
        }
    }

    func readerSlider(x: CGFloat, y: CGFloat, width: CGFloat) {
        let thumb = CGRect(x: x + width * 0.45 - 4, y: y - 2.3, width: 8.5, height: 6.4)
        box(x, y, width, 1.8, .fill, radius: 0.9)
        box(x + width * 0.45, y, width * 0.55, 1.8, .accent, radius: 0.9)
        drop(thumb, radius: 3.2, offsetY: 0.6, strength: 1.4)
        box(thumb.minX, thumb.minY, thumb.width, thumb.height, .white, radius: 3.2)
    }

    // MARK: - Search

    func drawSearch(_ style: DesignStyle) {
        switch style {
        case .shelf: drawSearchShelf()
        case .wall: drawSearchWall()
        case .ledger: drawSearchLedger()
        }
        drawKeyboard()
    }

    private func drawSearchShelf() {
        box(6, 8, 88, 10, .fill, radius: 5)
        drop(CGRect(x: 7.3, y: 9.3, width: 28, height: 7.4), radius: 3.7, offsetY: 0.5)
        boxes([
            (7.3, 9.3, 28, 7.4, .raised, 3.7),
            (13, 12, 16, 2.2, .label, 1.2), (43, 12, 16, 2.2, .secondary, 1.2), (72, 12, 14, 2.2, .secondary, 1.2),
            (6, 24, 26, 2.2, .tertiary, 1.2), (84, 24, 10, 2.2, .accent, 1.2), (6, 43.5, 22, 2.2, .tertiary, 1.2),
        ])
        var x: CGFloat = 6
        for width in [CGFloat(34), 40, 30] {
            box(x, 29.5, width, 8, .surface, radius: 4)
            box(x + 2.5, 32, 3, 3, .accent, radius: 0.8)
            x += width + 2.5
        }
        ring(18.6, 49.8, 3.4, .secondary, lineWidth: 0.8)
        box(25, 50, 34, 3.4, .label)
        rule(25, 57.5, 75)
        for row in 1..<4 {
            drawSearchSuggestion(y: 50 + CGFloat(row) * 10.5, index: row - 1)
            if row < 3 { rule(25, 57.5 + CGFloat(row) * 10.5, 75) }
        }
        chrome(5, 96, 12, 12, radius: 6)
        chrome(20, 96, 58, 12, radius: 6)
        ring(23, 100.3, 3.4, .secondary, lineWidth: 0.8)
        boxes([
            (28, 98.5, 21, 7, .accent, 2.5),
            (30.5, 101, 15, 2, .white90, 1),
            (51, 99.5, 0.8, 5, .accent, 0.4),
        ])
        chrome(81, 96, 12, 12, radius: 6)
    }

    private func drawSearchWall() {
        var cover = 0
        for y in [CGFloat(4), 58] {
            for column in 0..<3 {
                box(3.5 + CGFloat(column) * 31.8, y, 29.3, 41.8, .coverDim(cover), radius: 2.5)
                cover += 1
            }
        }
        box(6, 32.5, 26, 2.2, .tertiary)
        box(86, 32.5, 8, 2.2, .accent)
        var x: CGFloat = 6
        for width in [CGFloat(40), 46] {
            box(x, 37, width, 8, .fill, radius: 4)
            box(x + 2.5, 39.5, 3, 3, .accent, radius: 0.8)
            x += width + 2.5
        }
        rule(6, 48.1, 88)
        for (index, width) in [CGFloat(4.4), 3, 1.6].enumerated() {
            box(19.8 - width / 2, 50.6 + CGFloat(index) * 1.3, width, 0.7, .secondary, radius: 0.35)
        }
        box(25, 51, 13, 3.4, .label)
        box(76, 51.6, 18, 2.4, .tertiary)
        for row in 0..<4 {
            let y = 60.5 + CGFloat(row) * 9.5
            if row < 3 { rule(6, y - 2.9, 88) }
            drawSearchSuggestion(y: y, index: row, highlighted: row == 3)
        }
        chrome(5, 97, 74, 12, radius: 6)
        ring(9.5, 101.3, 3.4, .secondary, lineWidth: 0.8)
        boxes([
            (13.6, 102.6, 1.8, 0.8, .secondary, 0.4),
            (17, 99.5, 21, 7, .tokenGrey, 2.5),
            (19.5, 102, 15, 2, .white90, 1),
            (40, 100.5, 0.8, 5, .accent, 0.4),
        ])
        chrome(82, 97, 12, 12, radius: 6)
        let cross = CGRect(x: 85.8, y: 102.6, width: 4.4, height: 0.8)
        for degrees in [45.0, -45.0] {
            rotated(degrees, about: cross) {
                $0.box(cross.minX, cross.minY, cross.width, cross.height, .label, radius: 0.4)
            }
        }
    }

    private func drawSearchLedger() {
        chrome(73, 3, 21, 7, radius: 3.5)
        box(77.5, 5.4, 12, 2.2, .accent)
        box(6, 13, 26, 6.5, .label, radius: 1.5)
        card(5, 23, 90, 12, .raised, radius: 4.5)
        boxes([
            (9, 26.75, 4.5, 4.5, .accent, 1.5), (17, 26, 30, 2.8, .label, 1.2),
            (17, 30.3, 36, 2.2, .tertiary, 1.2), (77, 25.75, 14, 6.5, .accent, 3.25),
            (6, 38.5, 10, 2, .tertiary, 1.2),
        ])
        let namespaceWidths: [CGFloat] = [16, 11, 14]
        let tagWidths: [CGFloat] = [26, 26, 34]
        for row in 0..<3 {
            let y = 43.5 + CGFloat(row) * 8
            box(6, y + 0.6, namespaceWidths[row], 2.2, .namespace(row))
            box(27, y, tagWidths[row], 3.2, .label)
            box(74, y + 0.5, 20, 2.4, .tertiary)
            if row < 2 { rule(6, y + 6.2, 94) }
        }
        boxes([
            (6, 66.5, 11, 2, .tertiary, 1.2), (6.5, 71, 2.8, 4, .secondary, 0.6), (13, 71.7, 52, 2.6, .secondary, 1.2),
            (6, 77.5, 12, 2, .tertiary, 1.2), (86, 77.5, 8, 2, .accent, 1.2), (13, 82.2, 44, 3, .label, 1.2),
        ])
        ring(6.2, 81.8, 3.6, .secondary, lineWidth: 0.8)
        chrome(5, 88.5, 74, 11, radius: 5.5)
        ring(9, 92.4, 3.2, .secondary, lineWidth: 0.8)
        boxes([
            (13, 93.5, 2.4, 1.2, .secondary, 0.4), (17.5, 90.7, 22, 6.6, .accent, 2.5),
            (20, 93, 16, 2, .white90, 1), (42, 92.6, 6, 2.8, .label, 1.2), (49, 91.7, 0.8, 5, .accent, 0.4),
        ])
        chrome(82, 88.5, 12, 11, radius: 5.5)
        for (index, width) in [CGFloat(5), 3.6, 2.2].enumerated() {
            box(88 - width / 2, 91.9 + CGFloat(index) * 1.7, width, 0.7, .label, radius: 0.35)
        }
        var x: CGFloat = 3
        for width in [CGFloat(17), 18, 14, 18, 16, 10] {
            chrome(x, 102.5, width, 7.5, radius: 3.75)
            box(x + 3, 105.4, width - 6, 1.8, .label, radius: 0.6)
            x += width + 1.5
        }
    }

    private func drawSearchSuggestion(y: CGFloat, index: Int, highlighted: Bool = false) {
        if highlighted { box(3, y - 2.2, 94, 9.5, .fill, radius: 3.5) }
        box(8, y + 0.6, 14, 2.4, .namespace(index))
        box(25, y, [26, 20, 30, 22][index % 4], 3.4, .label)
        box(74, y + 0.6, 20, 2.4, .tertiary)
    }

    private func drawKeyboard() {
        let top: CGFloat = 112
        box(0, top, 100, 160 - top, .surface, radius: 0)
        for (row, count) in [10, 9, 7].enumerated() {
            let startX = (100 - CGFloat(count) * 9.5) / 2
            for key in 0..<count {
                card(startX + CGFloat(key) * 9.5, top + 3 + CGFloat(row) * 10.5, 8.2, 8.5, .raised, radius: 1.6)
            }
        }
        box(4, top + 34.5, 20, 8.5, .fill, radius: 1.6)
        card(26, top + 34.5, 48, 8.5, .raised, radius: 1.6)
        box(76, top + 34.5, 20, 8.5, .accent, radius: 1.6)
    }

    // MARK: - Library
}

nonisolated extension SchematicCanvas {
    func drawLibrary(_ style: DesignStyle) {
        switch style {
        case .shelf:
            circle(83, 9, 11, .fill)
            boxes([
                (6, 12, 34, 7, .label, 1.5), (6, 25, 88, 9.5, .fill, 4.8), (7.2, 26.2, 42, 7.1, .raised, 3.6),
                (19, 28.7, 18, 2.2, .label, 1.2), (63, 28.7, 14, 2.2, .secondary, 1.2),
                (6, 39.5, 22, 9, .accent, 4.5), (9.5, 43, 7, 2.2, .onAccent, 1.2),
                (18.5, 43, 6, 2.2, .onAccentDim, 1.2),
                (6, 54, 40, 2.2, .tertiary, 1.2), (82, 54, 12, 2.2, .accent, 1.2),
            ])
            var x: CGFloat = 30.5
            for (chip, width) in [CGFloat(30), 34].enumerated() {
                box(x, 39.5, width, 9, .surface, radius: 4.5)
                circle(x + 3, 42.7, 2.6, .folder(chip + 1))
                box(x + 8, 43, width - 18, 2.2, .label)
                box(x + width - 8.5, 43, 5, 2.2, .secondary)
                x += width + 2.5
            }
            drawListRows(.shelf, top: 61, folderFooter: true)
        case .wall:
            box(6, 10, 44, 7, .label, radius: 1.5)
            box(6, 20, 50, 2.4, .tertiary)
            let nameWidths: [CGFloat] = [12, 16, 14, 18, 15, 13, 17, 12, 15]
            for pile in 0..<9 {
                let x = 5 + CGFloat(pile % 3) * 31
                let y = 30 + CGFloat(pile / 3) * 42
                for (offsetX, cover, degrees) in [(CGFloat(1), pile * 2 + 5, -9.0), (11, pile * 2 + 3, 8.0)] {
                    let rect = CGRect(x: x + offsetX, y: y + 3, width: 17, height: 24)
                    rotated(degrees, about: rect) { $0.card(rect.minX, rect.minY, 17, 24, .cover(cover), radius: 1.8) }
                }
                card(x + 6, y + 1, 17, 24, .cover(pile * 2), radius: 1.8)
                if pile > 0 { circle(x + 3.5, y + 31.3, 2.6, .folder(pile)) }
                box(x + (pile > 0 ? 8 : 6), y + 31.5, nameWidths[pile], 2.6, .label)
                box(x + 10, y + 36.5, 8, 2.2, .tertiary)
            }
        case .ledger:
            boxes([
                (6, 10, 40, 7, .label, 1.5), (7.5, 23.3, 3.4, 3.4, .tertiary, 1),
                (15, 23.5, 28, 3, .label, 1.2), (66, 23.9, 24, 2.2, .tertiary, 1.2),
            ])
            drawFolderGrid(
                count: 10, top: 33, stepY: 12.5, cellHeight: 10.5, folderOffset: 0, nameWidths: [20, 16, 22, 18, 14]
            )
            // A folder's plain list slides in over the lower-trailing portion of the library.
            drop(CGRect(x: 22, y: 99, width: 82, height: height - 95), radius: 3, offsetY: 0.8)
            card(22, 99, 82, height - 95, .ground, radius: 3)
            box(46, 103.5, 28, 3, .label)
            box(75.5, 104, 3, 2, .secondary, radius: 0.6)
            box(49, 108.5, 24, 2, .tertiary)
            var row = 0
            var y: CGFloat = 116
            while y < height {
                box(27, y + 0.4, 3, 3, .folder(row % 5 + 1), radius: 0.8)
                box(33, y, [52, 44, 58, 40][row % 4], 3, .label)
                box(33, y + 4.6, [36, 30, 40, 34][row % 4], 2.2, .tertiary)
                rule(33, y + 9.2, 67)
                y += 11.5
                row += 1
            }
        }
    }

    func drawFolderGrid(
        count: Int, top: CGFloat, stepY: CGFloat, cellHeight: CGFloat, folderOffset: Int, nameWidths: [CGFloat]
    ) {
        let verticalShift: CGFloat = cellHeight > 10 ? 0.2 : 0
        for cell in 0..<count {
            let x = 5 + CGFloat(cell % 2) * 46
            let y = top + CGFloat(cell / 2) * stepY
            card(x, y, 44, cellHeight, .raised, radius: 3)
            box(x + 3, y + 3.3 + verticalShift, 3.4, 3.4, .folder(cell + folderOffset), radius: 1)
            box(x + 9, y + 3.6 + verticalShift, nameWidths[cell % nameWidths.count], 2.8, .label)
            box(x + 34, y + 3.8 + verticalShift, 6, 2.2, .tertiary)
        }
    }

    // MARK: - Look

    func drawLook() {
        let glyphs = palette.titleDesign == .serif ? SchematicRenderer.aaSerif : SchematicRenderer.aaDefault
        context.addPath(glyphs.cgPath)
        context.setFillColor(palette.label)
        context.fillPath()
        boxes([
            (52, 13, 40, 3, .secondary, 1.2), (52, 19.5, 28, 3, .tertiary, 1.2), (52, 27, 18, 3, .accent, 1.2),
            (6, 42, 88, 30, .surface, 6), (10, 46, 15, 22, .cover(4), 2),
            (29, 47.5, 50, 3.8, .label, 1.2), (29, 54, 34, 2.8, .tertiary, 1.2),
            (29, 60.5, 14, 4.6, .categoryDim(0), 2.3), (45, 60.5, 9, 4.6, .fill, 2.3),
            (6, 106, 30, 3, .tertiary, 1.2), (6, 112.5, 70, 3.8, .label, 1.2), (6, 119.5, 54, 3.8, .label, 1.2),
            (14, 136, 72, 15, .accent, 7.5), (34, 142.2, 32, 2.8, .onAccent, 1.2),
        ])
        rule(6, 100, 88)
        let swatches: [PaletteTone] = [.ground, .surface, .raised, .fill, .label, .accent]
        for (index, tone) in swatches.enumerated() {
            let x = 8 + CGFloat(index) * 15
            circle(x, 80, 11, tone)
            ring(x, 80, 11, .separator, lineWidth: hairline)
        }
    }
}
