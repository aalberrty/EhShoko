import Dependencies
import EhDatabase
import EhModels
import EhNetworking
import Foundation

/// Disk-touching launch steps, orchestrated by `AppModel`.
public struct LaunchClient: Sendable {
    public var prepareCookies: @Sendable () async -> Void
    public var openDatabase: @Sendable () async throws -> AppDatabase
    public var dropDatabase: @Sendable () async throws -> Void
    public var installDatabase: @Sendable (AppDatabase) -> Void
    public var expirePages: @Sendable (AppDatabase) async throws -> Void
    public var removeRetiredModels: @Sendable () async -> Void

    public static let pageLifetime: TimeInterval = 7 * 24 * 60 * 60
}

extension LaunchClient: DependencyKey {
    public static let liveValue = LaunchClient(
        prepareCookies: { @Dependency(\.cookieStore) var cookies; await CookieHousekeeping.run(cookies) },
        openDatabase: { try await AppDatabase.open(at: LiveDatabase.defaultURL) },
        dropDatabase: { try await DatabaseFiles.delete(at: LiveDatabase.defaultURL) },
        installDatabase: { LiveDatabase.install($0) },
        expirePages: { try await $0.deleteExpiredPages(notOpenedWithin: pageLifetime) },
        removeRetiredModels: { await ModelStoreLayout.applicationSupport.removeRetiredArtifacts() }
    )
    public static let testValue = LaunchClient(
        prepareCookies: unimplemented("LaunchClient.prepareCookies"),
        openDatabase: unimplemented("LaunchClient.openDatabase"),
        dropDatabase: unimplemented("LaunchClient.dropDatabase"),
        installDatabase: unimplemented("LaunchClient.installDatabase"),
        expirePages: unimplemented("LaunchClient.expirePages"),
        removeRetiredModels: unimplemented("LaunchClient.removeRetiredModels")
    )
}

enum CookieHousekeeping {
    @concurrent
    static func run(_ cookies: CookieStore) async {
        cookies.removeYay()
        cookies.fulfillAnotherHostField()
        cookies.syncExCookies()
        cookies.ignoreOffensive()
        cookies.shareForumCookies()
    }
}

enum DatabaseFiles {
    @concurrent
    static func delete(at url: URL) async throws {
        for suffix in ["", "-wal", "-shm"] {
            do {
                try FileManager.default.removeItem(at: URL(fileURLWithPath: url.path + suffix))
            } catch CocoaError.fileNoSuchFile {
                continue
            }
        }
    }
}

public struct ClipboardChangeCountStore: Sendable {
    public var load: @Sendable () -> Int?
    public var save: @Sendable (Int) -> Void

    static let key = "clipboardChangeCount"

    public static func inMemory(_ initial: Int? = nil) -> ClipboardChangeCountStore {
        let value = LockIsolated(initial)
        return ClipboardChangeCountStore(load: { value.value }, save: { value.setValue($0) })
    }
}

extension ClipboardChangeCountStore: DependencyKey {
    public static let liveValue = ClipboardChangeCountStore(
        load: { UserDefaults.standard.object(forKey: key) as? Int },
        save: { UserDefaults.standard.set($0, forKey: key) }
    )
    public static var testValue: ClipboardChangeCountStore { .inMemory() }
}

extension TagTranslationRemote {
    public static func client(_ client: EhClient) -> TagTranslationRemote {
        TagTranslationRemote(
            latestReleaseDate: { language, storedDate in
                do {
                    return try await client.tagTranslationReleaseDate(language: language, after: storedDate)
                } catch AppError.noUpdates {
                    return storedDate
                }
            },
            downloadDatabase: { language in try await client.tagTranslations(language: language) }
        )
    }
}

extension TagTranslationRemote: DependencyKey {
    public static let liveValue = TagTranslationRemote(
        latestReleaseDate: { language, storedDate in
            @Dependency(\.ehClient) var client
            return try await TagTranslationRemote.client(client).latestReleaseDate(language, storedDate)
        },
        downloadDatabase: { language in
            @Dependency(\.ehClient) var client
            return try await TagTranslationRemote.client(client).downloadDatabase(language)
        }
    )
}

extension DependencyValues {
    public var launchClient: LaunchClient {
        get { self[LaunchClient.self] }
        set { self[LaunchClient.self] = newValue }
    }
    public var clipboardChangeCountStore: ClipboardChangeCountStore {
        get { self[ClipboardChangeCountStore.self] }
        set { self[ClipboardChangeCountStore.self] = newValue }
    }
}
