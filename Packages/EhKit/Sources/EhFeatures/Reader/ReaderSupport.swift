import CoreGraphics
import EhModels
import Foundation

// MARK: - Decode target

/// Bounds decoded image dimensions against viewport size, pixel budget and GPU texture limits.
nonisolated public struct ImageDecodeTarget: Sendable, Hashable {
    public static let maximumPixelDimension = 16_384
    public static let defaultPixelBudget = 16_000_000

    public var pixelWidth: Int
    public var pixelHeight: Int?
    public var pixelBudget: Int

    public init(pixelWidth: Int, pixelHeight: Int? = nil, pixelBudget: Int = ImageDecodeTarget.defaultPixelBudget) {
        self.pixelWidth = max(pixelWidth, 1)
        self.pixelHeight = pixelHeight.map { max($0, 1) }
        self.pixelBudget = max(pixelBudget, 1)
    }

    public init(
        size: CGSize, constrainsHeight: Bool, displayScale: CGFloat, zoom: CGFloat = 1,
        pixelBudget: Int = ImageDecodeTarget.defaultPixelBudget
    ) {
        let factor = max(displayScale, 1) * max(zoom, 1)
        self.init(
            pixelWidth: Int((size.width * factor).rounded(.up)),
            pixelHeight: constrainsHeight ? Int((size.height * factor).rounded(.up)) : nil,
            pixelBudget: pixelBudget
        )
    }

    public var identifier: String {
        "fit-\(pixelWidth)x\(pixelHeight.map(String.init) ?? "any")-\(pixelBudget)"
    }

    public func scale(sourceWidth: Int, sourceHeight: Int) -> CGFloat {
        guard sourceWidth > 0, sourceHeight > 0 else { return 1 }
        let width = CGFloat(sourceWidth)
        let height = CGFloat(sourceHeight)
        var scale = min(1, CGFloat(pixelWidth) / width)
        if let pixelHeight {
            scale = min(scale, CGFloat(pixelHeight) / height)
        }
        scale = min(scale, (CGFloat(pixelBudget) / (width * height)).squareRoot())
        scale = min(scale, CGFloat(Self.maximumPixelDimension) / max(width, height))
        return scale
    }

    public func longestSide(sourceWidth: Int, sourceHeight: Int) -> Int {
        let longest = max(sourceWidth, sourceHeight)
        guard longest > 0 else { return min(max(pixelWidth, pixelHeight ?? 0), Self.maximumPixelDimension) }
        let scaled = (CGFloat(longest) * scale(sourceWidth: sourceWidth, sourceHeight: sourceHeight)).rounded()
        return min(max(Int(scaled), 1), longest)
    }

    public func allowsLargerDecode(thanWidth width: Int, height: Int) -> Bool {
        guard width > 0, height > 0 else { return false }
        return scale(sourceWidth: width * 2, sourceHeight: height * 2) * 2 > 1.1
    }

    public func limited(decodedWidth width: Int, height: Int) -> Bool {
        guard width > 0, height > 0 else { return false }
        if width >= pixelWidth - 2 { return true }
        if let pixelHeight, height >= pixelHeight - 2 { return true }
        if max(width, height) >= Self.maximumPixelDimension - 2 { return true }
        return CGFloat(width) * CGFloat(height) >= CGFloat(pixelBudget) * 0.97
    }
}

// MARK: - Configuration & page state

nonisolated public enum ReaderDirection: Sendable, Hashable, CaseIterable {
    case vertical
    case leftToRight
    case rightToLeft

    public var isPaged: Bool { self != .vertical }
}

nonisolated public struct ReaderConfiguration: Sendable, Equatable {
    public var direction: ReaderDirection
    public var allowsDualPage: Bool
    public var exceptCover: Bool
    public var pageGap: CGFloat
    public var maximumZoomScale: CGFloat
    public var doubleTapZoomScale: CGFloat
    public var prefetchLimit: Int
    public var isLiveTextEnabled: Bool

    public init(
        direction: ReaderDirection = .vertical,
        allowsDualPage: Bool = false,
        exceptCover: Bool = false,
        pageGap: CGFloat = 0,
        maximumZoomScale: CGFloat = 3,
        doubleTapZoomScale: CGFloat = 2,
        prefetchLimit: Int = 10,
        isLiveTextEnabled: Bool = false
    ) {
        self.direction = direction
        self.allowsDualPage = allowsDualPage
        self.exceptCover = exceptCover
        self.pageGap = pageGap
        self.maximumZoomScale = maximumZoomScale
        self.doubleTapZoomScale = doubleTapZoomScale
        self.prefetchLimit = prefetchLimit
        self.isLiveTextEnabled = isLiveTextEnabled
    }

    public func usesDualPage(in viewportSize: CGSize) -> Bool {
        allowsDualPage && direction.isPaged && viewportSize.width > viewportSize.height
    }

    public var sanitizedMaximumZoomScale: CGFloat {
        maximumZoomScale.isFinite ? max(maximumZoomScale, 1) : 1
    }

    public var sanitizedDoubleTapZoomScale: CGFloat {
        guard doubleTapZoomScale.isFinite else { return 1 }
        return min(max(doubleTapZoomScale, 1), sanitizedMaximumZoomScale)
    }
}

nonisolated public enum ReaderPageState: Sendable, Equatable {
    case pending
    case image(URL)
    case failed
}

// MARK: - Auto-play, image actions & closing rating

nonisolated public enum ReaderAutoPlayPolicy: Int, Sendable, Hashable, CaseIterable, Identifiable {
    case off = -1
    case oneSecond = 1
    case twoSeconds = 2
    case threeSeconds = 3
    case fourSeconds = 4
    case fiveSeconds = 5

    public var seconds: Int? { rawValue > 0 ? rawValue : nil }
}

nonisolated public enum ReaderImageAction: Sendable, Hashable, CaseIterable {
    case reload
    case copy
    case save
    case saveOriginal
    case share
}

public nonisolated enum ReaderClosingRatingState: Equatable, Sendable {
    case placeholder
    case signedOut
    case failed
    case rated(average: Float, count: Int)
    case unrated(average: Float, count: Int)

    public enum StarsMode: Equatable, Sendable {
        case rates
        case signsIn
        case inactive
    }

    @MainActor
    public init(detail model: GalleryDetailModel?) {
        guard let model else {
            self = .placeholder
            return
        }
        self.init(
            isLoggedIn: model.isLoggedIn, detail: model.detail, loadFailed: model.loadingState.failed != nil,
            userRating: model.userRating
        )
    }

    public init(isLoggedIn: Bool, detail: GalleryDetail?, loadFailed: Bool, userRating: Int) {
        if detail == nil, loadFailed {
            self = .failed
        } else if !isLoggedIn {
            self = .signedOut
        } else if let detail {
            self = userRating > 0
                ? .rated(average: detail.rating, count: detail.ratingCount)
                : .unrated(average: detail.rating, count: detail.ratingCount)
        } else {
            self = .placeholder
        }
    }

    public var starsMode: StarsMode {
        switch self {
        case .rated, .unrated: .rates
        case .signedOut: .signsIn
        case .placeholder, .failed: .inactive
        }
    }
}

// MARK: - Prefetch window & tap zones

nonisolated public enum ReaderPrefetchWindow {
    public static func reach(forLimit limit: Int) -> Int { max(limit, 0) / 2 + 2 }

    public static func range(visible: ClosedRange<Int>, pageCount: Int, limit: Int) -> ClosedRange<Int>? {
        guard pageCount > 0 else { return nil }
        let reach = reach(forLimit: limit)
        let lower = min(max(visible.lowerBound - reach, 1), pageCount)
        let upper = min(max(visible.upperBound + reach, 1), pageCount)
        return lower...max(lower, upper)
    }

    public static func prioritized(_ range: ClosedRange<Int>, around visible: ClosedRange<Int>) -> [Int] {
        var pages: [Int] = []
        pages.reserveCapacity(range.count)
        pages.append(contentsOf: visible.filter(range.contains))
        var ahead = visible.upperBound + 1
        var behind = visible.lowerBound - 1
        while ahead <= range.upperBound || behind >= range.lowerBound {
            if range.contains(ahead) { pages.append(ahead) }
            if range.contains(behind) { pages.append(behind) }
            ahead += 1
            behind -= 1
        }
        return pages
    }

    public static func changes(
        from old: ClosedRange<Int>?, to new: ClosedRange<Int>?
    ) -> (added: [Int], removed: [Int]) {
        switch (old, new) {
        case (nil, nil): ([], [])
        case let (nil, new?): (Array(new), [])
        case let (old?, nil): ([], Array(old))
        case let (old?, new?): (new.filter { !old.contains($0) }, old.filter { !new.contains($0) })
        }
    }
}

nonisolated public enum ReaderTapAction: Sendable, Equatable {
    case previousPage
    case nextPage
    case togglePanel
}

nonisolated public enum ReaderTapZone {
    public static let edgeFraction: CGFloat = 0.2

    public static func action(atX x: CGFloat, width: CGFloat, direction: ReaderDirection) -> ReaderTapAction {
        guard direction.isPaged, width > 0 else { return .togglePanel }
        let rightToLeft = direction == .rightToLeft
        if x < width * edgeFraction {
            return rightToLeft ? .nextPage : .previousPage
        }
        if x > width * (1 - edgeFraction) {
            return rightToLeft ? .previousPage : .nextPage
        }
        return .togglePanel
    }
}
