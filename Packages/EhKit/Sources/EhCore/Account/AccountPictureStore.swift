import Dependencies
import Foundation
import ImageIO

/// Stores the signed-in user's forum picture in an unbacked-up folder under Application Support.
nonisolated public struct AccountPictureStore: Sendable {
    public enum Failure: Error, Equatable { case notAnImage, tooLarge, undecodable }

    public static let maximumByteCount = 1_000_000
    private static let filePrefix = "picture-"
    public let directory: URL

    public init(directory: URL) { self.directory = directory }

    public static let live = AccountPictureStore(
        directory: URL.applicationSupportDirectory.appending(path: "Account", directoryHint: .isDirectory)
    )

    @concurrent public func save(_ data: Data, contentType: String) async throws -> String {
        try Self.check(data, contentType: contentType)
        let name = Self.filePrefix + UUID().uuidString
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var folder = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        try data.write(to: directory.appending(path: name), options: .atomic)
        removeFiles(except: name)
        return name
    }

    public func fileURL(named name: String) -> URL? {
        guard name.hasPrefix(Self.filePrefix),
              UUID(uuidString: String(name.dropFirst(Self.filePrefix.count))) != nil
        else { return nil }
        return directory.appending(path: name)
    }

    @concurrent public func removeAll() async { removeFiles(except: nil) }

    static func check(_ data: Data, contentType: String) throws {
        let type = contentType.split(separator: ";").first?.trimmingCharacters(in: .whitespaces).lowercased() ?? ""
        guard type.hasPrefix("image/") else { throw Failure.notAnImage }
        guard data.count <= maximumByteCount else { throw Failure.tooLarge }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 8
        ] as CFDictionary
        guard !data.isEmpty, let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0, CGImageSourceCreateThumbnailAtIndex(source, 0, options) != nil
        else { throw Failure.undecodable }
    }

    private func removeFiles(except kept: String?) {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.lastPathComponent != kept { try? FileManager.default.removeItem(at: file) }
    }
}

nonisolated enum AccountPictureStoreKey: DependencyKey {
    static let liveValue = AccountPictureStore.live
    static var testValue: AccountPictureStore {
        AccountPictureStore(directory: FileManager.default.temporaryDirectory.appending(
            path: "AccountPictureTests-\(UUID().uuidString)", directoryHint: .isDirectory
        ))
    }
}

nonisolated extension DependencyValues {
    public var accountPictures: AccountPictureStore {
        get { self[AccountPictureStoreKey.self] }
        set { self[AccountPictureStoreKey.self] = newValue }
    }
}
