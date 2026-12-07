import CoreGraphics
@testable import EhPageTranslation
import EhModels
import Foundation
import Testing

/// The device check's page: what is drawn where, and how a result is graded against it.
@Suite struct CheckPageTests {
    // MARK: The page

    @Test func thePageHasFiveBalloonsAndANoteOfInventedKana() throws {
        let page = try CheckPage.make()
        #expect(page.bitmap.width == CheckPage.width && page.bitmap.height == CheckPage.height)
        #expect(page.items.count { $0.kind == .balloon } == 5)
        #expect(page.items.count { $0.kind == .note } == 1)
        for item in page.items {
            #expect(item.text == item.columns.joined())
            // Hiragana only: the same forms in Japanese and in the Chinese font it is drawn in.
            #expect(item.text.unicodeScalars.allSatisfy { (0x3041...0x309F).contains($0.value) }, "\(item.text)")
        }
    }

    /// Each balloon holds its text's corners, and stands inside a panel apart from the others.
    @Test func everyBalloonHoldsItsTextAndStaysInItsPanel() throws {
        let items = try CheckPage.make().items
        for item in items {
            let panel = try #require(CheckPageLayout.panels.first { $0.contains(item.area) }, "\(item.text) leaves its panel")
            #expect(panel.contains(item.textBox))
            guard item.kind == .balloon else {
                #expect(CheckPageLayout.tone.contains(item.area), "the note stands on the screentone")
                continue
            }
            let a = item.area.width / 2, b = item.area.height / 2
            for corner in [
                CGPoint(x: item.textBox.minX, y: item.textBox.minY), CGPoint(x: item.textBox.maxX, y: item.textBox.minY),
                CGPoint(x: item.textBox.minX, y: item.textBox.maxY), CGPoint(x: item.textBox.maxX, y: item.textBox.maxY),
            ] {
                let x = (corner.x - item.area.midX) / a, y = (corner.y - item.area.midY) / b
                #expect(x * x + y * y < 1, "a corner of \(item.text) is outside its balloon")
            }
        }
        for (index, item) in items.enumerated() {
            for other in items[(index + 1)...] { #expect(!item.area.intersects(other.area)) }
        }
    }

    /// Ink in every character's cell, none between the columns, and none in a balloon outside
    /// its text. (A small kana has the least ink: some 30 dark pixels.)
    @Test func theTextIsDrawnWhereTheKeySaysAndNowhereElseInTheBalloon() throws {
        let page = try CheckPage.make()
        for item in page.items {
            for (column, text) in item.columns.enumerated() {
                for index in text.indices.map({ text.distance(from: text.startIndex, to: $0) }) {
                    let cell = CheckPageLayout.cell(column: column, index: index, in: item.textBox)
                    #expect(Self.darkPixels(in: cell, of: page.bitmap) > 12, "no ink for \(item.text) \(column):\(index)")
                }
            }
            for column in item.columns.indices.dropLast() {
                let right = CheckPageLayout.cell(column: column, index: 0, in: item.textBox)
                let left = CheckPageLayout.cell(column: column + 1, index: 0, in: item.textBox)
                let gap = CGRect(x: left.maxX, y: item.textBox.minY, width: right.minX - left.maxX, height: item.textBox.height)
                #expect(Self.darkPixels(in: gap, of: page.bitmap) == 0, "ink between the columns of \(item.text)")
            }
            guard item.kind == .balloon else { continue }
            // Between the text and the balloon's outline: white.
            let ring = item.textBox.insetBy(dx: -14, dy: -14)
            let above = CGRect(x: ring.minX, y: ring.minY, width: ring.width, height: 12)
            #expect(Self.darkPixels(in: above, of: page.bitmap) == 0)
        }
    }

    @Test func thePageIsTheSameEachTimeItIsDrawn() throws {
        #expect(try CheckPage.make().bitmap.pixels == CheckPage.make().bitmap.pixels)
    }

    static func darkPixels(in rect: CGRect, of bitmap: PageBitmap) -> Int {
        let bytesPerRow = bitmap.width * 4
        var count = 0
        bitmap.pixels.withUnsafeBytes { raw in
            for y in Int(rect.minY)..<Int(rect.maxY) {
                for x in Int(rect.minX)..<Int(rect.maxX) {
                    let offset = y * bytesPerRow + x * 4
                    let sum = Int(raw[offset]) + Int(raw[offset + 1]) + Int(raw[offset + 2])
                    if sum < 3 * 128 { count += 1 }
                }
            }
        }
        return count
    }

    // MARK: Grading

    /// What a perfect run gives: a block on each piece's text, read as drawn, translated, and a
    /// patch on each.
    static func perfect(_ items: [CheckPageItem]) -> (blocks: [CheckPageGrade.Block], patches: [CGRect]) {
        (items.map { CheckPageGrade.Block(box: $0.textBox, source: $0.text, translated: true) }, items.map(\.textBox))
    }

    @Test func aPerfectRunIsGradedPerfect() throws {
        let items = try CheckPage.make().items
        let run = Self.perfect(items)
        let grade = CheckPageGrade.grade(items: items, blocks: run.blocks, patches: run.patches, maximumEditDistance: 0)
        #expect(grade == CheckPageGrade(total: 6, found: 6, read: 6, translated: 6, inPlace: 6, strayPatches: 0))
    }

    @Test func aMissedBalloonIsNeitherFoundReadNorTranslated() throws {
        let items = try CheckPage.make().items
        var run = Self.perfect(items)
        run.blocks.removeFirst()
        run.patches.removeFirst()
        let grade = CheckPageGrade.grade(items: items, blocks: run.blocks, patches: run.patches, maximumEditDistance: 1)
        #expect(grade == CheckPageGrade(total: 6, found: 5, read: 5, translated: 5, inPlace: 5, strayPatches: 0))
    }

    /// A column found as a block of its own still reads as the balloon when its blocks are put
    /// together right to left.
    @Test func aBalloonFoundAsTwoColumnsReadsInOrder() throws {
        let items = try CheckPage.make().items
        let item = items[0]
        let right = CGRect(x: item.textBox.maxX - CheckPageLayout.cell, y: item.textBox.minY, width: CheckPageLayout.cell, height: item.textBox.height)
        let left = CGRect(x: item.textBox.minX, y: item.textBox.minY, width: CheckPageLayout.cell, height: item.textBox.height)
        let blocks = [
            CheckPageGrade.Block(box: left, source: item.columns[1], translated: true),
            CheckPageGrade.Block(box: right, source: item.columns[0], translated: true),
        ]
        let grade = CheckPageGrade.grade(items: [item], blocks: blocks, patches: [item.textBox], maximumEditDistance: 0)
        #expect(grade.found == 1 && grade.read == 1)
    }

    @Test(arguments: [(0, 0), (1, 1), (1, 2)])
    func aReadingCountsWithinTheEditDistance(allowed: Int, wrong: Int) throws {
        let items = try CheckPage.make().items
        var run = Self.perfect(items)
        var characters = Array(run.blocks[0].source)
        for index in 0..<wrong { characters[index] = "ア" }
        run.blocks[0].source = String(characters)
        let grade = CheckPageGrade.grade(items: items, blocks: run.blocks, patches: run.patches, maximumEditDistance: allowed)
        #expect(grade.read == (wrong <= allowed ? 6 : 5))
    }

    @Test func aBlockWithoutTranslationIsUntranslated() throws {
        let items = try CheckPage.make().items
        var run = Self.perfect(items)
        run.blocks[2].translated = false
        let grade = CheckPageGrade.grade(items: items, blocks: run.blocks, patches: run.patches, maximumEditDistance: 0)
        #expect(grade.translated == 5 && grade.read == 6)
    }

    /// A patch beside the balloon, or over the artwork where no text is, is out of place.
    @Test func patchesOutOfPlaceAreCounted() throws {
        let items = try CheckPage.make().items
        var run = Self.perfect(items)
        // Half of the first patch moved off its balloon.
        run.patches[0] = run.patches[0].offsetBy(dx: 0, dy: run.patches[0].height * 0.9)
        var grade = CheckPageGrade.grade(items: items, blocks: run.blocks, patches: run.patches, maximumEditDistance: 0)
        #expect(grade.inPlace == 5 && grade.strayPatches == 0)

        run = Self.perfect(items)
        run.patches.append(CGRect(x: 420, y: 1250, width: 40, height: 40))
        grade = CheckPageGrade.grade(items: items, blocks: run.blocks, patches: run.patches, maximumEditDistance: 0)
        #expect(grade.strayPatches == 1 && grade.inPlace == 5)
    }

    @Test func theEditDistanceIsLevenshteinsOverNormalizedText() {
        func distance(_ a: String, _ b: String) -> Int {
            CheckPageGrade.editDistance(CheckPageGrade.normalized(a), CheckPageGrade.normalized(b))
        }
        #expect(distance("きょうは", "きょうは") == 0)
        #expect(distance("きょうは", "きようは") == 1)
        #expect(distance("きょうは", "きょう") == 1)
        #expect(distance("", "あい") == 2)
        #expect(distance("あ い", "あい") == 0)
        // Half-width and full-width forms are one.
        #expect(distance("ｱｲ", "アイ") == 0)
    }

    // MARK: The translator's wrapper

    @Test func aLineWithoutTranslationKeepsItsReadingAndIsNoted() async throws {
        let wrapper = CheckPageTranslator(wrapping: CheckPageStubTranslator(answers: ["今天", nil, " "]))
        let lines = try await wrapper.translate(["きょう", "あした", "あさって"])
        #expect(lines == ["今天", "あした", "あさって"])
        #expect(wrapper.untranslated == ["あした", "あさって"])
    }
}

private struct CheckPageStubTranslator: PageTranslator {
    let answers: [String?]

    func translate(_ lines: [String]) async throws -> [String?] {
        Array(answers.prefix(lines.count))
    }
}
