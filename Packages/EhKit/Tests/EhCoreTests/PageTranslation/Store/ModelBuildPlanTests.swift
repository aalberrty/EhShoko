import EhModels
import Foundation
import Testing
@testable import EhCore

/// The second way to a model no store may pass on: what the catalog says of it, and where
/// its files come from.
@Suite struct ModelBuildPlanTests {
    private let privateStore = StoreSamples.privateStore
    private let publicStore = StoreSamples.publicStore

    // MARK: The catalog

    /// One model has a plan: the detector whose package the project may not pass on. Its
    /// recipe's list of files is the package's own, and its author's file is named at a
    /// revision that cannot move.
    @Test func theCatalogHasOnePlanForTheDetectorNoStoreMayPassOn() throws {
        let catalog = ModelCatalog.generated
        #expect(catalog.artifacts.filter { $0.build != nil }.map(\.id) == [.k2xl])
        let artifact = try #require(catalog.artifact(.k2xl))
        let plan = try #require(artifact.build)
        #expect(artifact.sharing == .privateOnly)
        #expect(artifact.packages.count == 1)
        let package = try #require(artifact.packages.first)
        #expect(plan.manifest.size == artifact.files.first { $0.path == "\(package)/Manifest.json" }?.size)
        #expect(plan.manifest.sha256 == artifact.files.first { $0.path == "\(package)/Manifest.json" }?.sha256)
        let description = artifact.files.first { $0.path.hasSuffix("model.mlmodel") }
        #expect(plan.template.size == description?.size)
        // The description without its trained numbers is another file than the one with them.
        #expect(plan.template.sha256 != description?.sha256)

        #expect(plan.sourceAddress.scheme == "https")
        #expect(plan.sourceAddress.host() == "huggingface.co")
        let parts = plan.sourceAddress.pathComponents
        let revision = try #require(parts.firstIndex(of: "resolve").map { parts[$0 + 1] })
        #expect(revision.count == 40 && revision.allSatisfy(\.isHexDigit))
        #expect(plan.sourceAddress.lastPathComponent == "model.safetensors")
        #expect(artifact.credit.source.host() == plan.sourceAddress.host())

        let paths = plan.files.map(\.path)
        #expect(paths == [
            "source/model.safetensors", "recipe/recipe.json", "recipe/model.mlmodel.template", "recipe/Manifest.json",
            "recipe/NOTICE.md", "recipe/LICENSE"
        ])
        for file in plan.files {
            #expect(file.size > 0 && file.sha256.count == 64 && file.sha256 == file.sha256.lowercased(), "\(file.path)")
            #expect(file.package == nil, "\(file.path)")
        }
        #expect(Set(paths).isDisjoint(with: artifact.files.map(\.path)))
        #expect(!plan.noticeName.isEmpty && !plan.authorsTerms.isEmpty)
    }

    /// What the built way downloads is the author's file, the recipe with its notices, and
    /// the artifact's own licence and credits: more than twice the package.
    @Test func theBuiltWaysDownloadIsCounted() throws {
        let artifact = try #require(ModelCatalog.generated.artifact(.k2xl))
        let plan = try #require(artifact.build)
        #expect(artifact.filesNotBuilt.map(\.path) == ["LICENSE", "CREDITS.md"])
        let expected = (plan.files + artifact.filesNotBuilt).reduce(Int64(0)) { $0 + $1.size }
        #expect(artifact.builtDownloadSize == expected)
        #expect(expected > 2 * artifact.downloadSize)
        #expect(plan.inputs == [plan.source, plan.recipe, plan.template, plan.manifest])
        #expect(ModelCatalog.generated.artifact(.v4s)?.builtDownloadSize == nil)

        let sample = StoreSamples.artifact(.k2xl)
        #expect(sample.builtDownloadSize == StoreBuildSamples.downloadSize)
        #expect(StoreSamples.artifact(.v4s).build == nil)
    }

    @Test func thePlanSurvivesCoding() throws {
        let data = try JSONEncoder().encode(StoreSamples.catalog)
        let decoded = try JSONDecoder().decode(ModelCatalog.self, from: data)
        #expect(decoded == StoreSamples.catalog)
        #expect(decoded.artifact(.k2xl)?.build == StoreBuildSamples.plan)
    }

    /// The plan decodes from the JSON the script prints with `--json`.
    @Test func thePlanDecodesFromTheScriptsJSON() throws {
        let json = """
        {
          "version": 3,
          "artifacts": [
            {
              "id": "det-k2xl-768", "version": "1", "role": "detector", "sharing": "privateOnly",
              "credit": {
                "name": "A detector", "author": "Someone", "source": "https://example.com/model",
                "licence": "other", "licenceText": "https://example.com/licence", "nonCommercial": false
              },
              "loading": { "coreML": { "_0": "cpuOnly" } },
              "publisherAddresses": [],
              "files": [ { "path": "D.mlpackage/Manifest.json", "size": 617, "sha256": "3a6b" } ],
              "build": {
                "source": { "path": "source/model.safetensors", "size": 1000, "sha256": "aa" },
                "recipe": { "path": "recipe/recipe.json", "size": 20, "sha256": "bb" },
                "template": { "path": "recipe/model.mlmodel.template", "size": 30, "sha256": "cc" },
                "manifest": { "path": "recipe/Manifest.json", "size": 617, "sha256": "3a6b" },
                "sourceAddress": "https://example.com/model/resolve/abc/model.safetensors",
                "notices": [ { "path": "recipe/NOTICE.md", "size": 40, "sha256": "dd" } ],
                "noticeName": "Some software: Apache-2.0",
                "authorsTerms": "The author's words."
              }
            }
          ]
        }
        """
        let decoded = try JSONDecoder().decode(ModelCatalog.self, from: Data(json.utf8))
        let plan = try #require(decoded.artifact(.k2xl)?.build)
        #expect(plan.source == ModelFile("source/model.safetensors", 1000, "aa"))
        #expect(plan.sourceAddress == URL(string: "https://example.com/model/resolve/abc/model.safetensors"))
        #expect(plan.notices == [ModelFile("recipe/NOTICE.md", 40, "dd")])
        #expect(plan.noticeName == "Some software: Apache-2.0" && plan.authorsTerms == "The author's words.")
        let size = decoded.artifact(.k2xl)?.builtDownloadSize
        #expect(size == 1707)
    }

    // MARK: Where the files come from

    /// The author's file from its author, everything else from the public store, and the
    /// private store's token with none of them.
    @Test func theAuthorsFileComesFromItsAuthorAndTheRestFromThePublicStore() throws {
        let artifact = StoreSamples.artifact(.k2xl)
        let plan = StoreBuildSamples.plan
        let configuration = ModelSourceConfiguration(privateStore: privateStore, token: "secret", publicStore: publicStore)
        #expect(configuration.canBuild(artifact))

        let source = configuration.buildSources(for: plan.source, of: artifact)
        #expect(source == [ModelFileSource(kind: .publisher, url: StoreBuildSamples.sourceAddress, token: nil)])
        for file in [plan.recipe, plan.template, plan.manifest] + plan.notices + artifact.filesNotBuilt {
            let sources = configuration.buildSources(for: file, of: artifact)
            #expect(sources.map(\.kind) == [.publicStore], "\(file.path)")
            #expect(sources.first?.url.absoluteString == "https://public.example/models/det-k2xl-768/1/\(file.path)")
            #expect(sources.first?.token == nil)
        }
    }

    /// The private store stays the first and only source of the package itself: having a
    /// plan changes nothing in the order of sources.
    @Test func thePrivateStoreIsStillWhereThePackageComesFrom() {
        let artifact = StoreSamples.artifact(.k2xl)
        let owner = ModelSourceConfiguration(privateStore: privateStore, token: "secret", publicStore: publicStore)
        #expect(owner.offers(artifact))
        for file in artifact.files {
            let sources = owner.sources(for: file, of: artifact)
            #expect(sources.map(\.kind) == [.privateStore], "\(file.path)")
            #expect(sources.first?.token == "secret")
        }
        // Without one, no store offers it; that it can be built is another matter.
        let everyoneElse = ModelSourceConfiguration(privateStore: nil, token: nil, publicStore: publicStore)
        #expect(!everyoneElse.offers(artifact))
        #expect(everyoneElse.sources(for: artifact.files[0], of: artifact).isEmpty)
        #expect(everyoneElse.canBuild(artifact))
    }

    /// The recipe lives in the public store: without that store nothing is built, and a
    /// model without a plan is never built.
    @Test func nothingIsBuiltWithoutThePublicStoreOrWithoutAPlan() {
        let artifact = StoreSamples.artifact(.k2xl)
        let withoutPublic = ModelSourceConfiguration(privateStore: privateStore, token: "t", publicStore: nil)
        #expect(!withoutPublic.canBuild(artifact))
        #expect(withoutPublic.buildSources(for: StoreBuildSamples.plan.source, of: artifact).isEmpty)
        let withPublic = ModelSourceConfiguration(privateStore: nil, token: nil, publicStore: publicStore)
        let other = StoreSamples.artifact(.v4s)
        #expect(!withPublic.canBuild(other))
        #expect(withPublic.buildSources(for: other.files[0], of: other).isEmpty)
    }
}
