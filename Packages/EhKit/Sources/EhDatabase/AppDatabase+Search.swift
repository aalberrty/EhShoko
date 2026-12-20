import EhModels
import Foundation
import GRDB

/// A tag translation as stored, with Markdown-derived display fields precomputed by the importer.
public struct StoredTagTranslation: Sendable, Hashable {
    public var key: String
    public var translation: TagTranslation
    public var displayValue: String
    public var valueImageURL: URL?

    public init(key: String, translation: TagTranslation, displayValue: String, valueImageURL: URL?) {
        self.key = key
        self.translation = translation
        self.displayValue = displayValue
        self.valueImageURL = valueImageURL
    }

    init?(row: Row) {
        let rawNamespace: String = row[1]
        guard let namespace = TagNamespace(rawValue: rawNamespace) else { return nil }
        self.init(
            key: row[0],
            translation: TagTranslation(
                namespace: namespace, key: row[2], value: row[3], description: row[6], linksString: row[7]
            ),
            displayValue: row[4], valueImageURL: row.url(at: 5)
        )
    }

    var databaseArguments: StatementArguments {
        [
            key, translation.namespace.rawValue, translation.key, translation.value,
            displayValue, valueImageURL?.absoluteString, translation.description, translation.linksString
        ]
    }
}

/// What rendering a translated tag needs, kept in memory for every tag.
public struct TagTranslationDisplay: Sendable, Hashable {
    public var displayValue: String
    public var valueImageURL: URL?

    public init(displayValue: String, valueImageURL: URL?) {
        self.displayValue = displayValue
        self.valueImageURL = valueImageURL
    }
}

// MARK: - Tag translations

extension AppDatabase {
    /// Replaces every stored translation in one transaction. Later duplicates win.
    public func replaceTagTranslations(_ translations: [StoredTagTranslation]) async throws {
        try await writer.write { db in
            try db.execute(sql: "DELETE FROM tagTranslation")
            guard !translations.isEmpty else { return }
            let statement = try db.makeStatement(sql: """
                INSERT OR REPLACE INTO tagTranslation
                    (key, namespace, tag, value, displayValue, valueImageURL, description, linksString)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                """)
            for translation in translations {
                try statement.execute(arguments: translation.databaseArguments)
            }
        }
    }

    /// Every translation's display data keyed by lookup key.
    public func tagTranslationLookup() async throws -> [String: TagTranslationDisplay] {
        try await writer.read { db in
            var lookup = [String: TagTranslationDisplay]()
            lookup.reserveCapacity(try Self.tagTranslationCount(db))
            let rows = try Row.fetchCursor(db, sql: "SELECT key, displayValue, valueImageURL FROM tagTranslation")
            while let row = try rows.next() {
                let key: String = row[0]
                lookup[key] = TagTranslationDisplay(displayValue: row[1], valueImageURL: row.url(at: 2))
            }
            return lookup
        }
    }

    /// Lightweight projection of every tag translation for building an in-memory suggestion index.
    public func allTagSuggestionRows() async throws -> [(namespace: TagNamespace, tag: String, displayValue: String)] {
        try await writer.read { db in
            var result = [(namespace: TagNamespace, tag: String, displayValue: String)]()
            result.reserveCapacity(try Self.tagTranslationCount(db))
            // Omit SQL ORDER BY: callers bucket into TagNamespace arrays in O(N) without a SQLite temp B-tree.
            let rows = try Row.fetchCursor(db, sql: "SELECT namespace, tag, displayValue FROM tagTranslation")
            while let row = try rows.next() {
                let rawNamespace: String = row[0], tag: String = row[1], displayValue: String = row[2]
                guard let namespace = TagNamespace(rawValue: rawNamespace) else { continue }
                result.append((namespace: namespace, tag: tag, displayValue: displayValue))
            }
            return result
        }
    }

    /// Full translations for `keys`; missing keys are absent.
    public func tagTranslations(keys: [String]) async throws -> [String: StoredTagTranslation] {
        guard !keys.isEmpty else { return [:] }
        return try await writer.read { db in
            var result = [String: StoredTagTranslation]()
            for start in stride(from: 0, to: keys.count, by: 500) {
                let chunk = Array(keys[start..<min(start + 500, keys.count)])
                let placeholders = databaseQuestionMarks(count: chunk.count)
                let rows = try Row.fetchCursor(
                    db, sql: "SELECT * FROM tagTranslation WHERE key IN (\(placeholders))",
                    arguments: StatementArguments(chunk)
                )
                while let row = try rows.next() {
                    if let translation = StoredTagTranslation(row: row) { result[translation.key] = translation }
                }
            }
            return result
        }
    }

    /// Translations whose tag or display value contains `keyword`, prefix matches first, then shorter tags.
    public func searchTagTranslations(matching keyword: String, limit: Int) async throws -> [StoredTagTranslation] {
        guard !keyword.isEmpty, limit > 0 else { return [] }
        let escaped = Self.escapeLikePattern(keyword)
        return try await writer.read { db in
            var results = [StoredTagTranslation]()
            let cursor = try Row.fetchCursor(
                db,
                sql: """
                SELECT t.* FROM tagTranslation t
                JOIN (
                    SELECT key,
                           (tag LIKE :prefix ESCAPE '\\' OR displayValue LIKE :prefix ESCAPE '\\') AS isPrefix,
                           length(tag) AS tagLen, tag AS sortTag
                    FROM tagTranslation
                    WHERE tag LIKE :contains ESCAPE '\\' OR displayValue LIKE :contains ESCAPE '\\'
                    ORDER BY isPrefix DESC, tagLen, sortTag LIMIT :limit
                ) m ON t.key = m.key
                ORDER BY m.isPrefix DESC, m.tagLen, m.sortTag
                """,
                arguments: ["contains": "%\(escaped)%", "prefix": "\(escaped)%", "limit": limit]
            )
            while let row = try cursor.next() {
                if let translation = StoredTagTranslation(row: row) { results.append(translation) }
            }
            return results
        }
    }

    public func tagTranslations(in namespace: TagNamespace, limit: Int) async throws -> [StoredTagTranslation] {
        try await writer.read { db in
            var results = [StoredTagTranslation]()
            let cursor = try Row.fetchCursor(
                db, sql: "SELECT * FROM tagTranslation WHERE namespace = ? ORDER BY tag LIMIT ?",
                arguments: [namespace.rawValue, limit]
            )
            while let row = try cursor.next() {
                if let translation = StoredTagTranslation(row: row) { results.append(translation) }
            }
            return results
        }
    }

    public func tagTranslationCount() async throws -> Int {
        try await writer.read { db in try Self.tagTranslationCount(db) }
    }

    public func deleteAllTagTranslations() async throws {
        try await writer.write { db in try db.execute(sql: "DELETE FROM tagTranslation") }
    }

    private static func tagTranslationCount(_ db: Database) throws -> Int {
        try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM tagTranslation") ?? 0
    }

    static func escapeLikePattern(_ text: String) -> String {
        guard text.contains(where: { $0 == "\\" || $0 == "%" || $0 == "_" }) else { return text }
        var escaped = ""
        escaped.reserveCapacity(text.count + 4)
        for character in text {
            if character == "\\" || character == "%" || character == "_" { escaped.append("\\") }
            escaped.append(character)
        }
        return escaped
    }
}

// MARK: - Search history & quick search words

extension AppDatabase {
    public static let searchHistoryLimit = 20

    public func recordSearchKeyword(_ keyword: String, at date: Date = .now) async throws {
        try await recordSearchKeywords([keyword], at: date)
    }

    public func recordSearchKeywords(_ keywords: [String], at date: Date = .now) async throws {
        let keywords = keywords.filter { !$0.isEmpty }
        guard !keywords.isEmpty else { return }
        try await writer.write { db in
            var stored = try String.fetchAll(db, sql: "SELECT keyword FROM searchHistory")
            let delete = try db.makeStatement(sql: "DELETE FROM searchHistory WHERE keyword = ?")
            let insert = try db.makeStatement(sql: "INSERT INTO searchHistory (keyword, lastUsedAt) VALUES (?, ?)")
            for (offset, keyword) in keywords.enumerated() {
                for match in stored where match.caseInsensitiveCompare(keyword) == .orderedSame {
                    try delete.execute(arguments: [match])
                }
                stored.removeAll { $0.caseInsensitiveCompare(keyword) == .orderedSame }
                let usedAt = date.addingTimeInterval(Double(offset - keywords.count + 1) / 1000)
                try insert.execute(arguments: [keyword, usedAt])
                stored.append(keyword)
            }
            try db.execute(
                sql: """
                DELETE FROM searchHistory WHERE keyword NOT IN
                    (SELECT keyword FROM searchHistory ORDER BY lastUsedAt DESC LIMIT ?)
                """,
                arguments: [Self.searchHistoryLimit]
            )
        }
    }

    public func removeSearchKeyword(_ keyword: String) async throws {
        try await writer.write { db in
            try db.execute(sql: "DELETE FROM searchHistory WHERE keyword = ?", arguments: [keyword])
        }
    }

    public func clearSearchHistory() async throws {
        try await writer.write { db in try db.execute(sql: "DELETE FROM searchHistory") }
    }

    public func observeSearchHistory() -> some AsyncSequence<[String], any Error> & Sendable {
        ValueObservation.tracking { db in
            try String.fetchAll(db, sql: "SELECT keyword FROM searchHistory ORDER BY lastUsedAt DESC, keyword")
        }
        .values(in: writer, scheduling: .task)
    }

    public func observeQuickSearchWords() -> some AsyncSequence<[QuickSearchWord], any Error> & Sendable {
        ValueObservation.tracking { db in
            var words = [QuickSearchWord]()
            let cursor = try Row.fetchCursor(
                db, sql: "SELECT id, name, content FROM quickSearchWord ORDER BY position, rowid"
            )
            while let row = try cursor.next() {
                let rawID: String = row[0]
                guard let id = UUID(uuidString: rawID) else { continue }
                words.append(QuickSearchWord(id: id, name: row[1], content: row[2]))
            }
            return words
        }
        .values(in: writer, scheduling: .task)
    }

    public func insertQuickSearchWord(_ word: QuickSearchWord) async throws {
        try await writer.write { db in
            try db.execute(
                sql: """
                INSERT INTO quickSearchWord (id, name, content, position)
                VALUES (?, ?, ?, (SELECT coalesce(max(position), -1) + 1 FROM quickSearchWord))
                """,
                arguments: [word.id.uuidString, word.name, word.content]
            )
        }
    }

    public func updateQuickSearchWord(_ word: QuickSearchWord) async throws {
        try await writer.write { db in
            try db.execute(
                sql: "UPDATE quickSearchWord SET name = ?, content = ? WHERE id = ?",
                arguments: [word.name, word.content, word.id.uuidString]
            )
        }
    }

    public func deleteQuickSearchWord(id: UUID) async throws {
        try await writer.write { db in
            try db.execute(sql: "DELETE FROM quickSearchWord WHERE id = ?", arguments: [id.uuidString])
        }
    }

    public func reorderQuickSearchWords(_ ids: [UUID]) async throws {
        try await writer.write { db in
            let stored = try String.fetchAll(db, sql: "SELECT id FROM quickSearchWord ORDER BY position, rowid")
            let listed = ids.map(\.uuidString), listedSet = Set(listed)
            let order = listed + stored.filter { !listedSet.contains($0) }
            let statement = try db.makeStatement(sql: "UPDATE quickSearchWord SET position = ? WHERE id = ?")
            for (position, id) in order.enumerated() { try statement.execute(arguments: [position, id]) }
        }
    }
}
