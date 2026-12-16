import EhModels
import Foundation
import Synchronization
import Testing
@testable import EhCore

// MARK: A detector that can be built

/// What the sample catalog's first detector is built from: a made-up file of its author's,
/// and a made-up recipe with its notices. Nothing here is a model's.
enum StoreBuildSamples {
    static let sourceAddress = URL(string: "https://author.example/detector/resolve/def456/model.safetensors")!
    static let package = "K2XL.mlpackage"
    static let source = StoreSamples.bytes(7300, seed: 63)

    /// A recipe that names the artifact and the author's file. It has no rule: the stub
    /// builder writes the package the catalog lists.
    static let recipe: Data = {
        let recipe = ModelRecipe(
            format: ModelRecipe.supportedFormat, artifact: ModelArtifactID.k2xl.rawValue, package: package,
            source: .init(file: "model.safetensors", bytes: Int64(source.count), sha256: StoreSamples.sha256(source)),
            inline: [], blobs: []
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(recipe)) ?? Data()
    }()

    /// The files of the built way that the other way does not download, by path.
    static let contents: [(path: String, data: Data)] = [
        ("source/model.safetensors", source),
        ("recipe/recipe.json", recipe),
        ("recipe/model.mlmodel.template", StoreSamples.bytes(900, seed: 64)),
        ("recipe/Manifest.json", StoreSamples.data("\(package)/Manifest.json", of: .k2xl)),
        ("recipe/NOTICE.md", StoreSamples.bytes(200, seed: 65)),
        ("recipe/LICENSE", StoreSamples.bytes(350, seed: 66))
    ]

    private static func file(_ index: Int) -> ModelFile {
        ModelFile(contents[index].path, Int64(contents[index].data.count), StoreSamples.sha256(contents[index].data))
    }

    static let plan = ModelBuildPlan(
        source: file(0), sourceAddress: sourceAddress, recipe: file(1), template: file(2), manifest: file(3),
        notices: [file(4), file(5)], noticeName: "Made-up software: Apache-2.0",
        authorsTerms: "Made-up terms of the author."
    )

    /// What the built way downloads: the six files above, the licence and the credits.
    static var downloadSize: Int64 {
        contents.reduce(0) { $0 + Int64($1.data.count) } + 400 + 120
    }

    /// What is in an artifact's folder once it was built and installed.
    static let installedFiles = [
        "CREDITS.md", "K2XL.mlmodelc/weights.bin", "LICENSE", "installed.json", "recipe/LICENSE", "recipe/NOTICE.md"
    ]
}

// MARK: A builder that copies

/// Stands in for the builder: "building" writes the package the sample catalog lists. It
/// keeps what it was asked and whether what it was given was in place.
final class StubBuilder: Sendable {
    struct Call: Sendable, Equatable {
        var artifact: String
        var files: [String]
        /// The author's file, the description and the list of files were where the request
        /// says, with the sample's contents.
        var inputsWereInPlace: Bool
        var workFolder: String
    }

    private struct State {
        var calls: [Call] = []
        var error: ModelBuildError?
        var gate: AsyncStream<Void>?
        var mainThreadCalls = 0
    }

    private let state = Mutex(State())

    var calls: [Call] { state.withLock { $0.calls } }
    var mainThreadCalls: Int { state.withLock { $0.mainThreadCalls } }

    func fail(_ error: ModelBuildError?) {
        state.withLock { $0.error = error }
    }

    /// Makes a build wait until the returned continuation finishes, or the build is cancelled.
    func hold() -> AsyncStream<Void>.Continuation {
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        state.withLock { $0.gate = stream }
        return continuation
    }

    func stopHolding() {
        state.withLock { $0.gate = nil }
    }

    var builder: ModelBuilder {
        ModelBuilder { [self] request in
            let onMainThread = isOnMainThread()
            let inputs: [(URL, String)] = [
                (request.source, "source/model.safetensors"), (request.template, "recipe/model.mlmodel.template"),
                (request.manifest, "recipe/Manifest.json")
            ]
            let inPlace = inputs.allSatisfy { url, path in
                (try? Data(contentsOf: url)) == StoreBuildSamples.contents.first { $0.path == path }?.data
            }
            let (error, gate) = state.withLock { state in
                state.calls.append(Call(
                    artifact: request.recipe.artifact, files: request.files.map(\.path), inputsWereInPlace: inPlace,
                    workFolder: request.temporaryFolder.lastPathComponent
                ))
                if onMainThread { state.mainThreadCalls += 1 }
                return (state.error, state.gate)
            }
            if let gate { for await _ in gate {} }
            try Task.checkCancellation()
            if let error { throw error }
            let package = request.temporaryFolder.appending(
                path: "ModelBuild-\(UUID().uuidString).mlpackage", directoryHint: .isDirectory
            )
            let id = ModelArtifactID(rawValue: request.recipe.artifact)
            for file in request.files {
                let inside = file.package.map { String(file.path.dropFirst($0.count + 1)) } ?? file.path
                let url = package.appending(path: inside, directoryHint: .notDirectory)
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try StoreSamples.data(file.path, of: id).write(to: url)
            }
            return package
        }
    }
}

// MARK: Publishing what a build needs

extension StoreHarness {
    /// Someone who built the app and set up nothing: the public store and no private one.
    static func publicUser() -> StoreHarness {
        let harness = StoreHarness(privateStore: false, publicStore: StoreSamples.publicStore)
        harness.publishBuild()
        return harness
    }

    /// Publishes what the detector is built from: its author's file at its own address, the
    /// recipe's files and the artifact's licence and credits in the public store.
    func publishBuild(withoutSource: Bool = false, corrupting corrupted: Set<String> = []) {
        for (path, data) in StoreBuildSamples.contents {
            var data = data
            if corrupted.contains(path) { data[data.count / 2] ^= 0xFF }
            if path == StoreBuildSamples.plan.source.path {
                if !withoutSource { transport.publish(data, at: StoreBuildSamples.sourceAddress) }
            } else {
                transport.publish(data, at: address(of: path, in: .k2xl, at: StoreSamples.publicStore))
            }
        }
        for path in ["LICENSE", "CREDITS.md"] {
            let address = address(of: path, in: .k2xl, at: StoreSamples.publicStore)
            transport.publish(StoreSamples.data(path, of: .k2xl), at: address)
        }
    }

    /// Puts what a build needs in place, as a download that finished would have.
    func copyInBuild() throws {
        for (path, data) in StoreBuildSamples.contents {
            let url = layout.url(ofPath: path, in: .k2xl)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url)
        }
    }

    /// Puts the detector's licence and credits in place, without its package.
    func copyInLicenceAndCredits() throws {
        for path in ["LICENSE", "CREDITS.md"] {
            let url = layout.url(ofPath: path, in: .k2xl)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try StoreSamples.data(path, of: .k2xl).write(to: url)
        }
    }

    /// The requests that asked for a file of the detector, at any source.
    func requests(forDetectorAt host: String) -> [StubModelTransport.Request] {
        transport.requests(to: host).filter {
            $0.url.path().contains(ModelArtifactID.k2xl.rawValue) || $0.url == StoreBuildSamples.sourceAddress
        }
    }

    var buildFolder: URL { layout.buildFolder }

    func leftInBuildFolder() -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: buildFolder.path(percentEncoded: false))) ?? []
    }
}
