import EhModels
import Foundation
import GRDB
import Synchronization

/// The app's SQLite database. Every public method runs on GRDB's queues, never the caller's actor.
public final class AppDatabase: Sendable {
    let writer: any DatabaseWriter

    private init(writer: any DatabaseWriter) throws {
        self.writer = writer
        try Self.migrator.migrate(writer)
    }

    /// Opens (creating if needed) the on-disk database at `url` in WAL mode and migrates it.
    @concurrent
    public static func open(at url: URL) async throws -> AppDatabase {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        return try AppDatabase(writer: DatabasePool(path: url.path, configuration: makeConfiguration(onDisk: true)))
    }

    /// An empty, migrated in-memory database for tests and previews.
    @concurrent
    public static func inMemory() async throws -> AppDatabase { try makeInMemory() }

    /// Synchronous form of `inMemory()`, for test and preview defaults that cannot await.
    public static func makeInMemory() throws -> AppDatabase {
        try AppDatabase(writer: DatabaseQueue(configuration: makeConfiguration(onDisk: false)))
    }

    private static func makeConfiguration(onDisk: Bool) -> Configuration {
        var configuration = Configuration()
        configuration.label = "EhShoko.AppDatabase"
        configuration.qos = .userInitiated
        configuration.busyMode = .timeout(5)
        configuration.prepareDatabase { db in
            if onDisk {
                if !db.configuration.readonly {
                    try db.execute(sql: "PRAGMA synchronous = NORMAL")
                }
                try db.execute(sql: "PRAGMA mmap_size = 67108864")
            }
            // Keep per-connection page cache modest (4 MB writer, 2 MB reader) across pool connections.
            let cacheSize = db.configuration.readonly ? -2000 : -4000
            try db.execute(sql: """
                PRAGMA cache_size = \(cacheSize);
                PRAGMA temp_store = MEMORY;
                """)
        }
        return configuration
    }

    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        #if DEBUG
        migrator.eraseDatabaseOnSchemaChange = true
        #endif
        Schema.registerMigrations(in: &migrator)
        return migrator
    }

    /// Deletes every row of `tables` in one transaction, zeroing freed pages and truncating the WAL.
    func deleteLeavingNoTrace(_ tables: [String]) async throws {
        try await writer.write { db in
            try db.execute(sql: "PRAGMA secure_delete = ON")
            defer { try? db.execute(sql: "PRAGMA secure_delete = OFF") }
            for table in tables { try db.execute(sql: "DELETE FROM \(table)") }
        }
        // Barrier waits for concurrent ValueObservation readers so WAL truncation cannot be blocked.
        try await writer.barrierWriteWithoutTransaction { db in
            try db.execute(sql: "PRAGMA wal_checkpoint(TRUNCATE)")
        }
    }
}

/// Table names and schema migrations.
enum Schema {
    static let gallery = "gallery", galleryDetail = "galleryDetail", galleryState = "galleryState"
    static let galleryPage = "galleryPage", tagTranslation = "tagTranslation"
    static let searchHistory = "searchHistory", quickSearchWord = "quickSearchWord"
    static let pageTranslation = "pageTranslation", listPage = "listPage"

    static func registerMigrations(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("v1") { db in
            try db.execute(sql: """
                CREATE TABLE gallery (
                    gid TEXT PRIMARY KEY, token TEXT NOT NULL, title TEXT NOT NULL, rating DOUBLE NOT NULL,
                    category TEXT NOT NULL, uploader TEXT, pageCount INTEGER NOT NULL,
                    postedDate DATETIME NOT NULL, coverURL TEXT, galleryURL TEXT,
                    tags TEXT NOT NULL, lastOpenDate DATETIME NOT NULL
                );
                CREATE INDEX gallery_on_lastOpenDate ON gallery(lastOpenDate);
                CREATE TABLE galleryDetail (
                    gid TEXT PRIMARY KEY, title TEXT NOT NULL, jpnTitle TEXT, isFavorited BOOLEAN NOT NULL,
                    visibility TEXT NOT NULL, rating DOUBLE NOT NULL, userRating DOUBLE NOT NULL,
                    ratingCount INTEGER NOT NULL, category TEXT NOT NULL, language TEXT NOT NULL,
                    uploader TEXT NOT NULL, postedDate DATETIME NOT NULL, coverURL TEXT, archiveURL TEXT,
                    parentURL TEXT, favoritedCount INTEGER NOT NULL, pageCount INTEGER NOT NULL,
                    sizeCount DOUBLE NOT NULL, sizeType TEXT NOT NULL, torrentCount INTEGER NOT NULL
                );
                CREATE TABLE galleryState (
                    gid TEXT PRIMARY KEY, readingProgress INTEGER NOT NULL DEFAULT 0,
                    previewConfig TEXT, tags TEXT, comments TEXT
                );
                CREATE TABLE galleryPage (
                    gid TEXT NOT NULL, pageIndex INTEGER NOT NULL, pageURL TEXT, imageURL TEXT,
                    originalImageURL TEXT, previewURL TEXT, imageWidth INTEGER, imageHeight INTEGER,
                    PRIMARY KEY (gid, pageIndex)
                ) WITHOUT ROWID;
                CREATE TABLE tagTranslation (
                    key TEXT PRIMARY KEY, namespace TEXT NOT NULL, tag TEXT NOT NULL, value TEXT NOT NULL,
                    displayValue TEXT NOT NULL, valueImageURL TEXT, description TEXT, linksString TEXT
                );
                CREATE TABLE searchHistory (keyword TEXT PRIMARY KEY, lastUsedAt DATETIME NOT NULL);
                CREATE INDEX searchHistory_on_lastUsedAt ON searchHistory(lastUsedAt);
                CREATE TABLE quickSearchWord (
                    id TEXT PRIMARY KEY, name TEXT NOT NULL, content TEXT NOT NULL, position INTEGER NOT NULL
                );
                CREATE INDEX quickSearchWord_on_position ON quickSearchWord(position);
                """)
        }
        migrator.registerMigration("pageTranslation-1") { db in
            try db.execute(sql: """
                CREATE TABLE pageTranslation (
                    gid TEXT NOT NULL, pageIndex INTEGER NOT NULL, modelSet TEXT NOT NULL,
                    imageWidth INTEGER NOT NULL, imageHeight INTEGER NOT NULL,
                    regions TEXT NOT NULL, createdAt DATETIME NOT NULL
                );
                CREATE UNIQUE INDEX pageTranslation_on_gid_modelSet_pageIndex
                    ON pageTranslation(gid, modelSet, pageIndex);
                """)
        }
        migrator.registerMigration("listPage-1") { db in
            try db.execute(sql: """
                CREATE TABLE listPage (list TEXT PRIMARY KEY, request TEXT NOT NULL, page TEXT NOT NULL)
                """)
        }
        migrator.registerMigration("indexes-1") { db in
            try db.execute(sql: """
                CREATE INDEX IF NOT EXISTS pageTranslation_on_createdAt_gid
                    ON pageTranslation(createdAt, gid);
                CREATE INDEX IF NOT EXISTS galleryState_on_gid_readingProgress
                    ON galleryState(gid, readingProgress);
                """)
        }
    }
}

/// JSON column codec. Columns are read leniently so stale rows return `nil`.
/// Decoders are passed per query closure to avoid global lock contention across concurrent reads.
enum JSONColumn {
    private static let encoder = Mutex(JSONEncoder())
    private static let visibilityYesJSON = #"{"yes":{}}"#

    static func encode<Value: Encodable & Sendable>(_ value: Value) throws -> String {
        String(decoding: try encoder.withLock { try $0.encode(value) }, as: UTF8.self)
    }

    static func decode<Value: Decodable>(
        _ type: Value.Type, from text: String?, using decoder: JSONDecoder? = nil
    ) -> Value? {
        guard let text else { return nil }
        return try? (decoder ?? JSONDecoder()).decode(type, from: Data(text.utf8))
    }

    static func encodeArray<Element: Encodable & Sendable>(_ values: [Element]) throws -> String {
        values.isEmpty ? "[]" : try encode(values)
    }

    static func decodeArray<Element: Decodable>(
        _ type: [Element].Type, from text: String?, using decoder: JSONDecoder? = nil
    ) -> [Element]? {
        guard let text else { return nil }
        return text == "[]" ? [] : decode(type, from: text, using: decoder)
    }

    static func encodeVisibility(_ visibility: GalleryVisibility) throws -> String {
        if case .yes = visibility { return visibilityYesJSON }
        return try encode(visibility)
    }

    static func decodeVisibility(from text: String?, using decoder: JSONDecoder? = nil) -> GalleryVisibility {
        guard let text else { return .yes }
        return text == visibilityYesJSON ? .yes : (decode(GalleryVisibility.self, from: text, using: decoder) ?? .yes)
    }
}

extension Row {
    func url(at index: Int) -> URL? {
        let string: String? = self[index]
        return string.flatMap(URL.init(string:))
    }
}
