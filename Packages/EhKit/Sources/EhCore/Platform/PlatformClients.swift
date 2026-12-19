import Dependencies
import Foundation
import LocalAuthentication

public enum OrientationLock: Sendable, Equatable { case portrait, unlocked }

public struct ApplicationClient: Sendable {
    public var isPad: @MainActor @Sendable () -> Bool
    public var openURL: @MainActor @Sendable (URL) async -> Bool
    public var openSettings: @MainActor @Sendable () async -> Void
    public var setOrientationLock: @MainActor @Sendable (OrientationLock) -> Void
    public var isInForeground: @MainActor @Sendable () -> Bool
    public var foregroundChanges: @MainActor @Sendable () -> AsyncStream<Void>

    public init(
        isPad: @escaping @MainActor @Sendable () -> Bool,
        openURL: @escaping @MainActor @Sendable (URL) async -> Bool,
        openSettings: @escaping @MainActor @Sendable () async -> Void,
        setOrientationLock: @escaping @MainActor @Sendable (OrientationLock) -> Void,
        isInForeground: @escaping @MainActor @Sendable () -> Bool = { true },
        foregroundChanges: @escaping @MainActor @Sendable () -> AsyncStream<Void> = { AsyncStream { $0.finish() } }
    ) {
        self.isPad = isPad; self.openURL = openURL; self.openSettings = openSettings
        self.setOrientationLock = setOrientationLock
        self.isInForeground = isInForeground; self.foregroundChanges = foregroundChanges
    }
}

extension ApplicationClient: TestDependencyKey {
    public static let testValue = ApplicationClient(
        isPad: unimplemented("ApplicationClient.isPad", placeholder: false),
        openURL: unimplemented("ApplicationClient.openURL", placeholder: false),
        openSettings: unimplemented("ApplicationClient.openSettings"),
        setOrientationLock: unimplemented("ApplicationClient.setOrientationLock")
    )
}

public struct BiometricsClient: Sendable {
    public var isAvailable: @Sendable () -> Bool
    public var authenticate: @Sendable (_ localizedReason: String) async -> Bool
}

extension BiometricsClient: DependencyKey {
    public static let liveValue = BiometricsClient(
        isAvailable: {
            var err: NSError?
            return LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &err)
        },
        authenticate: { reason in
            let context = LAContext()
            var err: NSError?
            guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err) else { return false }
            return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
        }
    )
    public static let testValue = BiometricsClient(
        isAvailable: unimplemented("BiometricsClient.isAvailable", placeholder: false),
        authenticate: unimplemented("BiometricsClient.authenticate", placeholder: false)
    )
}

public struct ClipboardClient: Sendable {
    public var changeCount: @MainActor @Sendable () -> Int
    public var url: @MainActor @Sendable () -> URL?
    public var copyText: @MainActor @Sendable (String) -> Void
    public var copyImage: @Sendable (Data) async -> Void
    public var hasProbableURL: @Sendable () async -> Bool

    public init(
        changeCount: @escaping @MainActor @Sendable () -> Int,
        url: @escaping @MainActor @Sendable () -> URL?,
        copyText: @escaping @MainActor @Sendable (String) -> Void,
        copyImage: @escaping @Sendable (Data) async -> Void,
        hasProbableURL: @escaping @Sendable () async -> Bool = { false }
    ) {
        self.changeCount = changeCount; self.url = url; self.copyText = copyText
        self.copyImage = copyImage; self.hasProbableURL = hasProbableURL
    }
}

extension ClipboardClient: TestDependencyKey {
    public static let testValue = ClipboardClient(
        changeCount: unimplemented("ClipboardClient.changeCount", placeholder: 0),
        url: unimplemented("ClipboardClient.url", placeholder: nil),
        copyText: unimplemented("ClipboardClient.copyText"),
        copyImage: unimplemented("ClipboardClient.copyImage"),
        hasProbableURL: unimplemented("ClipboardClient.hasProbableURL", placeholder: false)
    )
}

public struct ImageCacheLimits: Sendable, Equatable {
    public var memoryBytes: Int
    public var diskBytes: Int

    public static func standard(physicalMemory: UInt64) -> ImageCacheLimits {
        let megabyte: UInt64 = 1024 * 1024
        return ImageCacheLimits(
            memoryBytes: Int(min(physicalMemory / 8, 512 * megabyte)), diskBytes: Int(2048 * megabyte)
        )
    }
}

public struct ImageCacheClient: Sendable {
    public var configure: @Sendable (ImageCacheLimits) async -> Void
    public var diskCacheSize: @Sendable () async throws -> Int
    public var clearDiskCache: @Sendable () async -> Void
    public var imageData: @Sendable (URL) async throws -> Data

    public init(
        configure: @escaping @Sendable (ImageCacheLimits) async -> Void = { _ in },
        diskCacheSize: @escaping @Sendable () async throws -> Int,
        clearDiskCache: @escaping @Sendable () async -> Void,
        imageData: @escaping @Sendable (URL) async throws -> Data
    ) {
        self.configure = configure; self.diskCacheSize = diskCacheSize
        self.clearDiskCache = clearDiskCache; self.imageData = imageData
    }
}

extension ImageCacheClient: TestDependencyKey {
    public static let testValue = ImageCacheClient(
        configure: unimplemented("ImageCacheClient.configure"),
        diskCacheSize: unimplemented("ImageCacheClient.diskCacheSize"),
        clearDiskCache: unimplemented("ImageCacheClient.clearDiskCache"),
        imageData: unimplemented("ImageCacheClient.imageData")
    )
}

public struct PhotoLibraryClient: Sendable {
    public var saveImage: @Sendable (Data) async -> Bool
    public init(saveImage: @escaping @Sendable (Data) async -> Bool) { self.saveImage = saveImage }
}

extension PhotoLibraryClient: TestDependencyKey {
    public static let testValue = PhotoLibraryClient(
        saveImage: unimplemented("PhotoLibraryClient.saveImage", placeholder: false)
    )
}

extension DependencyValues {
    public var applicationClient: ApplicationClient {
        get { self[ApplicationClient.self] }
        set { self[ApplicationClient.self] = newValue }
    }
    public var biometricsClient: BiometricsClient {
        get { self[BiometricsClient.self] }
        set { self[BiometricsClient.self] = newValue }
    }
    public var clipboardClient: ClipboardClient {
        get { self[ClipboardClient.self] }
        set { self[ClipboardClient.self] = newValue }
    }
    public var imageCacheClient: ImageCacheClient {
        get { self[ImageCacheClient.self] }
        set { self[ImageCacheClient.self] = newValue }
    }
    public var photoLibraryClient: PhotoLibraryClient {
        get { self[PhotoLibraryClient.self] }
        set { self[PhotoLibraryClient.self] = newValue }
    }
}
