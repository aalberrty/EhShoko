#if DEBUG || HARNESS
import EhCore
import EhLlama
import EhModels
import EhPageTranslation
import Foundation

/// The `load` run of a language model's file.
extension TranslationHarnessRun {
    /// The file of `-TranslationHarnessModelFile` loaded alone, twice in this process, as the
    /// translator of `-TranslationHarnessTranslator` loads it. The first load has llama.cpp's
    /// own start and Metal's in it; the second is what a reader opened again pays. After each
    /// load a short answer is generated, because the GPU's programs are made in the first
    /// one, and the model is let go: what is left a second later is kept as a round.
    func runLanguageModelLoads(file path: String) async throws {
        let choice = options.modelSet.translator
        guard let profile = LanguageModelProfile(choice) else {
            throw TranslationHarnessError("\(choice.rawValue) is not a language model")
        }
        let file = TranslationHarnessOptions.containerURL(path)
        let configuration = LlamaConfiguration(contextLength: options.contextLength ?? profile.contextLength)
        let ms = TranslationHarnessCalls.milliseconds
        for (round, name) in ["first", "again"].enumerated() {
            guard !isPastDeadline else {
                result.stoppedBecause = "time limit before the load called \(name)"
                break
            }
            await say("loading \(choice.rawValue), \(name)")
            let opened = secondsSinceStart
            let start = clock.now
            var load = TranslationHarnessResult.Load(
                what: "\(choice.rawValue)/\(name)", atS: opened, ms: 0, units: "llama.cpp"
            )
            do {
                let engine = try await LlamaGenerationEngine.load(modelAt: file, configuration: configuration)
                load.ms = ms(clock.now - start)
                load.memory = sampler.now()
                if result.languageModel == nil {
                    result.languageModel = TranslationHarnessResult.LanguageModel(
                        translator: choice.rawValue, file: path, fileBytes: Self.size(of: file), info: engine.info,
                        systemInfo: try? await engine.systemInfo
                    )
                }
                let answer = try await engine.generate(
                    TranslationHarnessBackgroundGeneration.prompt(sentences: 8),
                    options: TextGenerationOptions(maxTokens: 16, sampling: TextSampling(temperature: 0))
                )
                load.parts = [
                    "firstPromptMs": ms(answer.promptDuration), "firstPromptTokens": Double(answer.promptTokens),
                    "firstGenerationMs": ms(answer.generationDuration),
                    "firstGeneratedTokens": Double(answer.generatedTokens)
                ]
                await engine.unload()
            } catch {
                load.ms = ms(clock.now - start)
                load.failed = String(describing: error)
            }
            result.loads.append(load)
            var record = TranslationHarnessResult.Round(round: round + 1, openedAtS: opened, closedAtS: secondsSinceStart)
            try? await Task.sleep(for: .seconds(1))
            record.afterClose.append(.init(afterS: 1, memory: sampler.now()))
            result.rounds.append(record)
            await write()
            if load.failed != nil { break }
        }
    }

    nonisolated static func size(of file: URL) -> Int? {
        (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
    }
}

nonisolated extension TranslationHarnessResult {
    /// What llama.cpp says about the file it loaded.
    struct LanguageModel: Codable, Sendable {
        var translator: String
        var file: String
        var fileBytes: Int?
        /// llama.cpp's one-line description.
        var summary: String
        var parameterCount: UInt64
        var weightBytes: UInt64
        /// The context the engine has, which llama.cpp may have rounded up.
        var contextLength: Int
        var trainedContextLength: Int
        var vocabularySize: Int
        /// What llama.cpp was built with and found on the device (Metal).
        var systemInfo: String?
    }
}

nonisolated extension TranslationHarnessResult.LanguageModel {
    init(translator: String, file: String, fileBytes: Int?, info: LlamaModelInfo, systemInfo: String?) {
        self.init(
            translator: translator, file: file, fileBytes: fileBytes, summary: info.summary,
            parameterCount: info.parameterCount, weightBytes: info.weightBytes, contextLength: info.contextLength,
            trainedContextLength: info.trainedContextLength, vocabularySize: info.vocabularySize, systemInfo: systemInfo
        )
    }
}
#endif
