import Dependencies
import EhDatabase
import EhModels
import EhParser
import Foundation
import Observation
import Synchronization

/// Lazily resolves `AppDatabase` once, sharing concurrent awaits and retrying after failures.
public final class AppDatabaseProvider: Sendable {
    private let open: @Sendable () async throws -> AppDatabase
    private let opening = Mutex<Task<AppDatabase, any Error>?>(nil)

    public init(open: @escaping @Sendable () async throws -> AppDatabase) { self.open = open }
    public convenience init(_ database: AppDatabase) { self.init(open: { database }) }

    public var value: AppDatabase {
        get async throws {
            let task = opening.withLock { existing in
                if let existing { return existing }
                let open = self.open
                let created = Task { try await open() }
                existing = created
                return created
            }
            do { return try await task.value } catch {
                opening.withLock { if $0 == task { $0 = nil } }
                throw error
            }
        }
    }
}

public struct TagTranslationMetadata: Sendable, Equatable {
    public var language: TranslatableLanguage?
    public var updatedDate: Date
    public var hasCustomTranslations: Bool

    public init(
        language: TranslatableLanguage? = nil, updatedDate: Date = .distantPast, hasCustomTranslations: Bool = false
    ) {
        self.language = language
        self.updatedDate = updatedDate
        self.hasCustomTranslations = hasCustomTranslations
    }

    private enum Key {
        static let language = "tagTranslation.language"
        static let updatedDate = "tagTranslation.updatedDate"
        static let hasCustomTranslations = "tagTranslation.hasCustomTranslations"
    }

    init(defaults: UserDefaults) {
        self.init(
            language: defaults.string(forKey: Key.language).flatMap { code in
                TranslatableLanguage.allCases.first { $0.languageCode == code }
            },
            updatedDate: (defaults.object(forKey: Key.updatedDate) as? Date) ?? .distantPast,
            hasCustomTranslations: defaults.bool(forKey: Key.hasCustomTranslations)
        )
    }

    func save(to defaults: UserDefaults) {
        defaults.set(language?.languageCode, forKey: Key.language)
        defaults.set(updatedDate, forKey: Key.updatedDate)
        defaults.set(hasCustomTranslations, forKey: Key.hasCustomTranslations)
    }
}

public enum TagTranslationLoadingState: Sendable, Equatable {
    case idle, loading, failed(TagTranslationError)
}

public enum TagTranslationError: Error, Sendable, Equatable {
    case noUpdates, parseFailed, networkingFailed, databaseFailed
}

public struct TagTranslationRemote: Sendable {
    public var latestReleaseDate: @Sendable (_ language: TranslatableLanguage, _ storedDate: Date) async throws -> Date
    public var downloadDatabase: @Sendable (_ language: TranslatableLanguage) async throws -> [String: TagTranslation]
}

extension TagTranslationRemote: TestDependencyKey {
    public static let testValue = TagTranslationRemote(
        latestReleaseDate: unimplemented("TagTranslationRemote.latestReleaseDate"),
        downloadDatabase: unimplemented("TagTranslationRemote.downloadDatabase")
    )
}

/// Owns the tag translation lookup table, downloads, custom imports, detail extraction and lazy suggestion index.
@MainActor @Observable
public final class TagTranslationService {
    public internal(set) var translations: [String: TagTranslationDisplay] = [:]
    public internal(set) var loadingState: TagTranslationLoadingState = .idle
    public internal(set) var isLoaded = false
    /// Monotonically bumped on every `translations` mutation so caches invalidate even on same-count swaps.
    public private(set) var revision = 0

    public internal(set) var metadata: TagTranslationMetadata {
        get { access(keyPath: \.metadata); return storedMetadata }
        set { withMutation(keyPath: \.metadata) { storedMetadata = newValue } }
    }

    @ObservationIgnored let databaseProvider: AppDatabaseProvider
    @ObservationIgnored let remote: TagTranslationRemote
    @ObservationIgnored private var storedMetadata: TagTranslationMetadata
    @ObservationIgnored let defaults: SendableUserDefaults
    @ObservationIgnored let preferredLanguages: @Sendable () -> [String]
    @ObservationIgnored @Dependency(\.appLogger) var logger
    @ObservationIgnored var updateTask: Task<Void, Never>?
    @ObservationIgnored var mutationTail: Task<Void, Never>?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var cachedSuggestionIndex: TagSuggestionIndex?
    @ObservationIgnored private var suggestionIndexTask: Task<TagSuggestionIndex, any Error>?

    nonisolated static let logCategory = "TagTranslation"

    public nonisolated init(
        database: AppDatabaseProvider, remote: TagTranslationRemote, defaults: UserDefaults,
        preferredLanguages: @escaping @Sendable () -> [String] = { Locale.preferredLanguages }
    ) {
        databaseProvider = database
        self.remote = remote
        self.defaults = SendableUserDefaults(defaults)
        self.preferredLanguages = preferredLanguages
        storedMetadata = TagTranslationMetadata(defaults: defaults)
    }

    public var hasCustomTranslations: Bool { metadata.hasCustomTranslations }
    public var isEmpty: Bool { translations.isEmpty }
    public nonisolated static func key(namespace: TagNamespace, tag: String) -> String { namespace.rawValue + tag }

    public func display(forKey key: String) -> TagTranslationDisplay? {
        guard let display = translations[key], !display.displayValue.isEmpty || display.valueImageURL != nil
        else { return nil }
        return display
    }

    public func details(forKeys keys: [String]) async -> [String: TagDetail] {
        guard let stored = try? await database().tagTranslations(keys: keys) else { return [:] }
        return await Self.makeDetails(stored)
    }

    public func load() async {
        if isLoaded { return }
        if let loadTask { return await loadTask.value }
        let task = Task { await reloadTranslations() }
        loadTask = task
        await task.value
        if loadTask == task { loadTask = nil }
    }

    func reloadTranslations() async {
        do {
            applyTranslations(try await database().tagTranslationLookup())
            isLoaded = true
        } catch {
            logger.error("Failed to load tag translations: \(error)", category: Self.logCategory)
        }
    }

    public func suggestions(for text: String) async -> [TagSuggestion] {
        await suggestions(for: text, limit: TagSuggestionEngine.candidateLimit).items
    }

    public func suggestions(for text: String, limit: Int) async -> (items: [TagSuggestion], totalMatches: Int) {
        guard !translations.isEmpty, let index = try? await suggestionIndex() else { return ([], 0) }
        return await Self.computeSuggestions(for: text, limit: limit, in: index)
    }

    private func suggestionIndex() async throws -> TagSuggestionIndex {
        if let cached = cachedSuggestionIndex { return cached }
        let task = suggestionIndexTask ?? {
            let provider = databaseProvider
            let created = Task.detached(priority: .userInitiated) {
                let rows = try await provider.value.allTagSuggestionRows()
                try Task.checkCancellation()
                return try TagSuggestionIndex.build(from: rows)
            }
            suggestionIndexTask = created
            return created
        }()
        do {
            let built = try await task.value
            if suggestionIndexTask == task { cachedSuggestionIndex = built; suggestionIndexTask = nil }
            return built
        } catch {
            if suggestionIndexTask == task { suggestionIndexTask = nil }
            throw error
        }
    }

    private func applyTranslations(_ table: [String: TagTranslationDisplay]) {
        translations = table
        revision += 1
        invalidateSuggestionIndex()
    }

    private func invalidateSuggestionIndex() {
        cachedSuggestionIndex = nil; suggestionIndexTask?.cancel(); suggestionIndexTask = nil
    }

    public func fetchUpdates() async {
        if let updateTask { return await updateTask.value }
        guard !metadata.hasCustomTranslations,
              let language = preferredLanguages().first.flatMap(TranslatableLanguage.matching(preferredLanguage:))
        else { return }
        let task = Task { await serialized { await performUpdate(language: language) } }
        updateTask = task
        await task.value
        if updateTask == task { updateTask = nil }
    }

    private func performUpdate(language: TranslatableLanguage) async {
        await load()
        guard !metadata.hasCustomTranslations, !Task.isCancelled else { return }
        loadingState = .loading
        do {
            if metadata.language != language {
                try await withDatabaseError { try await database().deleteAllTagTranslations() }
                applyTranslations([:])
                setMetadata(TagTranslationMetadata(language: language))
            }
            let storedDate = metadata.updatedDate
            let latestDate = try await remote.latestReleaseDate(language, storedDate)
            guard latestDate > storedDate else { throw TagTranslationError.noUpdates }
            let downloaded = try await remote.downloadDatabase(language)
            guard !downloaded.isEmpty else { throw TagTranslationError.parseFailed }
            let prepared = await Self.prepare(
                downloaded,
                traditionalChineseFor: language == .traditionalChinese ? preferredLanguages() : nil
            )
            try Task.checkCancellation()
            try await withDatabaseError { try await database().replaceTagTranslations(prepared.rows) }
            applyTranslations(prepared.table)
            setMetadata(TagTranslationMetadata(language: language, updatedDate: latestDate))
            loadingState = .idle
        } catch {
            loadingState = Self.loadingState(after: error)
        }
    }

    public func importCustomTranslations(from data: Data) async {
        cancelUpdate()
        await serialized {
            await load()
            loadingState = .loading
            do {
                let decoded = try await Self.decodeDatabaseFile(data)
                let prepared = await Self.prepare(decoded, traditionalChineseFor: nil)
                try await withDatabaseError { try await database().replaceTagTranslations(prepared.rows) }
                applyTranslations(prepared.table)
                setMetadata(TagTranslationMetadata(hasCustomTranslations: true))
                loadingState = .idle
            } catch {
                loadingState = Self.loadingState(after: error)
            }
        }
    }

    public func removeCustomTranslations() async {
        await serialized {
            await load()
            guard metadata.hasCustomTranslations else { return }
            do {
                try await database().deleteAllTagTranslations()
                applyTranslations([:])
                setMetadata(TagTranslationMetadata(
                    language: metadata.language, updatedDate: metadata.updatedDate, hasCustomTranslations: false
                ))
            } catch {
                logger.error("Failed to remove custom tag translations: \(error)", category: Self.logCategory)
            }
        }
    }

    func cancelUpdate() { updateTask?.cancel() }
    func database() async throws -> AppDatabase { try await databaseProvider.value }

    struct Prepared: Sendable {
        var rows: [StoredTagTranslation]
        var table: [String: TagTranslationDisplay]
    }

    @concurrent
    nonisolated static func prepare(
        _ translations: [String: TagTranslation], traditionalChineseFor preferredLanguages: [String]?
    ) async -> Prepared {
        let rows = await TagTranslationPreparation.prepare(translations, traditionalChineseFor: preferredLanguages)
        var table = [String: TagTranslationDisplay](minimumCapacity: rows.count)
        for row in rows {
            table[row.key] = TagTranslationDisplay(displayValue: row.displayValue, valueImageURL: row.valueImageURL)
        }
        return Prepared(rows: rows, table: table)
    }

    @concurrent
    nonisolated static func decodeDatabaseFile(_ data: Data) async throws -> [String: TagTranslation] {
        guard let translations = try? Parser.parseTagTranslations(data: data) else {
            throw TagTranslationError.parseFailed
        }
        return translations
    }

    @concurrent
    private nonisolated static func makeDetails(_ stored: [String: StoredTagTranslation]) async -> [String: TagDetail] {
        stored.compactMapValues(TagTranslationPreparation.detail(of:))
    }

    @concurrent
    private nonisolated static func computeSuggestions(
        for text: String, limit: Int, in index: TagSuggestionIndex
    ) async -> (items: [TagSuggestion], totalMatches: Int) {
        index.search(for: text, limit: limit)
    }

    func setMetadata(_ newValue: TagTranslationMetadata) {
        metadata = newValue
        newValue.save(to: defaults.defaults)
    }

    private func withDatabaseError(_ operation: () async throws -> Void) async throws {
        do { try await operation() } catch is CancellationError {
            throw CancellationError()
        } catch {
            logger.error("Tag translation database error: \(error)", category: Self.logCategory)
            throw TagTranslationError.databaseFailed
        }
    }

    nonisolated static func loadingState(after error: any Error) -> TagTranslationLoadingState {
        switch error {
        case is CancellationError: .idle
        case let error as TagTranslationError: .failed(error)
        case is DecodingError: .failed(.parseFailed)
        default: .failed(.networkingFailed)
        }
    }

    func serialized(_ operation: () async -> Void) async {
        let previous = mutationTail
        let (gate, open) = AsyncStream<Void>.makeStream()
        let current = Task { for await _ in gate {} }
        mutationTail = current
        await previous?.value
        await operation()
        open.finish()
        if mutationTail == current { mutationTail = nil }
    }
}

extension TagTranslationService: DependencyKey {
    public nonisolated static var liveValue: TagTranslationService {
        @Dependency(\.tagTranslationRemote) var remote
        let database = AppDatabaseProvider { @Dependency(\.database) var database; return database }
        return TagTranslationService(database: database, remote: remote, defaults: .standard)
    }

    public nonisolated static var testValue: TagTranslationService {
        @Dependency(\.database) var database
        @Dependency(\.tagTranslationRemote) var remote
        return TagTranslationService(
            database: AppDatabaseProvider(database), remote: remote, defaults: .ephemeral(),
            preferredLanguages: { ["en"] }
        )
    }
}

extension DependencyValues {
    public var tagTranslationRemote: TagTranslationRemote {
        get { self[TagTranslationRemote.self] }
        set { self[TagTranslationRemote.self] = newValue }
    }
    public var tagTranslationService: TagTranslationService {
        get { self[TagTranslationService.self] }
        set { self[TagTranslationService.self] = newValue }
    }
}

struct SendableUserDefaults: @unchecked Sendable {
    let defaults: UserDefaults
    init(_ defaults: UserDefaults) { self.defaults = defaults }
}

extension UserDefaults {
    static func ephemeral() -> UserDefaults {
        let name = "EhShoko.ephemeral.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name) ?? .standard
        defaults.removePersistentDomain(forName: name)
        return defaults
    }
}
