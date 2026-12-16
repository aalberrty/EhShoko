#if DEBUG || HARNESS
import EhCore
import EhLlama
import EhPageTranslation
import Foundation

/// How the harness's pipeline gets a language model as its translator, and what it keeps
/// of each page a language model translates.
///
/// The loader is the app's (`PageTranslatorLoader.llamaLanguageModel`: the choice's profile,
/// llama.cpp with its measured configuration), except that `-TranslationHarnessContext`
/// replaces the profile's context, so a second context is measured without a catalog entry.
nonisolated enum TranslationHarnessLanguageModel {
    /// With `calls`, every answer of the model is kept there, the ones a cancel stopped too.
    static func loader(
        _ options: TranslationHarnessOptions, calls: TranslationHarnessCalls? = nil
    ) -> PageTranslatorLoader.LanguageModelLoader {
        let context = options.contextLength
        return PageTranslatorLoader.languageModelLoader { file, profile in
            let engine = try await LlamaGenerationEngine.load(
                modelAt: file, configuration: LlamaConfiguration(contextLength: context ?? profile.contextLength)
            )
            guard let calls else { return engine }
            return TranslationHarnessRecordingEngine(inner: engine, calls: calls)
        }
    }

    /// Whether `-TranslationHarnessContext` reaches the engine in this build.
    static let appliesContextLength = true

    /// A page's requests to the model, from `LanguageModelTranslator.translateRecording`.
    struct Page: Sendable, Codable, Equatable {
        struct Request: Sendable, Codable, Equatable {
            var lines: Int
            var sourceTokens: Int
            var promptTokens: Int
            var generatedTokens: Int
            var promptMs: Double
            var generationMs: Double
            /// How the answer ended: `endOfGeneration`, or a limit (`tokenLimit`, `contextFull`).
            var finish: String
        }

        var lines: Int
        /// Lines the answer did not have: they stay in Japanese.
        var nilLines: Int
        /// More than one means the page was split to fit the context.
        var requests: [Request]
    }
}

nonisolated extension TranslationHarnessLanguageModel {
    /// One answer of the model as the engine gave it. A page that ends keeps its answers in
    /// `Page`; a page that was cancelled keeps nothing, so a cancel's record takes these.
    struct Generation: Sendable, Codable, Equatable {
        var promptTokens: Int
        var generatedTokens: Int
        /// Evaluating the prompt, up to the stop when the stop came first.
        var promptMs: Double
        var generationMs: Double
        /// `stopped` for the answer a cancel ended: with no token generated it ended while
        /// the prompt was evaluated.
        var finish: String
    }
}

nonisolated extension TranslationHarnessLanguageModel.Generation {
    init(_ generation: TextGeneration) {
        let ms = TranslationHarnessCalls.milliseconds
        promptTokens = generation.promptTokens
        generatedTokens = generation.generatedTokens
        promptMs = ms(generation.promptDuration)
        generationMs = ms(generation.generationDuration)
        finish = String(describing: generation.finish)
    }
}

/// The engine of the harness's language model, with every answer counted.
nonisolated struct TranslationHarnessRecordingEngine: TextGenerationEngine {
    let inner: any TextGenerationEngine
    let calls: TranslationHarnessCalls

    var contextLength: Int { inner.contextLength }

    func tokenCount(of text: String) async throws -> Int {
        try await inner.tokenCount(of: text)
    }

    func generate(_ prompt: String, options: TextGenerationOptions) async throws -> TextGeneration {
        let generation = try await inner.generate(prompt, options: options)
        calls.record(TranslationHarnessLanguageModel.Generation(generation))
        return generation
    }

    func stop() {
        inner.stop()
    }
}

nonisolated extension TranslationHarnessLanguageModel.Page {
    init(_ page: LanguageModelPage) {
        let ms = TranslationHarnessCalls.milliseconds
        lines = page.lines.count
        nilLines = page.lines.filter { $0 == nil }.count
        requests = page.requests.map { request in
            Request(
                lines: request.lineIndices.count, sourceTokens: request.sourceTokens,
                promptTokens: request.generation.promptTokens, generatedTokens: request.generation.generatedTokens,
                promptMs: ms(request.generation.promptDuration), generationMs: ms(request.generation.generationDuration),
                finish: String(describing: request.generation.finish)
            )
        }
    }
}
#endif
