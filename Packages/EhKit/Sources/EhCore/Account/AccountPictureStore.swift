import Dependencies
import Foundation
import ImageIO

/// The signed-in user's forum picture, kept as one file in a folder of the app's own.
///
/// The forum challenges every request that is not from a browser, so the picture is fetched
/// in the web sign-in's web view and kept here; Settings draws it from this file and never
/// asks the forum. The folder is excluded from backups (the next sign-in fetches it again).
/// Every method that touches the disk runs off the main actor.
nonisolated public struct AccountPictureStore: Sendable {
    public enum Failure: Error, Equatable {
        /// The answer was not an image.
        case notAnImage
        /// Larger than `maximumByteCount`.
        case tooLarge
        /// Image bytes that do not decode.
        case undecodable
    }

    /// The largest picture taken, in bytes. The forum's pictures are a few kilobytes.
    public static let maximumByteCount = 1_000_000

    /// The folder the file is kept in.
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    /// The live folder: `Account` in the app's own Application Support.
    public static let live = AccountPictureStore(
        directory: URL.applicationSupportDirectory.appending(path: "Account", directoryHint: .isDirectory)
    )

    /// Checks the picture and saves it in place of any earlier one.
    ///
    /// - Parameter contentType: the type the forum answered with; only `image/…` is taken.
    /// - Returns: the new file's name, for `fileURL(named:)`. Each picture gets a new name, so
    ///   an image cache keyed by it never shows the previous one.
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

    /// The file saved under `name`, or `nil` for a name this store does not make.
    public func fileURL(named name: String) -> URL? {
        guard name.hasPrefix(Self.filePrefix), UUID(uuidString: String(name.dropFirst(Self.filePrefix.count))) != nil
        else { return nil }
        return directory.appending(path: name)
    }

    /// Removes the picture (sign-out, or a sign-in that found none).
    @concurrent public func removeAll() async {
        removeFiles(except: nil)
    }

    /// Accepts an image type, at most `maximumByteCount` bytes, that decodes.
    static func check(_ data: Data, contentType: String) throws {
        let type = contentType.split(separator: ";").first?.trimmingCharacters(in: .whitespaces).lowercased() ?? ""
        guard type.hasPrefix("image/") else { throw Failure.notAnImage }
        guard data.count <= maximumByteCount else { throw Failure.tooLarge }
        // A thumbnail decodes the image without keeping a full-size bitmap.
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 8
        ] as CFDictionary
        guard !data.isEmpty,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0,
              CGImageSourceCreateThumbnailAtIndex(source, 0, options) != nil
        else { throw Failure.undecodable }
    }

    private func removeFiles(except kept: String?) {
        let manager = FileManager.default
        let files = (try? manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.lastPathComponent != kept {
            try? manager.removeItem(at: file)
        }
    }

    private static let filePrefix = "picture-"
}

// MARK: Dependency

nonisolated enum AccountPictureStoreKey: DependencyKey {
    static let liveValue = AccountPictureStore.live
    /// A folder of its own in the temporary directory for each test.
    static var testValue: AccountPictureStore {
        AccountPictureStore(
            directory: FileManager.default.temporaryDirectory.appending(
                path: "AccountPictureTests-\(UUID().uuidString)", directoryHint: .isDirectory
            )
        )
    }
    static var previewValue: AccountPictureStore { testValue }
}

nonisolated extension DependencyValues {
    /// Where the signed-in user's forum picture is kept.
    public var accountPictures: AccountPictureStore {
        get { self[AccountPictureStoreKey.self] }
        set { self[AccountPictureStoreKey.self] = newValue }
    }
}
