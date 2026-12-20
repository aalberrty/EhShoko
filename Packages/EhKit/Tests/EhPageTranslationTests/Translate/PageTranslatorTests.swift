import EhModels
@testable import EhPageTranslation
import Foundation
import Testing

@Suite struct PageTranslatorLoaderTests {
    @Test func failsToLoadTheDefaultFromAFolderWithoutItsFiles() async {
        let folder = FileManager.default.temporaryDirectory.appending(path: "jmt-missing-\(UUID().uuidString)")
        await #expect(throws: (any Error).self) {
            try await PageTranslatorLoader().load(.jmtFast1, from: folder)
        }
    }
}
