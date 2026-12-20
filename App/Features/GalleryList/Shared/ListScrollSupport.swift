import EhFeatures
import EhModels
import SwiftUI
import UIKit

// MARK: - Cover Prefetcher

/// Prefetches covers ahead of scrolling via `ImagePipeline.shared.prefetchCovers(_:)` using a
/// rolling 2-batch window so forward scrolling never aborts near-viewport covers.
/// Unprefixed shared helper safe to hold across any list design.
final class ListPrefetcher {
    var isEnabled = true
    var batch: Int
    var lead: Int

    private var urls: [URL?] = []
    private var indexByID: [String: Int] = [:]
    private var firstID: String?
    private var lastID: String?
    private var watermark = 0
    private var previousTask: Task<Void, Never>?
    private var currentTask: Task<Void, Never>?
    private var screenful = 0
    private var loadNextPage: (() -> Void)?

    init(batch: Int = 24, lead: Int = 12) {
        self.batch = max(batch, 1)
        self.lead = max(lead, 1)
    }

    func update(_ entries: [GalleryEntry]) {
        let first = entries.first?.id
        guard first != firstID || entries.last?.id != lastID || entries.count != urls.count else { return }
        let isSameList = first == firstID
        let grew = isSameList && !urls.isEmpty && entries.count > urls.count && entries[urls.count - 1].id == lastID
        if !isSameList {
            screenful = 0
            loadNextPage = nil
        }
        if !grew {
            stop()
            urls.removeAll(keepingCapacity: true)
            indexByID.removeAll(keepingCapacity: true)
        }
        urls.reserveCapacity(entries.count)
        for index in urls.count..<entries.count {
            let entry = entries[index]
            if indexByID[entry.id] == nil { indexByID[entry.id] = index }
            urls.append(entry.gallery.coverURL)
        }
        watermark = min(watermark, urls.count)
        firstID = first
        lastID = entries.last?.id
    }

    func scrolled(loadNextPage: @escaping () -> Void) {
        let isFirst = self.loadNextPage == nil
        self.loadNextPage = loadNextPage
        if isFirst, screenful > 0 { askAhead(from: screenful - 1) }
    }

    func appeared(_ id: String) {
        guard let index = indexByID[id] else { return }
        askAhead(from: index)
        guard isEnabled, index + lead >= watermark, watermark < urls.count else { return }
        let start = max(watermark, index + 1)
        let end = min(start + batch, urls.count)
        guard start < end else { return }
        watermark = end
        let slice = urls[start..<end].compactMap(\.self)
        guard !slice.isEmpty else { return }
        previousTask?.cancel()
        previousTask = currentTask
        currentTask = ImagePipeline.shared.prefetchCovers(slice)
    }

    private func askAhead(from index: Int) {
        guard !urls.isEmpty else { return }
        guard let loadNextPage else {
            screenful = max(screenful, index + 1)
            return
        }
        // Fallback to 12 if scrolling began before initial cells reported `appeared(_:)`.
        let ahead = min(max(screenful, 12), batch)
        if index + ahead >= urls.count - 1 { loadNextPage() }
    }

    func stop() {
        previousTask?.cancel()
        currentTask?.cancel()
        previousTask = nil
        currentTask = nil
        watermark = 0
    }
}

struct ListEntriesKey: Equatable {
    let first: String?
    let count: Int

    init(_ entries: [GalleryEntry]) {
        first = entries.first?.id
        count = entries.count
    }
}

struct ListFeedIdentityKey: Equatable {
    let source: ObjectIdentifier
    let first: String?

    init(_ feed: ListFeed, entries: [GalleryEntry]) {
        source = ObjectIdentifier(feed.source)
        first = entries.first?.id
    }
}

/// Memoizes `RankedPages` in O(1) across body re-evaluations while catching any entry mutation
/// via the backing COW buffer pointer (pinned by holding a refcount on `cachedEntries`).
final class RankedPagesCache {
    private var cachedEntries: [GalleryEntry] = []
    private var pageStarts: [PageStart] = []
    private var findText = ""
    private var cached: RankedPages?

    func pages(for entries: [GalleryEntry], pageStarts: [PageStart], findText: String) -> RankedPages {
        if let cached, self.pageStarts == pageStarts, self.findText == findText,
           Self.sameStorage(cachedEntries, entries) {
            return cached
        }
        let next = RankedPages(entries: entries, pageStarts: pageStarts, findText: findText)
        cachedEntries = entries
        self.pageStarts = pageStarts
        self.findText = findText
        cached = next
        return next
    }

    private static func sameStorage(_ lhs: [GalleryEntry], _ rhs: [GalleryEntry]) -> Bool {
        guard lhs.count == rhs.count else { return false }
        if lhs.isEmpty { return true }
        return lhs.withUnsafeBufferPointer(\.baseAddress) == rhs.withUnsafeBufferPointer(\.baseAddress)
    }
}

/// Bounded insertion-order entry cache that halves oldest entries instead of wiping visible rows.
struct ListBoundedCache<Key: Equatable, Value> {
    private var entries: [String: (key: Key, value: Value)] = [:]
    private var order: [String] = []

    func value(for id: String, key: Key) -> Value? {
        guard let stored = entries[id], stored.key == key else { return nil }
        return stored.value
    }

    mutating func insert(_ value: Value, for id: String, key: Key, limit: Int) {
        let isNew = entries[id] == nil
        entries[id] = (key, value)
        if isNew { order.append(id) }
        if entries.count > limit {
            let drop = order.count / 2
            for evicted in order.prefix(drop) { entries.removeValue(forKey: evicted) }
            order.removeFirst(drop)
        }
    }

    mutating func removeAll() {
        entries.removeAll(keepingCapacity: true)
        order.removeAll(keepingCapacity: true)
    }
}

nonisolated enum ListSpokenRows {
    static func isOn(_ isVoiceOverOn: Bool) -> Bool {
        #if DEBUG || HARNESS
        if isForced { return true }
        #endif
        return isVoiceOverOn
    }

    #if DEBUG || HARNESS
    private static let isForced = UserDefaults.standard.bool(forKey: "HarnessSpokenRows")
    #endif
}

// MARK: - Single-Pass Chip Strip Layout

/// Places single-line tag chips at their intrinsic width without triggering `.fixedSize()`
/// ideal-size recalculations on scrolling cells.
struct RowChipStripLayout: Layout {
    let spacing: CGFloat
    let height: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var cursorX = bounds.minX
        for subview in subviews {
            guard cursorX < bounds.maxX else {
                // Skip intrinsic text measurement for off-edge chips while placing them at zero
                // size outside bounds (unplaced subviews default to centered placement in SwiftUI).
                subview.place(at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .leading, proposal: .zero)
                continue
            }
            let size = subview.sizeThatFits(.unspecified)
            subview.place(
                at: CGPoint(x: cursorX, y: bounds.midY), anchor: .leading,
                proposal: ProposedViewSize(width: size.width, height: height)
            )
            cursorX += size.width + spacing
        }
    }
}

// MARK: - Dynamic Type Row & Grid Metrics

private enum ListTextMetrics {
    static func traits(typeSize: DynamicTypeSize, legibilityWeight: LegibilityWeight?) -> UITraitCollection {
        UITraitCollection { mutable in
            mutable.preferredContentSizeCategory = UIContentSizeCategory(typeSize)
            if legibilityWeight == .bold { mutable.legibilityWeight = .bold }
        }
    }

    /// Computes line height using the rendered weight, serif design, and legibility traits plus a
    /// CJK fallback floor so PingFang/Hiragino and New York serif titles never clip.
    static func lineHeight(
        _ style: UIFont.TextStyle,
        weight: UIFont.Weight = .regular,
        design: UIFontDescriptor.SystemDesign = .default,
        traits: UITraitCollection
    ) -> CGFloat {
        var descriptor = UIFontDescriptor.preferredFontDescriptor(withTextStyle: style, compatibleWith: traits)
        if design != .default, let styled = descriptor.withDesign(design) {
            descriptor = styled
        }
        if weight != .regular {
            let effective: UIFont.Weight = traits.legibilityWeight == .bold && weight == .semibold ? .bold : weight
            descriptor = descriptor.addingAttributes([.traits: [UIFontDescriptor.TraitKey.weight: effective]])
        }
        let font = UIFont(descriptor: descriptor, size: 0)
        return max(font.lineHeight, font.pointSize * 1.42).rounded(.up)
    }
}

struct ListRowMetrics: Equatable {
    static let capsuleHeight: CGFloat = 20
    static let creditSpacing: CGFloat = 2
    static let capsuleSpacing: CGFloat = 6
    static let tagSpacing: CGFloat = 6
    static let footerSpacing: CGFloat = 7
    static let coverHeight: CGFloat = 126
    static let rankedCoverHeight: CGFloat = 109

    let standardPlain: CGFloat
    let standardTags: CGFloat
    let ranked: CGFloat
    let starPointSize: CGFloat
    let chipHeight: CGFloat
    let chipWidth: CGFloat

    init(typeSize: DynamicTypeSize, look: Look = .shelf, legibilityWeight: LegibilityWeight? = nil) {
        let traits = ListTextMetrics.traits(typeSize: typeSize, legibilityWeight: legibilityWeight)
        let titleDesign: UIFontDescriptor.SystemDesign = look == .ledger ? .serif : .default
        let titleLine = ListTextMetrics.lineHeight(.callout, weight: .semibold, design: titleDesign, traits: traits)
        let creditLine = ListTextMetrics.lineHeight(.footnote, traits: traits)
        let capsuleLine = ListTextMetrics.lineHeight(.caption1, weight: .semibold, traits: traits)
        let footerLine = ListTextMetrics.lineHeight(.caption1, weight: .bold, traits: traits)
        let tagLine = ListTextMetrics.lineHeight(.caption2, traits: traits)
        let capsule = max(Self.capsuleHeight, capsuleLine + 4)
        let chip = max(Self.capsuleHeight, tagLine + 4)
        let text = titleLine * 2 + Self.creditSpacing + creditLine + Self.capsuleSpacing + capsule
            + Self.footerSpacing + footerLine
        standardPlain = max(Self.coverHeight, text)
        standardTags = max(Self.coverHeight, text + Self.tagSpacing + chip)
        ranked = max(Self.rankedCoverHeight, text)
        let caption2 = UIFontMetrics(forTextStyle: .caption2)
        starPointSize = min(caption2.scaledValue(for: 11, compatibleWith: traits), 15)
        chipHeight = chip
        chipWidth = caption2.scaledValue(for: 56, compatibleWith: traits)
    }
}

struct ListGridMetrics: Equatable {
    static let mediumTop: CGFloat = 5
    static let largeTop: CGFloat = 7
    static let mediumLineSpacing: CGFloat = 1
    static let creditSpacing: CGFloat = 2
    static let factsSpacing: CGFloat = 5
    static let tagSpacing: CGFloat = 5
    static let dotSize: CGFloat = 7
    static let coverRadius: CGFloat = 8

    let medium: CGFloat
    let largePlain: CGFloat
    let largeTags: CGFloat
    let chipHeight: CGFloat
    let chipWidth: CGFloat
    let dividerHeight: CGFloat

    init(typeSize: DynamicTypeSize, look: Look = .shelf, legibilityWeight: LegibilityWeight? = nil) {
        let traits = ListTextMetrics.traits(typeSize: typeSize, legibilityWeight: legibilityWeight)
        let titleDesign: UIFontDescriptor.SystemDesign = look == .ledger ? .serif : .default
        let mediumTitle = ListTextMetrics.lineHeight(.caption1, weight: .semibold, design: titleDesign, traits: traits)
        let largeTitle = ListTextMetrics.lineHeight(
            .subheadline, weight: .semibold, design: titleDesign, traits: traits
        )
        let caption1 = ListTextMetrics.lineHeight(.caption1, traits: traits)
        let caption2 = ListTextMetrics.lineHeight(.caption2, traits: traits)
        let dividerLine = ListTextMetrics.lineHeight(.footnote, weight: .semibold, traits: traits)
        medium = Self.mediumTop + mediumTitle + Self.mediumLineSpacing + caption2
        largePlain = Self.largeTop + largeTitle * 2 + Self.creditSpacing + caption1 + Self.factsSpacing + caption1
        chipHeight = max(19, caption2 + 4)
        largeTags = largePlain + Self.tagSpacing + chipHeight
        chipWidth = UIFontMetrics(forTextStyle: .caption2).scaledValue(for: 62, compatibleWith: traits)
        dividerHeight = dividerLine + 24
    }

    func captionHeight(for density: WallDensity, showsTags: Bool) -> CGFloat {
        switch density {
        case .large: showsTags ? largeTags : largePlain
        case .medium: medium
        case .small: 0
        }
    }
}
