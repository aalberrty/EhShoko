import CoreGraphics
import CoreML
import EhModels
import Foundation

/// Hayai OCR v2.7 Supernova, as converted by the research: one Core ML package with a prefill
/// function for each patch budget (`prefill128` … `prefill384`), from the crop's patches to the
/// first token and the decoder's cache of its visual tokens, and a `decode` function, one
/// greedy step over a cache of fixed length that this type keeps. Greedy decoding until the
/// end of the text or 128 tokens, then byte-level BPE.
///
/// It runs on the graphics chip: on the Neural Engine it read 268 of the 316 truth crops as the
/// Mac does, on the graphics chip all of them.
public struct HayaiReader: TextReader {
    static let beginToken = 16001
    static let endToken = 16002
    static let paddingToken = 16000
    static let maximumTokens = 128
    static let patchFeatures = HayaiInput.patch * HayaiInput.patch * 3

    let prefills: [Int: CoreMLModel]
    let decoder: CoreMLModel
    let cache: HayaiCacheShape
    let positions: HayaiPositions
    let text: HayaiText

    /// Loads the five functions of the compiled model (`.mlmodelc`), one after another, the
    /// position embeddings (`hayai-pos.f32`) and the vocabulary (`hayai-vocab.txt`).
    public static func load(
        compiledModel url: URL, positions positionsURL: URL, vocabulary: URL, computeUnits: MLComputeUnits
    ) async throws -> HayaiReader {
        var prefills: [Int: CoreMLModel] = [:]
        for budget in HayaiInput.budgets {
            let prefill = try await CoreMLModel.load(contentsOf: url, computeUnits: computeUnits, functionName: "prefill\(budget)")
            for name in ["pixel_values", "pos_embeds"] {
                let input = try prefill.inputArray(name, rank: 3)
                guard input.shape == [1, budget, patchFeatures] else { throw ModelSignatureError.unexpectedShape(name, input.shape) }
            }
            guard prefill.inputs["spatial_shapes"] != nil else { throw ModelSignatureError.missingInput("spatial_shapes") }
            for name in ["k_cache", "v_cache", "vis_valid", "next"] where prefill.outputs[name] == nil {
                throw ModelSignatureError.missingOutput(name)
            }
            prefills[budget] = prefill
        }
        let decoder = try await CoreMLModel.load(contentsOf: url, computeUnits: computeUnits, functionName: "decode")
        let cache = try HayaiCacheShape(decoder)
        guard HayaiInput.budgets.allSatisfy({ $0 / 2 + maximumTokens <= cache.length }) else {
            throw ModelSignatureError.unexpectedShape("k_cache_in", cache.cache)
        }
        let positions = try HayaiPositions(contentsOf: positionsURL)
        let text = try HayaiText(contentsOf: vocabulary)
        guard text.pieces.count > beginToken else { throw TextReaderError.vocabulary }
        return HayaiReader(prefills: prefills, decoder: decoder, cache: cache, positions: positions, text: text)
    }

    public func read(_ crop: CGImage) async throws -> String {
        try await tokens(crop).text
    }

    /// The tokens and their text; the tests compare both with the research's.
    func tokens(_ crop: CGImage) async throws -> (tokens: [Int], text: String) {
        try Task.checkCancellation()
        guard crop.width > 0, crop.height > 0 else { return ([], "") }
        let input = HayaiInput(cropWidth: crop.width, cropHeight: crop.height)
        guard let prefill = prefills[input.budget] else { throw ModelSignatureError.missingInput("prefill\(input.budget)") }
        let prefilled = try await prefill.prediction(prefillInputs(crop, input: input, model: prefill))
        // The visual tokens are half the budget; the start of the text takes the slot after them.
        let state = try HayaiDecoderState(cache, prefill: prefilled, filled: input.budget / 2 + 1)
        let first = try DecoderArrays.token(prefilled.multiArray("next"))
        let decoding = GreedyDecoding(start: Self.beginToken, end: Self.endToken, maximumSteps: Self.maximumTokens)
        let tokens = try await decoding.run { token, position in
            // The prefill has chosen the first token; each step after it feeds the last one.
            guard position > 0 else { return Self.ending(first) }
            state.prepare(token: token, position: position)
            let output = try await decoder.prediction(from: state.inputs)
            try state.store(keys: output.multiArray("k_new"), values: output.multiArray("v_new"))
            return Self.ending(try DecoderArrays.token(output.multiArray("next")))
        }
        return (tokens, text.text(tokens))
    }

    /// The padding token ends the text as the end token does.
    static func ending(_ token: Int) -> Int {
        token == paddingToken ? endToken : token
    }

    private func prefillInputs(_ crop: CGImage, input: HayaiInput, model: CoreMLModel) throws -> [String: MLFeatureValue] {
        guard let pixels = HayaiPixels.resized(crop, width: input.width, height: input.height) else {
            throw ModelInputBufferError.context
        }
        func array(_ name: String) throws -> MLMultiArray {
            let type = try model.inputArray(name, rank: 3).type
            return try MLMultiArray(shape: [1, NSNumber(value: input.budget), NSNumber(value: Self.patchFeatures)], dataType: type)
        }
        let patches = try array("pixel_values"), embeddings = try array("pos_embeds")
        HayaiPixels.writePatches(of: pixels, input: input, into: patches)
        positions.write(for: input, into: embeddings)
        let shapes = try MLMultiArray(shape: [1, 2], dataType: .int32)
        shapes.withUnsafeMutableBytes { raw, _ in
            let values = raw.bindMemory(to: Int32.self)
            values[0] = Int32(input.rows)
            values[1] = Int32(input.columns)
        }
        return [
            "pixel_values": MLFeatureValue(multiArray: patches), "pos_embeds": MLFeatureValue(multiArray: embeddings),
            "spatial_shapes": MLFeatureValue(multiArray: shapes)
        ]
    }
}
