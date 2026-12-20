import EhModels
import Foundation
import GRDB

// MARK: - Page translations

extension AppDatabase {
    /// Stored text of one page made with `modelSetKey`, or `nil` when absent or undecodable.
    public func pageTranslation(gid: String, pageIndex: Int, modelSetKey: String) async throws -> PageTranslation? {
        try await writer.read { db in
            try Row.fetchOne(
                db, sql: "SELECT * FROM pageTranslation WHERE gid = ? AND modelSet = ? AND pageIndex = ?",
                arguments: [gid, modelSetKey, pageIndex]
            ).flatMap(PageTranslation.init(row:))
        }
    }

    public func pageTranslationCount(gid: String, modelSetKey: String) async throws -> Int {
        try await writer.read { db in
            try Int.fetchOne(
                db, sql: "SELECT COUNT(*) FROM pageTranslation WHERE gid = ? AND modelSet = ?",
                arguments: [gid, modelSetKey]
            ) ?? 0
        }
    }

    public func translatedPageIndices(gid: String, modelSetKey: String) async throws -> [Int] {
        try await writer.read { db in
            let sql = "SELECT pageIndex FROM pageTranslation WHERE gid = ? AND modelSet = ? ORDER BY pageIndex"
            return try Int.fetchAll(db, sql: sql, arguments: [gid, modelSetKey])
        }
    }

    /// Stores `translations` in one transaction, replacing prior entries for the same model set.
    public func savePageTranslations(_ translations: [PageTranslation]) async throws {
        guard !translations.isEmpty else { return }
        try await writer.write { db in
            let statement = try db.makeStatement(sql: "INSERT OR REPLACE INTO pageTranslation VALUES (?,?,?,?,?,?,?)")
            var args = Array(repeating: DatabaseValue.null, count: 7)
            for item in translations {
                args[0] = item.gid.databaseValue
                args[1] = item.pageIndex.databaseValue
                args[2] = item.modelSetKey.databaseValue
                args[3] = item.imageWidth.databaseValue
                args[4] = item.imageHeight.databaseValue
                args[5] = try JSONColumn.encodeArray(item.regions).databaseValue
                args[6] = item.createdAt.databaseValue
                try statement.execute(arguments: StatementArguments(args))
            }
        }
    }

    /// Deletes every stored translated page, leaving no trace in the database files.
    public func deleteAllPageTranslations() async throws {
        try await deleteLeavingNoTrace([Schema.pageTranslation])
    }

    /// Deletes rows of other model sets, and rows of galleries neither opened nor translated within `interval`.
    public func deleteExpiredPageTranslations(
        keepingModelSetKey modelSetKey: String, notOpenedWithin interval: TimeInterval, now: Date = .now
    ) async throws {
        let cutoff = now.addingTimeInterval(-interval)
        try await writer.write { db in
            try db.execute(
                sql: """
                DELETE FROM pageTranslation
                WHERE modelSet <> :modelSet
                   OR (gid NOT IN (SELECT gid FROM gallery WHERE lastOpenDate >= :cutoff)
                       AND gid NOT IN (SELECT gid FROM pageTranslation WHERE createdAt >= :cutoff))
                """,
                arguments: ["modelSet": modelSetKey, "cutoff": cutoff]
            )
        }
    }
}

extension PageTranslation {
    init?(row: Row) {
        guard let regions = JSONColumn.decodeArray([TranslatedRegion].self, from: row[5]) else { return nil }
        self.init(
            gid: row[0], pageIndex: row[1], modelSetKey: row[2],
            imageWidth: row[3], imageHeight: row[4], regions: regions, createdAt: row[6]
        )
    }
}
