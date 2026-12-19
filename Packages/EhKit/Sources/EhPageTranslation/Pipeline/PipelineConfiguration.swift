import CoreML
import EhModels
import Foundation

/// Where the installed files of a model set are and what each model runs on: everything
/// `PagePipeline.load(_:)` needs.
public struct PipelineConfiguration: Sendable, Equatable {
    public var modelSet: PageTranslationModelSet
    /// The detector's compiled model (`.mlmodelc`).
    public var detector: URL
    public var reader: ReaderFiles
    /// The translator's installed folder.
    public var translator: URL
    /// `nil` runs a model where the research measured it best on the phone.
    public var detectorUnits: MLComputeUnits?
    public var readerUnits: MLComputeUnits?
    public var translatorUnits: MLComputeUnits?

    public enum ReaderFiles: Sendable, Equatable {
        /// The compiled encoder and decoder and `vocab.txt`.
        case cpt2(encoder: URL, decoder: URL, vocabulary: URL)
        /// The compiled model and `nar_vocabulary_6817.json`.
        case narSmall(model: URL, vocabulary: URL)
        /// The compiled model, `hayai-pos.f32` and `hayai-vocab.txt`.
        case hayai(model: URL, positions: URL, vocabulary: URL)

        public var choice: TextReaderChoice {
            switch self {
            case .cpt2: .cpt2
            case .narSmall: .narSmall
            case .hayai: .hayai
            }
        }
    }

    public init(
        modelSet: PageTranslationModelSet, detector: URL, reader: ReaderFiles, translator: URL,
        detectorUnits: MLComputeUnits? = nil, readerUnits: MLComputeUnits? = nil,
        translatorUnits: MLComputeUnits? = nil
    ) {
        self.modelSet = modelSet
        self.detector = detector
        self.reader = reader
        self.translator = translator
        self.detectorUnits = detectorUnits
        self.readerUnits = readerUnits
        self.translatorUnits = translatorUnits
    }
}

/// How long each model of a pipeline took to load.
public struct PipelineLoadTimings: Sendable, Equatable {
    public var detector: Duration = .zero
    public var reader: Duration = .zero
    public var translator: Duration = .zero

    public init() {}
}

public enum PipelineConfigurationError: Error, Equatable {
    /// The reader's files are not those of the model set's reader.
    case readerMismatch(expected: TextReaderChoice, files: TextReaderChoice)
}

extension PagePipeline {
    /// Loads the detector, the reader and the translator of `configuration` side by side: the
    /// page on screen waits for all three.
    ///
    /// The first load of a Core ML model builds its program for the Neural Engine and takes
    /// seconds (8.7, 6.7 and about 9 on the phone); later loads take tenths of a second. The
    /// Core ML translator returns once its shortest input length and its decoder are loaded
    /// and loads the longer lengths behind.
    ///
    /// - Parameter rules: which blocks are read; by default the model set's own, so the
    ///   switch for sound effects reaches the pipeline with the models.
    public static func load(
        _ configuration: PipelineConfiguration, rules: PipelineRules? = nil
    ) async throws -> PagePipeline {
        let set = configuration.modelSet
        let rules = rules ?? PipelineRules(set)
        guard configuration.reader.choice == set.reader else {
            throw PipelineConfigurationError.readerMismatch(expected: set.reader, files: configuration.reader.choice)
        }
        let readerUnits = configuration.readerUnits ?? TextReaders.preferredComputeUnits(for: set.reader)
        var loader = PageTranslatorLoader()
        if let units = configuration.translatorUnits { loader.computeUnits = units }

        async let detector = timed {
            try await TextDetectors.load(
                set.detector, compiledModel: configuration.detector, computeUnits: configuration.detectorUnits
            )
        }
        async let reader: (model: any TextReader, took: Duration) = timed {
            switch configuration.reader {
            case let .cpt2(encoder, decoder, vocabulary):
                try await CPTReader.load(
                    encoder: encoder, decoder: decoder, vocabulary: vocabulary, computeUnits: readerUnits
                )
            case let .narSmall(model, vocabulary):
                try await NARReader.load(compiledModel: model, vocabulary: vocabulary, computeUnits: readerUnits)
            case let .hayai(model, positions, vocabulary):
                try await HayaiReader.load(
                    compiledModel: model, positions: positions, vocabulary: vocabulary, computeUnits: readerUnits
                )
            }
        }
        async let translator = timed { [loader] in
            try await loader.load(set.translator, from: configuration.translator)
        }

        let models = try await (detector, reader, translator)
        var pipeline = PagePipeline(
            detector: models.0.model, reader: models.1.model, translator: models.2.model, rules: rules
        )
        pipeline.loadTimings.detector = models.0.took
        pipeline.loadTimings.reader = models.1.took
        pipeline.loadTimings.translator = models.2.took
        return pipeline
    }

    private static func timed<Model>(
        _ load: () async throws -> Model
    ) async rethrows -> (model: Model, took: Duration) {
        let clock = ContinuousClock()
        let start = clock.now
        return (try await load(), clock.now - start)
    }
}
