import Dependencies
import EhCore
import EhNetworking
import Foundation
import ImageIO
import Photos
import Synchronization
import TipKit
import UIKit

// MARK: - Image Configuration & Domain Fronting

/// Lightweight compatibility entry points; `ImagePipeline` creates its `URLSession` lazily on first miss.
nonisolated enum ImageDownloaderConfiguration {
    static func configure() {}
    static func setDomainFronting(_ enabled: Bool) { ImagePipeline.shared.setDomainFronting(enabled) }
}

nonisolated enum ImageCacheConfiguration {
    static func apply(_ limits: ImageCacheLimits) async { ImagePipeline.shared.applyLimits(limits) }
}

extension DomainFrontingClient {
    /// Switches the app's HTTP transport and `ImagePipeline` together.
    nonisolated static let appWide: DomainFrontingClient = {
        let transport = DomainFrontingClient.liveValue
        return DomainFrontingClient(
            isEnabled: { transport.isEnabled() },
            setEnabled: { enabled in
                transport.setEnabled(enabled)
                ImagePipeline.shared.setDomainFronting(enabled)
            }
        )
    }()
}

// MARK: - Live Platform Dependency Clients

extension ImageCacheClient: @retroactive DependencyKey {
    nonisolated public static let liveValue = ImageCacheClient(
        configure: { limits in await ImageCacheConfiguration.apply(limits) },
        diskCacheSize: { await ImagePipeline.shared.diskByteCount() },
        clearDiskCache: { await ImagePipeline.shared.clearDisk() },
        imageData: { url in try await ImagePipeline.shared.originalData(for: url) }
    )
}

extension PhotoLibraryClient: @retroactive DependencyKey {
    nonisolated public static let liveValue = PhotoLibraryClient(
        saveImage: { data in
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
                }
                return true
            } catch {
                return false
            }
        }
    )
}

extension ApplicationClient: @retroactive DependencyKey {
    nonisolated public static let liveValue = ApplicationClient(
        isPad: { UIDevice.current.userInterfaceIdiom == .pad },
        openURL: { url in await UIApplication.shared.open(url) },
        openSettings: {
            guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
            await UIApplication.shared.open(url)
        },
        setOrientationLock: { lock in AppDelegate.setOrientationLock(lock) },
        isInForeground: { UIApplication.shared.applicationState == .active },
        foregroundChanges: {
            AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
                let names = [UIApplication.didBecomeActiveNotification, UIApplication.willResignActiveNotification]
                let observers = NotificationTokens(names.map { name in
                    NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { _ in
                        continuation.yield()
                    }
                })
                continuation.onTermination = { _ in observers.removeAll() }
            }
        }
    )
}

private nonisolated final class NotificationTokens: @unchecked Sendable {
    private let tokens: [any NSObjectProtocol]
    init(_ tokens: [any NSObjectProtocol]) { self.tokens = tokens }
    func removeAll() { tokens.forEach(NotificationCenter.default.removeObserver) }
}

extension ClipboardClient: @retroactive DependencyKey {
    nonisolated public static let liveValue = ClipboardClient(
        changeCount: { UIPasteboard.general.changeCount },
        url: {
            let pasteboard = UIPasteboard.general
            return pasteboard.hasURLs ? pasteboard.url : pasteboard.string.flatMap(URL.init(string:))
        },
        copyText: { UIPasteboard.general.string = $0 },
        copyImage: { data in await copyImageData(data) },
        hasProbableURL: { await hasProbableWebURL() }
    )

    @MainActor
    private static func hasProbableWebURL() async -> Bool {
        let pasteboard = UIPasteboard.general
        if pasteboard.hasURLs { return true }
        guard pasteboard.hasStrings else { return false }
        let patterns = try? await pasteboard.detectedPatterns(for: [\.probableWebURL])
        return patterns?.contains(\.probableWebURL) == true
    }

    @concurrent
    nonisolated private static func copyImageData(_ data: Data) async {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source) as String?
        else { return }
        await MainActor.run { UIPasteboard.general.setData(data, forPasteboardType: type) }
    }
}

// MARK: - TipsConfiguration

nonisolated enum TipsConfiguration {
    private static let isConfigured = Mutex(false)

    @concurrent
    static func configure() async {
        let isFirst = isConfigured.withLock { flag -> Bool in
            defer { flag = true }
            return !flag
        }
        guard isFirst else { return }
        do {
            #if DEBUG || HARNESS
            try DebugRequest.atLaunch?.applyBeforeConfiguring()
            #endif
            try Tips.configure([.displayFrequency(.immediate), .datastoreLocation(.applicationDefault)])
        } catch {
            @Dependency(\.appLogger) var logger
            logger.warning("TipKit could not be configured: \(error)", category: "Tips")
        }
    }
}

#if DEBUG || HARNESS
extension TipsConfiguration {
    nonisolated enum DebugRequest: String {
        case reset, show, hide

        static var atLaunch: DebugRequest? {
            UserDefaults.standard.string(forKey: "Tips").flatMap(DebugRequest.init(rawValue:))
        }

        func applyBeforeConfiguring() throws {
            switch self {
            case .reset: try Tips.resetDatastore()
            case .show: Tips.showTipsForTesting([FavoriteTip.self])
            case .hide: Tips.hideAllTipsForTesting()
            }
        }
    }
}
#endif
