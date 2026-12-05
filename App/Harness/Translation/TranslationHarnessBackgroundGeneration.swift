#if DEBUG || HARNESS
import EhLlama
import Foundation

/// A language model generating without a pause, so that what the app does meanwhile can be
/// measured: the reader harness turns pages over it (`-ReaderHarnessLanguageModel`).
///
/// Each answer is shaped like a page's request: a prompt of some three hundred tokens is
/// evaluated, then two hundred tokens are generated, whatever the model would say (its end
/// token is ignored). The text is plain English, so it measures the load and nothing of
/// what a translation is.
nonisolated final class TranslationHarnessBackgroundGeneration: Sendable {
    struct Record: Sendable, Equatable {
        var loadMs: Double
        var seconds: Double = 0
        var answers = 0
        var promptTokens = 0
        var generatedTokens = 0
        /// Why generating ended by itself, if it did.
        var failure: String?
    }

    private let engine: LlamaEngine
    private let loadMs: Double
    private let task: Task<Record, Never>

    /// Loads the file as the app does (every layer on the GPU of a device) and starts
    /// generating.
    static func start(file: URL, contextLength: Int = 1_024) async throws -> TranslationHarnessBackgroundGeneration {
        let clock = ContinuousClock()
        let start = clock.now
        let engine = try await LlamaEngine.load(
            modelAt: file, configuration: LlamaConfiguration(contextLength: contextLength)
        )
        let prompt = try await engine.tokenize(prompt(sentences: 30), addingSpecial: false, parsingSpecial: false)
        let loadMs = TranslationHarnessCalls.milliseconds(clock.now - start)
        return TranslationHarnessBackgroundGeneration(engine: engine, prompt: prompt, loadMs: loadMs)
    }

    private init(engine: LlamaEngine, prompt: [LlamaToken], loadMs: Double) {
        self.engine = engine
        self.loadMs = loadMs
        // The priority the service gives a page's model work, so the turns compete with what
        // a translation in work would be.
        task = Task.detached(priority: .utility) {
            var record = Record(loadMs: loadMs)
            let clock = ContinuousClock()
            let start = clock.now
            let options = LlamaGenerationOptions(maxTokens: 200, sampling: .greedy, ignoresEndOfGeneration: true)
            while !Task.isCancelled {
                do {
                    let answer = try await engine.generate(prompt: prompt, options: options)
                    record.answers += 1
                    record.promptTokens += answer.promptTokenCount
                    record.generatedTokens += answer.tokens.count
                } catch {
                    record.failure = String(describing: error)
                    break
                }
            }
            record.seconds = TranslationHarnessCalls.milliseconds(clock.now - start) / 1_000
            return record
        }
    }

    /// Ends the answer in work within one token, frees the model and says what was generated.
    func stop() async -> Record {
        task.cancel()
        let record = await task.value
        await engine.unload()
        return record
    }

    /// Plain sentences, about ten tokens each.
    static func prompt(sentences: Int) -> String {
        String(repeating: "The quick brown fox jumps over the lazy dog. ", count: sentences)
    }
}
#endif
