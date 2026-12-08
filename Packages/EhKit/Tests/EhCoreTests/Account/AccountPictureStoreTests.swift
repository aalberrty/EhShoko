@testable import EhCore
import EhTestSupport
import Foundation
import Testing

@Suite struct AccountPictureStoreTests {
    private let store = AccountPictureStore(
        directory: FileManager.default.temporaryDirectory.appending(
            path: "AccountPictureStoreTests-\(UUID().uuidString)", directoryHint: .isDirectory
        )
    )

    private func files() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: store.directory.path(percentEncoded: false))) ?? []).sorted()
    }

    @Test func savesAPictureExcludedFromBackup() async throws {
        let data = TestImages.plainPNG()
        let name = try await store.save(data, contentType: "image/png")

        let url = try #require(store.fileURL(named: name))
        #expect(try Data(contentsOf: url) == data)
        #expect(files() == [name])
        let values = try store.directory.resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(values.isExcludedFromBackup == true)
    }

    @Test func aNewPictureReplacesTheEarlierOneUnderANewName() async throws {
        let first = try await store.save(TestImages.plainPNG(), contentType: "image/png")
        let second = try await store.save(TestImages.plainPNG(width: 8, height: 8), contentType: "image/png; charset=binary")
        #expect(first != second)
        #expect(files() == [second])
    }

    @Test func refusesWhatIsNotAnImage() async {
        await #expect(throws: AccountPictureStore.Failure.notAnImage) {
            try await store.save(TestImages.plainPNG(), contentType: "text/html")
        }
        #expect(files().isEmpty)
    }

    @Test func refusesAPictureTooLarge() async {
        let data = Data(count: AccountPictureStore.maximumByteCount + 1)
        await #expect(throws: AccountPictureStore.Failure.tooLarge) {
            try await store.save(data, contentType: "image/jpeg")
        }
    }

    @Test func refusesBytesThatDoNotDecode() async {
        await #expect(throws: AccountPictureStore.Failure.undecodable) {
            try await store.save(Data("not an image".utf8), contentType: "image/png")
        }
        await #expect(throws: AccountPictureStore.Failure.undecodable) {
            try await store.save(Data(), contentType: "image/png")
        }
    }

    @Test func removeAllRemovesThePicture() async throws {
        _ = try await store.save(TestImages.plainPNG(), contentType: "image/png")
        await store.removeAll()
        #expect(files().isEmpty)
    }

    @Test func fileURLTakesOnlyItsOwnNames() {
        #expect(store.fileURL(named: "../user.json") == nil)
        #expect(store.fileURL(named: "picture-../../x") == nil)
        #expect(store.fileURL(named: "picture-\(UUID().uuidString)") != nil)
    }
}
