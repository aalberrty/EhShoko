import EhFeatures
import EhModels
import SwiftUI
import UIKit

// MARK: - Cover Prefetcher

/// Prefetches covers ahead of scrolling via `ImagePipeline.shared.prefetchCovers(_:)` using a
/// rolling 2-batch window so forward scrolling never aborts near-viewport covers.
/// Unprefixed shared helper safe to hold across any list design.
final class ListPrefetcher {
    static let batch = 24
    static let lead = 12
    var isEnabled = true

    private var urls: [URL?] = []
    private var indexByID: [String: Int] = [:]
    private var firstID: String?
    private var lastID: String?
    private var watermark = 0
    private var previousTask: Task<Void, Never>?
    private var currentTask: Task<Void, Never>?
    private var screenful = 0
    private var loadNextPage: (() -> Void)?

    func update(_ entries: [GalleryEntry]) {
        let first = entries.first?.id
        guard first != firstID || entries.last?.id != lastID || entries.count != urls.count else { return }
        let isSameList = first == firstID
        let grew = isSameList && !urls.isEmpty && entries.count > urls.count && entries[urls.count - 1].id == lastID
        if !isSameList {
            stop()
            watermark = 0
            screenful = 0
            loadNextPage = nil
        }
        if !grew {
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
        if isFirst { askAhead(from: screenful - 1) }
    }

    func appeared(_ id: String) {
        guard let index = indexByID[id] else { return }
        askAhead(from: index)
        guard isEnabled, index + Self.lead >= watermark, watermark < urls.count else { return }
        let start = max(watermark, index + 1)
        let end = min(start + Self.batch, urls.count)
        guard start < end else { return }
        watermark = end
        let batch = urls[start..<end].compactMap(\.self)
        guard !batch.isEmpty else { return }
        previousTask?.cancel()
        previousTask = currentTask
        currentTask = ImagePipeline.shared.prefetchCovers(batch)
    }

    private func askAhead(from index: Int) {
        guard let loadNextPage else {
            screenful = max(screenful, index + 1)
            return
        }
        if index + min(screenful, Self.batch) >= urls.count - 1 { loadNextPage() }
    }

    func stop() {
        previousTask?.cancel()
        currentTask?.cancel()
        previousTask = nil
        currentTask = nil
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

    init(typeSize: DynamicTypeSize) {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(typeSize))
        func line(_ style: UIFont.TextStyle) -> CGFloat {
            UIFont.preferredFont(forTextStyle: style, compatibleWith: traits).lineHeight.rounded(.up)
        }
        let capsule = max(Self.capsuleHeight, line(.caption1) + 4)
        let chip = max(Self.capsuleHeight, line(.caption2) + 4)
        let text = line(.callout) * 2 + Self.creditSpacing + line(.footnote) + Self.capsuleSpacing + capsule
            + Self.footerSpacing + line(.caption1)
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

    init(typeSize: DynamicTypeSize) {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(typeSize))
        func line(_ style: UIFont.TextStyle) -> CGFloat {
            UIFont.preferredFont(forTextStyle: style, compatibleWith: traits).lineHeight.rounded(.up)
        }
        medium = Self.mediumTop + line(.caption1) + Self.mediumLineSpacing + line(.caption2)
        largePlain = Self.largeTop + line(.subheadline) * 2 + Self.creditSpacing + line(.caption1)
            + Self.factsSpacing + line(.caption1)
        chipHeight = max(19, line(.caption2) + 4)
        largeTags = largePlain + Self.tagSpacing + chipHeight
        chipWidth = UIFontMetrics(forTextStyle: .caption2).scaledValue(for: 62, compatibleWith: traits)
        dividerHeight = line(.footnote) + 24
    }

    func captionHeight(for density: WallDensity, showsTags: Bool) -> CGFloat {
        switch density {
        case .large: showsTags ? largeTags : largePlain
        case .medium: medium
        case .small: 0
        }
    }
}
