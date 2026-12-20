import EhModels
import Foundation

/// One gallery row with derived title, language, credit, rating, tags and ages precomputed off-actor.
public nonisolated struct GalleryEntry: Identifiable, Equatable, Sendable {
    public let gallery: Gallery
    public let title: ParsedTitle
    public let languageCode: String?
    public private(set) var favorite: FavoriteMark?
    public internal(set) var readingProgress: Int?
    public let credit: String?
    public let uploader: String?
    public let halfStars: Int
    public let ratingText: String
    public let tags: [Tag]
    public private(set) var postedAge: Age
    public private(set) var addedAge: Age?
    public private(set) var openedAge: Age?

    public var id: String { gallery.gid }
    public static let rowTagLimit = 8

    public init(gallery: Gallery, favorite: FavoriteMark? = nil, readingProgress: Int? = nil, now: Date = .now) {
        self.init(gallery: gallery, favorite: favorite, readingProgress: readingProgress, mapping: Mapping(now: now))
    }

    init(gallery: Gallery, favorite: FavoriteMark?, readingProgress: Int?, mapping: Mapping) {
        let title = TitleParser.parse(gallery.title)
        let rating = Self.clamped(gallery.rating)
        self.gallery = gallery
        self.title = title
        languageCode = Self.languageCode(of: gallery, title: title)
        self.favorite = favorite
        self.readingProgress = readingProgress
        credit = Self.credit(of: title)
        uploader = Self.uploader(of: gallery)
        halfStars = Int((rating * 2).rounded())
        ratingText = Self.ratingText(rating, decimalSeparator: mapping.decimalSeparator)
        tags = Self.rowTags(of: gallery.tags)
        postedAge = Age(from: gallery.postedDate, to: mapping.now)
        addedAge = favorite?.favoritedDate.map { Age(from: $0, to: mapping.now) }
        openedAge = gallery.lastOpenDate.map { Age(from: $0, to: mapping.now) }
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.gallery == rhs.gallery && lhs.favorite == rhs.favorite && lhs.readingProgress == rhs.readingProgress
            && lhs.postedAge == rhs.postedAge && lhs.addedAge == rhs.addedAge && lhs.openedAge == rhs.openedAge
    }
}

nonisolated extension GalleryEntry {
    public nonisolated struct Tag: Identifiable, Hashable, Sendable {
        public let id: String
        public let text: String
        public let namespace: TagNamespace?
        public let watchedColor: RGBColor?

        public init(id: String, text: String, namespace: TagNamespace?, watchedColor: RGBColor? = nil) {
            self.id = id
            self.text = text
            self.namespace = namespace
            self.watchedColor = watchedColor
        }
    }

    public nonisolated struct Age: Hashable, Sendable {
        public enum Unit: Int, Hashable, Sendable, CaseIterable {
            case minute, hour, day, week, month, year
        }

        public let count: Int
        public let unit: Unit

        public init(count: Int, unit: Unit) {
            self.count = count
            self.unit = unit
        }

        public init(from date: Date, to now: Date) {
            let interval = now.timeIntervalSince(date)
            let seconds = interval.isNaN ? 0 : min(max(interval, 0), 1e12)
            let days = Int(seconds / 86_400)
            switch seconds {
            case ..<3_600: self.init(count: max(Int(seconds / 60), 1), unit: .minute)
            case ..<86_400: self.init(count: Int(seconds / 3_600), unit: .hour)
            default:
                switch days {
                case ..<7: self.init(count: days, unit: .day)
                case ..<30: self.init(count: days / 7, unit: .week)
                case ..<365: self.init(count: min(days / 30, 11), unit: .month)
                default: self.init(count: days / 365, unit: .year)
                }
            }
        }

        public var dateComponents: DateComponents {
            switch unit {
            case .minute: DateComponents(minute: count)
            case .hour: DateComponents(hour: count)
            case .day: DateComponents(day: count)
            case .week: DateComponents(weekOfMonth: count)
            case .month: DateComponents(month: count)
            case .year: DateComponents(year: count)
            }
        }
    }

    nonisolated struct Mapping: Sendable {
        let now: Date
        let decimalSeparator: String

        init(now: Date, locale: Locale = .current) {
            self.now = now
            decimalSeparator = locale.decimalSeparator ?? "."
        }
    }

    static func languageCode(of gallery: Gallery, title: ParsedTitle) -> String? {
        if let code = gallery.language?.code { return code }
        return title.language.flatMap(TitleParser.language(named:))?.code
    }

    static func credit(of title: ParsedTitle) -> String? {
        title.credit { circle, artists in
            circle.caseInsensitiveCompare(artists) == .orderedSame ? circle : circle + " · " + artists
        }
    }

    static func uploader(of gallery: Gallery) -> String? {
        guard let name = gallery.uploader?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { return nil }
        return name
    }

    static func clamped(_ rating: Float) -> Double {
        let value = Double(rating)
        return value.isFinite ? min(max(value, 0), 5) : 0
    }

    static func ratingText(_ rating: Double, decimalSeparator: String) -> String {
        let hundredths = Int((rating * 100).rounded())
        let whole = String(hundredths / 100)
        let fraction = hundredths % 100
        if fraction % 10 == 0 { return whole + decimalSeparator + String(fraction / 10) }
        return whole + decimalSeparator + (fraction < 10 ? "0" : "") + String(fraction)
    }

    static func rowTags(of tags: [GalleryTag]) -> [Tag] {
        var result: [Tag] = []
        result.reserveCapacity(min(tags.reduce(0) { $0 + $1.contents.count }, rowTagLimit))
        for group in tags {
            let namespace = group.namespace
            for content in group.contents {
                let id = content.id
                guard !result.contains(where: { $0.id == id }) else { continue }
                result.append(Tag(
                    id: id, text: content.text, namespace: namespace, watchedColor: content.backgroundColor
                ))
                if result.count == rowTagLimit { return result }
            }
        }
        return result
    }

    static func entries(
        for galleries: [Gallery], marks: [String: FavoriteMark] = [:], reusing previous: [GalleryEntry] = [],
        now: Date = .now
    ) -> [GalleryEntry] {
        let mapping = Mapping(now: now)
        let known = previous.isEmpty
            ? [:] : Dictionary(previous.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return galleries.map { gallery in
            let favorite = marks[gallery.gid]
            if let entry = known[gallery.gid], entry.gallery == gallery {
                return entry.recounted(favorite: favorite, now: now)
            }
            return GalleryEntry(gallery: gallery, favorite: favorite, readingProgress: nil, mapping: mapping)
        }
    }

    func recounted(favorite: FavoriteMark?, now: Date) -> GalleryEntry {
        var entry = self
        entry.favorite = favorite
        entry.postedAge = Age(from: gallery.postedDate, to: now)
        entry.addedAge = favorite?.favoritedDate.map { Age(from: $0, to: now) }
        entry.openedAge = gallery.lastOpenDate.map { Age(from: $0, to: now) }
        return entry
    }

    func with(readingProgress: Int?) -> GalleryEntry {
        var entry = self
        entry.readingProgress = readingProgress
        return entry
    }
}
