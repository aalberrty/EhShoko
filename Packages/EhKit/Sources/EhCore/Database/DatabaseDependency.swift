import Dependencies
import EhDatabase
import Foundation
import Synchronization

/// On-disk database installed during launch before feature screens read `\.database`.
public enum LiveDatabase {
    private static let installed = Mutex<AppDatabase?>(nil)

    public static var defaultURL: URL { URL.applicationSupportDirectory.appending(path: "Database/App.sqlite") }
    public static func install(_ database: AppDatabase) { installed.withLock { $0 = database } }
    static var current: AppDatabase? { installed.withLock { $0 } }
}

private enum DatabaseKey: DependencyKey {
    static var liveValue: AppDatabase {
        guard let database = LiveDatabase.current else {
            preconditionFailure("\\.database was read before launch installed it with LiveDatabase.install(_:).")
        }
        return database
    }

    static var testValue: AppDatabase {
        do { return try AppDatabase.makeInMemory() } catch {
            fatalError("Could not create an in-memory database: \(error)")
        }
    }
}

extension DependencyValues {
    public var database: AppDatabase {
        get { self[DatabaseKey.self] }
        set { self[DatabaseKey.self] = newValue }
    }
}
