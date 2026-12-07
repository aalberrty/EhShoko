import EhModels
import Foundation
import Testing
@testable import EhCore

/// The installer's step between checking a download and compiling, with the app's own
/// builder over a tiny made-up file and recipe: the package comes out as the catalog lists
/// it and what it was built from is cleared away, or nothing comes out at all.
@Suite struct ModelInstallerBuildTests {
    private let root = StoreSamples.temporaryFolder()
    private let compiler = StubCompiler()
    private let stub = StubBuilder()

    private static let id = ModelArtifactID("made-up")
    private static let package = "MadeUp.mlpackage"
    private static let source = (try? SafetensorsSample.data(MadeUpTensors.small)) ?? Data()
    private static let manifest = Data(#"{"made-up":true}"#.utf8)
    private static let licence = StoreSamples.bytes(400, seed: 70)
    private static let notice = Data("A made-up notice.".utf8)

    /// The recipe of `ModelRecipeVectors`, for the made-up file above.
    private static func recipe(artifact: String = "made-up") -> Data {
        let text = ModelRecipeVectors.recipe
            .replacingOccurrences(of: #""artifact":"made-up""#, with: #""artifact":"\#(artifact)""#)
            .replacingOccurrences(
                of: #""bytes":0,"sha256":"""#,
                with: #""bytes":\#(source.count),"sha256":"\#(StoreSamples.sha256(source))""#
            )
        return Data(text.utf8)
    }

    private static func file(_ path: String, _ data: Data) -> ModelFile {
        ModelFile(path, Int64(data.count), StoreSamples.sha256(data))
    }

    private static let plan = ModelBuildPlan(
        source: file("source/model.safetensors", source),
        sourceAddress: URL(string: "https://author.example/made-up/resolve/abc/model.safetensors")!,
        recipe: file("recipe/recipe.json", recipe()),
        template: file("recipe/model.mlmodel.template", Data(ModelRecipeVectors.template)),
        manifest: file("recipe/Manifest.json", manifest),
        notices: [file("recipe/NOTICE.md", notice)],
        noticeName: "Made-up software: Apache-2.0", authorsTerms: "Made-up terms."
    )

    /// What the reference says the build gives, as a catalog lists it.
    private static let artifact = ModelArtifact(
        id: id, version: "1", role: .detector, sharing: .privateOnly, credit: StoreSamples.credit("Made up"),
        loading: .coreML(.cpuOnly),
        files: [
            file("\(package)/Manifest.json", manifest),
            file("\(package)/Data/com.apple.CoreML/model.mlmodel", Data(ModelRecipeVectors.description)),
            ModelFile(
                "\(package)/Data/com.apple.CoreML/weights/weight.bin", Int64(ModelRecipeVectors.weightFileSize),
                ModelRecipeVectors.weightFileSHA256
            ),
            file("LICENSE", licence)
        ],
        build: plan
    )

    private var artifact: ModelArtifact { Self.artifact }
    private var layout: ModelStoreLayout { ModelStoreLayout(root: root) }

    private func installer(_ builder: ModelBuilder = .recipes) -> ModelInstaller {
        let downloader = ModelDownloader(
            transport: StubModelTransport(), layout: layout, chunkSize: StoreSamples.chunkSize, slots: ModelWorkSlots(4)
        )
        return ModelInstaller(
            layout: layout, catalog: ModelCatalog(version: 7, artifacts: [artifact]), compiler: compiler.compiler,
            builder: builder, downloader: downloader
        )
    }

    private func write(_ data: Data, at path: String) throws {
        let url = layout.url(ofPath: path, in: Self.id)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
    }

    /// Everything the built way downloads, in place as checked downloads leave it.
    private func writeDownloads(source: Data = Self.source, recipe: Data = Self.recipe()) throws {
        try write(source, at: "source/model.safetensors")
        try write(recipe, at: "recipe/recipe.json")
        try write(Data(ModelRecipeVectors.template), at: "recipe/model.mlmodel.template")
        try write(Self.manifest, at: "recipe/Manifest.json")
        try write(Self.notice, at: "recipe/NOTICE.md")
        try write(Self.licence, at: "LICENSE")
    }

    private func files() -> [String] {
        let folder = layout.folder(of: Self.id).standardizedFileURL.path(percentEncoded: false)
        return (FileManager.default.subpaths(atPath: folder) ?? []).filter { path in
            var isDirectory: ObjCBool = false
            return FileManager.default.fileExists(atPath: folder + "/" + path, isDirectory: &isDirectory)
                && !isDirectory.boolValue
        }.sorted()
    }

    private func leftInBuildFolder() -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: layout.buildFolder.path(percentEncoded: false))) ?? []
    }

    private func isInvalidRecipe(_ error: (any Error)?) -> Bool {
        if case .invalidRecipe = error as? ModelBuildError { return true }
        return false
    }

    // MARK: A build

    @Test func thePackageIsBuiltPutInPlaceAndWhatItWasBuiltFromIsRemoved() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try writeDownloads()
        let installer = installer()
        #expect(try await installer.filesToDownload(of: artifact, built: true).isEmpty)

        try await installer.build(artifact)

        #expect(files() == [
            "LICENSE", "MadeUp.mlpackage/Data/com.apple.CoreML/model.mlmodel",
            "MadeUp.mlpackage/Data/com.apple.CoreML/weights/weight.bin", "MadeUp.mlpackage/Manifest.json",
            "recipe/NOTICE.md"
        ])
        // The package is the catalog's, checked as a download is.
        #expect(await installer.isPackageInPlace(of: artifact))
        #expect(try await installer.uncheckedFiles(of: artifact).isEmpty)
        #expect(leftInBuildFolder().isEmpty)
        #expect(await installer.survey(artifact).isComplete)
        #expect(await installer.survey(artifact).builtBytesOnDisk == artifact.builtDownloadSize)

        let record = try await installer.install(artifact)

        #expect(record.builtOnDevice == true && record.isBuilt)
        #expect(record.items.map(\.path) == ["MadeUp.mlmodelc", "LICENSE", "recipe/NOTICE.md"])
        #expect(record.bytes == Int64(ModelRecipeVectors.weightFileSize + 400 + Self.notice.count))
        #expect(files() == ["LICENSE", "MadeUp.mlmodelc/weights.bin", "installed.json", "recipe/NOTICE.md"])
        #expect(await installer.survey(artifact).record == record)
        #expect(try await installer.filesToDownload(of: artifact, built: true).isEmpty)
    }

    /// An install that did not come from a build says nothing of one, and an older record
    /// without the field reads as not built.
    @Test func aPackageFromAStoreIsNotRecordedAsBuilt() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try write(Self.manifest, at: "\(Self.package)/Manifest.json")
        try write(Data(ModelRecipeVectors.description), at: "\(Self.package)/Data/com.apple.CoreML/model.mlmodel")
        try write(StoreSamples.bytes(ModelRecipeVectors.weightFileSize, seed: 71), at: "\(Self.package)/Data/com.apple.CoreML/weights/weight.bin")
        try write(Self.licence, at: "LICENSE")

        let record = try await installer().install(artifact)

        #expect(record.builtOnDevice == nil && !record.isBuilt)
        let data = try Data(contentsOf: layout.recordURL(of: Self.id))
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["builtOnDevice"] == nil)
        #expect(try JSONDecoder().decode(InstalledArtifact.self, from: data) == record)
    }

    // MARK: A build that fails

    /// One number of the author's file is another: the weights are not the catalog's, and
    /// neither a package nor what it was built from stays.
    @Test func anAuthorsFileWithAnotherNumberLeavesNothing() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        var source = Self.source
        source[source.count - 1] ^= 0x01
        try writeDownloads(source: source)

        let error = await #expect(throws: ModelBuildError.self) { try await installer().build(artifact) }

        guard case .mismatch = error else {
            Issue.record("\(String(describing: error))")
            return
        }
        #expect(files() == ["LICENSE", "recipe/NOTICE.md"])
        #expect(leftInBuildFolder().isEmpty)
    }

    @Test func anAuthorsFileThatWasCutShortLeavesNothing() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try writeDownloads(source: Self.source.prefix(Self.source.count - 40))

        await #expect(throws: ModelBuildError.self) { try await installer().build(artifact) }

        #expect(files() == ["LICENSE", "recipe/NOTICE.md"])
        #expect(leftInBuildFolder().isEmpty)
    }

    /// The recipe on disk must be the one for this artifact and for the author's file the
    /// catalog lists; the builder is not asked otherwise.
    @Test(arguments: ["another", "det-k2xl-768"])
    func aRecipeForAnotherArtifactIsRefusedBeforeAnythingIsBuilt(name: String) async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try writeDownloads(recipe: Self.recipe(artifact: name))

        let error = await #expect(throws: ModelBuildError.self) { try await installer(stub.builder).build(artifact) }

        #expect(isInvalidRecipe(error))
        #expect(stub.calls.isEmpty)
        #expect(files() == ["LICENSE", "recipe/NOTICE.md"])
    }

    @Test func aRecipeForAFileOfAnotherChecksumIsRefused() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let other = String(decoding: Self.recipe(), as: UTF8.self)
            .replacingOccurrences(of: StoreSamples.sha256(Self.source), with: String(repeating: "0", count: 64))
        try writeDownloads(recipe: Data(other.utf8))

        let error = await #expect(throws: ModelBuildError.self) { try await installer(stub.builder).build(artifact) }

        #expect(isInvalidRecipe(error))
        #expect(stub.calls.isEmpty)
    }

    @Test func aRecipeThatCannotBeReadIsRefused() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try writeDownloads(recipe: Data("not a recipe".utf8))

        let error = await #expect(throws: ModelBuildError.self) { try await installer(stub.builder).build(artifact) }

        #expect(isInvalidRecipe(error))
        #expect(stub.calls.isEmpty)
    }

    @Test func anArtifactWithoutAPlanIsNotBuilt() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        var plain = artifact
        plain.build = nil

        let error = await #expect(throws: ModelBuildError.self) { try await installer(stub.builder).build(plain) }

        #expect(isInvalidRecipe(error))
        #expect(stub.calls.isEmpty)
    }

    // MARK: Stopped and cut short

    /// A cancelled build is not a failed one: what was downloaded stays for the next attempt.
    @Test func aCancelledBuildKeepsWhatItIsBuiltFrom() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try writeDownloads()
        let gate = stub.hold()
        defer { gate.finish() }
        let installer = installer(stub.builder)
        let artifact = artifact

        let build = Task { try await installer.build(artifact) }
        while stub.calls.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        build.cancel()
        let result = await build.result

        #expect(throws: CancellationError.self) { try result.get() }
        #expect(files() == [
            "LICENSE", "recipe/Manifest.json", "recipe/NOTICE.md", "recipe/model.mlmodel.template", "recipe/recipe.json",
            "source/model.safetensors"
        ])
        #expect(leftInBuildFolder().isEmpty)
    }

    /// The app was killed while a build was writing. The folder builds are made in is
    /// emptied when the folder is first looked at, and only then: a build of this launch
    /// is not what a later look removes.
    @Test func whatAKilledBuildLeftIsRemovedByTheFirstLookOnly() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let left = layout.buildFolder.appending(path: "ModelBuild-LEFT.mlpackage/Data/com.apple.CoreML/weights")
        try FileManager.default.createDirectory(at: left, withIntermediateDirectories: true)
        try StoreSamples.bytes(4000, seed: 72).write(to: left.appending(path: "weight.bin"))
        let installer = installer()

        _ = await installer.survey()
        #expect(leftInBuildFolder().isEmpty)

        let underWay = layout.buildFolder.appending(path: "ModelBuild-NOW.mlpackage")
        try FileManager.default.createDirectory(at: underWay, withIntermediateDirectories: true)
        _ = await installer.survey()
        #expect(leftInBuildFolder() == ["ModelBuild-NOW.mlpackage"])
    }

    /// Killed after the package was put in place: nothing is built again, and what it was
    /// built from is cleared away.
    @Test func aPackageThatIsInPlaceIsNotBuiltAgain() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try writeDownloads()
        try await installer().build(artifact)
        try writeDownloads()

        try await installer(stub.builder).build(artifact)

        #expect(stub.calls.isEmpty)
        #expect(!files().contains("source/model.safetensors") && !files().contains("recipe/recipe.json"))
        #expect(await installer().isPackageInPlace(of: artifact))
    }

    /// The same when the files were found in place and installed without a build step.
    @Test func installingClearsAwayWhatAPackageWasBuiltFrom() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try writeDownloads()
        try await installer().build(artifact)
        try writeDownloads()

        let record = try await installer().install(artifact)

        #expect(record.isBuilt)
        #expect(files() == ["LICENSE", "MadeUp.mlmodelc/weights.bin", "installed.json", "recipe/NOTICE.md"])
    }

    // MARK: What is on disk and what is left to fetch

    @Test func theBuiltWayFetchesTheAuthorsFileTheRecipeAndTheLicence() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let installer = installer()
        let plan = Self.plan

        let all = try await installer.filesToDownload(of: artifact, built: true)
        #expect(all.map(\.path) == [
            "source/model.safetensors", "recipe/recipe.json", "recipe/model.mlmodel.template", "recipe/Manifest.json",
            "recipe/NOTICE.md", "LICENSE"
        ])
        #expect(all.reduce(0) { $0 + $1.size } == artifact.builtDownloadSize)
        // The other way is what it was.
        #expect(try await installer.filesToDownload(of: artifact) == artifact.files)

        try write(Self.source, at: plan.source.path)
        try write(Self.notice, at: "recipe/NOTICE.md")
        var survey = await installer.survey(artifact)
        #expect(survey.builtBytesOnDisk == plan.source.size + Int64(Self.notice.count))
        #expect(survey.bytesOnDisk == 0 && !survey.isComplete)
        #expect(survey.fetchedBytes(built: true) == survey.builtBytesOnDisk)
        #expect(try await installer.filesToDownload(of: artifact, built: true).map(\.path) == [
            "recipe/recipe.json", "recipe/model.mlmodel.template", "recipe/Manifest.json", "LICENSE"
        ])

        // A file in place that is not the catalog's is removed and fetched again.
        var wrong = Self.recipe()
        wrong[10] ^= 0x01
        try write(wrong, at: "recipe/recipe.json")
        #expect(try await installer.filesToDownload(of: artifact, built: true).map(\.path).contains("recipe/recipe.json"))
        #expect(!files().contains("recipe/recipe.json"))
        survey = await installer.survey(artifact)
        #expect(survey.builtBytesOnDisk == plan.source.size + Int64(Self.notice.count))
    }
}
