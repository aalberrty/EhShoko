import EhModels
import Foundation
import Testing
@testable import EhCore

/// The opt-in tier: an install through the built way with the author's real file and the
/// real recipe, which only the development Mac has (`PAGE_TRANSLATION_PRIVATE`). Neither is
/// in the repository, and never on GitHub.
///
///     PAGE_TRANSLATION_PRIVATE=/path/to/folder swift test --filter ModelInstallerBuildPrivateTests
///
/// The folder is laid out as `ModelBuilderPrivateTests` says. Everything is copied into a
/// temporary folder first: the installer removes what a package was built from.
@Suite struct ModelInstallerBuildPrivateTests {
    private static let source = "models/authors/koharu-layout-rfdetr-seg-2xl-1152/model.safetensors"
    private static let recipeFolder = "models/recipes/det-k2xl-768/1"
    private static let storeFolder = "models/store/det-k2xl-768/1"

    /// The catalog's plan lists the files the script wrote and the file the author
    /// publishes, each at its size and checksum: what the public store is given is what
    /// the app will accept.
    @Test(.privateTranslationFolder, .timeLimit(.minutes(10)))
    func theCatalogsPlanIsTheRecipeOnDisk() async throws {
        let artifact = try #require(ModelCatalog.generated.artifact(.k2xl))
        let plan = try #require(artifact.build)
        let folder = try PrivateTranslationFolder.url(Self.recipeFolder)
        for file in [plan.recipe, plan.template, plan.manifest] + plan.notices {
            let url = folder.appending(path: String(file.path.dropFirst("recipe/".count)))
            #expect(ModelFiles.size(of: url) == file.size, "\(file.path)")
            #expect(try await ModelChecksum.sha256(of: url) == file.sha256, "\(file.path)")
        }
        let source = try PrivateTranslationFolder.url(Self.source)
        #expect(ModelFiles.size(of: source) == plan.source.size)
        #expect(try await ModelChecksum.sha256(of: source) == plan.source.sha256)
        let recipe = try JSONDecoder().decode(
            ModelRecipe.self, from: Data(contentsOf: folder.appending(path: "recipe.json"))
        )
        #expect(recipe.artifact == artifact.id.rawValue)
        #expect(recipe.source.bytes == plan.source.size && recipe.source.sha256 == plan.source.sha256)
        #expect(recipe.source.file == plan.sourceAddress.lastPathComponent)
        #expect([recipe.package] == artifact.packages)
    }

    /// The installer, given what the built way downloads, leaves the model a download from
    /// a store would have left, with the notices beside it and nothing it was built from.
    @Test(.privateTranslationFolder, .timeLimit(.minutes(30)))
    func theRealFilesInstallAsTheCatalogsDetector() async throws {
        let artifact = try #require(ModelCatalog.generated.artifact(.k2xl))
        let plan = try #require(artifact.build)
        let root = StoreSamples.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let layout = ModelStoreLayout(root: root)
        let recipes = try PrivateTranslationFolder.url(Self.recipeFolder)
        let store = try PrivateTranslationFolder.url(Self.storeFolder)
        var copies = [(try PrivateTranslationFolder.url(Self.source), plan.source)]
        for file in [plan.recipe, plan.template, plan.manifest] + plan.notices {
            copies.append((recipes.appending(path: String(file.path.dropFirst("recipe/".count))), file))
        }
        for file in artifact.filesNotBuilt {
            copies.append((store.appending(path: file.path), file))
        }
        for (from, file) in copies {
            let url = layout.url(of: file, in: artifact.id)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: from, to: url)
        }
        let compiler = StubCompiler()
        let downloader = ModelDownloader(
            transport: StubModelTransport(), layout: layout, chunkSize: ModelStoreEnvironment.standardChunkSize,
            slots: ModelWorkSlots(4)
        )
        let installer = ModelInstaller(
            layout: layout, catalog: .generated, compiler: compiler.compiler, builder: .recipes, downloader: downloader
        )

        // Every file of the built way is the catalog's: nothing is left to fetch.
        #expect(try await installer.filesToDownload(of: artifact, built: true).isEmpty)
        try await installer.build(artifact)
        #expect(try await installer.uncheckedFiles(of: artifact).isEmpty)
        #expect(await installer.survey(artifact).isComplete)
        let record = try await installer.install(artifact)

        #expect(record.isBuilt)
        #expect(record.items.map(\.path) == [
            "K2XL-r768-fp16.mlmodelc", "LICENSE", "CREDITS.md", "recipe/NOTICE.md", "recipe/LICENSE"
        ])
        #expect(compiler.compiled == ["K2XL-r768-fp16.mlpackage"])
        #expect(!ModelFiles.exists(layout.url(of: plan.source, in: artifact.id)))
        #expect(!ModelFiles.exists(layout.url(of: plan.recipe, in: artifact.id)))
        let left = try? FileManager.default.contentsOfDirectory(atPath: layout.buildFolder.path(percentEncoded: false))
        #expect(left ?? [] == [])
    }
}
