import EhCore
import EhModels
import Foundation
import Testing

/// The default set as Core ML packages, so the store makes a pipeline of them and the device
/// check runs with them. The settings' samples are plain files that make no pipeline.
nonisolated enum DeviceCheckFeatureSamples {
    static let contents: [ModelArtifactID: [(path: String, data: Data)]] = [
        .highRes: package("HighRes.mlpackage", seed: 1),
        .cpt2: package("Encoder.mlpackage", seed: 2) + package("Decoder.mlpackage", seed: 3)
            + [("vocab.txt", TranslationSamples.bytes(70, seed: 4))],
        .jmtFast1: package("coreml/decoder.mlpackage", seed: 5) + [
            ("coreml/host/table.npy", TranslationSamples.bytes(50, seed: 6)),
            ("tokenizer/tokenizer.json", TranslationSamples.bytes(30, seed: 7)),
        ],
        .hayaiNano: package("Nano.mlpackage", seed: 8),
    ]

    private static func package(_ name: String, seed: UInt8) -> [(path: String, data: Data)] {
        [
            ("\(name)/Manifest.json", TranslationSamples.bytes(61, seed: seed)),
            ("\(name)/Data/com.apple.CoreML/model.mlmodel", TranslationSamples.bytes(90, seed: seed &+ 100)),
            ("\(name)/Data/com.apple.CoreML/weights/weight.bin", TranslationSamples.bytes(120, seed: seed &+ 200)),
        ]
    }

    private static func artifact(
        _ id: ModelArtifactID, _ role: ModelRole, _ sharing: ArtifactSharing, _ units: ModelComputeUnits
    ) -> ModelArtifact {
        ModelArtifact(
            id: id, version: "1", role: role, sharing: sharing, credit: TranslationSamples.credit(id.rawValue),
            loading: .coreML(units),
            publisherAddresses: sharing == .fromPublisher ? [TranslationSamples.publisher] : [],
            files: (contents[id] ?? []).map {
                ModelFile($0.path, Int64($0.data.count), TranslationSamples.sha256($0.data))
            }
        )
    }

    static let catalog = ModelCatalog(version: 3, artifacts: [
        artifact(.highRes, .detector, .privateOnly, .cpuAndNeuralEngine),
        artifact(.cpt2, .reader, .publicStore, .cpuAndNeuralEngine),
        artifact(.jmtFast1, .translator, .fromPublisher, .cpuAndNeuralEngine),
        artifact(.hayaiNano, .repaint, .publicStore, .cpuAndGPU),
    ])

    /// Makes a folder of the package's name, as Core ML's compiler would.
    static var compiler: ModelCompiler {
        ModelCompiler(
            compile: { package in
                let output = URL.temporaryDirectory
                    .appending(path: "compiled-\(UUID().uuidString)", directoryHint: .isDirectory)
                    .appending(path: package.deletingPathExtension().lastPathComponent + ".mlmodelc", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
                try Data("compiled".utf8).write(to: output.appending(path: "model.bin"))
                return output
            },
            prepare: { _, _ in }
        )
    }
}

extension TranslationStoreHarness {
    /// The default set as packages, copied in and installed, with `check` as the device check.
    /// Call it before the store is first used.
    func installCheckableSet(check: PageTranslationDeviceCheckEnvironment) async throws {
        catalog = DeviceCheckFeatureSamples.catalog
        compiler = DeviceCheckFeatureSamples.compiler
        deviceCheck = check
        let layout = ModelStoreLayout(root: root)
        for (id, files) in DeviceCheckFeatureSamples.contents {
            for (path, data) in files {
                let url = layout.url(ofPath: path, in: id)
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: url)
            }
        }
        let store = store
        await store.refresh()
        await eventually("the packages are installed") {
            DeviceCheckFeatureSamples.contents.keys.allSatisfy { store.state(of: $0) == .installed }
        }
    }
}
