import Foundation
import GRDB

// MARK: - Lists' stored pages

extension AppDatabase {
    /// The page `list` keeps for `request`, or `nil` when it keeps none, keeps one that answered
    /// another request, or one that no longer decodes. Decoded on the database's queue.
    public func listPage<Page: Decodable & Sendable>(
        _ type: Page.Type, list: String, request: String
    ) async throws -> Page? {
        try await writer.read { db in
            let page = try String.fetchOne(
                db, sql: "SELECT page FROM \(Schema.listPage) WHERE list = ? AND request = ?", arguments: [list, request]
            )
            return JSONColumn.decode(type, from: page)
        }
    }

    /// Keeps `page` as `list`'s, the answer to `request`, in place of the one it kept. Encoded
    /// on the database's queue.
    public func saveListPage<Page: Encodable & Sendable>(_ page: Page, list: String, request: String) async throws {
        try await writer.write { db in
            try db.execute(
                sql: "INSERT OR REPLACE INTO \(Schema.listPage) (list, request, page) VALUES (?, ?, ?)",
                arguments: [list, request, try JSONColumn.encode(page)]
            )
        }
    }

    /// Deletes every list's stored page: the site's settings changed what a request answers.
    public func deleteListPages() async throws {
        try await writer.write { db in
            try db.execute(sql: "DELETE FROM \(Schema.listPage)")
        }
    }
}
