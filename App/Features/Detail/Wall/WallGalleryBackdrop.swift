import CoreGraphics
import EhCore
import EhModels
import SwiftUI
import Synchronization
import UIKit

// MARK: - WallCoverPalette

/// Caches extracted cover palettes and pre-rendered static 3×3 gradient textures (48×48 sRGB, ~9 KB)
/// so Wall's backdrop renders in one GPU bilinear texture fetch instead of a live Metal `MeshGradient`
/// composited behind `ScrollView` on every scroll frame.
enum WallCoverPalette {
    nonisolated struct Entry: Sendable {
        let palette: CoverPalette
        let texture: CGImage
    }

    private nonisolated static let paletteCache = BoundedValueCache<URL, CoverPalette>(capacity: 64)
    private nonisolated static let textureCache = BoundedValueCache<CoverPalette, CGImage>(capacity: 64)
    private nonisolated static let memoryObserverInstalled = Mutex(false)
    private nonisolated static let textureSize = 48

    nonisolated static func cached(_ url: URL?) -> Entry? {
        guard let url, let palette = paletteCache.value(for: url) else { return nil }
        let texture = textureCache.value(for: palette) ?? {
            guard let rendered = renderTexture(for: palette) else { return nil }
            textureCache.insert(rendered, for: palette)
            return rendered
        }()
        guard let texture else { return nil }
        return Entry(palette: palette, texture: texture)
    }

    static func load(_ url: URL) async -> Entry? {
        installMemoryWarningObserverIfNeeded()
        if let hit = cached(url) { return hit }
        // Fast path: reuse an already-decoded in-memory cover without hopping through `CoverLoads.shared.load`.
        if let memory = CoverLoads.memoryImage(for: url), let bitmap = memory.cgImage {
            return await extractAndRender(url: url, bitmap: bitmap)
        }
        guard case .image(let image) = await CoverLoads.shared.load(url), let bitmap = image.cgImage else {
            return nil
        }
        return await extractAndRender(url: url, bitmap: bitmap)
    }

    @concurrent
    private nonisolated static func extractAndRender(url: URL, bitmap: CGImage) async -> Entry? {
        let palette: CoverPalette
        if let cached = paletteCache.value(for: url) {
            palette = cached
        } else {
            guard let extracted = CoverPaletteExtractor.palette(of: bitmap) else { return nil }
            paletteCache.insert(extracted, for: url)
            palette = extracted
        }
        let texture: CGImage
        if let cached = textureCache.value(for: palette) {
            texture = cached
        } else {
            guard let rendered = renderTexture(for: palette) else { return nil }
            textureCache.insert(rendered, for: palette)
            texture = rendered
        }
        return Entry(palette: palette, texture: texture)
    }

    private nonisolated static func installMemoryWarningObserverIfNeeded() {
        let shouldInstall = memoryObserverInstalled.withLock { installed -> Bool in
            guard !installed else { return false }
            installed = true
            return true
        }
        guard shouldInstall else { return }
        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: nil
        ) { _ in
            paletteCache.removeAll()
            textureCache.removeAll()
        }
    }

    /// Rasterizes the 3×3 cover mesh once into a tiny premultiplied sRGB texture.
    private nonisolated static func renderTexture(for palette: CoverPalette) -> CGImage? {
        let colors = palette.colors
        guard colors.count >= CoverPaletteExtractor.colorCount,
              let space = CGColorSpace(name: CGColorSpace.sRGB)
        else { return nil }
        let top = [rgb(colors[1]), rgb(colors[0]), rgb(colors[2])]
        let mid = [rgb(colors[3]), rgb(colors[0]), rgb(colors[4])]
        let side = textureSize
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let denom = Double(side - 1)
        for row in 0..<side {
            let vPos = Double(row) / denom
            for col in 0..<side {
                let uPos = Double(col) / denom
                let topCol = sample3(top, uPos)
                let midCol = sample3(mid, uPos)
                let vMid = 0.55 - 0.05 * sin(uPos * .pi)
                let color: SIMD3<Double>
                let alpha: Double
                if vPos <= vMid {
                    let frac = smoothstep(vPos / vMid)
                    color = topCol + (midCol - topCol) * frac
                    alpha = 0.62 + (0.44 - 0.62) * frac
                } else {
                    let frac = smoothstep((vPos - vMid) / (1 - vMid))
                    color = midCol
                    alpha = 0.44 * (1 - frac)
                }
                let idx = (row * side + col) * 4
                pixels[idx] = byte(color.x * alpha)
                pixels[idx + 1] = byte(color.y * alpha)
                pixels[idx + 2] = byte(color.z * alpha)
                pixels[idx + 3] = byte(alpha)
            }
        }
        let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrderDefault.rawValue
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(
            width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
            space: space, bitmapInfo: CGBitmapInfo(rawValue: info), provider: provider,
            decode: nil, shouldInterpolate: true, intent: .defaultIntent
        )
    }

    private nonisolated static func rgb(_ color: RGBColor) -> SIMD3<Double> {
        SIMD3(color.red, color.green, color.blue)
    }

    private nonisolated static func sample3(_ row: [SIMD3<Double>], _ pos: Double) -> SIMD3<Double> {
        if pos <= 0.5 {
            let frac = smoothstep(pos * 2)
            return row[0] + (row[1] - row[0]) * frac
        }
        let frac = smoothstep((pos - 0.5) * 2)
        return row[1] + (row[2] - row[1]) * frac
    }

    private nonisolated static func smoothstep(_ value: Double) -> Double {
        let clamped = min(max(value, 0), 1)
        return clamped * clamped * (3 - 2 * clamped)
    }

    private nonisolated static func byte(_ value: Double) -> UInt8 {
        UInt8(min(max((value * 255).rounded(), 0), 255))
    }
}

/// Thread-safe bounded LRU cache for cover palettes and static gradient textures.
private nonisolated final class BoundedValueCache<Key: Hashable & Sendable, Value: Sendable>: Sendable {
    private struct Storage {
        var values: [Key: Value] = [:]
        var order: [Key] = []
    }

    private let capacity: Int
    private let storage = Mutex(Storage())

    init(capacity: Int) {
        self.capacity = max(capacity, 1)
    }

    func value(for key: Key) -> Value? {
        storage.withLock { state in
            guard let found = state.values[key] else { return nil }
            if let index = state.order.firstIndex(of: key), index != state.order.count - 1 {
                state.order.remove(at: index)
                state.order.append(key)
            }
            return found
        }
    }

    func insert(_ value: Value, for key: Key) {
        storage.withLock { state in
            state.values[key] = value
            if let index = state.order.firstIndex(of: key) {
                state.order.remove(at: index)
            }
            state.order.append(key)
            while state.order.count > capacity {
                let oldest = state.order.removeFirst()
                state.values.removeValue(forKey: oldest)
            }
        }
    }

    func removeAll() {
        storage.withLock { state in
            state.values.removeAll(keepingCapacity: false)
            state.order.removeAll(keepingCapacity: false)
        }
    }
}

// MARK: - Backdrop & Cover Layers

private struct WallGalleryBackdrop: View, Equatable {
    let entry: WallCoverPalette.Entry?
    let height: CGFloat
    let ground: Color

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.entry?.palette == rhs.entry?.palette && lhs.height == rhs.height && lhs.ground == rhs.ground
    }

    var body: some View {
        ground
            .overlay(alignment: .top) {
                if let texture = entry?.texture {
                    Image(decorative: texture, scale: 1)
                        .resizable()
                        .interpolation(.high)
                        .frame(height: height)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.35), value: entry?.palette)
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

struct WallGalleryBackdropLayer: View {
    let coverURL: URL?
    let height: CGFloat
    let ground: Color

    @State private var loaded: (url: URL, entry: WallCoverPalette.Entry)?

    var body: some View {
        let entry = (loaded?.url == coverURL ? loaded?.entry : nil) ?? WallCoverPalette.cached(coverURL)
        WallGalleryBackdrop(entry: entry, height: height, ground: ground)
            .equatable()
            // Re-run after a memory-warning eviction clears `WallCoverPalette` instead of staying blank.
            .task(id: entry == nil ? coverURL : nil) {
                guard entry == nil, let coverURL else { return }
                if let fetched = await WallCoverPalette.load(coverURL) {
                    loaded = (coverURL, fetched)
                }
            }
    }
}

@Observable
final class WallCoverCoverage {
    var isCovered = false
}

struct WallGalleryCoverLayer: View {
    let url: URL?
    let size: CGSize
    let coverage: WallCoverCoverage

    @Environment(\.look) private var look

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        CoverImage(url: url, size: size, cornerRadius: 12)
            .background {
                shape
                    .fill(look.background)
                    .shadow(color: .black.opacity(0.4), radius: 22, y: 16)
            }
            .overlay { shape.strokeBorder(.gray.opacity(0.35), lineWidth: 0.5) }
            .opacity(coverage.isCovered ? 0 : 1)
    }
}
