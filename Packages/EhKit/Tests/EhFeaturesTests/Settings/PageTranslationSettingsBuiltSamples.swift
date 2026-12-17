@testable import EhCore
import EhFeatures
import EhModels
import Foundation
import Testing

// The first detector as one that can be built on the device: a package no store may pass
// on, a made-up file of its author's and a made-up recipe in the public store. The builder
// is a stub that writes the package the catalog lists.

nonisolated enum BuiltDetectorSamples {
    static let publicStore = URL(string: "https://public.example/models")!
    static let sourceAddress = URL(string: "https://author.example/detector/resolve/def456/model.safetensors")!
    static let package = "K2XL.mlpackage"
    static let noticeName = "Made-up software: Apache-2.0"
    static let authorsTerms = "Made-up terms of the author."

    /// The detector's own files: a package of three, and its licence.
    static let contents: [(path: String, data: Data)] = [
        ("\(package)/Manifest.json", TranslationSamples.bytes(60, seed: 20)),
        ("\(package)/Data/com.apple.CoreML/model.mlmodel", TranslationSamples.bytes(300, seed: 21)),
        ("\(package)/Data/com.apple.CoreML/weights/weight.bin", TranslationSamples.bytes(700, seed: 22)),
        ("LICENSE", Data("The detector's licence.".utf8))
    ]

    static let source = TranslationSamples.bytes(1000, seed: 23)

    /// What the built way downloads beside the licence.
    static let buildContents: [(path: String, data: Data)] = [
        ("source/model.safetensors", source),
        ("recipe/recipe.json", recipe),
        ("recipe/model.mlmodel.template", TranslationSamples.bytes(300, seed: 24)),
        ("recipe/Manifest.json", contents[0].data),
        ("recipe/NOTICE.md", Data("A made-up notice.".utf8)),
        ("recipe/LICENSE", Data("The made-up software's licence.".utf8))
    ]

    private static let recipe: Data = {
        let recipe = ModelRecipe(
            format: ModelRecipe.supportedFormat, artifact: ModelArtifactID.k2xl.rawValue, package: package,
            source: .init(file: "model.safetensors", bytes: Int64(source.count), sha256: TranslationSamples.sha256(source)),
            inline: [], blobs: []
        )
        return (try? JSONEncoder().encode(recipe)) ?? Data()
    }()

    private static func file(_ entry: (path: String, data: Data)) -> ModelFile {
        ModelFile(entry.path, Int64(entry.data.count), TranslationSamples.sha256(entry.data))
    }

    static let plan = ModelBuildPlan(
        source: file(buildContents[0]), sourceAddress: sourceAddress, recipe: file(buildContents[1]),
        template: file(buildContents[2]), manifest: file(buildContents[3]),
        notices: [file(buildContents[4]), file(buildContents[5])], noticeName: noticeName, authorsTerms: authorsTerms
    )

    static let artifact = ModelArtifact(
        id: .k2xl, version: "1", role: .detector, sharing: .privateOnly, credit: TranslationSamples.credit("Detector A"),
        loading: .coreML(.cpuOnly), files: contents.map(file), build: plan
    )

    /// The samples' catalog with the first detector as the one that can be built.
    static let catalog = ModelCatalog(
        version: 3,
        artifacts: TranslationSamples.catalog.artifacts.map { $0.id == .k2xl ? artifact : $0 }
    )

    /// What the built way downloads: the author's file, the recipe's files and the licence.
    static var downloadSize: Int64 {
        buildContents.reduce(0) { $0 + Int64($1.data.count) } + Int64(contents[3].data.count)
    }

    /// Writes the package the catalog lists, as the app's builder would from the real files.
    static let builder = ModelBuilder { request in
        let built = request.temporaryFolder.appending(
            path: "ModelBuild-\(UUID().uuidString).mlpackage", directoryHint: .isDirectory
        )
        for file in request.files {
            let inside = String(file.path.dropFirst(package.count + 1))
            let url = built.appending(path: inside, directoryHint: .notDirectory)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try (contents.first { $0.path == file.path }?.data ?? Data()).write(to: url)
        }
        return built
    }
}

extension TranslationStoreHarness {
    /// A harness whose first detector can be built, with the public store. Without a
    /// private store it is someone who built the app and set up nothing.
    static func withBuiltDetector(privateStore: Bool = false) -> TranslationStoreHarness {
        let harness = TranslationStoreHarness(privateStore: privateStore)
        harness.catalog = BuiltDetectorSamples.catalog
        harness.publicStore = BuiltDetectorSamples.publicStore
        harness.builder = BuiltDetectorSamples.builder
        let folder = BuiltDetectorSamples.publicStore.appending(path: "det-k2xl-768/1")
        for (path, data) in BuiltDetectorSamples.buildContents {
            let isSource = path == BuiltDetectorSamples.plan.source.path
            harness.transport.publish(data, at: isSource ? BuiltDetectorSamples.sourceAddress : folder.appending(path: path))
        }
        harness.transport.publish(BuiltDetectorSamples.contents[3].data, at: folder.appending(path: "LICENSE"))
        return harness
    }

    /// The public set installed: the detector everyone may have, the reader, the translator
    /// and the repaint model.
    func installPublicSet() async throws {
        try copyIn([.v4s, .cpt2, .jmtFast1, .lamaManga])
        await store.refresh()
        await eventually("the public set is installed") {
            self.copied.allSatisfy { self.store.state(of: $0) == .installed }
        }
    }
}
