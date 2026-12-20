import Dependencies
import Foundation
import ImageIO

/// Stores the signed-in user's forum picture in an unbacked-up folder under Application Support.
nonisolated public struct AccountPictureStore: Sendable {
    public enum Failure: Error, Equatable { case notAnImage, tooLarge, undecodable }

    public static let maximumByteCount = 1_000_000
    private static let filePrefix = "picture-"
    // Serializes disk mutations so concurrent `save` / `removeAll` calls cannot delete a freshly written avatar.
    private static let serializer = Serializer()
    public let directory: URL

    public init(directory: URL) { self.directory = directory }

    public static let live = AccountPictureStore(
        directory: URL.applicationSupportDirectory.appending(path: "Account", directoryHint: .isDirectory)
    )

    @concurrent public func save(_ data: Data, contentType: String) async throws -> String {
        try Self.check(data, contentType: contentType)
        return try await Self.serializer.save(data, in: directory)
    }

    public func fileURL(named name: String) -> URL? {
        guard name.hasPrefix(Self.filePrefix),
              UUID(uuidString: String(name.dropFirst(Self.filePrefix.count))) != nil
        else { return nil }
        return directory.appending(path: name)
    }

    @concurrent public func removeAll() async {
        await Self.serializer.removeAll(in: directory)
    }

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

    private actor Serializer {
        func save(_ data: Data, in directory: URL) throws -> String {
            let name = AccountPictureStore.filePrefix + UUID().uuidString
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var folder = directory
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try folder.setResourceValues(values)
            try data.write(to: directory.appending(path: name), options: .atomic)
            removeFiles(in: directory, except: name)
            return name
        }

        func removeAll(in directory: URL) {
            removeFiles(in: directory, except: nil)
        }

        private func removeFiles(in directory: URL, except kept: String?) {
            let files = (try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: nil
            )) ?? []
            for file in files where file.lastPathComponent != kept { try? FileManager.default.removeItem(at: file) }
        }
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
