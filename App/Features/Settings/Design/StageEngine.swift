import EhCore
import EhModels
import os
import SwiftUI
import UIKit

/// Playback clock for `PresetStage`: loops Shelf, Wall, and Ledger with a 0.35 s cross-dissolve,
/// or pins a single preset, and automatically stops and rewinds after 72 s without interaction.
nonisolated struct StagePlayback: Equatable, Sendable {
    static let order: [DesignStyle] = [.shelf, .wall, .ledger]
    static let idleLimit: TimeInterval = 72
    static let dissolve: TimeInterval = 0.35

    private(set) var first: DesignStyle
    private(set) var takesTurns: Bool
    let tabBarTucks: Bool
    private(set) var anchor = Date.distantPast
    private(set) var held: TimeInterval? = 0
    private(set) var lastTouch: TimeInterval = 0

    init(
        first: DesignStyle = .shelf, takesTurns: Bool = true,
        tabBarTucks: Bool = TabAccessoryKind.tabBarMinimizesOnScroll
    ) {
        self.first = first
        self.takesTurns = takesTurns
        self.tabBarTucks = tabBarTucks
    }

    var isRunning: Bool { held == nil }
    var idleStop: Date? { isRunning ? anchor.addingTimeInterval(lastTouch + Self.idleLimit) : nil }
    func time(at date: Date) -> TimeInterval { held ?? max(date.timeIntervalSince(anchor), 0) }
    func storyboard(_ style: DesignStyle) -> Storyboard { Storyboard.forStyle(style, tabBarTucks: tabBarTucks) }

    var turns: [DesignStyle] {
        guard takesTurns else { return [first] }
        let start = Self.order.firstIndex(of: first) ?? 0
        return Self.order.indices.map { Self.order[(start + $0) % Self.order.count] }
    }

    func turn(at time: TimeInterval) -> (style: DesignStyle, began: TimeInterval) {
        let clamped = max(time, 0)
        let sequence = turns
        let cycle = sequence.reduce(0) { $0 + storyboard($1).length }
        var began = (clamped / cycle).rounded(.down) * cycle
        for style in sequence {
            let length = storyboard(style).length
            if clamped < began + length { return (style, began) }
            began += length
        }
        return (sequence[0], began)
    }

    func beat(at time: TimeInterval) -> (style: DesignStyle, beat: Int) {
        let shifted = max(time, 0) + 0.01
        let (style, began) = turn(at: shifted)
        let beatIndex = Int((storyboard(style).start + shifted - began) / Storyboard.beat)
        return (style, min(beatIndex, Storyboard.beats - 1))
    }

    func frame(at time: TimeInterval) -> StageFrame {
        let clamped = max(time, 0)
        let (style, began) = turn(at: clamped)
        let board = storyboard(style)
        let elapsed = clamped - began
        let current = scene(style, at: board.start + elapsed)
        let remaining = board.length - elapsed
        guard remaining < Self.dissolve else { return StageFrame(scenes: [current]) }
        let next = turn(at: began + board.length + 0.001).style
        let outgoing = scene(style, at: current.time, opacity: Easing.inOut(remaining / Self.dissolve))
        return StageFrame(scenes: [scene(next, at: storyboard(next).start), outgoing])
    }

    func scene(_ style: DesignStyle, at time: TimeInterval, opacity: Double = 1) -> StageScene {
        StageScene(style: style, time: time, opacity: opacity, tabBarTucks: tabBarTucks)
    }

    mutating func stop(at date: Date) { if held == nil { held = time(at: date) } }
    mutating func touch(at date: Date) { lastTouch = time(at: date) }
    mutating func rewind() { held = 0; lastTouch = 0 }

    mutating func run(at date: Date) {
        guard let held else { return }
        anchor = date.addingTimeInterval(-held)
        self.held = nil
    }

    mutating func show(_ style: DesignStyle, takesTurns: Bool, at date: Date) {
        first = style; self.takesTurns = takesTurns; setTime(0, at: date)
    }

    mutating func takeTurns(at date: Date) {
        let now = time(at: date)
        let (style, began) = turn(at: now)
        first = style; takesTurns = true; setTime(now - began, at: date)
    }

    private mutating func setTime(_ time: TimeInterval, at date: Date) {
        if held == nil { anchor = date.addingTimeInterval(-time) } else { held = time }
        lastTouch = time
    }
}

nonisolated struct StageFrame: Equatable, Sendable { var scenes: [StageScene] }
nonisolated struct StageBeat: Equatable, Sendable { let style: DesignStyle; let beat: Int }

nonisolated struct StageScene: Equatable, Sendable {
    let style: DesignStyle
    let time: TimeInterval
    let opacity: Double
    let tabBarTucks: Bool
    var storyboard: Storyboard { Storyboard.forStyle(style, tabBarTucks: tabBarTucks) }
}

/// Resolved, pose-evaluated stage frame so `StageSnapshotCanvas.equatable()` skips redundant 30 fps
/// CoreGraphics redraws during static storyboard hold intervals.
nonisolated struct StageSnapshot: Equatable, Sendable {
    struct LayerDraw: Equatable, Sendable {
        let drawing: StageDrawing
        let height: CGFloat
        let fillsGround: Bool
        let transformOrigin: CGPoint
        let pose: LayerPose
    }

    struct SceneDraw: Equatable, Sendable {
        let style: DesignStyle
        let opacity: Double
        let layers: [LayerDraw]
        let fingertips: [LayerPose]
    }

    private static let nominalStage = CGRect(x: 0, y: 0, width: SchematicRenderer.gridWidth, height: 160)

    let backgroundStyle: DesignStyle?
    let scenes: [SceneDraw]

    init(_ frame: StageFrame) {
        backgroundStyle = frame.scenes.first?.style
        scenes = frame.scenes.compactMap { Self.resolve($0) }
    }

    private static func resolve(_ scene: StageScene) -> SceneDraw? {
        guard scene.opacity > 0.001 else { return nil }
        let board = scene.storyboard
        let poses = board.layers.map { $0.track.pose(at: scene.time) }
        // Skip layers completely occluded beneath the topmost opaque occluding layer.
        let lowestVisible = poses.indices.reversed().first { index in
            let layer = board.layers[index]
            return layer.occludesBelow && poses[index].opacity >= 0.999
                && frame(height: layer.height, origin: layer.transformOrigin, pose: poses[index]).contains(nominalStage)
        } ?? 0
        let layers = (lowestVisible..<board.layers.count).compactMap { index -> LayerDraw? in
            let layer = board.layers[index], pose = poses[index]
            guard pose.opacity > 0.001, pose.scale > 0.001,
                  frame(height: layer.height, origin: layer.transformOrigin, pose: pose).intersects(nominalStage)
            else { return nil }
            return LayerDraw(
                drawing: layer.drawing, height: layer.height, fillsGround: layer.fillsGround,
                transformOrigin: layer.transformOrigin, pose: pose
            )
        }
        let fingertips = board.fingertips.compactMap { tip -> LayerPose? in
            guard tip.isShown(at: scene.time) else { return nil }
            let pose = tip.track.pose(at: scene.time)
            return pose.opacity > 0.001 ? pose : nil
        }
        return SceneDraw(
            style: scene.style, opacity: scene.opacity >= 0.999 ? 1 : scene.opacity,
            layers: layers, fingertips: fingertips
        )
    }

    static func frame(height: CGFloat, origin: CGPoint, pose: LayerPose) -> CGRect {
        CGRect(
            x: origin.x + pose.x - origin.x * pose.scale, y: origin.y + pose.y - origin.y * pose.scale,
            width: SchematicRenderer.gridWidth * pose.scale, height: height * pose.scale
        )
    }
}

/// Maps continuous swipe/tap page positions to discrete storyboard stills for Reduce Motion mode.
nonisolated enum StagePager {
    static func pages(of playback: StagePlayback) -> [StageBeat] {
        playback.turns.flatMap { style in
            playback.storyboard(style).playedBeats.map { StageBeat(style: style, beat: $0) }
        }
    }

    static func scene(_ page: Int, of playback: StagePlayback, opacity: Double = 1) -> StageScene {
        let hit = beat(page, of: playback)
        return playback.scene(hit.style, at: playback.storyboard(hit.style).stills[hit.beat], opacity: opacity)
    }

    static func frame(at position: Double, of playback: StagePlayback) -> StageFrame {
        let lower = position.rounded(.down)
        let progress = position - lower
        let below = scene(Int(lower), of: playback)
        let scenes = progress > 0.001 ? [below, scene(Int(lower) + 1, of: playback, opacity: progress)] : [below]
        return StageFrame(scenes: scenes)
    }

    static func beat(at position: Double, of playback: StagePlayback) -> StageBeat {
        beat(Int(position.rounded()), of: playback)
    }

    static func page(of beat: StageBeat, in playback: StagePlayback) -> Int {
        pages(of: playback).firstIndex(of: beat) ?? 0
    }

    private static func beat(_ page: Int, of playback: StagePlayback) -> StageBeat {
        let list = pages(of: playback)
        return list[(page % list.count + list.count) % list.count]
    }
}

/// Fires `PresetStage`'s caption and beat-indicator `TimelineView` once every 2 s beat boundary,
/// keeping SwiftUI layout completely decoupled from the 30 fps canvas.
nonisolated struct StageBeatSchedule: TimelineSchedule {
    let anchor: Date?

    func entries(from start: Date, mode: TimelineScheduleMode) -> Entries {
        Entries(upcoming: start, anchor: anchor)
    }

    struct Entries: Sequence, IteratorProtocol {
        var upcoming: Date?
        let anchor: Date?

        mutating func next() -> Date? {
            guard let current = upcoming else { return nil }
            let step = Storyboard.beat
            upcoming = anchor.map { startAnchor in
                let nextStep = (current.timeIntervalSince(startAnchor) / step).rounded(.down) + 1
                return startAnchor.addingTimeInterval(nextStep * step)
            }
            return current
        }
    }
}

nonisolated struct StagePalettes: Equatable, Sendable {
    let shelf: SchematicPalette
    let wall: SchematicPalette
    let ledger: SchematicPalette

    subscript(style: DesignStyle) -> SchematicPalette {
        switch style {
        case .shelf: shelf
        case .wall: wall
        case .ledger: ledger
        }
    }

    @MainActor
    init(accent: RGBColor, colorScheme: ColorScheme, contrast: ColorSchemeContrast) {
        shelf = .cached(look: .shelf, accent: accent, colorScheme: colorScheme, contrast: contrast)
        wall = .cached(look: .wall, accent: accent, colorScheme: colorScheme, contrast: contrast)
        ledger = .cached(look: .ledger, accent: accent, colorScheme: colorScheme, contrast: contrast)
    }
}

/// Asynchronous stage renderer with a bounded 12-entry LRU `CGImage` layer cache (evicted in
/// `PresetStage.onDisappear`) so steady-state 30 fps playback composites pre-rasterized layers
/// directly in `CGContext` with minimal per-frame CPU work.
nonisolated enum StageRenderer {
    static let cornerRadius: CGFloat = 16

    private static let signposter = OSSignposter(
        subsystem: PerformanceSignposts.subsystem, category: PerformanceSignposts.category
    )

    private struct LayerKey: Hashable, Sendable {
        let drawing: StageDrawing
        let height: CGFloat
        let fillsGround: Bool
        let paletteKey: SchematicPalette.Key
        let pixelWidth: Int
    }

    private struct Cache: Sendable {
        static let limit = 12
        var images: [LayerKey: CGImage] = [:]
        var order: [LayerKey] = []
    }

    private static let layerCache = OSAllocatedUnfairLock(initialState: Cache())

    static func evictCache() {
        layerCache.withLock { cache in
            cache.images.removeAll(keepingCapacity: false)
            cache.order.removeAll(keepingCapacity: false)
        }
    }

    /// Created in a `nonisolated` context so the closure is not main-actor isolated and can run off
    /// the main thread inside `Canvas(rendersAsynchronously: true)`.
    static func renderer(
        _ snapshot: StageSnapshot, palettes: StagePalettes
    ) -> @Sendable (inout GraphicsContext, CGSize) -> Void {
        { graphicsContext, size in render(snapshot, palettes: palettes, into: graphicsContext, size: size) }
    }

    static func render(
        _ snapshot: StageSnapshot, palettes: StagePalettes, into graphicsContext: GraphicsContext, size: CGSize
    ) {
        guard size.width > 0, size.height > 0, let backgroundStyle = snapshot.backgroundStyle else { return }
        let interval = signposter.beginInterval("StageDraw")
        defer { signposter.endInterval("StageDraw", interval) }
        let unit = size.width / SchematicRenderer.gridWidth
        let radius = cornerRadius / unit
        let stage = CGRect(x: 0, y: 0, width: SchematicRenderer.gridWidth, height: size.height / unit)
        graphicsContext.withCGContext { context in
            context.saveGState()
            defer { context.restoreGState() }
            let pixelsPerUnit = unit * max(min(hypot(context.ctm.a, context.ctm.b), 3), 2)
            context.scaleBy(x: unit, y: unit)
            context.saveGState()
            SchematicCanvas.clipRoundedRect(stage, radius: radius, in: context)
            context.setFillColor(palettes[backgroundStyle].ground)
            context.fill(stage)
            for scene in snapshot.scenes {
                let isOpaque = scene.opacity >= 0.999
                if !isOpaque {
                    context.saveGState()
                    context.setAlpha(scene.opacity)
                    context.beginTransparencyLayer(auxiliaryInfo: nil)
                }
                draw(
                    scene, palette: palettes[scene.style], stage: stage,
                    unit: unit, pixelsPerUnit: pixelsPerUnit, in: context
                )
                if !isOpaque {
                    context.endTransparencyLayer()
                    context.restoreGState()
                }
            }
            context.restoreGState()
            SchematicCanvas.addRoundedRect(stage.insetBy(dx: 0.25 / unit, dy: 0.25 / unit), radius: radius, in: context)
            context.setStrokeColor(palettes[backgroundStyle].separator)
            context.setLineWidth(0.5 / unit)
            context.strokePath()
        }
    }

    private static func draw(
        _ scene: StageSnapshot.SceneDraw, palette: SchematicPalette, stage: CGRect,
        unit: CGFloat, pixelsPerUnit: CGFloat, in context: CGContext
    ) {
        for layer in scene.layers {
            let pose = layer.pose
            guard StageSnapshot.frame(height: layer.height, origin: layer.transformOrigin, pose: pose)
                .intersects(stage),
                let image = cachedImage(for: layer, palette: palette, unit: unit, pixelsPerUnit: pixelsPerUnit)
            else { continue }
            let origin = layer.transformOrigin
            let drawWidth = CGFloat(image.width) / pixelsPerUnit
            let drawHeight = CGFloat(image.height) / pixelsPerUnit
            context.saveGState()
            context.translateBy(x: origin.x + pose.x, y: origin.y + pose.y)
            context.scaleBy(x: pose.scale, y: pose.scale)
            context.translateBy(x: -origin.x, y: -origin.y)
            if pose.opacity < 0.999 { context.setAlpha(pose.opacity) }
            // `CGContext.draw` places the image's bottom at `minY`; flip locally inside our Y-down context.
            context.translateBy(x: 0, y: drawHeight)
            context.scaleBy(x: 1, y: -1)
            context.draw(image, in: CGRect(x: 0, y: 0, width: drawWidth, height: drawHeight))
            context.restoreGState()
        }
        for tipPose in scene.fingertips { StagePieces.fingertip(tipPose, in: context) }
    }

    private static func cachedImage(
        for layer: StageSnapshot.LayerDraw, palette: SchematicPalette, unit: CGFloat, pixelsPerUnit: CGFloat
    ) -> CGImage? {
        let pixelWidth = Int((SchematicRenderer.gridWidth * pixelsPerUnit).rounded(.up))
        let pixelHeight = Int((layer.height * pixelsPerUnit).rounded(.up))
        guard pixelWidth > 0, pixelHeight > 0 else { return nil }
        let key = LayerKey(
            drawing: layer.drawing, height: layer.height, fillsGround: layer.fillsGround,
            paletteKey: palette.key, pixelWidth: pixelWidth
        )
        if let hit = lookupCache(key) { return hit }
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let bitmap = CGContext(
            data: nil, width: pixelWidth, height: pixelHeight, bitsPerComponent: 8, bytesPerRow: 0,
            space: SchematicPalette.srgb, bitmapInfo: bitmapInfo
        ) else { return nil }
        // Flip the offscreen bitmap to Y-down so schematic coordinates map directly to top-down pixels.
        bitmap.translateBy(x: 0, y: CGFloat(pixelHeight))
        bitmap.scaleBy(x: pixelsPerUnit, y: -pixelsPerUnit)
        if layer.fillsGround {
            bitmap.setFillColor(palette.ground)
            bitmap.fill(CGRect(x: 0, y: 0, width: SchematicRenderer.gridWidth, height: layer.height))
        }
        let canvas = SchematicCanvas(context: bitmap, palette: palette, height: layer.height, hairline: 0.5 / unit)
        StagePieces.draw(layer.drawing, in: canvas)
        guard let image = bitmap.makeImage() else { return nil }
        storeInCache(image, for: key)
        return image
    }

    private static func lookupCache(_ key: LayerKey) -> CGImage? {
        layerCache.withLock { cache in
            guard let image = cache.images[key] else { return nil }
            if cache.order.last != key, let index = cache.order.firstIndex(of: key) {
                cache.order.remove(at: index)
                cache.order.append(key)
            }
            return image
        }
    }

    private static func storeInCache(_ image: CGImage, for key: LayerKey) {
        layerCache.withLock { cache in
            if cache.images[key] == nil {
                if cache.order.count >= Cache.limit { cache.images.removeValue(forKey: cache.order.removeFirst()) }
                cache.order.append(key)
            }
            cache.images[key] = image
        }
    }
}

private struct StageSnapshotCanvas: View, Equatable {
    let snapshot: StageSnapshot
    let palettes: StagePalettes

    var body: some View {
        Canvas(rendersAsynchronously: true, renderer: StageRenderer.renderer(snapshot, palettes: palettes))
    }
}

struct StageCanvas: View, Equatable {
    let playback: StagePlayback
    let palettes: StagePalettes

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !playback.isRunning)) { timeline in
            let snapshot = StageSnapshot(playback.frame(at: playback.time(at: timeline.date)))
            StageSnapshotCanvas(snapshot: snapshot, palettes: palettes).equatable()
        }
    }
}

struct StageStill: View, Animatable {
    var position: Double
    let playback: StagePlayback
    let palettes: StagePalettes

    var animatableData: Double { get { position } set { position = newValue } }

    var body: some View {
        let snapshot = StageSnapshot(StagePager.frame(at: position, of: playback))
        StageSnapshotCanvas(snapshot: snapshot, palettes: palettes).equatable()
    }
}

/// Isolates the 30 fps `TimelineView` inside its own `UIHostingController` so frame ticks never
/// invalidate or re-diff parent SwiftUI views (such as `ExperienceOfferSheet` or `DesignSetupScreen`).
struct StageHost: UIViewControllerRepresentable {
    let playback: StagePlayback
    let palettes: StagePalettes

    func makeUIViewController(context: Context) -> UIHostingController<StageCanvas> {
        let host = UIHostingController(rootView: StageCanvas(playback: playback, palettes: palettes))
        host.sizingOptions = []
        host.safeAreaRegions = []
        host.view.backgroundColor = .clear
        host.view.isUserInteractionEnabled = false
        host.view.accessibilityElementsHidden = true
        return host
    }

    func updateUIViewController(_ host: UIHostingController<StageCanvas>, context: Context) {
        let canvas = StageCanvas(playback: playback, palettes: palettes)
        if host.rootView != canvas { host.rootView = canvas }
    }
}
