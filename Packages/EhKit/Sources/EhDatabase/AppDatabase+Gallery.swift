import EhModels
import Foundation
import GRDB

/// What is known about one page of a gallery; optional fields merge as URLs arrive.
public struct GalleryPage: Sendable, Hashable {
    public var gid: String
    public var index: Int
    public var pageURL, imageURL, originalImageURL, previewURL: URL?
    public var imageWidth, imageHeight: Int?

    public init(
        gid: String, index: Int, pageURL: URL? = nil, imageURL: URL? = nil,
        originalImageURL: URL? = nil, previewURL: URL? = nil, imageWidth: Int? = nil, imageHeight: Int? = nil
    ) {
        self.gid = gid
        self.index = index
        self.pageURL = pageURL
        self.imageURL = imageURL
        self.originalImageURL = originalImageURL
        self.previewURL = previewURL
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
    }

    init(row: Row) {
        self.init(
            gid: row[0], index: row[1], pageURL: row.url(at: 2), imageURL: row.url(at: 3),
            originalImageURL: row.url(at: 4), previewURL: row.url(at: 5), imageWidth: row[6], imageHeight: row[7]
        )
    }

    public static func pages(gid: String, listedOn previewPage: PreviewPage) -> [GalleryPage] {
        previewPage.indices.sorted().map {
            GalleryPage(gid: gid, index: $0, pageURL: previewPage.pageURLs[$0], previewURL: previewPage.previewURLs[$0])
        }
    }
}

public struct ReadingState: Sendable, Equatable {
    public var readingProgress: Int
    public var previewConfig: PreviewConfig?
}

public struct HistoryPage: Sendable, Equatable {
    public let galleries: [Gallery]
    public let hasMore, isHistoryEmpty: Bool
}

public struct ReadingListItem: Sendable, Equatable, Identifiable {
    public let gallery: Gallery
    public let page, pageCount: Int
    public var id: String { gallery.gid }
}

// MARK: - History

extension AppDatabase {
    public func recordOpened(_ gallery: Gallery, at date: Date = .now) async throws {
        try await writer.write { db in try Self.upsertGallery(gallery, lastOpenDate: date, in: db) }
    }
    public func gallery(gid: String) async throws -> Gallery? {
        try await writer.read { db in
            try Row.fetchOne(db, sql: "SELECT * FROM gallery WHERE gid = ?", arguments: [gid])
                .map { Self.gallery(from: $0) }
        }
    }
    public func observeHistory(limit: Int? = nil) -> some AsyncSequence<[Gallery], any Error> & Sendable {
        ValueObservation.tracking { db in
            let sql = "SELECT * FROM gallery ORDER BY lastOpenDate DESC" + (limit != nil ? " LIMIT ?" : "")
            let arguments = limit.map { StatementArguments([$0]) } ?? StatementArguments()
            let decoder = JSONDecoder()
            var galleries = [Gallery]()
            let cursor = try Row.fetchCursor(db, sql: sql, arguments: arguments)
            while let row = try cursor.next() { galleries.append(Self.gallery(from: row, decoder: decoder)) }
            return galleries
        }.values(in: writer, scheduling: .task)
    }

    public func observeHistory(
        limit: Int, titleFilter: String
    ) -> some AsyncSequence<HistoryPage, any Error> & Sendable {
        let keyword = titleFilter.lowercased()
        let likePattern = (!keyword.isEmpty && keyword.allSatisfy(\.isASCII))
            ? "%\(Self.escapeLikePattern(keyword))%" : nil
        let fetchLimit = limit < Int.max ? limit + 1 : Int.max
        return ValueObservation.tracking { db in
            let cursor: RowCursor
            if keyword.isEmpty {
                let sql = "SELECT * FROM gallery ORDER BY lastOpenDate DESC LIMIT ?"
                cursor = try Row.fetchCursor(db, sql: sql, arguments: [fetchLimit])
            } else if let likePattern {
                let sql = "SELECT * FROM gallery WHERE title LIKE ? ESCAPE '\\' ORDER BY lastOpenDate DESC LIMIT ?"
                cursor = try Row.fetchCursor(db, sql: sql, arguments: [likePattern, fetchLimit])
            } else {
                let request: SQLRequest<Row> = """
                    SELECT * FROM gallery WHERE instr(\(Column("title").lowercased), \(keyword)) > 0
                    ORDER BY lastOpenDate DESC LIMIT \(fetchLimit)
                    """
                cursor = try request.fetchCursor(db)
            }
            let decoder = JSONDecoder()
            var galleries = [Gallery]()
            var hasMore = false
            while let row = try cursor.next() {
                if galleries.count < limit {
                    galleries.append(Self.gallery(from: row, decoder: decoder))
                } else {
                    hasMore = true
                    break
                }
            }
            let isEmpty = (!galleries.isEmpty || hasMore) ? false : (
                keyword.isEmpty ? true : try Int.fetchOne(db, sql: "SELECT 1 FROM gallery LIMIT 1") == nil
            )
            return HistoryPage(galleries: galleries, hasMore: hasMore, isHistoryEmpty: isEmpty)
        }.values(in: writer, scheduling: .task)
    }

    public func observeHistoryCount() -> some AsyncSequence<Int, any Error> & Sendable {
        ValueObservation.tracking { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM gallery") ?? 0 }
            .removeDuplicates().values(in: writer, scheduling: .task)
    }
    public func clearHistory() async throws {
        try await deleteLeavingNoTrace([
            Schema.gallery, Schema.galleryDetail, Schema.galleryState,
            Schema.galleryPage, Schema.pageTranslation, Schema.listPage
        ])
    }

    static func upsertGallery(_ gallery: Gallery, lastOpenDate: Date, in db: Database) throws {
        let statement = try db.cachedStatement(sql: "INSERT OR REPLACE INTO gallery VALUES (?,?,?,?,?,?,?,?,?,?,?,?)")
        try statement.execute(arguments: [
            gallery.gid, gallery.token, gallery.title, Double(gallery.rating), gallery.category.rawValue,
            gallery.uploader, gallery.pageCount, gallery.postedDate, gallery.coverURL?.absoluteString,
            gallery.galleryURL?.absoluteString, try JSONColumn.encodeArray(gallery.tags), lastOpenDate
        ])
    }

    static func gallery(from row: Row, decoder: JSONDecoder? = nil) -> Gallery {
        let rating: Double = row[3], rawCategory: String = row[4]
        return Gallery(
            gid: row[0], token: row[1], title: row[2], rating: Float(rating),
            tags: JSONColumn.decodeArray([GalleryTag].self, from: row[10], using: decoder) ?? [],
            category: Category(rawValue: rawCategory) ?? .private, uploader: row[5], pageCount: row[6],
            postedDate: row[7], coverURL: row.url(at: 8), galleryURL: row.url(at: 9), lastOpenDate: row[11]
        )
    }
}

// MARK: - Detail & State

extension AppDatabase {
    public func saveDetail(_ detail: GalleryDetail, state: GalleryState) async throws {
        try await writer.write { db in
            try Self.upsertDetail(detail, in: db)
            let sql = """
                INSERT INTO galleryState (gid, tags, comments, previewConfig) VALUES (?, ?, ?, ?)
                ON CONFLICT (gid) DO UPDATE SET tags = excluded.tags, comments = excluded.comments,
                    previewConfig = coalesce(excluded.previewConfig, previewConfig)
                """
            try db.execute(sql: sql, arguments: [
                detail.gid, try JSONColumn.encodeArray(state.tags), try JSONColumn.encodeArray(state.comments),
                try state.previewConfig.map { try JSONColumn.encode($0) }
            ])
            let indices = Set(state.previewURLs.keys).union(state.thumbnailURLs.keys)
                .union(state.imageURLs.keys).union(state.originalImageURLs.keys)
            try Self.upsert(indices.sorted().map {
                GalleryPage(
                    gid: detail.gid, index: $0, pageURL: state.thumbnailURLs[$0], imageURL: state.imageURLs[$0],
                    originalImageURL: state.originalImageURLs[$0], previewURL: state.previewURLs[$0]
                )
            }, in: db)
        }
    }

    public func detail(gid: String) async throws -> GalleryDetail? {
        try await writer.read { db in
            try Row.fetchOne(db, sql: "SELECT * FROM galleryDetail WHERE gid = ?", arguments: [gid])
                .map(Self.galleryDetail(from:))
        }
    }
    public func state(gid: String) async throws -> GalleryState? {
        try await writer.read { db in
            let sql = "SELECT readingProgress, previewConfig, tags, comments FROM galleryState WHERE gid = ?"
            guard let row = try Row.fetchOne(db, sql: sql, arguments: [gid]) else { return nil }
            let decoder = JSONDecoder()
            return GalleryState(
                gid: gid, tags: JSONColumn.decodeArray([GalleryTag].self, from: row[2], using: decoder) ?? [],
                readingProgress: row[0],
                previewConfig: JSONColumn.decode(PreviewConfig.self, from: row[1], using: decoder),
                comments: JSONColumn.decodeArray([GalleryComment].self, from: row[3], using: decoder) ?? []
            )
        }
    }
    public func readingState(gid: String) async throws -> ReadingState? {
        try await writer.read { db in
            let sql = "SELECT readingProgress, previewConfig FROM galleryState WHERE gid = ?"
            guard let row = try Row.fetchOne(db, sql: sql, arguments: [gid]) else { return nil }
            return ReadingState(
                readingProgress: row[0], previewConfig: JSONColumn.decode(PreviewConfig.self, from: row[1])
            )
        }
    }
    public func updateReadingProgress(gid: String, progress: Int) async throws {
        let sql = """
            INSERT INTO galleryState (gid, readingProgress) VALUES (?, ?)
            ON CONFLICT (gid) DO UPDATE SET readingProgress = excluded.readingProgress
            """
        try await writer.write { db in try db.execute(sql: sql, arguments: [gid, progress]) }
    }

    private static func upsertDetail(_ detail: GalleryDetail, in db: Database) throws {
        let statement = try db.cachedStatement(
            sql: "INSERT OR REPLACE INTO galleryDetail VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)"
        )
        try statement.execute(arguments: [
            detail.gid, detail.title, detail.jpnTitle, detail.isFavorited,
            try JSONColumn.encodeVisibility(detail.visibility), Double(detail.rating), Double(detail.userRating),
            detail.ratingCount, detail.category.rawValue, detail.language.rawValue, detail.uploader, detail.postedDate,
            detail.coverURL?.absoluteString, detail.archiveURL?.absoluteString, detail.parentURL?.absoluteString,
            detail.favoritedCount, detail.pageCount, Double(detail.sizeCount), detail.sizeType, detail.torrentCount
        ])
    }

    private static func galleryDetail(from row: Row) -> GalleryDetail {
        let rating: Double = row[5], userRating: Double = row[6], sizeCount: Double = row[17]
        let rawCategory: String = row[8], rawLanguage: String = row[9]
        return GalleryDetail(
            gid: row[0], title: row[1], jpnTitle: row[2], isFavorited: row[3],
            visibility: JSONColumn.decodeVisibility(from: row[4]), rating: Float(rating),
            userRating: Float(userRating), ratingCount: row[7], category: Category(rawValue: rawCategory) ?? .private,
            language: Language(rawValue: rawLanguage) ?? .invalid, uploader: row[10], postedDate: row[11],
            coverURL: row.url(at: 12), archiveURL: row.url(at: 13), parentURL: row.url(at: 14),
            favoritedCount: row[15], pageCount: row[16], sizeCount: Float(sizeCount),
            sizeType: row[18], torrentCount: row[19]
        )
    }
}

// MARK: - Pages, Reading List & List Pages

extension AppDatabase {
    public func upsertPages(_ pages: [GalleryPage]) async throws {
        guard !pages.isEmpty else { return }
        try await writer.write { db in try Self.upsert(pages, in: db) }
    }
    static func upsert(_ pages: [GalleryPage], in db: Database) throws {
        guard !pages.isEmpty else { return }
        let statement = try db.cachedStatement(sql: """
            INSERT INTO galleryPage VALUES (?,?,?,?,?,?,?,?)
            ON CONFLICT (gid, pageIndex) DO UPDATE SET
                pageURL = coalesce(excluded.pageURL, pageURL), imageURL = coalesce(excluded.imageURL, imageURL),
                originalImageURL = coalesce(excluded.originalImageURL, originalImageURL),
                previewURL = coalesce(excluded.previewURL, previewURL),
                imageWidth = coalesce(excluded.imageWidth, imageWidth),
                imageHeight = coalesce(excluded.imageHeight, imageHeight)
            """)
        var args = Array(repeating: DatabaseValue.null, count: 8)
        for page in pages {
            args[0] = page.gid.databaseValue
            args[1] = page.index.databaseValue
            args[2] = page.pageURL?.absoluteString.databaseValue ?? .null
            args[3] = page.imageURL?.absoluteString.databaseValue ?? .null
            args[4] = page.originalImageURL?.absoluteString.databaseValue ?? .null
            args[5] = page.previewURL?.absoluteString.databaseValue ?? .null
            args[6] = page.imageWidth?.databaseValue ?? .null
            args[7] = page.imageHeight?.databaseValue ?? .null
            try statement.execute(arguments: StatementArguments(args))
        }
    }
    public func pages(gid: String) async throws -> [GalleryPage] {
        try await writer.read { db in
            let sql = "SELECT * FROM galleryPage WHERE gid = ? ORDER BY pageIndex"
            var results = [GalleryPage]()
            let cursor = try Row.fetchCursor(db, sql: sql, arguments: [gid])
            while let row = try cursor.next() { results.append(GalleryPage(row: row)) }
            return results
        }
    }
    public func previewURLs(gid: String) async throws -> [Int: URL] {
        try await writer.read { db in
            var urls = [Int: URL]()
            let sql = "SELECT pageIndex, previewURL FROM galleryPage WHERE gid = ? AND previewURL IS NOT NULL"
            let cursor = try Row.fetchCursor(db, sql: sql, arguments: [gid])
            while let row = try cursor.next() {
                let pageIndex: Int = row[0]
                if let url = row.url(at: 1) { urls[pageIndex] = url }
            }
            return urls
        }
    }

    public func deletePages(gid: String) async throws {
        try await writer.write { db in try db.execute(sql: "DELETE FROM galleryPage WHERE gid = ?", arguments: [gid]) }
    }
    public func deleteAllPages() async throws {
        try await writer.write { db in try db.execute(sql: "DELETE FROM galleryPage; DELETE FROM listPage") }
    }
    public func deleteExpiredPages(notOpenedWithin interval: TimeInterval, now: Date = .now) async throws {
        let cutoff = now.addingTimeInterval(-interval)
        let sql = "DELETE FROM galleryPage WHERE gid NOT IN (SELECT gid FROM gallery WHERE lastOpenDate >= ?)"
        try await writer.write { db in try db.execute(sql: sql, arguments: [cutoff]) }
    }

    public func observeReadingList(limit: Int) -> some AsyncSequence<[ReadingListItem], any Error> & Sendable {
        ValueObservation.tracking { db in try Self.readingList(limit: limit, in: db) }
            .removeDuplicates().values(in: writer, scheduling: .task)
    }
    static func readingList(limit: Int, in db: Database) throws -> [ReadingListItem] {
        let decoder = JSONDecoder()
        var items = [ReadingListItem]()
        let cursor = try Row.fetchCursor(db, sql: readingListSQL, arguments: [limit])
        while let row = try cursor.next() {
            items.append(ReadingListItem(
                gallery: gallery(from: row, decoder: decoder), page: row[12], pageCount: row[13]
            ))
        }
        return items
    }
    static let readingListSQL = """
        SELECT g.*, s.readingProgress AS progress, coalesce(nullif(d.pageCount, 0), g.pageCount) AS totalPages
        FROM gallery g JOIN galleryState s ON s.gid = g.gid LEFT JOIN galleryDetail d ON d.gid = g.gid
        WHERE s.readingProgress > 0 AND s.readingProgress < coalesce(nullif(d.pageCount, 0), g.pageCount)
        ORDER BY g.lastOpenDate DESC LIMIT ?
        """

    static let readingProgressChunk = 500
    public func readingProgress(gids: [String]) async throws -> [String: Int] {
        guard !gids.isEmpty else { return [:] }
        return try await writer.read { db in try Self.readingProgress(gids: gids, in: db) }
    }
    static func readingProgress(gids: [String], in db: Database) throws -> [String: Int] {
        var progress = [String: Int]()
        for start in stride(from: 0, to: gids.count, by: readingProgressChunk) {
            let chunk = Array(gids[start..<min(start + readingProgressChunk, gids.count)])
            let rows = try Row.fetchCursor(
                db, sql: readingProgressSQL(count: chunk.count), arguments: StatementArguments(chunk)
            )
            while let row = try rows.next() {
                let gid: String = row[0], value: Int = row[1]
                progress[gid] = value
            }
        }
        return progress
    }
    static func readingProgressSQL(count: Int) -> String {
        let placeholders = databaseQuestionMarks(count: count)
        return "SELECT gid, readingProgress FROM galleryState WHERE gid IN (\(placeholders)) AND readingProgress > 0"
    }
    public func observeReadingProgress(gid: String) -> some AsyncSequence<Int, any Error> & Sendable {
        ValueObservation.tracking { db in
            try Int.fetchOne(db, sql: "SELECT readingProgress FROM galleryState WHERE gid = ?", arguments: [gid]) ?? 0
        }.removeDuplicates().values(in: writer, scheduling: .task)
    }

    public func listPage<Page: Decodable & Sendable>(
        _ type: Page.Type, list: String, request: String
    ) async throws -> Page? {
        try await writer.read { db in
            let sql = "SELECT page FROM listPage WHERE list = ? AND request = ?"
            return JSONColumn.decode(type, from: try String.fetchOne(db, sql: sql, arguments: [list, request]))
        }
    }
    public func saveListPage<Page: Encodable & Sendable>(_ page: Page, list: String, request: String) async throws {
        try await writer.write { db in
            let sql = "INSERT OR REPLACE INTO listPage (list, request, page) VALUES (?, ?, ?)"
            try db.execute(sql: sql, arguments: [list, request, try JSONColumn.encode(page)])
        }
    }
    public func deleteListPages() async throws {
        try await writer.write { db in try db.execute(sql: "DELETE FROM listPage") }
    }
}
