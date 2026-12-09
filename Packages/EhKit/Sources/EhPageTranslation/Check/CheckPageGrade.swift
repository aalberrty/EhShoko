import CoreGraphics
import Foundation

/// How the pipeline did on the check page, against its answer key: what the device check calls
/// "right". Counted for each balloon of the page (`CheckPage.items`).
///
/// - **Found**: the blocks that stand in the balloon (their centre inside it) together cover at
///   least `foundCover` of its ink (`CheckPageItem.ink`), whether the detector made one block
///   of a balloon or one of each column, tight to its ink or round its cells.
/// - **Read**: the readings of those blocks, in reading order (right to left), are the
///   balloon's text within `maximumEditDistance` (whitespace and width forms aside).
/// - **Translated**: each of those blocks has a translation.
/// - **In place**: patches cover at least `patchCover` of the balloon's ink, and every patch
///   that touches its text box lies at least `patchInside` within the balloon. A patch that
///   touches no piece of text at all was drawn where the page has no text: each such patch
///   takes one balloon off the count, as the repaint then misses its place.
///
/// The note is not counted: notes standing on artwork are where the detectors differ most
/// (`notesFound` in `PageTranslationMeasurements`; RTMDet scores this one as a sound effect,
/// under its threshold), and a device is not to be turned down for what its chosen detector
/// leaves out on every device. A patch on the note is not a stray.
public struct CheckPageGrade: Sendable, Hashable, Codable {
    public var total: Int
    public var found: Int
    public var read: Int
    public var translated: Int
    public var inPlace: Int
    /// Patches drawn where the page has no text.
    public var strayPatches: Int

    public init(total: Int, found: Int, read: Int, translated: Int, inPlace: Int, strayPatches: Int) {
        self.total = total
        self.found = found
        self.read = read
        self.translated = translated
        self.inPlace = inPlace
        self.strayPatches = strayPatches
    }

    /// What the blocks made by the detector must cover of a piece's text box to have found it.
    public static let foundCover = 0.5
    /// What the patches must cover of a piece's text box.
    public static let patchCover = 0.5
    /// What a patch that touches a piece must lie inside the piece's area.
    public static let patchInside = 0.8

    /// The one block of the pipeline's result, and whether the translator gave a line for it.
    public struct Block: Sendable, Equatable {
        public var box: CGRect
        public var source: String
        public var translated: Bool

        public init(box: CGRect, source: String, translated: Bool) {
            self.box = box
            self.source = source
            self.translated = translated
        }
    }

    /// Grades what the pipeline made of the page.
    ///
    /// - Parameters:
    ///   - blocks: every block that was read, in page pixels, with whether it was translated.
    ///   - patches: the drawn patches' rectangles, in page pixels.
    ///   - maximumEditDistance: how far a reading may be from the text and still count as read.
    public static func grade(
        items: [CheckPageItem], blocks: [Block], patches: [CGRect], maximumEditDistance: Int
    ) -> CheckPageGrade {
        let balloons = items.filter { $0.kind == .balloon }
        var grade = CheckPageGrade(total: balloons.count, found: 0, read: 0, translated: 0, inPlace: 0, strayPatches: 0)
        for item in balloons {
            let own = blocks.filter { item.area.contains(CGPoint(x: $0.box.midX, y: $0.box.midY)) }
                .sorted { $0.box.midX > $1.box.midX }
            guard coveredShare(of: item.ink, by: own.map(\.box)) >= foundCover else { continue }
            grade.found += 1
            let reading = own.map(\.source).joined()
            if editDistance(normalized(reading), normalized(item.text)) <= maximumEditDistance { grade.read += 1 }
            if !own.isEmpty, own.allSatisfy(\.translated) { grade.translated += 1 }
        }
        for item in balloons where isInPlace(item, patches: patches) {
            grade.inPlace += 1
        }
        grade.strayPatches = patches.count { patch in
            !items.contains { $0.area.intersects(patch) || $0.textBox.intersects(patch) }
        }
        grade.inPlace = max(0, grade.inPlace - grade.strayPatches)
        return grade
    }

    static func isInPlace(_ item: CheckPageItem, patches: [CGRect]) -> Bool {
        let touching = patches.filter { $0.intersects(item.textBox) }
        guard touching.allSatisfy({ share(of: $0, coveredBy: item.area) >= patchInside }) else { return false }
        return coveredShare(of: item.ink, by: touching) >= patchCover
    }

    /// The share of `rect`'s area that `cover` overlaps.
    static func share(of rect: CGRect, coveredBy cover: CGRect) -> Double {
        let area = rect.width * rect.height
        guard area > 0 else { return 0 }
        let overlap = rect.intersection(cover)
        return overlap.isNull ? 0 : Double(overlap.width * overlap.height / area)
    }

    /// The share of `rects` (taken together, not overlapping each other) covered by the union
    /// of `covers`, counted on a grid of 2-pixel steps (the covers may overlap each other).
    static func coveredShare(of rects: [CGRect], by covers: [CGRect]) -> Double {
        guard !covers.isEmpty else { return 0 }
        let step: CGFloat = 2
        var inside = 0, all = 0
        for rect in rects where rect.width > 0 && rect.height > 0 {
            var y = rect.minY + step / 2
            while y < rect.maxY {
                var x = rect.minX + step / 2
                while x < rect.maxX {
                    all += 1
                    let point = CGPoint(x: x, y: y)
                    if covers.contains(where: { $0.contains(point) }) { inside += 1 }
                    x += step
                }
                y += step
            }
        }
        return all == 0 ? 0 : Double(inside) / Double(all)
    }

    /// The text as compared: no whitespace, full-width and half-width forms made one.
    static func normalized(_ text: String) -> [Character] {
        Array(text.precomposedStringWithCompatibilityMapping.filter { !$0.isWhitespace })
    }

    /// The Levenshtein distance between two strings of characters.
    static func editDistance(_ a: [Character], _ b: [Character]) -> Int {
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var previous = Array(0...b.count)
        var current = [Int](repeating: 0, count: b.count + 1)
        for (i, x) in a.enumerated() {
            current[0] = i + 1
            for (j, y) in b.enumerated() {
                current[j + 1] = min(previous[j + 1] + 1, current[j] + 1, previous[j] + (x == y ? 0 : 1))
            }
            swap(&previous, &current)
        }
        return previous[b.count]
    }
}
