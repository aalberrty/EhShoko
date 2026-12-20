import CoreGraphics
import EhModels
import Foundation

// MARK: - Day sections

/// Tracks day boundaries across date-ordered gallery lists, caching each civil day's epoch interval
/// so consecutive same-day entries avoid repeated `Calendar` queries.
public nonisolated struct DaySections: Equatable, Sendable {
    public enum Order: Sendable {
        case posted
        case opened

        func date(of gallery: Gallery) -> Date {
            switch self {
            case .posted: gallery.postedDate
            case .opened: gallery.lastOpenDate ?? gallery.postedDate
            }
        }
    }

    public struct Section: Identifiable, Equatable, Sendable {
        public let day: Date
        public internal(set) var rows: Range<Int>

        public var id: Int { rows.lowerBound }
    }

    public private(set) var sections: [Section] = []
    private var firstID: String?
    private var lastID: String?
    private var firstDate: Date?
    private var lastDate: Date?
    private var calendar: Calendar?
    private var timeZone: TimeZone?
    private var todayStart: Date?
    private var order: Order?

    public init() {}

    public static func group(_ dates: some Sequence<Date>, calendar: Calendar) -> DaySections {
        var sections = DaySections()
        sections.calendar = calendar
        sections.append(dates, calendar: calendar)
        return sections
    }

    public var count: Int { sections.last?.rows.upperBound ?? 0 }

    public mutating func append(_ dates: some Sequence<Date>, calendar: Calendar) {
        var index = count
        var cachedStart = -Double.infinity
        var cachedEnd = -Double.infinity
        if let lastDay = sections.last?.day, let interval = calendar.dateInterval(of: .day, for: lastDay) {
            cachedStart = interval.start.timeIntervalSinceReferenceDate
            cachedEnd = interval.end.timeIntervalSinceReferenceDate
        }
        for date in dates {
            let timestamp = date.timeIntervalSinceReferenceDate
            if timestamp >= cachedStart && timestamp < cachedEnd, let last = sections.indices.last {
                sections[last].rows = sections[last].rows.lowerBound..<(index + 1)
            } else {
                let day: Date
                if let interval = calendar.dateInterval(of: .day, for: date) {
                    day = interval.start
                    cachedStart = interval.start.timeIntervalSinceReferenceDate
                    cachedEnd = interval.end.timeIntervalSinceReferenceDate
                } else {
                    day = calendar.startOfDay(for: date)
                    cachedStart = -Double.infinity
                    cachedEnd = -Double.infinity
                }
                if let last = sections.indices.last, sections[last].day == day {
                    sections[last].rows = sections[last].rows.lowerBound..<(index + 1)
                } else {
                    sections.append(Section(day: day, rows: index..<(index + 1)))
                }
            }
            index += 1
        }
    }

    public mutating func update(with entries: [GalleryEntry], by order: Order, calendar: Calendar) {
        let currentTimeZone = calendar.timeZone
        let currentToday = calendar.startOfDay(for: .now)
        let newFirstDate = entries.first.map { order.date(of: $0.gallery) }
        let prefixEndDate = count > 0 && entries.count >= count ? order.date(of: entries[count - 1].gallery) : nil
        // Track first/last dates plus live timeZone/day so in-place date updates and midnight/TZ changes regroup.
        let grew = self.calendar == calendar && self.timeZone == currentTimeZone && self.todayStart == currentToday
            && self.order == order && entries.count >= count && count > 0
            && entries.first?.id == firstID && newFirstDate == firstDate
            && entries[count - 1].id == lastID && prefixEndDate == lastDate
        if grew {
            append(entries[count...].lazy.map { order.date(of: $0.gallery) }, calendar: calendar)
        } else {
            self = Self.group(entries.lazy.map { order.date(of: $0.gallery) }, calendar: calendar)
        }
        self.order = order
        self.timeZone = currentTimeZone
        self.todayStart = currentToday
        firstID = entries.first?.id
        lastID = entries.last?.id
        firstDate = newFirstDate
        lastDate = entries.last.map { order.date(of: $0.gallery) }
    }
}

// MARK: - Page spans & ranked pages

/// Vertical layout spans of fixed-row-height pages separated by dividers.
nonisolated public struct ListPageSpans: Sendable, Equatable {
    public let columns: Int
    public let rowHeight: CGFloat
    public let dividerHeight: CGFloat
    let starts: [Int]
    let tops: [CGFloat]
    let entryCount: Int
    public let height: CGFloat

    public static let reachScreens: CGFloat = 0.25
    public static let leastReach: CGFloat = 200
    public static let leadScreens: CGFloat = 1.5

    public struct Drawn: Equatable, Sendable {
        public var pages = IndexSet()
        public var asksForMore = false

        public init() {}
    }

    public init(pages: [Int], columns: Int, rowHeight: CGFloat, dividerHeight: CGFloat = 0) {
        self.columns = max(columns, 1)
        self.rowHeight = rowHeight
        self.dividerHeight = dividerHeight
        var starts: [Int] = []
        var tops: [CGFloat] = []
        starts.reserveCapacity(pages.count)
        tops.reserveCapacity(pages.count)
        var index = 0
        var y: CGFloat = 0
        for (offset, page) in pages.enumerated() {
            let entries = max(page, 0)
            if offset > 0 { y += dividerHeight }
            starts.append(index)
            tops.append(y)
            index += entries
            y += CGFloat(Self.rows(entries, columns: self.columns)) * rowHeight
        }
        self.starts = starts
        self.tops = tops
        entryCount = index
        height = y
    }

    public func entries(inPage page: Int) -> Int {
        guard starts.indices.contains(page) else { return 0 }
        return (page + 1 < starts.count ? starts[page + 1] : entryCount) - starts[page]
    }

    public func height(ofPage page: Int) -> CGFloat {
        CGFloat(Self.rows(entries(inPage: page), columns: columns)) * rowHeight
    }

    public func page(ofEntry index: Int) -> Int? {
        guard !starts.isEmpty else { return nil }
        let clamped = min(max(index, 0), max(entryCount - 1, 0))
        return max(Self.firstIndex(in: starts.count) { starts[$0] > clamped } - 1, 0)
    }

    public func pages(near stretch: ClosedRange<CGFloat>, reach: CGFloat = 0) -> Range<Int> {
        guard !tops.isEmpty else { return 0..<0 }
        let reach = max(reach, 0)
        let from = stretch.lowerBound - reach
        let through = stretch.upperBound + reach
        let lower = Self.firstIndex(in: tops.count) { tops[$0] + height(ofPage: $0) >= from }
        let upper = Self.firstIndex(in: tops.count) { tops[$0] - ($0 > 0 ? dividerHeight : 0) > through }
        let first = min(lower, tops.count - 1)
        return first..<max(upper, first + 1)
    }

    public func pages(onScreensAt tops: [CGFloat], height: CGFloat) -> IndexSet {
        let height = max(height, 0)
        let reach = max(height * Self.reachScreens, Self.leastReach)
        var pages = IndexSet()
        for top in tops {
            pages.insert(integersIn: self.pages(near: top...(top + height), reach: reach))
        }
        return pages
    }

    public func drawn(onScreensAt tops: [CGFloat], height: CGFloat) -> Drawn {
        var drawn = Drawn()
        drawn.pages = pages(onScreensAt: tops, height: height)
        let reach = max(height, 0) * (1 + Self.leadScreens)
        drawn.asksForMore = height > 0 && tops.contains { $0 + reach >= self.height }
        return drawn
    }

    private static func firstIndex(in count: Int, where holds: (Int) -> Bool) -> Int {
        var low = 0
        var high = count
        while low < high {
            let middle = (low + high) / 2
            if holds(middle) { high = middle } else { low = middle + 1 }
        }
        return low
    }

    static func rows(_ entries: Int, columns: Int) -> Int {
        (entries + columns - 1) / max(columns, 1)
    }
}

public nonisolated struct RankedEntry: Identifiable, Equatable, Sendable {
    public let entry: GalleryEntry
    public let rank: Int?

    public init(entry: GalleryEntry, rank: Int?) {
        self.entry = entry
        self.rank = rank
    }

    public var id: String { entry.id }
}

/// Groups ranked Toplists entries by loaded page number.
public nonisolated struct RankedPages: Sendable {
    public struct Page: Identifiable, Sendable {
        public let number: Int
        public let index: Int
        public let rows: ArraySlice<RankedEntry>

        public var id: Int { number }
    }

    public let first: ArraySlice<RankedEntry>
    public let later: [Page]

    public static let sitePageSize = 50

    public var sections: [Int] { [first.count] + later.map(\.rows.count) }

    public init(entries: [GalleryEntry], pageStarts: [PageStart], findText: String) {
        guard !pageStarts.isEmpty else {
            let ranks = findText.isEmpty
            first = entries.enumerated().map { RankedEntry(entry: $1, rank: ranks ? $0 + 1 : nil) }[...]
            later = []
            return
        }
        let pageSize = Self.pageSize(of: pageStarts)
        var rows: [RankedEntry] = []
        rows.reserveCapacity(entries.count)
        var bounds: [(number: Int, range: Range<Int>)] = []
        for (offset, page) in pageStarts.enumerated() {
            let end = offset + 1 < pageStarts.count ? pageStarts[offset + 1].index : entries.count
            let lower = min(page.index, entries.count)
            let base = Self.firstRank(ofPage: page.page, pageSize: pageSize)
            let rowsStart = rows.count
            for index in lower..<max(min(end, entries.count), lower) {
                rows.append(RankedEntry(entry: entries[index], rank: base + index - lower))
            }
            bounds.append((page.page, rowsStart..<rows.count))
        }
        first = rows[bounds.first?.range ?? 0..<0]
        later = bounds.enumerated().dropFirst().map {
            Page(number: $0.element.number, index: $0.offset, rows: rows[$0.element.range])
        }
    }

    public static func pageSize(of pageStarts: [PageStart]) -> Int {
        guard pageStarts.count > 1 else { return sitePageSize }
        let size = pageStarts[1].index - pageStarts[0].index
        return size > 0 ? size : sitePageSize
    }

    public static func firstRank(ofPage page: Int, pageSize: Int) -> Int {
        (page - 1) * pageSize + 1
    }
}

// MARK: - Wall grid geometry

nonisolated public struct WallGridLayout: Sendable, Equatable {
    public static let margin: CGFloat = 6
    public static let coverAspect: CGFloat = 7 / 10

    public let density: WallDensity
    public let columns: Int
    public let columnSpacing: CGFloat
    public let rowSpacing: CGFloat
    public let cellWidth: CGFloat
    public let coverHeight: CGFloat
    public let captionHeight: CGFloat

    public var pitch: CGFloat { coverHeight + captionHeight + rowSpacing }

    public init(
        width: CGFloat, density: WallDensity, captionHeight: CGFloat, usesLargeText: Bool = false,
        displayScale: CGFloat = 1
    ) {
        self.density = density
        columns = Self.columns(width: width, density: density, usesLargeText: usesLargeText)
        columnSpacing = density == .large ? 6 : 5
        rowSpacing = density == .large ? 12 : 8
        let gaps = CGFloat(columns - 1) * columnSpacing
        cellWidth = max((width - Self.margin * 2 - gaps) / CGFloat(columns), 1)
        let scale = displayScale > 0 ? displayScale : 1
        coverHeight = (cellWidth / Self.coverAspect * scale).rounded() / scale
        self.captionHeight = max(captionHeight, 0)
    }

    public static func targetWidth(for density: WallDensity) -> CGFloat {
        switch density {
        case .large: 200
        case .medium: 136
        case .small: 82
        }
    }

    public static func columns(width: CGFloat, density: WallDensity, usesLargeText: Bool = false) -> Int {
        func count(_ density: WallDensity) -> Int {
            max(Int((max(width, 0) / targetWidth(for: density)).rounded()), 2)
        }
        let large = count(.large)
        if usesLargeText {
            return density == .small ? max(count(.medium), large) : large
        }
        let medium = max(count(.medium), large + 1)
        switch density {
        case .large: return large
        case .medium: return medium
        case .small: return max(count(.small), medium + 1)
        }
    }
}

nonisolated public struct WallGridMap: Sendable, Equatable {
    public let layout: WallGridLayout
    public let top: CGFloat
    public let spans: ListPageSpans

    public var dividerHeight: CGFloat { spans.dividerHeight }

    public init(layout: WallGridLayout, sections: [Int], top: CGFloat, dividerHeight: CGFloat = 0) {
        self.layout = layout
        self.top = top
        spans = ListPageSpans(
            pages: sections, columns: layout.columns, rowHeight: layout.pitch, dividerHeight: dividerHeight
        )
    }

    public func rowTop(ofEntry index: Int) -> CGFloat {
        guard spans.entryCount > 0, let section = spans.page(ofEntry: index) else { return top }
        let local = min(max(index, 0), spans.entryCount - 1) - spans.starts[section]
        return top + spans.tops[section] + CGFloat(local / layout.columns) * layout.pitch
    }

    public func anchor(at y: CGFloat) -> Int? {
        guard spans.entryCount > 0, layout.pitch > 0, y > top - layout.pitch / 2 else { return nil }
        var section = 0
        for (offset, sectionTop) in spans.tops.enumerated() where offset > 0 && y >= top + sectionTop - dividerHeight {
            section = offset
        }
        let entries = spans.entries(inPage: section)
        // Multiple leading empty sections have `starts[section] == 0`; avoid returning `-1`.
        guard entries > 0 else { return spans.starts[section] > 0 ? spans.starts[section] - 1 : nil }
        let rows = ListPageSpans.rows(entries, columns: layout.columns)
        let row = min(max(Int(((y - top - spans.tops[section]) / layout.pitch).rounded()), 0), rows - 1)
        return spans.starts[section] + row * layout.columns
    }

    public func offset(
        keeping kept: Int? = nil, from offset: CGFloat, in other: WallGridMap
    ) -> (offset: CGFloat, anchor: Int?) {
        guard let anchor = kept ?? anchor(at: offset) else { return (offset, nil) }
        return (max(offset - rowTop(ofEntry: anchor) + other.rowTop(ofEntry: anchor), 0), anchor)
    }
}
