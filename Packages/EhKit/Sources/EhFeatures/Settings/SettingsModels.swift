import Dependencies
import EhCore
import EhDatabase
import EhModels
import Foundation
import Observation

// MARK: - General

/// General settings: passcode status, disk image cache size/clearing, and system language link.
@Observable
public final class GeneralSettingsModel {
    public private(set) var imageCacheSize: Int?
    public private(set) var isClearingImageCache = false
    public private(set) var isPasscodeSet = true

    @ObservationIgnored @Dependency(\.imageCacheClient) private var imageCache
    @ObservationIgnored @Dependency(\.database) private var database
    @ObservationIgnored @Dependency(\.biometricsClient) private var biometrics
    @ObservationIgnored @Dependency(\.applicationClient) private var application
    @ObservationIgnored @Dependency(\.appLogger) private var logger

    public init() {}

    public func onAppear() async {
        async let passcode = Self.checkPasscode(biometrics)
        async let cacheSize: Void = refreshImageCacheSize()
        isPasscodeSet = await passcode
        await cacheSize
    }

    public func refreshImageCacheSize() async {
        do {
            imageCacheSize = try await imageCache.diskCacheSize()
        } catch is CancellationError {
        } catch {
            logger.warning("Failed to measure the image cache: \(error)", category: "Settings")
        }
    }

    public func clearImageCache() async {
        guard !isClearingImageCache else { return }
        isClearingImageCache = true
        defer { isClearingImageCache = false }
        await imageCache.clearDiskCache()
        do {
            try await database.deleteAllPages()
        } catch {
            logger.error("Failed to remove stored image URLs: \(error)", category: "Settings")
        }
        await refreshImageCacheSize()
    }

    public func openSystemSettings() async {
        await application.openSettings()
    }

    @concurrent
    nonisolated private static func checkPasscode(_ biometrics: BiometricsClient) async -> Bool {
        biometrics.isAvailable()
    }
}

// MARK: - Reading

/// Reading settings, including immediate iPhone portrait lock restoration.
@Observable
public final class ReadingSettingsModel {
    @ObservationIgnored @Dependency(\.settings) private var settings
    @ObservationIgnored @Dependency(\.applicationClient) private var application

    public init() {}

    public func setEnablesLandscape(_ isOn: Bool) {
        settings.enablesLandscape = isOn
        if !isOn && !application.isPad() {
            application.setOrientationLock(.portrait)
        }
    }
}

// MARK: - Tag translation

/// Tags section in Settings › General: extension download and custom JSON import.
@Observable
public final class TagTranslationSettingsModel {
    public private(set) var fileReadFailed = false

    @ObservationIgnored @Dependency(\.tagTranslationService) private var service
    @ObservationIgnored @Dependency(\.settings) private var settings

    public init() {}

    public var isLoading: Bool { service.loadingState == .loading }
    public var hasCustomTranslations: Bool { service.hasCustomTranslations }
    public var showsTranslationOptions: Bool { settings.enablesTagsExtension && !service.isEmpty }
    public var showsEmptyWarning: Bool { settings.translatesTags && service.isEmpty && !isLoading }

    public var failure: AppError? {
        if fileReadFailed { return .parseFailed }
        guard case .failed(let error) = service.loadingState else { return nil }
        return switch error {
        case .noUpdates: nil
        case .parseFailed: .parseFailed
        case .networkingFailed: .networkingFailed
        case .databaseFailed: .unknown
        }
    }

    public func onAppear() async {
        await service.load()
    }

    public func setEnablesTagsExtension(_ isOn: Bool) async {
        settings.enablesTagsExtension = isOn
        guard isOn else { return }
        fileReadFailed = false
        // Load stored translations even when custom translations or an unsupported locale skips `fetchUpdates()`.
        if !service.isLoaded { await service.load() }
        await service.fetchUpdates()
    }

    public func importCustomTranslations(from url: URL) async {
        fileReadFailed = false
        guard let data = await Self.readFile(at: url) else {
            fileReadFailed = true
            return
        }
        await service.importCustomTranslations(from: data)
    }

    public func removeCustomTranslations() async {
        fileReadFailed = false
        await service.removeCustomTranslations()
    }

    @concurrent
    nonisolated static func readFile(at url: URL) async -> Data? {
        let isAccessing = url.startAccessingSecurityScopedResource()
        defer { if isAccessing { url.stopAccessingSecurityScopedResource() } }
        return try? Data(contentsOf: url)
    }
}

// MARK: - Logs

/// Logs list screen: on-disk log files, newest first.
@Observable
public final class LogsModel {
    public private(set) var logs: [LogSummary] = []
    public private(set) var loadingState: LoadingState = .idle

    @ObservationIgnored @Dependency(\.appLogger) private var logger
    @ObservationIgnored @Dependency(\.applicationClient) private var application

    public init() {}

    public var latestLog: LogFile? { logs.first?.file }

    public func load() async {
        guard !loadingState.isLoading else { return }
        loadingState = .loading
        let summaries = await logger.logSummaries()
        guard !Task.isCancelled else {
            loadingState = .idle
            return
        }
        logs = summaries
        loadingState = .idle
    }

    public func delete(_ log: LogSummary) async {
        logs.removeAll { $0.id == log.id }
        await logger.delete(log.file)
    }

    public func openLogsFolder() async {
        guard let url = Self.filesAppURL(for: AppLogger.defaultDirectory) else { return }
        _ = await application.openURL(url)
    }

    nonisolated static func filesAppURL(for directory: URL) -> URL? {
        URL(string: "shareddocuments://" + directory.path(percentEncoded: true))
    }
}

/// Log file viewer displaying every line of one log file.
@Observable
public final class LogDetailModel {
    public let file: LogFile
    public private(set) var lines: [String] = []
    public private(set) var loadingState: LoadingState = .idle

    @ObservationIgnored @Dependency(\.appLogger) private var logger

    public init(file: LogFile) {
        self.file = file
    }

    public func load() async {
        guard !loadingState.isLoading else { return }
        loadingState = .loading
        do {
            let lines = try await logger.lines(of: file)
            guard !Task.isCancelled else {
                loadingState = .idle
                return
            }
            self.lines = lines
            loadingState = .idle
        } catch {
            loadingState = .failed(.notFound)
        }
    }
}
