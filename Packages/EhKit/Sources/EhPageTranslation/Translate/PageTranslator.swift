import CoreML
import EhModels
import Foundation

/// Translates the Japanese of one page into Chinese. Every translator the user can choose sits
/// behind this protocol, so the pipeline knows none of them.
public protocol PageTranslator: Sendable {
    /// The lines of one page in, one result for each line out, in the same order. `nil` means
    /// the model returned nothing usable for that line; the block then stays as it is.
    ///
    /// Throws `CancellationError` when the calling task is cancelled between two lines.
    func translate(_ lines: [String]) async throws -> [String?]

    /// Returns once everything the translator loads behind its first use is loaded: the Core ML
    /// translator's longer input lengths. A warm-up waits for it, so the reader pays no part
    /// of the first load.
    func finishLoading() async throws
}

extension PageTranslator {
    /// Most translators load everything before they are handed out.
    public func finishLoading() async throws {}
}

/// How a `TranslatorChoice` becomes a translator.
public struct PageTranslatorLoader: Sendable {
    /// Compute units for the Core ML translator. The Neural Engine is the measured best on the
    /// phone; a Mac without one runs the same setting on its CPU.
    public var computeUnits: MLComputeUnits

    public init(computeUnits: MLComputeUnits = .cpuAndNeuralEngine) {
        self.computeUnits = computeUnits
    }

    /// Loads the translator `choice` names from the release's folder at `location`, with the
    /// models compiled into `coreml/` (`JMTFiles`).
    ///
    /// Returns once its shortest input length and its decoder are loaded; the longer input
    /// lengths follow at low priority.
    public func load(_ choice: TranslatorChoice, from location: URL) async throws -> any PageTranslator {
        switch choice {
        case .jmtFast1: try await JMTTranslator.load(files: JMTFiles(root: location), computeUnits: computeUnits)
        }
    }
}
