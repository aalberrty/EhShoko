import CoreGraphics

// MARK: - Vertical strip layout (Fenwick Tree)

/// Vertical strip geometry backed by an integer-pixel Binary Indexed Tree so aspect-ratio updates
/// and `minY` / `page(atY:)` queries run in O(log N) with zero floating-point accumulation drift.
nonisolated public struct ReaderStripLayout: Sendable, Equatable {
    public static let placeholderAspectRatio: CGFloat = 0.7

    nonisolated public struct Anchor: Sendable, Equatable {
        public var page: Int
        public var fraction: CGFloat

        public init(page: Int, fraction: CGFloat) {
            self.page = page
            self.fraction = fraction
        }
    }

    public private(set) var width: CGFloat
    public private(set) var gap: CGFloat
    public let displayScale: CGFloat
    public private(set) var pagesHeight: CGFloat = 0
    public private(set) var trailerHeight: CGFloat = 0

    private var aspectRatios: [CGFloat?]
    private var pixelHeights: [Int]
    private var totalPixels = 0
    /// 1-indexed Fenwick tree over `pixelHeights`.
    private var bit: [Int]

    public init(
        pageCount: Int, width: CGFloat, gap: CGFloat, displayScale: CGFloat,
        aspectRatio: (Int) -> CGFloat?
    ) {
        let count = max(pageCount, 0)
        self.width = max(width, 0)
        self.gap = max(gap, 0)
        self.displayScale = displayScale > 0 ? displayScale : 1
        aspectRatios = (0..<count).map { aspectRatio($0 + 1) }
        pixelHeights = Array(repeating: 0, count: count)
        bit = Array(repeating: 0, count: count + 1)
        rebuildTree()
    }

    public var pageCount: Int { pixelHeights.count }

    public var contentHeight: CGFloat { trailerFrame.map(\.maxY) ?? pagesHeight }

    public var trailerFrame: CGRect? {
        guard trailerHeight > 0, !pixelHeights.isEmpty else { return nil }
        return CGRect(x: 0, y: pagesHeight + gap, width: width, height: trailerHeight)
    }

    // MARK: Queries

    public func frame(ofPage page: Int) -> CGRect {
        guard contains(page) else { return .zero }
        let index = page - 1
        return CGRect(x: 0, y: minY(ofIndex: index), width: width, height: height(at: index))
    }

    public func page(atY y: CGFloat) -> Int? {
        pageAndMinY(atY: y)?.page
    }

    public func pages(fromY minY: CGFloat, toY maxY: CGFloat) -> ClosedRange<Int>? {
        guard let (firstPage, firstMinY) = pageAndMinY(atY: minY),
              let last = page(atY: maxY)
        else { return nil }
        var first = firstPage
        if first < last, firstMinY + height(at: first - 1) <= minY {
            first += 1
        }
        return first...max(first, last)
    }

    public func maximumOffset(viewportHeight: CGFloat) -> CGFloat {
        max(contentHeight - viewportHeight, 0)
    }

    public func maximumPageOffset(viewportHeight: CGFloat) -> CGFloat {
        max(pagesHeight - viewportHeight, 0)
    }

    public func offset(forPage page: Int, viewportHeight: CGFloat) -> CGFloat {
        guard !pixelHeights.isEmpty else { return 0 }
        let frame = frame(ofPage: min(max(page, 1), pageCount))
        let proposed = frame.height <= viewportHeight ? frame.midY - viewportHeight / 2 : frame.minY
        let aligned = (proposed * displayScale).rounded() / displayScale
        return min(max(aligned, 0), maximumPageOffset(viewportHeight: viewportHeight))
    }

    public func trailerOffset(viewportHeight: CGFloat) -> CGFloat? {
        guard let frame = trailerFrame else { return nil }
        let proposed = frame.height <= viewportHeight ? frame.midY - viewportHeight / 2 : frame.minY
        let aligned = (proposed * displayScale).rounded() / displayScale
        return min(max(aligned, 0), maximumOffset(viewportHeight: viewportHeight))
    }

    public func isTrailerCurrent(viewportMinY: CGFloat, viewportHeight: CGFloat) -> Bool {
        guard let frame = trailerFrame else { return false }
        if viewportMinY + viewportHeight / 2 >= frame.minY { return true }
        let maximum = maximumOffset(viewportHeight: viewportHeight)
        let isAtEnd = maximum <= 0 || viewportMinY >= maximum - 0.5
        return isAtEnd && viewportMinY + viewportHeight > frame.minY
    }

    public func currentPage(viewportMinY: CGFloat, viewportHeight: CGFloat) -> Int? {
        guard !pixelHeights.isEmpty else { return nil }
        let maximum = maximumPageOffset(viewportHeight: viewportHeight)
        if maximum > 0 {
            if viewportMinY <= 0 { return 1 }
            if viewportMinY >= maximum - 0.5 { return pageCount }
        }
        return page(atY: viewportMinY + viewportHeight / 2)
    }

    public func anchor(atY y: CGFloat) -> Anchor? {
        guard let (page, minY) = pageAndMinY(atY: y) else { return nil }
        let pageHeight = height(at: page - 1)
        let fraction = pageHeight > 0 ? (y - minY) / pageHeight : 0
        return Anchor(page: page, fraction: min(max(fraction, 0), 1))
    }

    public func y(for anchor: Anchor) -> CGFloat {
        guard !pixelHeights.isEmpty else { return 0 }
        let frame = frame(ofPage: min(max(anchor.page, 1), pageCount))
        return frame.minY + frame.height * anchor.fraction
    }

    public static func scrollAdjustment(
        forHeightDelta heightDelta: CGFloat, pageMinY: CGFloat, viewportMinY: CGFloat
    ) -> CGFloat {
        pageMinY < viewportMinY ? heightDelta : 0
    }

    // MARK: Changes

    @discardableResult
    public mutating func setAspectRatio(_ ratio: CGFloat?, forPage page: Int) -> CGFloat {
        guard contains(page) else { return 0 }
        let index = page - 1
        aspectRatios[index] = ratio
        let newPixels = pixelHeight(forAspectRatio: ratio)
        let oldPixels = pixelHeights[index]
        guard newPixels != oldPixels else { return 0 }
        let delta = CGFloat(newPixels) / displayScale - CGFloat(oldPixels) / displayScale
        let pixelDelta = newPixels - oldPixels
        pixelHeights[index] = newPixels
        totalPixels += pixelDelta
        var treeIndex = index + 1
        let count = pixelHeights.count
        while treeIndex <= count {
            bit[treeIndex] += pixelDelta
            treeIndex += treeIndex & -treeIndex
        }
        updatePagesHeight()
        return delta
    }

    public mutating func setWidth(_ newWidth: CGFloat) {
        let newWidth = max(newWidth, 0)
        guard newWidth != width else { return }
        width = newWidth
        rebuildTree()
    }

    public mutating func setGap(_ newGap: CGFloat) {
        let newGap = max(newGap, 0)
        guard newGap != gap else { return }
        gap = newGap
        updatePagesHeight()
    }

    public mutating func setTrailerHeight(_ height: CGFloat) {
        trailerHeight = height.isFinite ? max(height, 0) : 0
    }

    // MARK: Fenwick internals

    private func contains(_ page: Int) -> Bool { page >= 1 && page <= pixelHeights.count }

    private func height(at index: Int) -> CGFloat {
        CGFloat(pixelHeights[index]) / displayScale
    }

    private func minY(ofIndex index: Int) -> CGFloat {
        CGFloat(prefixPixels(index)) / displayScale + CGFloat(index) * gap
    }

    private func prefixPixels(_ count: Int) -> Int {
        var sum = 0
        var treeIndex = count
        while treeIndex > 0 {
            sum += bit[treeIndex]
            treeIndex -= treeIndex & -treeIndex
        }
        return sum
    }

    /// Binary lifting over the Fenwick tree finding the largest page index with `minY <= y` in O(log N).
    private func pageAndMinY(atY y: CGFloat) -> (page: Int, minY: CGFloat)? {
        let count = pixelHeights.count
        guard count > 0 else { return nil }
        var pos = 0
        var accPixels = 0
        var step = 1 << (Int.bitWidth - 1 - count.leadingZeroBitCount)
        while step > 0 {
            let next = pos + step
            if next < count {
                let candidatePixels = accPixels + bit[next]
                let candidateMinY = CGFloat(candidatePixels) / displayScale + CGFloat(next) * gap
                if candidateMinY <= y {
                    pos = next
                    accPixels = candidatePixels
                }
            }
            step >>= 1
        }
        return (pos + 1, CGFloat(accPixels) / displayScale + CGFloat(pos) * gap)
    }

    private func pixelHeight(forAspectRatio ratio: CGFloat?) -> Int {
        var usable = Self.placeholderAspectRatio
        if let ratio, ratio.isFinite, ratio > 0 { usable = ratio }
        let scaled = (width / usable * displayScale).rounded()
        guard scaled.isFinite else { return 1 }
        return max(Int(min(scaled, CGFloat(Int.max / 1_000_000))), 1)
    }

    private mutating func rebuildTree() {
        let count = pixelHeights.count
        guard count > 0 else {
            totalPixels = 0
            pagesHeight = 0
            return
        }
        var sum = 0
        for index in 0..<count {
            let pixels = pixelHeight(forAspectRatio: aspectRatios[index])
            pixelHeights[index] = pixels
            bit[index + 1] = pixels
            sum += pixels
        }
        for treeIndex in 1...count {
            let parent = treeIndex + (treeIndex & -treeIndex)
            if parent <= count { bit[parent] += bit[treeIndex] }
        }
        totalPixels = sum
        updatePagesHeight()
    }

    private mutating func updatePagesHeight() {
        let count = pixelHeights.count
        pagesHeight = count > 0 ? CGFloat(totalPixels) / displayScale + CGFloat(count - 1) * gap : 0
    }
}

// MARK: - Spread layout

nonisolated public struct ReaderSpreadLayout: Sendable, Equatable {
    public let pageCount: Int
    public let isDualPage: Bool
    public let exceptCover: Bool
    public let hasTrailer: Bool

    nonisolated public enum TrailerPlacement: Sendable, Equatable {
        case none
        case besideLastPage(spread: Int)
        case ownSlot
    }

    public init(pageCount: Int, isDualPage: Bool, exceptCover: Bool, hasTrailer: Bool = false) {
        self.pageCount = max(pageCount, 0)
        self.isDualPage = isDualPage
        self.exceptCover = isDualPage && exceptCover
        self.hasTrailer = hasTrailer && pageCount > 0
    }

    public var trailerPlacement: TrailerPlacement {
        guard hasTrailer, spreadCount > 0 else { return .none }
        let last = spreadCount - 1
        let isCoverAlone = exceptCover && last == 0
        if isDualPage, !isCoverAlone, pages(inSpread: last).count == 1 {
            return .besideLastPage(spread: last)
        }
        return .ownSlot
    }

    public var slotCount: Int { trailerPlacement == .ownSlot ? spreadCount + 1 : spreadCount }

    public var trailerSlot: Int? {
        switch trailerPlacement {
        case .none: nil
        case .besideLastPage(let spread): spread
        case .ownSlot: spreadCount
        }
    }

    public func reportedPage(forSlot index: Int) -> Int {
        if trailerPlacement == .ownSlot, index >= spreadCount { return pageCount }
        return reportedPage(forSpread: index)
    }

    public var spreadCount: Int {
        guard pageCount > 0 else { return 0 }
        guard isDualPage else { return pageCount }
        return exceptCover ? 1 + pageCount / 2 : (pageCount + 1) / 2
    }

    public func firstPage(ofSpread index: Int) -> Int {
        guard isDualPage else { return index + 1 }
        if exceptCover { return index == 0 ? 1 : index * 2 }
        return index * 2 + 1
    }

    public func pages(inSpread index: Int) -> ClosedRange<Int> {
        let first = firstPage(ofSpread: index)
        let isCoverAlone = exceptCover && index == 0
        guard isDualPage, !isCoverAlone, first + 1 <= pageCount else { return first...first }
        return first...(first + 1)
    }

    public func pagesOnScreen(inSpread index: Int, rightToLeft: Bool) -> [Int] {
        let pages = pages(inSpread: index)
        return rightToLeft ? pages.reversed() : Array(pages)
    }

    public func spreadIndex(forPage page: Int) -> Int {
        guard spreadCount > 0 else { return 0 }
        let index: Int
        if !isDualPage {
            index = page - 1
        } else if page <= 1 {
            index = 0
        } else {
            index = exceptCover ? page / 2 : (page - 1) / 2
        }
        return min(max(index, 0), spreadCount - 1)
    }

    public func reportedPage(forSpread index: Int) -> Int {
        guard pageCount > 0 else { return 1 }
        guard isDualPage else { return min(max(index + 1, 1), pageCount) }
        guard index > 0 else { return 1 }
        let first = firstPage(ofSpread: index)
        return first + 1 == pageCount ? pageCount : min(first, pageCount)
    }
}

// MARK: - Geometry, prefetch & tap zones

nonisolated public enum ReaderGeometry {
    public static let zoomTolerance: CGFloat = 0.01

    public static func isZoomed(_ scale: CGFloat) -> Bool { scale > 1 + zoomTolerance }

    public static func doubleTapScale(current: CGFloat, configuration: ReaderConfiguration) -> CGFloat? {
        if isZoomed(current) { return 1 }
        let target = configuration.sanitizedDoubleTapZoomScale
        return isZoomed(target) ? target : nil
    }

    public static func zoomRect(
        scale: CGFloat, contentPoint: CGPoint, viewportPoint: CGPoint, viewportSize: CGSize
    ) -> CGRect {
        guard scale > 0 else { return CGRect(origin: .zero, size: viewportSize) }
        return CGRect(
            x: contentPoint.x - viewportPoint.x / scale,
            y: contentPoint.y - viewportPoint.y / scale,
            width: viewportSize.width / scale,
            height: viewportSize.height / scale
        )
    }

    public static func usableAspectRatio(_ ratio: CGFloat?) -> CGFloat {
        guard let ratio, ratio.isFinite, ratio > 0 else { return ReaderStripLayout.placeholderAspectRatio }
        return ratio
    }

    public static func aspectFitSize(aspectRatio: CGFloat, in bounds: CGSize) -> CGSize {
        guard bounds.width > 0, bounds.height > 0, aspectRatio > 0 else { return .zero }
        if bounds.width / bounds.height > aspectRatio {
            return CGSize(width: bounds.height * aspectRatio, height: bounds.height)
        }
        return CGSize(width: bounds.width, height: bounds.width / aspectRatio)
    }

    public static func pixelAligned(_ rect: CGRect, displayScale: CGFloat) -> CGRect {
        let scale = displayScale > 0 ? displayScale : 1
        let minX = (rect.minX * scale).rounded() / scale
        let minY = (rect.minY * scale).rounded() / scale
        let maxX = (rect.maxX * scale).rounded() / scale
        let maxY = (rect.maxY * scale).rounded() / scale
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    public static func spreadPageFrames(
        aspectRatios: [CGFloat?], in viewport: CGSize, displayScale: CGFloat
    ) -> [CGRect] {
        guard !aspectRatios.isEmpty, viewport.width > 0, viewport.height > 0 else { return [] }
        let slot = CGSize(width: viewport.width / CGFloat(aspectRatios.count), height: viewport.height)
        let sizes = aspectRatios.map { aspectFitSize(aspectRatio: usableAspectRatio($0), in: slot) }
        var x = (viewport.width - sizes.reduce(0) { $0 + $1.width }) / 2
        return sizes.map { size in
            let frame = CGRect(x: x, y: (viewport.height - size.height) / 2, width: size.width, height: size.height)
            x += size.width
            return pixelAligned(frame, displayScale: displayScale)
        }
    }

    public static func slot(forSpread index: Int, spreadCount: Int, rightToLeft: Bool) -> Int {
        rightToLeft ? spreadCount - 1 - index : index
    }

    public static func spread(forSlot slot: Int, spreadCount: Int, rightToLeft: Bool) -> Int {
        rightToLeft ? spreadCount - 1 - slot : slot
    }

    public static func nearestSlot(offsetX: CGFloat, pageWidth: CGFloat, slotCount: Int) -> Int {
        guard pageWidth > 0, slotCount > 0, offsetX.isFinite else { return 0 }
        return min(max(Int((offsetX / pageWidth).rounded()), 0), slotCount - 1)
    }

    public static func slots(
        fromX minX: CGFloat, toX maxX: CGFloat, pageWidth: CGFloat, slotCount: Int, margin: Int
    ) -> ClosedRange<Int>? {
        guard pageWidth > 0, slotCount > 0, minX.isFinite, maxX.isFinite else { return nil }
        let first = Int((minX / pageWidth).rounded(.down)) - margin
        let last = Int((maxX / pageWidth).rounded(.up)) - 1 + margin
        let lower = min(max(first, 0), slotCount - 1)
        let upper = min(max(last, 0), slotCount - 1)
        return lower...max(lower, upper)
    }

    public static func pagesNearestFirst(visible: ClosedRange<Int>?, current: Int) -> [Int] {
        guard let visible else { return [] }
        guard visible.contains(current) else { return Array(visible) }
        return Array(current...visible.upperBound) + (visible.lowerBound..<current).reversed()
    }
}
