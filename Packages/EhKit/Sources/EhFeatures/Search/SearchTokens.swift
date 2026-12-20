import EhModels
import Foundation

// MARK: - Search tokens

/// One accepted exact tag (`namespace:tag$`) shown as a token in the search field.
nonisolated public struct SearchToken: Hashable, Sendable, Identifiable {
    public let term: String
    public let namespace: String?
    public let tag: String
    public let isExcluded: Bool

    public var id: String { term }

    public init?(term: String) {
        var body = Substring(term)
        let isExcluded = body.first == "-"
        if isExcluded { body = body.dropFirst() }
        var namespace: String?
        if let colon = body.firstIndex(of: ":"), !body[..<colon].contains("\"") {
            let prefix = body[..<colon]
            guard !prefix.isEmpty else { return nil }
            namespace = String(prefix)
            body = body[body.index(after: colon)...]
        }
        let tag: Substring
        if body.hasPrefix("\""), body.hasSuffix("$\""), body.count > 3 {
            tag = body.dropFirst().dropLast(2)
            guard !tag.contains("\"") else { return nil }
        } else if body.hasSuffix("$"), body.count > 1, !body.contains("\""), !body.contains(" ") {
            tag = body.dropLast()
        } else {
            return nil
        }
        guard !tag.contains("$"), !tag.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        self.term = term
        self.namespace = namespace
        self.tag = String(tag)
        self.isExcluded = isExcluded
    }
}

/// A search keyword split into exact tag tokens and the remaining free text.
nonisolated public struct SearchTokens: Hashable, Sendable {
    public var tokens: [SearchToken] = []
    public var remainder: String = ""

    public static func split(_ keyword: String) -> SearchTokens {
        var tokens = [SearchToken]()
        var rest = [String]()
        for term in terms(of: keyword) {
            if let token = SearchToken(term: term) {
                tokens.append(token)
            } else {
                rest.append(term)
            }
        }
        return SearchTokens(tokens: tokens, remainder: rest.joined(separator: " "))
    }

    public var keyword: String {
        (tokens.map(\.term) + [remainder]).filter { !$0.isEmpty }.joined(separator: " ")
    }

    static func terms(of keyword: String) -> [String] {
        var terms = [String]()
        var current = ""
        var isQuoted = false
        for character in keyword {
            if character == "\"" {
                isQuoted.toggle()
                current.append(character)
            } else if character.isWhitespace, !isQuoted {
                if !current.isEmpty { terms.append(current) }
                current = ""
            } else {
                current.append(character)
            }
        }
        if !current.isEmpty { terms.append(current) }
        return terms
    }
}

// MARK: - Search field editing rules

nonisolated public struct TagSearchFieldEdit: Equatable, Sendable {
    public var tokens: [SearchToken]
    public var text: String
    public var beforeCaret: String

    public init(tokens: [SearchToken], text: String, beforeCaret: String) {
        self.tokens = tokens
        self.text = text
        self.beforeCaret = beforeCaret
    }

    public static let empty = TagSearchFieldEdit(tokens: [], text: "", beforeCaret: "")
}

nonisolated extension SearchTokens {
    public static let marks: Set<Character> = ["-", "~"]

    public static func lookupText(beforeCaret text: String) -> String {
        guard let mark = lastWordMark(in: text) else { return text }
        var text = text
        text.remove(at: mark)
        return text
    }

    private static func lastWordMark(in text: String) -> String.Index? {
        let start = text.lastIndex(where: \.isWhitespace).map(text.index(after:)) ?? text.startIndex
        return start < text.endIndex && marks.contains(text[start]) ? start : nil
    }

    public static func needsSpace(beforeKey key: String, after previous: Character?) -> Bool {
        guard key.hasSuffix(":"), let previous else { return false }
        return !previous.isWhitespace && !marks.contains(previous)
    }

    public static func completedTerm(beforeCaret text: String) -> String? {
        guard text.last == " " else { return nil }
        let body = text.dropLast()
        let start = body.lastIndex(where: \.isWhitespace).map(body.index(after:)) ?? body.startIndex
        let word = String(body[start...])
        if word.hasPrefix("\"") || word.contains(":\"") || word.hasSuffix("\"") {
            return quotedTerm(endingAt: body)
        }
        return SearchToken(term: word) == nil ? nil : word
    }

    private static func quotedTerm(endingAt text: Substring) -> String? {
        guard text.hasSuffix("$\""), let close = text.indices.last else { return nil }
        guard let open = text[..<close].lastIndex(of: "\"") else { return nil }
        let start = text[..<open].lastIndex(where: \.isWhitespace).map(text.index(after:)) ?? text.startIndex
        let term = String(text[start...])
        return SearchToken(term: term) == nil ? nil : term
    }

    public static func replacement(
        for fragment: String, keyword: String, beforeCaret text: String
    ) -> (length: Int, term: String)? {
        let lookup = lookupText(beforeCaret: text)
        guard let length = matchedLength(of: fragment, atEndOf: lookup) else { return nil }
        guard let mark = lastWordMark(in: text) else { return (length, keyword) }
        return (length + 1, String(text[mark]) + keyword)
    }

    private static func matchedLength(of fragment: String, atEndOf text: String) -> Int? {
        let fragment = TagSuggestionModel.normalize(fragment)
        guard !fragment.isEmpty else { return nil }
        let normalized = TagSuggestionModel.normalize(text)
        guard normalized.lowercased().hasSuffix(fragment.lowercased()) else { return nil }
        var remaining = fragment.count
        var index = text.endIndex
        var previousWasSpace = false
        while remaining > 0, index > text.startIndex {
            index = text.index(before: index)
            let isSpace = text[index] == " "
            if !(isSpace && previousWasSpace) { remaining -= 1 }
            previousWasSpace = isSpace
        }
        return text[index...].utf16.count
    }
}

// MARK: - Search loosening & credit searches

/// Actions offered on an empty search result to relax narrow filters or drop the last tag.
nonisolated public enum SearchLoosening: Hashable, Sendable {
    case dropMinimumRating(Int)
    case includeAllCategories
    case dropTag(SearchToken)

    public static func actions(for keyword: String, filter: Filter) -> [SearchLoosening] {
        let summary = FilterSummary(filter)
        var actions = [SearchLoosening]()
        if let rating = summary.minimumRating {
            actions.append(.dropMinimumRating(rating))
        }
        if summary.categoriesShown < FilterSummary.categoryCount {
            actions.append(.includeAllCategories)
        }
        if let tag = SearchTokens.split(keyword).tokens.last {
            actions.append(.dropTag(tag))
        }
        return actions
    }

    public func applied(to keyword: String, filter: Filter) -> (keyword: String, filter: Filter) {
        var keyword = keyword
        var filter = filter
        switch self {
        case .dropMinimumRating:
            filter.minRatingActivated = false
        case .includeAllCategories:
            filter.doujinshi = false
            filter.manga = false
            filter.artistCG = false
            filter.gameCG = false
            filter.western = false
            filter.nonH = false
            filter.imageSet = false
            filter.cosplay = false
            filter.asianPorn = false
            filter.misc = false
        case .dropTag(let tag):
            var split = SearchTokens.split(keyword)
            if let index = split.tokens.lastIndex(of: tag) {
                split.tokens.remove(at: index)
                keyword = split.keyword
            }
        }
        return (keyword, filter)
    }
}

/// Search targets built from a gallery's circle and up to three artists.
nonisolated public struct GalleryCreditSearch: Identifiable, Equatable, Sendable {
    public enum Kind: Sendable {
        case circle, artist
    }

    public let name: String
    public let keyword: String
    public let kind: Kind

    public var id: String { keyword }

    public static func targets(for entry: GalleryEntry) -> [GalleryCreditSearch] {
        let title = entry.title
        let tags = entry.gallery.tags
        var targets: [GalleryCreditSearch] = []
        if let circle = title.circle, !circle.isEmpty {
            targets.append(target(circle, namespace: .group, kind: .circle, tags: tags))
        }
        for artist in title.artists.prefix(3) where !artist.isEmpty {
            targets.append(target(artist, namespace: .artist, kind: .artist, tags: tags))
        }
        var seen = Set<String>()
        return targets.filter { seen.insert($0.keyword).inserted }
    }

    private static func target(_ name: String, namespace: TagNamespace, kind: Kind, tags: [GalleryTag]) -> Self {
        let lowered = name.lowercased()
        let match = tags.first { $0.namespace == namespace }.flatMap { tag in
            tag.contents.first { $0.text.lowercased() == lowered }.map { $0.searchKeyword(tag: tag) }
        }
        return GalleryCreditSearch(name: name, keyword: match ?? "\"\(name)\"", kind: kind)
    }
}
