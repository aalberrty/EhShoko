import EhModels
import Foundation
import Testing
@testable import EhCore

/// The detector no store may pass on, built on the device from its author's file: who gets
/// it that way, what is downloaded for it, and how a build that does not end well is left.
/// Transport, compiler and builder are stubs.
@MainActor
@Suite struct PageTranslationModelStoreBuildTests {
    private let builtSize = StoreBuildSamples.downloadSize
    private let storeSize = StoreSamples.artifact(.k2xl).downloadSize

    /// Someone who built the app and set up nothing: the public store and no private one.
    private func publicUser() -> StoreHarness {
        let harness = StoreHarness(privateStore: false, publicStore: StoreSamples.publicStore)
        harness.publishBuild()
        return harness
    }

    // MARK: A choice, never the default

    @Test func withoutAPrivateStoreTheDetectorIsBuiltWhenItIsAskedFor() async throws {
        let harness = publicUser()
        let store = harness.store
        await store.refresh()
        #expect(store.isBuiltOnDevice(.k2xl))
        #expect(store.downloadSize(of: .k2xl) == builtSize)
        #expect(store.bytesToDownload(for: [.k2xl]) == builtSize)

        store.download([.k2xl])
        await store.waitUntilIdle()

        #expect(store.state(of: .k2xl) == .installed)
        #expect(store.isInstalledBuilt(.k2xl))
        #expect(store.records[.k2xl]?.builtOnDevice == true)
        #expect(harness.builder.calls == [
            StubBuilder.Call(
                artifact: "det-k2xl-768", files: StoreSamples.artifact(.k2xl).files.prefix(3).map(\.path),
                inputsWereInPlace: true, workFolder: "builds"
            )
        ])
        #expect(harness.compiler.compiled == ["K2XL.mlpackage"])
        // The model, its licence and credits, and the notices that came with the recipe.
        // What it was built from is gone, and so is the folder it was built in.
        #expect(harness.files(in: .k2xl) == StoreBuildSamples.installedFiles)
        #expect(harness.leftInBuildFolder().isEmpty)
        #expect(store.installedBytes(of: .k2xl) == 5300 + 400 + 120 + 200 + 350)
        #expect(store.bytesToDownload(for: [.k2xl]) == 0)
        #expect(harness.builder.mainThreadCalls == 0)
    }

    /// The author's file comes from its author's own address and the rest from the public
    /// store; no token goes anywhere, and a private store that is not set up is not asked.
    @Test func theAuthorsFileComesFromItsAuthorAndTheRecipeFromThePublicStore() async throws {
        let harness = publicUser()
        try harness.tokens.write(StoreSamples.token)
        let store = harness.store
        await store.refresh()

        store.download([.k2xl])
        await store.waitUntilIdle()

        let requests = harness.transport.requests
        #expect(requests.allSatisfy { $0.token == nil })
        #expect(harness.transport.requests(to: "private.example").isEmpty)
        let fromAuthor = harness.transport.requests(to: "author.example")
        #expect(Set(fromAuthor.map(\.url)) == [StoreBuildSamples.sourceAddress])
        #expect(fromAuthor.count == 8)
        let fromStore = Set(harness.transport.requests(to: "public.example").map(\.url.absoluteString))
        let folder = "https://public.example/models/det-k2xl-768/1/"
        #expect(fromStore == Set(
            ["recipe/recipe.json", "recipe/model.mlmodel.template", "recipe/Manifest.json", "recipe/NOTICE.md",
             "recipe/LICENSE", "LICENSE", "CREDITS.md"].map { folder + $0 }
        ))
    }

    /// Nothing changes for anyone who does not choose it: it is not what a choice falls
    /// back to, not part of the set that is downloaded, and not counted.
    @Test func itIsNeverTheDefaultAndNeverDownloadedUnasked() async throws {
        let harness = publicUser()
        for id in [ModelArtifactID.v4s, .cpt2, .lamaManga] { harness.publish(id, at: StoreSamples.publicStore) }
        harness.publish(.jmtFast1, atPublisher: StoreSamples.publisher)
        let store = harness.store
        await store.refresh()
        // The settings still name it, as they do for everyone who never chose.
        #expect(harness.settings.modelSet.detector == .k2xl)
        #expect(!store.isAvailable(.k2xl))
        #expect(store.resolvedDetector == .v4s)
        #expect(store.requiredArtifacts == [.v4s, .cpt2, .jmtFast1, .lamaManga])

        store.downloadRequiredModels()
        await store.waitUntilIdle()

        #expect(store.requiredModelsState == .ready)
        #expect(store.state(of: .k2xl) == .missing)
        #expect(harness.requests(forDetectorAt: "author.example").isEmpty)
        #expect(harness.requests(forDetectorAt: "public.example").isEmpty)
        #expect(harness.builder.calls.isEmpty)
    }

    /// Once it is installed it is the detector the settings name, and deleting it gives the
    /// other one back.
    @Test func onceInstalledItIsUsedAndDeletingItGivesTheOtherBack() async throws {
        let harness = publicUser()
        harness.publish(.v4s, at: StoreSamples.publicStore)
        let store = harness.store
        await store.refresh()
        store.download([.k2xl, .v4s])
        await store.waitUntilIdle()
        #expect(store.resolvedDetector == .k2xl)

        await store.delete([.k2xl])

        #expect(store.resolvedDetector == .v4s)
        #expect(harness.files(in: .k2xl).isEmpty)
        #expect(store.isBuiltOnDevice(.k2xl))
        #expect(store.bytesToDownload(for: [.k2xl]) == builtSize)
    }

    @Test func withoutAPublicStoreNothingCanBeBuilt() async throws {
        let harness = StoreHarness(privateStore: false, publicStore: nil)
        let store = harness.store
        await store.refresh()
        #expect(!store.isBuiltOnDevice(.k2xl))

        store.download([.k2xl])
        await store.waitUntilIdle()

        #expect(store.state(of: .k2xl) == .failed(.noSource))
        #expect(harness.transport.requests.isEmpty)
        #expect(harness.builder.calls.isEmpty)
    }

    // MARK: The private store comes first

    /// The owner's install is what it was: every file from the private store, nothing asked
    /// of the author or the public store, nothing built.
    @Test func whoeverHasItInAPrivateStoreGetsItThereAndBuildsNothing() async throws {
        let harness = StoreHarness(publicStore: StoreSamples.publicStore)
        harness.publish(.k2xl, at: StoreSamples.privateStore)
        harness.publishBuild()
        let store = harness.store
        await store.refresh()
        #expect(!store.isBuiltOnDevice(.k2xl))
        #expect(store.isAvailable(.k2xl))
        #expect(store.resolvedDetector == .k2xl)
        #expect(store.bytesToDownload(for: [.k2xl]) == storeSize)

        store.download([.k2xl])
        await store.waitUntilIdle()

        #expect(store.state(of: .k2xl) == .installed)
        #expect(!store.isInstalledBuilt(.k2xl))
        #expect(store.records[.k2xl]?.builtOnDevice == nil)
        #expect(harness.builder.calls.isEmpty)
        #expect(harness.requests(forDetectorAt: "author.example").isEmpty)
        #expect(harness.requests(forDetectorAt: "public.example").isEmpty)
        #expect(harness.transport.requests.allSatisfy { $0.url.host() == "private.example" })
        #expect(harness.files(in: .k2xl) == ["CREDITS.md", "K2XL.mlmodelc/weights.bin", "LICENSE", "installed.json"])
    }

    /// A private store that answers "not found" for the files: they are built instead.
    @Test func aPrivateStoreWithoutTheFilesLeadsToABuild() async throws {
        let harness = StoreHarness(publicStore: StoreSamples.publicStore)
        harness.publishBuild()
        let store = harness.store
        await store.refresh()
        #expect(!store.isBuiltOnDevice(.k2xl))

        store.download([.k2xl])
        await store.waitUntilIdle()

        #expect(store.state(of: .k2xl) == .installed)
        #expect(store.isInstalledBuilt(.k2xl))
        #expect(harness.builder.calls.count == 1)
        // The private store was asked first, with its token; the token went no further.
        let first = try #require(harness.transport.requests.first)
        #expect(first.url.host() == "private.example")
        for request in harness.transport.requests {
            #expect(request.token == (request.url.host() == "private.example" ? StoreSamples.token : nil))
        }
        #expect(harness.logs.get().contains { $0.contains("built on this device from its author's file") })
        #expect(harness.files(in: .k2xl) == StoreBuildSamples.installedFiles)
    }

    /// A store that refuses the token, or cannot be reached, has not said that it lacks the
    /// files: the download stops as it always did and nothing is built behind the user's back.
    @Test(arguments: [401, 403, 500])
    func aPrivateStoreThatRefusesIsNotReplacedByABuild(status: Int) async throws {
        let harness = StoreHarness(publicStore: StoreSamples.publicStore)
        harness.publishBuild()
        for file in StoreSamples.artifact(.k2xl).files {
            harness.transport.script(
                Array(repeating: .status(status), count: 64), at: harness.address(of: file.path, in: .k2xl)
            )
        }
        let store = harness.store
        await store.refresh()

        store.download([.k2xl])
        await store.waitUntilIdle()

        #expect(store.state(of: .k2xl) == .failed(.refused(status: status)))
        #expect(harness.builder.calls.isEmpty)
        #expect(harness.requests(forDetectorAt: "author.example").isEmpty)
    }

    // MARK: Room

    /// What a build fetches is larger than the package, and the room is judged by it.
    @Test func theRoomNeededIsThatOfWhatABuildDownloads() async throws {
        let enoughForTheStore = ModelStoreEnvironment.spaceNeeded(forDownloading: storeSize)
        let needed = ModelStoreEnvironment.spaceNeeded(forDownloading: builtSize)
        #expect(needed > enoughForTheStore)

        let harness = publicUser()
        harness.freeSpace.set(needed - 1)
        let store = harness.store
        await store.refresh()
        store.download([.k2xl])
        await store.waitUntilIdle()

        #expect(store.state(of: .k2xl) == .failed(.noSpace(needed: needed, available: needed - 1)))
        #expect(harness.transport.requests.isEmpty)

        harness.freeSpace.set(needed)
        store.download([.k2xl])
        await store.waitUntilIdle()
        #expect(store.state(of: .k2xl) == .installed)
    }

    /// The same room is enough for the package from a private store, and not for the build
    /// a store without the files leads to.
    @Test func theRoomIsCheckedAgainWhenAStoreLeadsToABuild() async throws {
        let enoughForTheStore = ModelStoreEnvironment.spaceNeeded(forDownloading: storeSize)
        let needed = ModelStoreEnvironment.spaceNeeded(forDownloading: builtSize)
        let harness = StoreHarness(publicStore: StoreSamples.publicStore)
        harness.publishBuild()
        harness.freeSpace.set(enoughForTheStore)
        let store = harness.store
        await store.refresh()

        store.download([.k2xl])
        await store.waitUntilIdle()

        #expect(store.state(of: .k2xl) == .failed(.noSpace(needed: needed, available: enoughForTheStore)))
        #expect(harness.requests(forDetectorAt: "author.example").isEmpty)
        #expect(harness.builder.calls.isEmpty)
    }

    // MARK: Progress

    /// The download's total is what this way fetches, and a pause keeps what arrived.
    @Test func progressCountsWhatTheBuildDownloadsAndAPauseKeepsIt() async throws {
        let harness = publicUser()
        harness.transport.hang(StoreBuildSamples.sourceAddress, from: 3 * 1024)
        let store = harness.store
        await store.refresh()
        store.download([.k2xl])
        let small = builtSize - 7300
        await waitUntil("everything but the end of the author's file is here") {
            if case .downloading(let progress) = store.state(of: .k2xl) { progress.completedBytes >= small + 3 * 1024 } else { false }
        }
        guard case .downloading(let progress) = store.state(of: .k2xl) else { return }
        #expect(progress.totalBytes == builtSize)

        store.pause()
        await store.waitUntilIdle()
        guard case .paused(let paused) = store.state(of: .k2xl) else {
            Issue.record("\(store.state(of: .k2xl))")
            return
        }
        #expect(paused.totalBytes == builtSize)
        #expect(paused.completedBytes >= small + 3 * 1024)
        harness.transport.release(StoreBuildSamples.sourceAddress)
        harness.transport.clearRequests()

        store.resume()
        await store.waitUntilIdle()

        #expect(store.state(of: .k2xl) == .installed)
        // Only the ranges of the author's file that were missing are asked for again.
        #expect(Set(harness.transport.requests.map(\.url)) == [StoreBuildSamples.sourceAddress])
        #expect(harness.transport.requests.allSatisfy { $0.range.lowerBound >= 3 * 1024 })
        #expect(harness.builder.calls.count == 1)
    }
}
