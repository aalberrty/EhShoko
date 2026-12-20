import EhCore
import EhFeatures
import EhModels
import SwiftUI

/// Unprefixed per-list-screen formatting, metrics, `AttributedString`, and star-strip cache shared
/// across all three list designs. Plain class held as `@State` so lookups invalidate nothing.
final class ListRowCache {
    struct Inputs: Equatable {
        var look: Look
        var tint: Color
        var typeSize: DynamicTypeSize
        var legibilityWeight: LegibilityWeight?
        var translations: TagTranslationService?
        var translationRevision = 0
        var favoriteCategories: [Int: String]?

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.look == rhs.look && lhs.tint == rhs.tint && lhs.typeSize == rhs.typeSize
                && lhs.legibilityWeight == rhs.legibilityWeight && lhs.translations === rhs.translations
                && lhs.translationRevision == rhs.translationRevision
                && lhs.favoriteCategories == rhs.favoriteCategories
        }
    }

    struct CategoryInfo {
        let name: String
        let color: Color
        let capsuleTint: Color
        let coverTile: Color
    }

    nonisolated enum AgeKind: Hashable { case posted, added, opened }
    enum RowFooterKind: Equatable { case posted, favorites, history }

    nonisolated fileprivate struct AgeKey: Hashable {
        let age: GalleryEntry.Age
        let kind: AgeKind
    }

    nonisolated fileprivate struct RatingKey: Equatable {
        let rating: String
        let uploader: String?
        let age: GalleryEntry.Age?
        let isHistory: Bool
    }

    nonisolated fileprivate struct FactsKey: Equatable {
        let category: EhModels.Category
        let language: String?
        let pages: Int
        let rating: String
        let age: AgeKey
        let rank: Int?
    }

    nonisolated fileprivate struct GridFactsKey: Equatable {
        let category: EhModels.Category
        let language: String?
        let pages: Int
        let rating: String
        let opened: GalleryEntry.Age?
        let isLarge: Bool
        let isHistory: Bool
    }

    nonisolated fileprivate struct NonLanguageTagsKey: Equatable {
        let limit: Int
        let tags: [GalleryEntry.Tag]
    }

    private(set) var revision = 0
    private(set) var inputs: Inputs?
    private(set) var rowMetrics = ListRowMetrics(typeSize: .large)
    private(set) var gridMetrics = ListGridMetrics(typeSize: .large)
    private(set) var rowTitleFont = Font.system(.callout, design: .default, weight: .semibold)
    private(set) var gridLargeTitleFont = Font.system(.subheadline, design: .default, weight: .semibold)
    private(set) var gridMediumTitleFont = Font.system(.caption, design: .default, weight: .semibold)
    let coverMissing = L10n.Localizable.List.Cover.missing
    let coverUnavailable = L10n.Localizable.List.Cover.unavailable

    var look: Look { inputs?.look ?? .shelf }
    var tint: Color { inputs?.tint ?? .accentColor }

    private static let maxEntryCacheCount = 600

    fileprivate var translations: TagTranslationService?
    fileprivate var translationRevision = 0
    fileprivate var starStrips: [Image] = []
    fileprivate var categories: [EhModels.Category: CategoryInfo] = [:]
    fileprivate var folderNames: [Int: String] = [:]
    fileprivate var pageTexts: [Int: String] = [:]
    fileprivate var shortPageTexts: [Int: String] = [:]
    fileprivate var shortAges: [GalleryEntry.Age: String] = [:]
    fileprivate var agos: [GalleryEntry.Age: String] = [:]
    fileprivate var openedAges: [GalleryEntry.Age: String] = [:]
    fileprivate var addedAges: [GalleryEntry.Age: String] = [:]
    fileprivate var categoryNames: [EhModels.Category: String] = [:]
    fileprivate var tagTexts: [String: String] = [:]
    fileprivate var spokenAges: [GalleryEntry.Age: String] = [:]
    fileprivate var languageNames: [String: String] = [:]
    fileprivate var ratingWords: [String: String] = [:]
    fileprivate var ratingLines = ListBoundedCache<RatingKey, AttributedString>()
    fileprivate var factsLines = ListBoundedCache<FactsKey, AttributedString>()
    fileprivate var gridFactsLines = ListBoundedCache<GridFactsKey, String>()
    fileprivate var gridTags = ListBoundedCache<NonLanguageTagsKey, [GalleryEntry.Tag]>()
    fileprivate var dayTitles: [Date: String] = [:]
    fileprivate var today: Date?

    fileprivate lazy var shortAgeFormatter: DateComponentsFormatter = {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .abbreviated
        formatter.maximumUnitCount = 1
        return formatter
    }()

    fileprivate lazy var relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        formatter.dateTimeStyle = .numeric
        return formatter
    }()

    fileprivate lazy var spokenAgeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        formatter.dateTimeStyle = .numeric
        return formatter
    }()

    fileprivate lazy var dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
        return formatter
    }()

    fileprivate lazy var dayOtherYearFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("EEEEdMMMMy")
        return formatter
    }()

    func prepare(_ next: Inputs) {
        guard next != inputs else { return }
        let old = inputs
        inputs = next
        revision += 1
        if old?.look != next.look {
            let design = next.look.titleDesign
            rowTitleFont = .system(.callout, design: design, weight: .semibold)
            gridLargeTitleFont = .system(.subheadline, design: design, weight: .semibold)
            gridMediumTitleFont = .system(.caption, design: design, weight: .semibold)
            categories.removeAll(keepingCapacity: true)
            ratingLines.removeAll()
        }
        if old?.favoriteCategories != next.favoriteCategories {
            folderNames.removeAll(keepingCapacity: true)
        }
        if old?.typeSize != next.typeSize || old?.look != next.look
            || old?.legibilityWeight != next.legibilityWeight {
            rowMetrics = ListRowMetrics(
                typeSize: next.typeSize, look: next.look, legibilityWeight: next.legibilityWeight
            )
            gridMetrics = ListGridMetrics(
                typeSize: next.typeSize, look: next.look, legibilityWeight: next.legibilityWeight
            )
        }
        if old?.typeSize != next.typeSize || old?.legibilityWeight != next.legibilityWeight {
            starStrips = []
        }
        if next.translations !== translations || next.translationRevision != translationRevision {
            translations = next.translations
            translationRevision = next.translationRevision
            tagTexts.removeAll(keepingCapacity: true)
        }
    }

    func resetEntries() {
        ratingLines.removeAll()
        factsLines.removeAll()
        gridFactsLines.removeAll()
        gridTags.removeAll()
    }
}

// MARK: - Word, Line & Label Lookups

extension ListRowCache {
    func category(_ category: EhModels.Category) -> CategoryInfo {
        if let cached = categories[category] { return cached }
        let color = category.markColor
        let info = CategoryInfo(
            name: categoryName(category), color: color,
            capsuleTint: color.opacity(0.17), coverTile: look.surface.mix(with: color, by: 0.26)
        )
        categories[category] = info
        return info
    }

    func categoryName(_ category: EhModels.Category) -> String {
        Self.memo(&categoryNames, category) { category.localizedName }
    }

    func coverFailureCaption(isOffline: Bool) -> String {
        isOffline ? coverMissing : coverUnavailable
    }

    func pages(_ count: Int) -> String {
        Self.memo(&pageTexts, count) {
            count == 1 ? L10n.Localizable.List.page(count) : L10n.Localizable.List.pages(count)
        }
    }
    func shortPages(_ count: Int) -> String {
        Self.memo(&shortPageTexts, count) { L10n.Localizable.List.Pages.short(count) }
    }
    func shortAge(_ age: GalleryEntry.Age) -> String {
        Self.memo(&shortAges, age) { shortAgeFormatter.string(from: age.dateComponents) ?? "" }
    }
    func ago(_ age: GalleryEntry.Age) -> String {
        Self.memo(&agos, age) { relativeFormatter.localizedString(from: Self.past(age)) }
    }
    func opened(_ age: GalleryEntry.Age) -> String {
        Self.memo(&openedAges, age) { L10n.Localizable.List.opened(ago(age)) }
    }
    func added(_ age: GalleryEntry.Age) -> String {
        Self.memo(&addedAges, age) { L10n.Localizable.List.added(ago(age)) }
    }
    func spokenAgo(_ age: GalleryEntry.Age) -> String {
        Self.memo(&spokenAges, age) { spokenAgeFormatter.localizedString(from: Self.past(age)) }
    }
    func spokenOpened(_ age: GalleryEntry.Age) -> String { L10n.Localizable.List.opened(spokenAgo(age)) }
    func spokenAdded(_ age: GalleryEntry.Age) -> String { L10n.Localizable.List.added(spokenAgo(age)) }
    func spokenRating(_ text: String) -> String {
        Self.memo(&ratingWords, text) { L10n.Localizable.Common.Value.stars(text) }
    }

    func languageName(code: String) -> String {
        Self.memo(&languageNames, code) { Language.allCases.first { $0.code == code }?.localizedName ?? code }
    }

    func tagText(_ tag: GalleryEntry.Tag) -> String {
        guard let translations else { return tag.text }
        return Self.memo(&tagTexts, tag.id) {
            guard let value = translations.display(forKey: tag.id)?.displayValue, !value.isEmpty else {
                return tag.text
            }
            return value.removingEmojiPresentation
        }
    }

    func stars(halfStars: Int) -> Image {
        if starStrips.isEmpty { starStrips = StarStrip.strips(pointSize: rowMetrics.starPointSize) }
        return StarStrip.strip(halfStars, of: starStrips)
    }

    func nonLanguageTags(for entry: GalleryEntry, limit: Int) -> [GalleryEntry.Tag] {
        guard limit > 0, !entry.tags.isEmpty else { return [] }
        let key = NonLanguageTagsKey(limit: limit, tags: entry.tags)
        if let cached = gridTags.value(for: entry.id, key: key) { return cached }
        var result: [GalleryEntry.Tag] = []
        result.reserveCapacity(min(limit, entry.tags.count))
        for tag in entry.tags where tag.namespace != .language {
            result.append(tag)
            if result.count == limit { break }
        }
        gridTags.insert(result, for: entry.id, key: key, limit: Self.maxEntryCacheCount)
        return result
    }

    func folderName(_ index: Int) -> String {
        Self.memo(&folderNames, index) {
            if let custom = inputs?.favoriteCategories?[index], custom != "Favorites \(index)" { return custom }
            return L10n.Localizable.Struct.User.FavoriteCategory.default("\(index)")
        }
    }

    func favoriteLine(favorite: FavoriteMark, added age: GalleryEntry.Age?) -> String {
        let name = folderName(favorite.folder)
        guard let age else { return name }
        let addedText = added(age)
        return name.isEmpty ? addedText : name + " · " + addedText
    }

    func ratingLine(for entry: GalleryEntry, isHistory: Bool) -> AttributedString {
        let age: GalleryEntry.Age? = isHistory ? entry.openedAge : entry.postedAge
        let key = RatingKey(rating: entry.ratingText, uploader: entry.uploader, age: age, isHistory: isHistory)
        if let cached = ratingLines.value(for: entry.id, key: key) { return cached }
        var rating = AttributedString(entry.ratingText)
        rating.font = Font.caption.weight(.bold)
        rating.foregroundColor = look.label
        let ageText = age.map { isHistory ? opened($0) : shortAge($0) }
        var tail = "  "
        if let uploader = entry.uploader {
            tail += uploader
            if ageText != nil { tail += " · " }
        }
        if let ageText { tail += ageText }
        let line = rating + AttributedString(tail)
        ratingLines.insert(line, for: entry.id, key: key, limit: Self.maxEntryCacheCount)
        return line
    }

    func factsLine(for entry: GalleryEntry, ending kind: AgeKind, rank: Int?) -> AttributedString {
        let gallery = entry.gallery
        let age = ageKey(of: entry, ending: kind)
        let key = FactsKey(
            category: gallery.category, language: entry.languageCode, pages: gallery.pageCount,
            rating: entry.ratingText, age: age, rank: rank
        )
        if let cached = factsLines.value(for: entry.id, key: key) { return cached }
        var name = AttributedString(categoryName(key.category))
        name.swiftUI.foregroundColor = key.category.markColor
        name.swiftUI.font = Font.caption.weight(.semibold).monospacedDigit()
        var rest: [String] = []
        if let language = key.language { rest.append(language) }
        rest.append(shortPages(key.pages))
        rest.append("★ " + key.rating)
        rest.append(ageText(key.age))
        let sep = " · "
        var line = AttributedString(key.rank.map { L10n.Localizable.List.rank($0) + sep } ?? "")
        line.append(name)
        line.append(AttributedString(sep + rest.joined(separator: sep)))
        factsLines.insert(line, for: entry.id, key: key, limit: Self.maxEntryCacheCount)
        return line
    }

    func gridFactsLine(for entry: GalleryEntry, isLarge: Bool, isHistory: Bool) -> String {
        let gallery = entry.gallery
        let key = GridFactsKey(
            category: gallery.category, language: entry.languageCode, pages: gallery.pageCount,
            rating: entry.ratingText, opened: isHistory ? entry.openedAge : nil, isLarge: isLarge, isHistory: isHistory
        )
        if let cached = gridFactsLines.value(for: entry.id, key: key) { return cached }
        var line = isLarge ? categoryName(gallery.category) : ""
        func add(_ part: String) {
            if !line.isEmpty { line += " · " }
            line += part
        }
        if isHistory, let age = entry.openedAge {
            add(opened(age))
        } else {
            if let code = entry.languageCode { add(code) }
            add(isLarge ? pages(gallery.pageCount) : shortPages(gallery.pageCount))
            add("★ " + entry.ratingText)
        }
        gridFactsLines.insert(line, for: entry.id, key: key, limit: Self.maxEntryCacheCount)
        return line
    }

    func dayTitle(for day: Date, calendar: Calendar) -> String {
        let now = Date()
        let startOfToday = calendar.startOfDay(for: now)
        if today != startOfToday {
            dayTitles.removeAll(keepingCapacity: true)
            today = startOfToday
        }
        if let title = dayTitles[day] { return title }
        let title: String
        if day == startOfToday {
            title = L10n.Localizable.List.Day.today
        } else if let yesterday = calendar.date(byAdding: .day, value: -1, to: startOfToday), day == yesterday {
            title = L10n.Localizable.List.Day.yesterday
        } else {
            let formatter = calendar.isDate(day, equalTo: now, toGranularity: .year)
                ? dayFormatter : dayOtherYearFormatter
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            title = formatter.string(from: day)
        }
        dayTitles[day] = title
        return title
    }

    func compactRowLabel(for entry: GalleryEntry) -> String {
        entry.credit.map { entry.title.core + ", " + $0 } ?? entry.title.core
    }

    func compactLedgerLabel(for entry: GalleryEntry, rank: Int?) -> String {
        let cat = categoryName(entry.gallery.category)
        let tail = rank.map { L10n.Localizable.List.rank($0) + " · " + cat } ?? cat
        return entry.credit.map { "\($0), \(entry.title.core), \(tail)" } ?? "\(entry.title.core), \(tail)"
    }

    func spokenRowLine(for entry: GalleryEntry, rank: Int?, footer: RowFooterKind) -> String {
        var parts: [String] = []
        if let rank { parts.append(L10n.Localizable.List.rank(rank)) }
        parts.append(entry.title.core)
        if let credit = entry.credit { parts.append(credit) }
        parts.append(categoryName(entry.gallery.category))
        if let code = entry.languageCode { parts.append(languageName(code: code)) }
        parts.append(pages(entry.gallery.pageCount))
        switch footer {
        case .posted, .history:
            parts.append(spokenRating(entry.ratingText))
            if let uploader = entry.uploader { parts.append(uploader) }
            if footer == .history {
                if let age = entry.openedAge { parts.append(spokenOpened(age)) }
            } else {
                parts.append(spokenAgo(entry.postedAge))
            }
        case .favorites:
            parts.append(spokenRating(entry.ratingText))
            if let favorite = entry.favorite {
                let name = folderName(favorite.folder)
                if !name.isEmpty { parts.append(name) }
                if let age = entry.addedAge { parts.append(spokenAdded(age)) }
            }
        }
        return parts.joined(separator: ", ")
    }

    func spokenGridLine(for entry: GalleryEntry, rank: Int?, footer: RowFooterKind) -> String {
        var parts: [String] = []
        if let rank { parts.append(L10n.Localizable.List.rank(rank)) }
        parts.append(entry.title.core)
        if let credit = entry.credit { parts.append(credit) }
        parts.append(categoryName(entry.gallery.category))
        if let code = entry.languageCode { parts.append(languageName(code: code)) }
        parts.append(pages(entry.gallery.pageCount))
        parts.append(spokenRating(entry.ratingText))
        switch footer {
        case .posted:
            break
        case .history:
            if let age = entry.openedAge { parts.append(spokenOpened(age)) }
        case .favorites:
            if let favorite = entry.favorite {
                let name = folderName(favorite.folder)
                if !name.isEmpty { parts.append(name) }
            }
        }
        return parts.joined(separator: ", ")
    }

    func spokenLedgerLine(for entry: GalleryEntry, ending kind: AgeKind, rank: Int?) -> String {
        var parts: [String] = []
        if let credit = entry.credit { parts.append(credit) }
        parts.append(entry.title.core)
        if let rank { parts.append(L10n.Localizable.List.rank(rank)) }
        parts.append(categoryName(entry.gallery.category))
        if let code = entry.languageCode { parts.append(languageName(code: code)) }
        parts.append(pages(entry.gallery.pageCount))
        parts.append(spokenRating(entry.ratingText))
        let age = ageKey(of: entry, ending: kind)
        switch age.kind {
        case .posted: parts.append(spokenAgo(age.age))
        case .added: parts.append(spokenAdded(age.age))
        case .opened: parts.append(spokenOpened(age.age))
        }
        return parts.joined(separator: ", ")
    }

    private func ageKey(of entry: GalleryEntry, ending kind: AgeKind) -> AgeKey {
        switch kind {
        case .added:
            entry.addedAge.map { AgeKey(age: $0, kind: .added) } ?? AgeKey(age: entry.postedAge, kind: .posted)
        case .opened:
            entry.openedAge.map { AgeKey(age: $0, kind: .opened) } ?? AgeKey(age: entry.postedAge, kind: .posted)
        case .posted:
            AgeKey(age: entry.postedAge, kind: .posted)
        }
    }

    private func ageText(_ key: AgeKey) -> String {
        switch key.kind {
        case .posted: ago(key.age)
        case .added: added(key.age)
        case .opened: opened(key.age)
        }
    }

    private static func past(_ age: GalleryEntry.Age) -> DateComponents {
        switch age.unit {
        case .minute: DateComponents(minute: -age.count)
        case .hour: DateComponents(hour: -age.count)
        case .day: DateComponents(day: -age.count)
        case .week: DateComponents(weekOfMonth: -age.count)
        case .month: DateComponents(month: -age.count)
        case .year: DateComponents(year: -age.count)
        }
    }

    private static func memo<Key: Hashable>(_ table: inout [Key: String], _ key: Key, make: () -> String) -> String {
        if let text = table[key] { return text }
        let text = make()
        table[key] = text
        return text
    }
}
