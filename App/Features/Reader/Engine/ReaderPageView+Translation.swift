import EhCore
import EhFeatures
import Synchronization
import UIKit

// MARK: - Page Translation State & Wipe Line

struct ReaderPageTranslation {
    var overlay: PageTranslationOverlay?
    var isDisplayed = false
    var view: ReaderTranslationOverlayView?
    var wipe: ReaderTranslationWipeLine?
    /// Set when an offscreen page drops its overlay bitmaps under memory pressure.
    var needsReload = false
}

struct ReaderTranslationWipeLine {
    var fraction: CGFloat
    weak var space: UIView?
}

// MARK: - ReaderPageView Translation Extension

extension ReaderPageView {
    var showsTranslation: Bool { translation.view?.isHidden == false }

    /// Applies an overlay update with O(N) incremental patch preparation during progressive
    /// `.translating` draws. Finalized `.translated` (`drawn == nil`) always loads the written
    /// patch file because `PageRenderer` emits `onDrawn` before—not after—the final repaint.
    func setTranslation(_ overlay: PageTranslationOverlay?, isDisplayed: Bool) {
        translation.isDisplayed = isDisplayed
        guard overlay != translation.overlay else {
            updateTranslationVisibility(animated: false)
            return
        }
        let previous = translation.overlay
        let sameStream = previous?.patchFile == overlay?.patchFile && previous?.variant == overlay?.variant

        translationLoad?.cancel()
        translationLoad = nil
        translation.overlay = overlay
        // Clear immediately when removing or switching variants/files so stale patches never linger.
        if overlay == nil || !sameStream { translation.view?.clear() }
        updateTranslationVisibility(animated: false)
        guard let overlay else { return }

        if overlay.drawn == nil, let cached = ReaderTranslationOverlayLoader.cached(for: overlay) {
            show(cached, appending: false, animated: false)
            return
        }
        let existingCount = incrementalExistingCount(for: overlay, sameStream: sameStream)
        startTranslationLoad(overlay, existingCount: existingCount, appending: existingCount > 0)
    }

    private func incrementalExistingCount(for overlay: PageTranslationOverlay, sameStream: Bool) -> Int {
        guard sameStream, let drawn = overlay.drawn, let view = translation.view, view.canAppend(drawn) else {
            return 0
        }
        return view.patchCount
    }

    private func startTranslationLoad(_ overlay: PageTranslationOverlay, existingCount: Int, appending: Bool) {
        translationLoad = Task { [weak self] in
            do {
                let patches = try await ReaderTranslationOverlayLoader.load(overlay, existingCount: existingCount)
                guard !Task.isCancelled, let self, translation.overlay == overlay else { return }
                translationLoad = nil
                show(patches, appending: appending)
            } catch {
                guard !Task.isCancelled, !(error is CancellationError), let self, translation.overlay == overlay
                else { return }
                translationLoad = nil
                delegate?.pageView(self, didFailToShowTranslation: overlay)
            }
        }
    }

    func setTranslationDisplayed(_ isDisplayed: Bool) {
        guard isDisplayed != translation.isDisplayed else { return }
        translation.isDisplayed = isDisplayed
        updateTranslationVisibility(animated: false)
    }

    func translationImageDidChange(animated: Bool) {
        UIView.performWithoutAnimation { placeTranslation() }
        updateTranslationVisibility(animated: animated)
    }

    func dropTranslation() {
        translationLoad?.cancel()
        translationLoad = nil
        translation.overlay = nil
        translation.isDisplayed = false
        translation.wipe = nil
        translation.needsReload = false
        translation.view?.clear()
        updateTranslationVisibility(animated: false)
    }

    func dropTranslationForMemoryWarning() {
        guard translation.overlay != nil || translation.view?.hasPatches == true else { return }
        translationLoad?.cancel()
        translationLoad = nil
        translation.overlay = nil
        translation.needsReload = true
        translation.view?.clear()
        updateTranslationVisibility(animated: false)
    }

    func setTranslationWipe(_ wipe: ReaderTranslationWipeLine?) {
        translation.wipe = wipe
        placeTranslationWipe()
    }

    func updateTranslationWipeOnMove(_ wipe: ReaderTranslationWipeLine?) {
        translation.wipe = wipe
        placeTranslationWipeOnMove()
    }

    func placeTranslationWipe() {
        guard let view = translation.view, view.hasPatches else { return }
        guard let wipe = translation.wipe, let space = wipe.space, let window, space.window === window else {
            view.showOnly(fromX: nil)
            return
        }
        guard !view.isHidden else { return }
        let line = CGPoint(x: space.bounds.minX + space.bounds.width * wipe.fraction, y: space.bounds.midY)
        view.showOnly(fromX: view.convert(line, from: space).x)
    }

    /// Scroll/zoom hot path: skips hidden overlays and offscreen overlays already clamped to the edge.
    func placeTranslationWipeOnMove() {
        guard let view = translation.view, !view.isHidden, view.hasPatches,
              let wipe = translation.wipe, let space = wipe.space, let window, space.window === window
        else { return }
        let frameInSpace = convert(bounds, to: space)
        let lineX = space.bounds.minX + space.bounds.width * wipe.fraction
        if !frameInSpace.intersects(space.bounds) {
            if frameInSpace.maxX <= lineX, view.visibleFromX == view.pageSize.width { return }
            if frameInSpace.minX >= lineX, view.visibleFromX == 0 { return }
        }
        let line = CGPoint(x: lineX, y: space.bounds.midY)
        view.showOnly(fromX: view.convert(line, from: space).x)
    }

    func placeTranslation() {
        guard let view = translation.view, view.hasPatches, let size = imageView.image?.size,
              size.width > 0, size.height > 0
        else { return }
        let fitted = ReaderGeometry.aspectFitSize(aspectRatio: size.width / size.height, in: bounds.size)
        let imageRect = CGRect(
            x: bounds.midX - fitted.width / 2, y: bounds.midY - fitted.height / 2,
            width: fitted.width, height: fitted.height
        )
        view.place(over: imageRect, displayScale: traitCollection.displayScale)
        placeTranslationWipe()
    }

    private func show(_ patches: PageTranslationPatches, appending: Bool, animated: Bool = true) {
        let view: ReaderTranslationOverlayView
        if let existing = translation.view {
            view = existing
        } else {
            view = ReaderTranslationOverlayView()
            insertSubview(view, aboveSubview: imageView)
            translation.view = view
        }
        let wasHidden = view.isHidden
        view.show(patches, appending: appending)
        UIView.performWithoutAnimation { placeTranslation() }
        updateTranslationVisibility(animated: animated && wasHidden)
    }

    private func updateTranslationVisibility(animated: Bool) {
        guard let view = translation.view else { return }
        let shows = translation.isDisplayed && showsImage && view.hasPatches
        if shows == view.isHidden {
            view.layer.removeAllAnimations()
            view.alpha = 1
            view.isHidden = !shows
            if shows { placeTranslationWipe() }
            if shows, animated, !UIAccessibility.isReduceMotionEnabled {
                view.alpha = 0
                UIView.animate(withDuration: 0.2, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
                    view.alpha = 1
                }
            }
        }
        setLiveTextSuspended(shows)
    }
}

// MARK: - ReaderTranslationOverlayLoader (O(N) Incremental + Bounded LRU Cache)

nonisolated enum ReaderTranslationOverlayLoader {
    private struct CacheKey: Hashable, Sendable {
        let patchFile: URL
        let variant: String
    }

    private struct CacheState {
        var entries: [CacheKey: PageTranslationPatches] = [:]
        var order: [CacheKey] = []
    }

    private static let cacheCapacity = 8
    private static let cache = Mutex(CacheState())
    private static let memoryObserverInstalled = Mutex(false)

    static func cached(for overlay: PageTranslationOverlay) -> PageTranslationPatches? {
        guard overlay.drawn == nil else { return nil }
        let key = CacheKey(patchFile: overlay.patchFile, variant: overlay.variant)
        return cache.withLock { state in
            guard let found = state.entries[key] else { return nil }
            if let index = state.order.firstIndex(of: key), index != state.order.count - 1 {
                state.order.remove(at: index)
                state.order.append(key)
            }
            return found
        }
    }

    /// Prepares only newly added patches (`patches[existingCount...]`) off the main actor.
    @concurrent
    static func load(_ overlay: PageTranslationOverlay, existingCount: Int = 0) async throws -> PageTranslationPatches {
        installMemoryWarningObserverIfNeeded()
        if let hit = cached(for: overlay) { return hit }
        #if DEBUG || HARNESS
        loads.withLock { $0 += 1 }
        #endif
        var patches = try await overlay.patches()
        let start = min(max(existingCount, 0), patches.patches.count)
        for index in start..<patches.patches.count {
            try Task.checkCancellation()
            if let prepared = UIImage(cgImage: patches.patches[index].image).preparingForDisplay()?.cgImage {
                patches.patches[index].image = prepared
            }
        }
        if overlay.drawn == nil {
            store(patches, for: CacheKey(patchFile: overlay.patchFile, variant: overlay.variant))
        }
        return patches
    }

    private static func store(_ patches: PageTranslationPatches, for key: CacheKey) {
        cache.withLock { state in
            state.entries[key] = patches
            if let index = state.order.firstIndex(of: key) {
                state.order.remove(at: index)
            }
            state.order.append(key)
            while state.order.count > cacheCapacity {
                let oldest = state.order.removeFirst()
                state.entries.removeValue(forKey: oldest)
            }
        }
    }

    private static func installMemoryWarningObserverIfNeeded() {
        let shouldInstall = memoryObserverInstalled.withLock { installed -> Bool in
            guard !installed else { return false }
            installed = true
            return true
        }
        guard shouldInstall else { return }
        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: nil
        ) { _ in
            cache.withLock { state in
                state.entries.removeAll(keepingCapacity: false)
                state.order.removeAll(keepingCapacity: false)
            }
        }
    }

    #if DEBUG || HARNESS
    static var loadCount: Int { loads.withLock { $0 } }
    private static let loads = Mutex(0)
    #endif
}

private nonisolated struct PatchRectKey: Hashable {
    var x: CGFloat
    var y: CGFloat
    var width: CGFloat
    var height: CGFloat

    init(_ rect: CGRect) {
        x = rect.origin.x
        y = rect.origin.y
        width = rect.size.width
        height = rect.size.height
    }
}

// MARK: - ReaderTranslationOverlayView

/// Axis-aligned `CALayer` patch overlay supporting incremental append, rect-keyed layer reuse,
/// and zero-bitmap compare wipe.
final class ReaderTranslationOverlayView: UIView {
    private(set) var pageSize = CGSize.zero
    private(set) var visibleFromX: CGFloat?

    private var patchLayers: [CALayer] = []
    private var usesMipmaps = false
    private var imageRect = CGRect.zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isOpaque = false
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    var hasPatches: Bool { !patchLayers.isEmpty }
    var patchCount: Int { patchLayers.count }

    func canAppend(_ patches: PageTranslationPatches) -> Bool {
        guard !patchLayers.isEmpty, pageSize == patches.pageSize,
              patchLayers.count <= patches.patches.count
        else { return false }
        for index in patchLayers.indices where patchLayers[index].frame != patches.patches[index].rect {
            return false
        }
        return true
    }

    /// Updates patch layers without rebuilding unchanged layers: fast-appends trailing patches or
    /// reuses existing `CALayer`s by patch rect (preserving compare-wipe state) on middle inserts.
    func show(_ patches: PageTranslationPatches, appending: Bool = true) {
        guard patches.pageSize.width > 0, patches.pageSize.height > 0, !patches.patches.isEmpty else {
            clear()
            return
        }
        let filter: CALayerContentsFilter = usesMipmaps ? .trilinear : .linear
        if appending, canAppend(patches) {
            appendPatches(patches.patches[patchLayers.count...], filter: filter)
            return
        }
        if pageSize == patches.pageSize, !patchLayers.isEmpty {
            reconcilePatches(patches.patches, filter: filter)
            return
        }
        clear()
        pageSize = patches.pageSize
        appendPatches(patches.patches[...], filter: filter)
    }

    private func appendPatches(_ slice: ArraySlice<PageTranslationPatches.Patch>, filter: CALayerContentsFilter) {
        guard !slice.isEmpty else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for patch in slice {
            let layer = makePatchLayer(for: patch, filter: filter)
            self.layer.addSublayer(layer)
            patchLayers.append(layer)
        }
        CATransaction.commit()
    }

    private func reconcilePatches(_ patches: [PageTranslationPatches.Patch], filter: CALayerContentsFilter) {
        var reusable: [PatchRectKey: [CALayer]] = Dictionary(minimumCapacity: patchLayers.count)
        for layer in patchLayers {
            reusable[PatchRectKey(layer.frame), default: []].append(layer)
        }
        var updated: [CALayer] = []
        updated.reserveCapacity(patches.count)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        var currentSublayers = self.layer.sublayers ?? []
        for (index, patch) in patches.enumerated() {
            let key = PatchRectKey(patch.rect)
            let layer: CALayer
            if var bucket = reusable[key], !bucket.isEmpty {
                layer = bucket.removeFirst()
                reusable[key] = bucket.isEmpty ? nil : bucket
                if layer.contents.map({ ObjectIdentifier($0 as AnyObject) }) != ObjectIdentifier(patch.image) {
                    layer.contents = patch.image
                }
                if layer.minificationFilter != filter {
                    layer.minificationFilter = filter
                }
            } else {
                layer = makePatchLayer(for: patch, filter: filter)
            }
            updated.append(layer)
            if !currentSublayers.indices.contains(index) || currentSublayers[index] !== layer {
                self.layer.insertSublayer(layer, at: UInt32(index))
                if let existingIndex = currentSublayers.firstIndex(where: { $0 === layer }) {
                    currentSublayers.remove(at: existingIndex)
                }
                currentSublayers.insert(layer, at: min(index, currentSublayers.count))
            }
        }
        for leftover in reusable.values.flatMap({ $0 }) {
            leftover.removeFromSuperlayer()
        }
        patchLayers = updated
        CATransaction.commit()
    }

    private func makePatchLayer(
        for patch: PageTranslationPatches.Patch, filter: CALayerContentsFilter
    ) -> CALayer {
        let layer = CALayer()
        layer.frame = patch.rect
        layer.contents = patch.image
        layer.contentsGravity = .resize
        layer.minificationFilter = filter
        return layer
    }

    func clear() {
        visibleFromX = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.masksToBounds = false
        patchLayers.forEach { $0.removeFromSuperlayer() }
        CATransaction.commit()
        patchLayers = []
        pageSize = .zero
    }

    func showOnly(fromX x: CGFloat?) {
        let clamped = x.map { min(max($0, 0), pageSize.width) }
        guard clamped != visibleFromX else { return }
        visibleFromX = clamped
        let shouldClip = clamped != nil
        if layer.masksToBounds != shouldClip {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.masksToBounds = shouldClip
            CATransaction.commit()
        }
        layOutVisiblePart()
    }

    func place(over imageRect: CGRect, displayScale: CGFloat) {
        guard pageSize.width > 0, pageSize.height > 0, imageRect.width > 0, imageRect.height > 0 else { return }
        self.imageRect = imageRect
        let scale = layOutVisiblePart()

        let needsMipmaps = scale.a * max(displayScale, 1) < 0.5
        guard needsMipmaps != usesMipmaps else { return }
        usesMipmaps = needsMipmaps
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let filter: CALayerContentsFilter = needsMipmaps ? .trilinear : .linear
        for layer in patchLayers { layer.minificationFilter = filter }
        CATransaction.commit()
    }

    @discardableResult
    private func layOutVisiblePart() -> CGAffineTransform {
        guard pageSize.width > 0, pageSize.height > 0, imageRect.width > 0, imageRect.height > 0 else {
            return layer.affineTransform()
        }
        let start = visibleFromX ?? 0
        let shown = CGRect(x: start, y: 0, width: pageSize.width - start, height: pageSize.height)
        let scaleX = imageRect.width / pageSize.width
        let scaleY = imageRect.height / pageSize.height
        let scale = CGAffineTransform(scaleX: scaleX, y: scaleY)
        let centre = CGPoint(x: imageRect.minX + shown.midX * scaleX, y: imageRect.minY + shown.midY * scaleY)
        let currentTransform = layer.affineTransform()
        if layer.bounds != shown || layer.position != centre || currentTransform != scale {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if layer.bounds != shown { layer.bounds = shown }
            if layer.position != centre { layer.position = centre }
            if currentTransform != scale { layer.setAffineTransform(scale) }
            CATransaction.commit()
        }
        return scale
    }
}
