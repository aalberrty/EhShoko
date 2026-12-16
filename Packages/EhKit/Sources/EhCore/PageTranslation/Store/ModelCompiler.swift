import CoreML
import Foundation

/// Turns a Core ML package into what the app loads. Tests replace it.
public struct ModelCompiler: Sendable {
    /// Compiles the package at the given place and returns where the compiled model was
    /// put, which is a temporary place.
    public var compile: @Sendable (URL) async throws -> URL
    /// Loads a compiled model once with the compute units it will run on, so the system
    /// builds its program now and keeps it. A model with several functions is loaded once
    /// for each of them, and a model that runs on the GPU is also run once.
    public var prepare: @Sendable (URL, ModelComputeUnits) async throws -> Void

    public init(
        compile: @escaping @Sendable (URL) async throws -> URL,
        prepare: @escaping @Sendable (URL, ModelComputeUnits) async throws -> Void
    ) {
        self.compile = compile
        self.prepare = prepare
    }

    /// Core ML itself. Its calls are the asynchronous ones, which do their work on Core
    /// ML's own threads.
    public static let coreML = ModelCompiler(
        compile: { try await MLModel.compileModel(at: $0) },
        prepare: { url, units in
            try await ModelCompiler.prepareEveryFunction(
                of: url, units: units, functionNames: ModelCompiler.functionNames(of:),
                load: ModelCompiler.load(_:units:function:)
            )
        }
    )

    /// Loads each function of a compiled model once.
    ///
    /// A package may hold several functions: the default translator's encoder has one for
    /// each input length. To the system each is a program of its own, and a load that
    /// names none builds only the default one, so the others would still be slow the first
    /// time they are used. A model with one function is loaded without a name, as whoever
    /// uses it will load it.
    static func prepareEveryFunction(
        of url: URL, units: ModelComputeUnits,
        functionNames: (URL) async -> [String],
        load: (URL, ModelComputeUnits, String?) async throws -> Void
    ) async throws {
        let names = await functionNames(url)
        guard names.count > 1 else { return try await load(url, units, nil) }
        for name in names {
            try Task.checkCancellation()
            try await load(url, units, name)
        }
    }

    /// The functions of a compiled model, or none when it cannot say.
    private static func functionNames(of url: URL) async -> [String] {
        guard let asset = try? MLModelAsset(url: url) else { return [] }
        return (try? await asset.functionNames) ?? []
    }

    /// One load, dropped at once: what stays is what the system keeps of it. A model that
    /// runs on the GPU is also run once (`runsOnceWhenPrepared`).
    private static func load(_ url: URL, units: ModelComputeUnits, function: String?) async throws {
        let configuration = MLModelConfiguration()
        configuration.computeUnits = switch units {
        case .cpuOnly: .cpuOnly
        case .cpuAndGPU: .cpuAndGPU
        case .cpuAndNeuralEngine: .cpuAndNeuralEngine
        case .all: .all
        }
        configuration.functionName = function
        let model = try await MLModel.load(contentsOf: url, configuration: configuration)
        guard runsOnceWhenPrepared(units), let input = zeroInput(for: model.modelDescription) else { return }
        // A run that fails here is not a model that failed: it runs again when it is used.
        _ = try? await model.prediction(from: input)
    }

    /// Whether preparing a model also runs it once, on zeros.
    ///
    /// For a model on the GPU the system builds its programs at the first run, not at the
    /// load, and keeps them in the app's caches. Measured on the phone with the repaint
    /// model: the first tile after an install took 6.1 s, the first tile of each later launch
    /// 1.5 s, every other tile 0.5 s. Run once here, the difference is part of "Preparing"
    /// and the first page with text on artwork does not pay it. A model on the Neural Engine
    /// has its program built by the load, and its first run is as fast as the next.
    static func runsOnceWhenPrepared(_ units: ModelComputeUnits) -> Bool {
        units == .cpuAndGPU
    }

    /// Inputs of zeros for a model whose inputs are all arrays of a fixed shape, which is
    /// what the repaint models take; `nil` for any other model, which is then not run.
    static func zeroInput(for description: MLModelDescription) -> (any MLFeatureProvider)? {
        var features: [String: MLFeatureValue] = [:]
        for (name, input) in description.inputDescriptionsByName {
            guard input.type == .multiArray, let constraint = input.multiArrayConstraint, !constraint.shape.isEmpty,
                  constraint.shape.allSatisfy({ $0.intValue > 0 }),
                  let array = try? MLMultiArray(shape: constraint.shape, dataType: constraint.dataType)
            else { return nil }
            // A new array's memory is not cleared.
            array.withUnsafeMutableBytes { bytes, _ in _ = bytes.initializeMemory(as: UInt8.self, repeating: 0) }
            features[name] = MLFeatureValue(multiArray: array)
        }
        guard !features.isEmpty else { return nil }
        return try? MLDictionaryFeatureProvider(dictionary: features)
    }
}
