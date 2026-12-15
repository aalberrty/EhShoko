import EhModels
import Foundation
import Testing
@testable import EhCore

/// A build that does not end well, is stopped, or was cut short by the system: what is left
/// on disk and what the screens are told. Transport, compiler and builder are stubs.
@MainActor
@Suite struct PageTranslationModelStoreBuildFailureTests {
    private func publicUser() -> StoreHarness {
        let harness = StoreHarness(privateStore: false, publicStore: StoreSamples.publicStore)
        harness.publishBuild()
        return harness
    }

    // MARK: A build that fails

    /// A build that fails ends like a download that failed, with the texts there are for
    /// one: a package that is not the catalog's is a file that did not match, anything else
    /// an install that failed. Nothing is tried again by itself, and nothing stays on disk
    /// but the small files a next attempt would use again.
    @Test(arguments: [
        (ModelBuildError.mismatch(path: "K2XL.mlpackage/Manifest.json"), ModelStoreFailure.checksumMismatch),
        (ModelBuildError.wrongSource("made up"), ModelStoreFailure.installFailed),
        (ModelBuildError.unreadableSource("made up"), ModelStoreFailure.installFailed),
        (ModelBuildError.invalidRecipe("made up"), ModelStoreFailure.installFailed)
    ])
    func aBuildThatFailsEndsAsADownloadThatFailed(error: ModelBuildError, failure: ModelStoreFailure) async throws {
        let harness = publicUser()
        harness.builder.fail(error)
        let store = harness.store
        await store.refresh()

        store.download([.k2xl])
        await store.waitUntilIdle()

        #expect(store.state(of: .k2xl) == .failed(failure))
        #expect(harness.builder.calls.count == 1)
        #expect(store.records[.k2xl] == nil)
        #expect(!store.isAvailable(.k2xl))
        // What it was built from is removed: the same files would fail the same way.
        #expect(harness.files(in: .k2xl) == ["CREDITS.md", "LICENSE", "recipe/LICENSE", "recipe/NOTICE.md"])
        #expect(harness.leftInBuildFolder().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: harness.root.appending(path: "downloads.json").path(percentEncoded: false)))
        #expect(harness.logs.get().contains { $0.contains("det-k2xl-768 stopped") })
    }

    /// Asking again starts again from the author's file.
    @Test func afterAFailedBuildAskingAgainDownloadsAndBuildsAgain() async throws {
        let harness = publicUser()
        harness.builder.fail(.mismatch(path: "K2XL.mlpackage/Manifest.json"))
        let store = harness.store
        await store.refresh()
        store.download([.k2xl])
        await store.waitUntilIdle()
        harness.builder.fail(nil)
        harness.transport.clearRequests()

        store.download([.k2xl])
        await store.waitUntilIdle()

        #expect(store.state(of: .k2xl) == .installed)
        #expect(harness.builder.calls.count == 2)
        #expect(harness.transport.requests(to: "author.example").count == 8)
        #expect(harness.files(in: .k2xl) == StoreBuildSamples.installedFiles)
    }

    /// The author took the file down, or changed it: no source has it.
    @Test func withoutTheAuthorsFileNothingIsBuilt() async throws {
        let harness = StoreHarness(privateStore: false, publicStore: StoreSamples.publicStore)
        harness.publishBuild(withoutSource: true)
        let store = harness.store
        await store.refresh()

        store.download([.k2xl])
        await store.waitUntilIdle()

        #expect(store.state(of: .k2xl) == .failed(.refused(status: 404)))
        #expect(harness.builder.calls.isEmpty)
    }

    /// A file of the recipe that is not the one the catalog lists is refused like any file.
    @Test func aRecipeThatIsNotTheCatalogsIsRefused() async throws {
        let harness = StoreHarness(privateStore: false, publicStore: StoreSamples.publicStore)
        harness.publishBuild(corrupting: ["recipe/recipe.json"])
        let store = harness.store
        await store.refresh()

        store.download([.k2xl])
        await store.waitUntilIdle()

        #expect(store.state(of: .k2xl) == .failed(.checksumMismatch))
        #expect(harness.builder.calls.isEmpty)
        #expect(!harness.exists("recipe/recipe.json", in: .k2xl))
    }

    // MARK: A build that is stopped

    /// Cancelled while it builds: nothing is installed, the downloads stay, and asking
    /// again builds without fetching anything a second time.
    @Test func aCancelledBuildKeepsWhatWasDownloaded() async throws {
        let harness = publicUser()
        let gate = harness.builder.hold()
        let store = harness.store
        await store.refresh()
        store.download([.k2xl])
        await waitUntil("the build has started") { harness.builder.calls.count == 1 }
        // No state of its own: a build is a part of installing.
        #expect(store.state(of: .k2xl) == .installing)

        store.cancelDownloads()
        await store.waitUntilIdle()

        #expect(store.state(of: .k2xl) == .missing)
        #expect(store.records[.k2xl] == nil)
        #expect(harness.exists("source/model.safetensors", in: .k2xl))
        #expect(harness.leftInBuildFolder().isEmpty)
        #expect(store.bytesToDownload(for: [.k2xl]) == 0)
        gate.finish()
        harness.builder.stopHolding()
        harness.transport.clearRequests()

        store.download([.k2xl])
        await store.waitUntilIdle()

        #expect(store.state(of: .k2xl) == .installed)
        #expect(harness.transport.requests.isEmpty)
        #expect(harness.builder.calls.count == 2)
        #expect(harness.files(in: .k2xl) == StoreBuildSamples.installedFiles)
    }

    /// Deleted while it builds: everything of it goes.
    @Test func deletingWhileItBuildsRemovesEverything() async throws {
        let harness = publicUser()
        let gate = harness.builder.hold()
        defer { gate.finish() }
        let store = harness.store
        await store.refresh()
        store.download([.k2xl])
        await waitUntil("the build has started") { harness.builder.calls.count == 1 }

        await store.delete([.k2xl])

        #expect(store.state(of: .k2xl) == .missing)
        #expect(harness.files(in: .k2xl).isEmpty)
        #expect(harness.leftInBuildFolder().isEmpty)
        #expect(store.bytesToDownload(for: [.k2xl]) == StoreBuildSamples.downloadSize)
    }

    // MARK: A build the system cut short

    /// The app was killed while a build was writing: what it left in the build folder is
    /// removed when the store first looks, and the build is done again from the files that
    /// are still there.
    @Test func whatAKilledBuildLeftIsRemovedAndTheBuildIsDoneAgain() async throws {
        let harness = publicUser()
        try harness.copyInBuild()
        try harness.copyInLicenceAndCredits()
        let left = harness.buildFolder.appending(path: "ModelBuild-LEFT.mlpackage/Data/com.apple.CoreML/weights")
        try FileManager.default.createDirectory(at: left, withIntermediateDirectories: true)
        try StoreSamples.bytes(4000, seed: 90).write(to: left.appending(path: "weight.bin"))
        // What the killed launch had asked for.
        try Data(#"{"artifacts":["det-k2xl-768"],"isPaused":false}"#.utf8)
            .write(to: harness.root.appending(path: "downloads.json"))

        let store = harness.store
        await store.refresh()
        await store.waitUntilIdle()

        #expect(store.state(of: .k2xl) == .installed)
        #expect(store.isInstalledBuilt(.k2xl))
        #expect(harness.transport.requests.isEmpty)
        #expect(harness.builder.calls.count == 1)
        #expect(harness.leftInBuildFolder().isEmpty)
        #expect(harness.files(in: .k2xl) == StoreBuildSamples.installedFiles)
    }

    /// The app was killed after the package was put in place and before it was recorded:
    /// the package is checked like files copied in, installed as the built one it is, and
    /// what it was built from is cleared away.
    @Test func aPackageBuiltBeforeAKillIsInstalledWithoutBuildingAgain() async throws {
        let harness = publicUser()
        try harness.copyInBuild()
        try harness.copyIn(.k2xl)

        let store = harness.store
        await store.refresh()
        await store.waitUntilIdle()

        #expect(store.state(of: .k2xl) == .installed)
        #expect(store.isInstalledBuilt(.k2xl))
        #expect(harness.builder.calls.isEmpty)
        #expect(harness.transport.requests.isEmpty)
        #expect(harness.files(in: .k2xl) == StoreBuildSamples.installedFiles)
    }

    /// The same for a private store's user who copied the package in: it is not a built one.
    @Test func aPackageCopiedInWithoutTheNoticesIsNotCalledBuilt() async throws {
        let harness = StoreHarness(publicStore: StoreSamples.publicStore)
        try harness.copyIn(.k2xl)

        let store = harness.store
        await store.refresh()
        await store.waitUntilIdle()

        #expect(store.state(of: .k2xl) == .installed)
        #expect(!store.isInstalledBuilt(.k2xl))
    }
}
