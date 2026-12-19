import Dispatch
import EhModels
import Foundation
import GRDB
import Synchronization

/// Minimal internal shim preserved for `ReadingListPerformanceTests`.
struct GalleryRecord {
    let gallery: Gallery
    let lastOpenDate: Date
    func insert(_ db: Database) throws { try AppDatabase.upsertGallery(gallery, lastOpenDate: lastOpenDate, in: db) }
    static func fetchCount(_ db: Database) throws -> Int {
        try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM gallery") ?? 0
    }
}

// Internal helpers that let tests inspect schema, row counts and transactions without GRDB.
extension AppDatabase {
    func schemaColumns() async throws -> [String: [String]] {
        try await writer.read { db in
            let tables = try String.fetchAll(db, sql: """
                SELECT name FROM sqlite_master
                WHERE type = 'table' AND name NOT LIKE 'sqlite_%' AND name NOT LIKE 'grdb_%'
                """)
            var result = [String: [String]]()
            for table in tables { result[table] = try db.columns(in: table).map(\.name) }
            return result
        }
    }

    func indexNames() async throws -> Set<String> {
        try await writer.read { db in
            try Set(String.fetchAll(db, sql: """
                SELECT name FROM sqlite_master WHERE type = 'index' AND name NOT LIKE 'sqlite_%'
                """))
        }
    }

    func rowCount(_ table: String) async throws -> Int {
        try await writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table)") ?? 0 }
    }

    func commitCount(
        isolation: isolated (any Actor)? = #isolation, during body: () async throws -> Void
    ) async throws -> Int {
        let counter = CommitCounter()
        try await writer.writeWithoutTransaction { db in
            db.add(transactionObserver: counter, extent: .observerLifetime)
        }
        try await body()
        try await writer.writeWithoutTransaction { _ in }
        return counter.commits
    }

    func whileWriterIsBusy(
        isolation: isolated (any Actor)? = #isolation, _ body: () async throws -> Void
    ) async throws {
        let gate = DispatchSemaphore(value: 0)
        let (entered, signal) = AsyncStream<Void>.makeStream()
        async let held: Void = writer.writeWithoutTransaction { _ in
            signal.yield()
            gate.wait()
        }
        for await _ in entered { break }
        let result: Result<Void, any Error>
        do { result = .success(try await body()) } catch { result = .failure(error) }
        gate.signal()
        try await held
        try result.get()
    }
}

private final class CommitCounter: TransactionObserver, Sendable {
    private let count = Mutex(0)
    var commits: Int { count.withLock { $0 } }
    func observes(eventsOfKind eventKind: DatabaseEventKind) -> Bool { false }
    func databaseDidChange(with event: DatabaseEvent) {}
    func databaseDidCommit(_ db: Database) { count.withLock { $0 += 1 } }
    func databaseDidRollback(_ db: Database) {}
}
