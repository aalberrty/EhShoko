import EhModels
import SwiftUI

/// Exact CSS `ease-in-out` (`cubic-bezier(0.42, 0, 0.58, 1)`): because `dx/dt ≥ 0.87` everywhere on
/// `[0, 1]`, four Newton iterations reach IEEE 754 `Double` precision with no bisection fallback.
nonisolated enum Easing {
    static func inOut(_ progress: Double) -> Double {
        let clamped = min(max(progress, 0), 1)
        var param = clamped
        for _ in 0..<4 {
            let residual = (0.52 * param - 0.78) * param * param + 1.26 * param - clamped
            let slope = (1.56 * param - 1.56) * param + 1.26
            param -= residual / slope
        }
        return param * param * (3 - 2 * param)
    }
}

nonisolated struct LayerPose: Equatable, Sendable {
    var opacity: Double = 1
    var x: CGFloat = 0
    var y: CGFloat = 0
    var scale: CGFloat = 1

    static let rest = LayerPose()
    static func fade(_ opacity: Double) -> LayerPose { LayerPose(opacity: opacity) }
    static func down(_ y: CGFloat, _ opacity: Double = 1) -> LayerPose { LayerPose(opacity: opacity, y: y) }
    static func across(_ x: CGFloat, _ opacity: Double = 1) -> LayerPose { LayerPose(opacity: opacity, x: x) }
    static func zoom(_ scale: CGFloat, _ opacity: Double = 1) -> LayerPose { LayerPose(opacity: opacity, scale: scale) }

    static func interpolate(_ from: LayerPose, to target: LayerPose, progress: Double) -> LayerPose {
        let factor = CGFloat(progress)
        return LayerPose(
            opacity: from.opacity + (target.opacity - from.opacity) * progress,
            x: from.x + (target.x - from.x) * factor,
            y: from.y + (target.y - from.y) * factor,
            scale: from.scale + (target.scale - from.scale) * factor
        )
    }
}

nonisolated struct Keyframe: Sendable {
    let time: TimeInterval
    let pose: LayerPose
    init(_ time: TimeInterval, _ pose: LayerPose) {
        self.time = time
        self.pose = pose
    }
}

nonisolated struct KeyframeTrack: Sendable {
    let frames: [Keyframe]

    init(_ frames: [Keyframe]) {
        self.frames = frames.sorted { $0.time < $1.time }
    }

    func pose(at time: TimeInterval) -> LayerPose {
        guard let first = frames.first, let last = frames.last else { return .rest }
        if time <= first.time { return first.pose }
        if time >= last.time { return last.pose }
        var index = 1
        while frames[index].time < time { index += 1 }
        let start = frames[index - 1]
        let end = frames[index]
        let span = end.time - start.time
        guard span > 0 else { return end.pose }
        if start.pose == end.pose { return start.pose }
        return LayerPose.interpolate(start.pose, to: end.pose, progress: Easing.inOut((time - start.time) / span))
    }
}

nonisolated enum StageDrawing: Hashable, Sendable {
    case start(DesignStyle)
    case watched
    case list(DesignStyle, top: CGFloat, first: Int = 0, columns: Int = 3)
    case pushedList(DesignStyle)
    case bar(BarStyle, selected: Int = 0, place: Int = 0, minimised: Bool = false, index: Bool = false)
    case gallery(DesignStyle)
    case readerPage(DesignStyle, shrunk: Bool = false)
    case readerControls(DesignStyle)
    case filmstrip
    case swipeActions(y: CGFloat)
    case openSheet
}

nonisolated struct StageLayer: Sendable {
    let drawing: StageDrawing
    let height: CGFloat
    let fillsGround: Bool
    let occludesBelow: Bool
    let origin: CGPoint?
    let track: KeyframeTrack

    init(
        _ drawing: StageDrawing, height: CGFloat = 160, ground: Bool = false,
        occludesBelow: Bool? = nil, origin: CGPoint? = nil, _ frames: [Keyframe]
    ) {
        self.drawing = drawing
        self.height = height
        self.fillsGround = ground
        self.occludesBelow = occludesBelow ?? ground
        self.origin = origin
        self.track = KeyframeTrack(frames)
    }

    var transformOrigin: CGPoint {
        origin ?? CGPoint(x: SchematicRenderer.gridWidth / 2, y: height / 2)
    }
}

nonisolated struct Fingertip: Sendable {
    static let diameter: CGFloat = 22 / 1.5
    let start: TimeInterval
    let duration: TimeInterval
    let track: KeyframeTrack

    init(
        _ start: TimeInterval, _ x: CGFloat, _ y: CGFloat,
        to end: (CGFloat, CGFloat)? = nil, duration: TimeInterval = 0.5
    ) {
        self.start = start
        self.duration = duration
        let (endX, endY) = end ?? (x, y)
        self.track = KeyframeTrack([
            Keyframe(start - 0.01, LayerPose(opacity: 0, x: x, y: y, scale: 0.5)),
            Keyframe(start + 0.12, LayerPose(opacity: 0.6, x: x, y: y, scale: 1)),
            Keyframe(start + duration - 0.12, LayerPose(opacity: 0.6, x: endX, y: endY, scale: 1)),
            Keyframe(start + duration, LayerPose(opacity: 0, x: endX, y: endY, scale: 1.3)),
        ])
    }

    func isShown(at time: TimeInterval) -> Bool {
        time > start - 0.01 && time < start + duration
    }
}

/// Timed layers, gesture fingertips, and still-frame timestamps for each preset's animated demo.
nonisolated struct Storyboard: Sendable {
    static let duration: TimeInterval = 8
    static let beat: TimeInterval = 2
    static let beats = 4

    let layers: [StageLayer]
    let fingertips: [Fingertip]
    let stills: [TimeInterval]
    var firstBeat = 0

    var start: TimeInterval { Double(firstBeat) * Self.beat }
    var length: TimeInterval { Self.duration - start }
    var playedBeats: Range<Int> { firstBeat..<Self.beats }

    static func forStyle(_ style: DesignStyle, tabBarTucks: Bool) -> Storyboard {
        switch style {
        case .shelf: tabBarTucks ? shelf : shelfWithoutTuck
        case .wall: wall
        case .ledger: ledger
        }
    }

    /// 1. Home scrolls and the tab bar tucks into one button with Continue inline.
    /// 2. Tapping restores the bar; tapping Watched switches lists.
    /// 3. Tapping a cover zooms into the gallery page with its dock.
    /// 4. Tapping Continue opens the reader and brings in its controls.
    static let shelf = makeShelf(tucksTabBar: true)

    /// Shelf on devices where the tab bar never tucks on scroll: starts at beat 1 on Home at rest.
    static let shelfWithoutTuck = makeShelf(tucksTabBar: false)

    private static func makeShelf(tucksTabBar tucks: Bool) -> Storyboard {
        let home: [Keyframe] = tucks
            ? [Keyframe(0.5, .down(0)), Keyframe(1.7, .down(-60)),
               Keyframe(2.9, .down(-60)), Keyframe(3.3, .down(-60, 0))]
            : [Keyframe(2.9, .down(0)), Keyframe(3.3, .down(0, 0))]
        let homeBar: [Keyframe] = tucks
            ? [Keyframe(0.9, .fade(1)), Keyframe(1.3, .fade(0)), Keyframe(2.35, .fade(0)),
               Keyframe(2.6, .fade(1)), Keyframe(2.95, .fade(1)), Keyframe(3.15, .fade(0))]
            : [Keyframe(2.95, .fade(1)), Keyframe(3.15, .fade(0))]
        let tuckedBar: [StageLayer] = tucks
            ? [StageLayer(.bar(.tabs, minimised: true), [
                Keyframe(0.9, .fade(0)), Keyframe(1.3, .fade(1)),
                Keyframe(2.35, .fade(1)), Keyframe(2.6, .fade(0)),
            ])]
            : []
        return Storyboard(
            layers: [
                StageLayer(.start(.shelf), height: 300, ground: true, home),
                StageLayer(.watched, height: 220, ground: true, [Keyframe(2.9, .fade(0)), Keyframe(3.3, .fade(1))]),
                StageLayer(.bar(.tabs, selected: 0), homeBar),
            ] + tuckedBar + [
                StageLayer(.bar(.tabs, selected: 1), [
                    Keyframe(2.95, .fade(0)), Keyframe(3.15, .fade(1)),
                    Keyframe(4.3, .fade(1)), Keyframe(4.7, .fade(0)),
                ]),
                StageLayer(.gallery(.shelf), ground: true, origin: CGPoint(x: 16, y: 40), [
                    Keyframe(4.25, .zoom(0.2, 0)), Keyframe(4.9, .zoom(1)),
                    Keyframe(6.4, .zoom(1)), Keyframe(6.75, .zoom(1, 0)),
                ]),
                StageLayer(.readerPage(.shelf), occludesBelow: true, [
                    Keyframe(6.3, .fade(0)), Keyframe(6.7, .fade(1)),
                ]),
                StageLayer(.readerControls(.shelf), [Keyframe(6.9, .down(6, 0)), Keyframe(7.3, .down(0))]),
            ],
            fingertips: (tucks ? [Fingertip(2.2, 15, 141)] : []) + [
                Fingertip(2.8, 31, 141), Fingertip(4.05, 16, 40), Fingertip(6.05, 50, 146),
            ],
            stills: [1.8, 3.6, 5.5, 7.6],
            firstBeat: tucks ? 0 : 1
        )
    }

    /// 1. The wall scrolls; a two-finger pinch grows covers from three columns to two.
    /// 2. Swiping the command bar slides to the next place.
    /// 3. Tapping a cover lifts it into the gallery card over its tinted backdrop.
    /// 4. The reader opens with one cluster; dragging raises the filmstrip.
    static let wall = Storyboard(
        layers: [
            StageLayer(.start(.wall), height: 300, ground: true, origin: CGPoint(x: 50, y: 110), [
                Keyframe(0.4, .down(0)), Keyframe(1, .down(-30)), Keyframe(1.15, .down(-30)),
                Keyframe(1.7, LayerPose(opacity: 0, y: -30, scale: 1.45)),
            ]),
            StageLayer(.list(.wall, top: 6, columns: 2), height: 300, ground: true, origin: CGPoint(x: 50, y: 80), [
                Keyframe(1.25, .zoom(0.7, 0)), Keyframe(1.7, .zoom(1)),
                Keyframe(2.85, .zoom(1)), Keyframe(3.25, .across(-100, 0)),
            ]),
            StageLayer(.list(.wall, top: 6, first: 5, columns: 2), height: 300, ground: true, [
                Keyframe(2.85, .across(100)), Keyframe(3.25, .across(0)),
            ]),
            StageLayer(.bar(.command, place: 0), [Keyframe(2.85, .across(0)), Keyframe(3.1, .across(-8, 0))]),
            StageLayer(.bar(.command, place: 1), [
                Keyframe(2.95, .across(8, 0)), Keyframe(3.25, .across(0)),
                Keyframe(4.3, .across(0)), Keyframe(4.75, .across(0, 0)),
            ]),
            StageLayer(.gallery(.wall), ground: true, origin: CGPoint(x: 26, y: 38), [
                Keyframe(4.25, .zoom(0.3, 0)), Keyframe(4.9, .zoom(1)),
                Keyframe(6.4, .zoom(1)), Keyframe(6.75, .zoom(1, 0)),
            ]),
            StageLayer(.readerPage(.wall), occludesBelow: true, [
                Keyframe(6.3, .fade(0)), Keyframe(6.7, .fade(1)),
            ]),
            StageLayer(.readerControls(.wall), [Keyframe(6.85, .down(6, 0)), Keyframe(7.15, .down(0))]),
            StageLayer(.filmstrip, [Keyframe(7.3, .down(8, 0)), Keyframe(7.55, .down(0))]),
        ],
        fingertips: [
            Fingertip(1.1, 44, 74, to: (26, 50), duration: 0.6),
            Fingertip(1.1, 56, 86, to: (74, 110), duration: 0.6),
            Fingertip(2.7, 64, 141, to: (30, 141), duration: 0.55),
            Fingertip(4.05, 26, 38),
            Fingertip(6.05, 50, 146),
            Fingertip(7.25, 40, 146, to: (60, 146), duration: 0.65),
        ],
        stills: [1.9, 3.6, 5.5, 7.6]
    )

    /// 1. Tapping Front Page on the Index pushes its dense rows and scrolls.
    /// 2. Swiping a row reveals Favourite and More, then closes.
    /// 3. Tapping a row opens the document-style gallery page.
    /// 4. The reader sheet pulls up and the page shrinks cleanly into the room above it.
    static let ledger = Storyboard(
        layers: [
            StageLayer(.start(.ledger), ground: true, [Keyframe(1, .across(0)), Keyframe(1.5, .across(-30, 0))]),
            StageLayer(.pushedList(.ledger), height: 260, ground: true, [
                Keyframe(1, .across(100)), Keyframe(1.5, .across(0)),
                Keyframe(1.75, .across(0)), Keyframe(2.35, .down(-22)),
            ]),
            StageLayer(.swipeActions(y: 43.5), [
                Keyframe(2.9, .across(40, 0)), Keyframe(3.3, .across(0)),
                Keyframe(3.75, .across(0)), Keyframe(4.05, .across(40, 0)),
            ]),
            StageLayer(.bar(.command, index: true), [Keyframe(1, .fade(1)), Keyframe(1.4, .fade(0))]),
            StageLayer(.bar(.command), [
                Keyframe(1.1, .fade(0)), Keyframe(1.5, .fade(1)),
                Keyframe(4.3, .fade(1)), Keyframe(4.75, .fade(0)),
            ]),
            StageLayer(.gallery(.ledger), ground: true, origin: CGPoint(x: 11, y: 30), [
                Keyframe(4.25, .zoom(0.22, 0)), Keyframe(4.9, .zoom(1)),
                Keyframe(6.4, .zoom(1)), Keyframe(6.75, .zoom(1, 0)),
            ]),
            StageLayer(.readerPage(.ledger), occludesBelow: true, [
                Keyframe(6.3, .fade(0)), Keyframe(6.7, .fade(1)),
                Keyframe(7.3, .fade(1)), Keyframe(7.6, .fade(0)),
            ]),
            StageLayer(.readerPage(.ledger, shrunk: true), occludesBelow: true, [
                Keyframe(7.3, .fade(0)), Keyframe(7.6, .fade(1)),
            ]),
            StageLayer(.readerControls(.ledger), [
                Keyframe(6.8, .down(8, 0)), Keyframe(7.1, .down(0)),
                Keyframe(7.3, .down(0)), Keyframe(7.45, .down(0, 0)),
            ]),
            StageLayer(.openSheet, [Keyframe(7.3, .down(160 - StagePieces.openSheetTop)), Keyframe(7.7, .down(0))]),
        ],
        fingertips: [
            Fingertip(0.8, 40, 57),
            Fingertip(2.8, 84, 54, to: (52, 54), duration: 0.55),
            Fingertip(4.1, 11, 30),
            Fingertip(6.05, 50, 146),
            Fingertip(7.2, 50, 126, to: (50, StagePieces.openSheetTop), duration: 0.55),
        ],
        stills: [1.7, 3.5, 5.5, 7.6]
    )
}

/// Schematic pieces used by `PresetStage` storyboards (reusing static schematics where possible).
nonisolated enum StagePieces {
    /// Top edge of Ledger's open reader sheet (~98.5 of 160 units, matching the real sheet + safe area).
    static let openSheetTop: CGFloat = 61.5

    static func draw(_ drawing: StageDrawing, in canvas: SchematicCanvas) {
        switch drawing {
        case .start(let style): canvas.drawStart(style)
        case .watched:
            canvas.box(6, 12, 40, 7, .label, radius: 1.5)
            canvas.drawListRows(.shelf, top: 26, first: 4)
        case .list(let style, let top, let first, let columns):
            canvas.drawListRows(style, top: top, first: first, columns: columns)
        case .pushedList(let style):
            canvas.box(36, 6, 28, 3.6, .label)
            canvas.drawListRows(style, top: 15)
        case .bar(let style, let selected, let place, let minimised, let index):
            canvas.drawBar(style, selected: selected, place: place, minimised: minimised, index: index)
        case .gallery(let style): canvas.drawGallery(style)
        case .readerPage(let style, let shrunk): canvas.drawReaderBackground(style, shrunk: shrunk)
        case .readerControls(let style): canvas.drawReaderControls(style)
        case .filmstrip: drawFilmstrip(in: canvas)
        case .swipeActions(let y): drawSwipeActions(in: canvas, y: y)
        case .openSheet: drawOpenSheet(in: canvas)
        }
    }

    private static func drawFilmstrip(in canvas: SchematicCanvas) {
        var x: CGFloat = 4
        for page in 0..<11 {
            let isCurrent = page == 5
            let width: CGFloat = isCurrent ? 10 : 6.5
            let y: CGFloat = isCurrent ? 113 : 118
            if isCurrent {
                canvas.box(x - 1.1, y - 1.1, width + 2.2, width * 1.4 + 2.2, .white, radius: 2.1)
            }
            canvas.box(x, y, width, width * 1.4, isCurrent ? .paper : .paper85, radius: 1)
            x += width + 1.6
        }
    }

    private static func drawSwipeActions(in canvas: SchematicCanvas, y: CGFloat) {
        canvas.boxes([
            (64, y, 18, 20.5, .accent, 0), (70, y + 6, 6, 5, .onAccent, 2.5),
            (68, y + 14, 10, 1.8, .onAccent, 1.2), (82, y, 18, 20.5, .muted, 0),
            (86, y + 14, 10, 1.8, .white, 1.2),
        ])
        for dot in 0..<3 { canvas.circle(87.5 + CGFloat(dot) * 3, y + 7.5, 2, .white) }
    }

    private static func drawOpenSheet(in canvas: SchematicCanvas) {
        let top = openSheetTop
        canvas.drop(CGRect(x: 0, y: top, width: 100, height: 160 - top), radius: 9, offsetY: -1.5, strength: 1.2)
        canvas.boxes([
            (0, top, 100, 160 - top, .surface, 9), (44, top + 2.5, 12, 1.6, .tertiary, 1.2),
            (8, top + 5.6, 26, 5, .label, 1.2), (70, top + 6.9, 22, 2.4, .tertiary, 1.2),
            (9, top + 31.6, 30, 1.6, .tertiary, 1.2),
        ])
        canvas.readerSlider(x: 12, y: top + 14.5, width: 76)
        canvas.readerStrip(top: top + 20.3, count: 9, width: 5.5)

        // Translation group.
        let translationTop = top + 34.8
        canvas.card(6, translationTop, 88, 17.6, .raised, radius: 4)
        canvas.boxes([
            (9.5, translationTop + 2.9, 3.4, 2.6, .secondary, 0.8),
            (16, translationTop + 3.3, 24, 1.8, .label, 1.2),
            (80, translationTop + 2.1, 10, 4.2, .accent, 2.1),
            (8.5, translationTop + 10, 83, 5.9, .fill, 2.9),
            (36.9, translationTop + 10.5, 27.3, 4.9, .surface, 2.4),
        ])
        canvas.circle(86.2, translationTop + 2.5, 3.4, .white)
        canvas.rule(16, translationTop + 8.4, 78)

        // Reading options group.
        let readingTop = top + 54.2
        canvas.card(6, readingTop, 88, 26, .raised, radius: 4)
        canvas.box(8.5, readingTop + 1.6, 83, 5.9, .fill, radius: 2.9)
        canvas.box(9, readingTop + 2.1, 27.3, 4.9, .surface, radius: 2.4)
        for (row, rowTop) in [readingTop + 9.1, readingTop + 17.5].enumerated() {
            canvas.rule(16, rowTop, 78)
            canvas.box(9.5, rowTop + 2.9, 3.4, 2.6, .secondary, radius: 0.8)
            canvas.box(16, rowTop + 3.3, row == 0 ? 18 : 15, 1.8, .label)
            if row == 0 { canvas.box(66, rowTop + 3.3, 9, 1.8, .tertiary) }
            canvas.box(80, rowTop + 2.1, 10, 4.2, .fill, radius: 2.1)
            canvas.circle(80.4, rowTop + 2.5, 3.4, .white)
        }

        // Bottom action pills.
        for pill in 0..<4 { canvas.box(6 + CGFloat(pill) * 22.7, top + 82, 20, 7.3, .fill, radius: 3.65) }
    }

    static func fingertip(_ pose: LayerPose, in context: CGContext) {
        guard pose.opacity > 0.001 else { return }
        let radius = Fingertip.diameter / 2 * pose.scale
        let edge: CGFloat = 2 / 1.5
        let disc = CGRect(x: pose.x - radius, y: pose.y - radius, width: radius * 2, height: radius * 2)
        context.setFillColor(SchematicPalette.hex(0x808086, 0.75 * pose.opacity))
        context.fillEllipse(in: disc)
        // The ring sits completely outside the disc, so the two never overlap while fading.
        context.setStrokeColor(SchematicPalette.hex(0xFFFFFF, 0.75 * pose.opacity))
        context.setLineWidth(edge)
        context.strokeEllipse(in: disc.insetBy(dx: -edge / 2, dy: -edge / 2))
    }
}
