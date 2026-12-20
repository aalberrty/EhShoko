import Dependencies
import EhModels
import Foundation
import Observation
import Synchronization

/// Thread-safe box around `UserDefaults` shared across isolation domains.
struct PreferenceStorage: @unchecked Sendable {
    let defaults: UserDefaults

    init(_ defaults: UserDefaults) { self.defaults = defaults }
    static func ephemeral() -> PreferenceStorage { PreferenceStorage(InMemoryDefaults()) }

    /// One-shot snapshot avoiding `dictionaryRepresentation()` (which bridges all of `NSGlobalDomain`).
    /// For `.standard`, merges the app's persistent domain with launch arguments; for named suites and
    /// test subclasses (e.g. `CountingDefaults`), returns `nil` so callers read only our own keys directly.
    func snapshot() -> [String: Any]? {
        if let memory = defaults as? InMemoryDefaults { return memory.snapshot() }
        guard defaults === UserDefaults.standard, let bundleID = Bundle.main.bundleIdentifier else { return nil }
        var merged = defaults.persistentDomain(forName: bundleID) ?? [:]
        let args = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        if !args.isEmpty { merged.merge(args) { _, arg in arg } }
        return merged
    }
}

private final class InMemoryDefaults: UserDefaults {
    private let lock = NSLock()
    private var values: [String: Any] = [:]

    override func object(forKey key: String) -> Any? { lock.withLock { values[key] } }
    override func set(_ value: Any?, forKey key: String) { lock.withLock { values[key] = value } }
    override func removeObject(forKey key: String) { lock.withLock { values[key] = nil } }
    override func dictionaryRepresentation() -> [String: Any] { snapshot() }
    func snapshot() -> [String: Any] { lock.withLock { values } }
}

/// Synchronous JSON preference codec (`<500B` payloads) so rapid logout/reopen never races a background queue.
final class JSONPreferenceWriter: Sendable {
    private let storage: PreferenceStorage

    init(storage: PreferenceStorage) { self.storage = storage }

    func write<Value: Encodable>(_ value: Value, forKey key: String) {
        do {
            let data = try JSONEncoder().encode(value)
            storage.defaults.set(data, forKey: key)
        } catch {
            assertionFailure("Failed to encode preference \(key): \(error)")
        }
    }

    func waitUntilIdle() {}

    static func read<Value: Decodable>(
        _ type: Value.Type, forKey key: String, from storage: PreferenceStorage
    ) -> Value? {
        guard let data = storage.defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}

/// Signed-in user's profile with per-field observation, persisted as JSON under `"user"`.
@MainActor @Observable
public final class UserStore {
    @ObservationIgnored private let writer: JSONPreferenceWriter

    public private(set) var displayName: String?
    public private(set) var avatarURL: URL?
    public private(set) var pictureFile: String?
    public private(set) var apikey: String?
    public private(set) var credits: String?
    public private(set) var galleryPoints: String?
    public private(set) var greeting: Greeting?
    public private(set) var favoriteCategories: [Int: String]?
    public private(set) var favoriteFolderCounts: [Int: Int] = [:]

    nonisolated static let key = "user"

    public nonisolated convenience init(defaults: UserDefaults) { self.init(storage: PreferenceStorage(defaults)) }

    nonisolated init(storage: PreferenceStorage) {
        writer = JSONPreferenceWriter(storage: storage)
        let user = JSONPreferenceWriter.read(User.self, forKey: Self.key, from: storage) ?? User()
        _displayName = user.displayName; _avatarURL = user.avatarURL
        _pictureFile = user.pictureFile; _apikey = user.apikey
        _credits = user.credits; _galleryPoints = user.galleryPoints
        _greeting = user.greeting; _favoriteCategories = user.favoriteCategories
    }

    public var user: User {
        User(
            displayName: displayName, avatarURL: avatarURL, pictureFile: pictureFile, apikey: apikey,
            credits: credits, galleryPoints: galleryPoints,
            greeting: greeting, favoriteCategories: favoriteCategories
        )
    }

    public var favoriteTotalCount: Int? {
        favoriteFolderCounts.isEmpty ? nil : favoriteFolderCounts.values.reduce(0, +)
    }

    public func customFavoriteCategoryName(index: Int) -> String? {
        guard let name = favoriteCategories?[index], name != "Favorites \(index)" else { return nil }
        return name
    }

    public func updateGreeting(_ greeting: Greeting) {
        guard let newDate = greeting.updateTime else { return }
        update { user in
            if let storedDate = user.greeting?.updateTime, storedDate >= newDate { return }
            user.greeting = greeting
        }
    }

    public func updateGalleryFunds(galleryPoints: String, credits: String) {
        update { $0.galleryPoints = galleryPoints; $0.credits = credits }
    }
    public func updateFavoriteCategories(_ categories: [Int: String]) { update { $0.favoriteCategories = categories } }

    public func updateFavoriteFolders(_ folders: [FavoriteFolder]) {
        guard !folders.isEmpty else { return }
        let counts = Dictionary(folders.map { ($0.index, $0.count) }, uniquingKeysWith: { _, last in last })
        if counts != _favoriteFolderCounts { favoriteFolderCounts = counts }
        update { user in
            var names = user.favoriteCategories ?? [:]
            for folder in folders { names[folder.index] = folder.name }
            user.favoriteCategories = names
        }
    }

    public func updateForumProfile(_ profile: ForumProfile, pictureFile: String?) {
        update { $0.displayName = profile.displayName; $0.avatarURL = profile.avatarURL; $0.pictureFile = pictureFile }
    }

    public func updateAPIKey(_ apikey: String) { update { $0.apikey = apikey } }
    public func apply(_ user: User) { update { $0 = user } }

    public func clear() {
        if !_favoriteFolderCounts.isEmpty { favoriteFolderCounts = [:] }
        update { $0 = User() }
    }

    func waitForPendingWrites() { writer.waitUntilIdle() }

    private func update(_ change: (inout User) -> Void) {
        let old = User(
            displayName: _displayName, avatarURL: _avatarURL, pictureFile: _pictureFile, apikey: _apikey,
            credits: _credits, galleryPoints: _galleryPoints,
            greeting: _greeting, favoriteCategories: _favoriteCategories
        )
        var new = old
        change(&new)
        guard new != old else { return }
        if new.displayName != old.displayName { displayName = new.displayName }
        if new.avatarURL != old.avatarURL { avatarURL = new.avatarURL }
        if new.pictureFile != old.pictureFile { pictureFile = new.pictureFile }
        if new.apikey != old.apikey { apikey = new.apikey }
        if new.credits != old.credits { credits = new.credits }
        if new.galleryPoints != old.galleryPoints { galleryPoints = new.galleryPoints }
        if new.greeting != old.greeting { greeting = new.greeting }
        if new.favoriteCategories != old.favoriteCategories { favoriteCategories = new.favoriteCategories }
        writer.write(new, forKey: Self.key)
    }
}

/// Gallery filters per `FilterRange`, persisted as JSON under `"filters.<range>"`.
@MainActor @Observable
public final class FilterStore {
    @ObservationIgnored private let writer: JSONPreferenceWriter
    @ObservationIgnored private var storedSearchFilter: Filter
    @ObservationIgnored private var storedGlobalFilter: Filter
    @ObservationIgnored private var storedWatchedFilter: Filter

    public var searchFilter: Filter {
        get { access(keyPath: \.searchFilter); return storedSearchFilter }
        set { setFilter(newValue, for: .search, keyPath: \.searchFilter, storage: \.storedSearchFilter) }
    }
    public var globalFilter: Filter {
        get { access(keyPath: \.globalFilter); return storedGlobalFilter }
        set { setFilter(newValue, for: .global, keyPath: \.globalFilter, storage: \.storedGlobalFilter) }
    }
    public var watchedFilter: Filter {
        get { access(keyPath: \.watchedFilter); return storedWatchedFilter }
        set { setFilter(newValue, for: .watched, keyPath: \.watchedFilter, storage: \.storedWatchedFilter) }
    }

    public nonisolated convenience init(defaults: UserDefaults) { self.init(storage: PreferenceStorage(defaults)) }

    nonisolated init(storage: PreferenceStorage) {
        writer = JSONPreferenceWriter(storage: storage)
        storedSearchFilter = Self.load(.search, from: storage)
        storedGlobalFilter = Self.load(.global, from: storage)
        storedWatchedFilter = Self.load(.watched, from: storage)
    }

    public subscript(range: FilterRange) -> Filter {
        get {
            switch range {
            case .search: searchFilter
            case .global: globalFilter
            case .watched: watchedFilter
            }
        }
        set {
            switch range {
            case .search: searchFilter = newValue
            case .global: globalFilter = newValue
            case .watched: watchedFilter = newValue
            }
        }
    }

    public func reset(_ range: FilterRange) { self[range] = Filter() }
    func waitForPendingWrites() { writer.waitUntilIdle() }

    nonisolated static func key(for range: FilterRange) -> String {
        switch range {
        case .search: "filters.search"
        case .global: "filters.global"
        case .watched: "filters.watched"
        }
    }

    private nonisolated static func load(_ range: FilterRange, from storage: PreferenceStorage) -> Filter {
        var filter = JSONPreferenceWriter.read(Filter.self, forKey: key(for: range), from: storage) ?? Filter()
        filter.fixInvalidData()
        return filter
    }

    /// Sanitizes before storing so invalid edits never double-notify observers or double-write JSON.
    private func setFilter(
        _ newValue: Filter, for range: FilterRange,
        keyPath: KeyPath<FilterStore, Filter>, storage: ReferenceWritableKeyPath<FilterStore, Filter>
    ) {
        var fixed = newValue
        fixed.fixInvalidData()
        guard fixed != self[keyPath: storage] else { return }
        withMutation(keyPath: keyPath) { self[keyPath: storage] = fixed }
        writer.write(fixed, forKey: Self.key(for: range))
    }
}

enum SettingsStoreKey: DependencyKey {
    static let liveValue = SettingsStore(defaults: .standard)
    static var testValue: SettingsStore { SettingsStore(storage: .ephemeral()) }
}
enum FilterStoreKey: DependencyKey {
    static let liveValue = FilterStore(defaults: .standard)
    static var testValue: FilterStore { FilterStore(storage: .ephemeral()) }
}
enum UserStoreKey: DependencyKey {
    static let liveValue = UserStore(defaults: .standard)
    static var testValue: UserStore { UserStore(storage: .ephemeral()) }
}

extension DependencyValues {
    public var settings: SettingsStore {
        get { self[SettingsStoreKey.self] }
        set { self[SettingsStoreKey.self] = newValue }
    }
    public var filterStore: FilterStore {
        get { self[FilterStoreKey.self] }
        set { self[FilterStoreKey.self] = newValue }
    }
    public var userStore: UserStore {
        get { self[UserStoreKey.self] }
        set { self[UserStoreKey.self] = newValue }
    }
}
