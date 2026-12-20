import CoreML
import Foundation
import Testing
@testable import EhCore

/// "Preparing": which loads a compiled model gets. Core ML itself is replaced; what is
/// tested is that each function of a model is loaded once.
@Suite struct ModelCompilerTests {
    private let model = URL(fileURLWithPath: "/tmp/Encoder.mlmodelc")

    /// Prepares a model whose functions are `names` and returns the loads that were made.
    private func loads(
        ofModelWith names: [String], failingAt failing: String? = nil
    ) async throws -> [Load] {
        let made = Shared<[Load]>([])
        do {
            try await ModelCompiler.prepareEveryFunction(
                of: model, units: .cpuAndNeuralEngine,
                functionNames: { url in
                    #expect(url == model)
                    return names
                },
                load: { url, units, function in
                    made.update { $0.append(Load(url: url, units: units, function: function)) }
                    if let failing, function == failing { throw CocoaError(.fileReadCorruptFile) }
                }
            )
        } catch is CocoaError {
            return made.get() + [Load(url: model, units: .cpuOnly, function: "threw")]
        }
        return made.get()
    }

    private struct Load: Equatable, Sendable {
        var url: URL
        var units: ModelComputeUnits
        var function: String?
    }

    /// The default translator's encoder is one package with a function for each input
    /// length. A load that names none builds only the default one.
    @Test func aModelWithSeveralFunctionsIsLoadedOnceForEach() async throws {
        let loads = try await loads(ofModelWith: ["L32", "L64", "L128"])

        #expect(loads.map(\.function) == ["L32", "L64", "L128"])
        #expect(loads.allSatisfy { $0.url == model && $0.units == .cpuAndNeuralEngine })
    }

    /// As whoever uses it will load it: without a name.
    @Test func aModelWithOneFunctionIsLoadedOnceWithoutAName() async throws {
        #expect(try await loads(ofModelWith: ["main"]) == [Load(url: model, units: .cpuAndNeuralEngine, function: nil)])
    }

    @Test func aModelThatCannotNameItsFunctionsIsLoadedOnce() async throws {
        #expect(try await loads(ofModelWith: []).map(\.function) == [nil])
    }

    @Test func aFunctionThatDoesNotLoadEndsThePreparing() async throws {
        let loads = try await loads(ofModelWith: ["L32", "L64", "L128"], failingAt: "L64")

        // The third is not tried, and the failure reaches the caller.
        #expect(loads.map(\.function) == ["L32", "L64", "threw"])
    }

    /// The GPU builds a model's programs at its first run, the Neural Engine at the load.
    @Test func onlyAModelOnTheGPUIsAlsoRunOnceWhenItIsPrepared() {
        #expect(ModelCompiler.runsOnceWhenPrepared(.cpuAndGPU))
        #expect(!ModelCompiler.runsOnceWhenPrepared(.cpuAndNeuralEngine))
        #expect(!ModelCompiler.runsOnceWhenPrepared(.cpuOnly))
        // `.all` may put the model on the Neural Engine, where a run adds nothing.
        #expect(!ModelCompiler.runsOnceWhenPrepared(.all))
    }

    /// The artifacts the catalog runs on the GPU are the repaint models and Hayai OCR, whose
    /// inputs are all arrays: the run on zeros is made for them.
    @Test func theCatalogsRepaintModelsAreTheOnesRunOnce() {
        let onGPU = ModelCatalog.generated.artifacts.filter { artifact in
            if case .coreML(let units) = artifact.loading { return ModelCompiler.runsOnceWhenPrepared(units) }
            return false
        }
        #expect(Set(onGPU.filter { $0.role == .repaint }.map(\.id)) == [.hayaiNano, .lamaManga, .bigLama])
        #expect(Set(onGPU.map(\.id)) == [.hayaiNano, .lamaManga, .bigLama, .hayai])
    }

    /// The folder with the model files that only the development Mac has (the opt-in tier of
    /// `EhPageTranslationTests`): without it the test below is skipped.
    private static let privateFolder = ProcessInfo.processInfo.environment["PAGE_TRANSLATION_PRIVATE"]
        .flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath, isDirectory: true) }

    /// The real repaint models, lama_large_512px and the default Hayai Nano: the inputs made
    /// from a description are the ones the model takes, and preparing it as the store does,
    /// the run on zeros included, ends without an error.
    @Test(
        .enabled(if: privateFolder != nil, "Set PAGE_TRANSLATION_PRIVATE to run the opt-in tests"),
        .timeLimit(.minutes(10)),
        arguments: ["models/render/coreml/LaMa-fp16.mlpackage", "research/mt38/lama/HayaiNano-fp16.mlpackage"]
    )
    func theRepaintModelTakesTheInputsOfZerosAndIsPrepared(package: String) async throws {
        let folder = try #require(Self.privateFolder)
        let compiled = try await MLModel.compileModel(at: folder.appending(path: package))
        defer { try? FileManager.default.removeItem(at: compiled) }
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .cpuOnly
        let model = try await MLModel.load(contentsOf: compiled, configuration: configuration)
        let description = model.modelDescription

        let input = try #require(ModelCompiler.zeroInput(for: description))

        #expect(input.featureNames == Set(description.inputDescriptionsByName.keys))
        for (name, expected) in description.inputDescriptionsByName {
            let array = try #require(input.featureValue(for: name)?.multiArrayValue)
            #expect(array.shape == expected.multiArrayConstraint?.shape)
            #expect((0..<min(array.count, 64)).allSatisfy { array[$0].doubleValue == 0 })
        }
        let output = try await model.prediction(from: input)
        #expect(!output.featureNames.isEmpty)
        try await ModelCompiler.coreML.prepare(compiled, .cpuAndGPU)
    }
}
