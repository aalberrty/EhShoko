import CoreML

/// The shapes of Hayai OCR's decode step, read from its description: a cache of `length` slots
/// of (layers, 1, heads, slot, width) keys and values, opened slot by slot by a 0/1 mask.
struct HayaiCacheShape: Sendable, Equatable {
    var cache: [Int]
    var cacheType: MLMultiArrayDataType
    var maskType: MLMultiArrayDataType
    var tokenShape: [Int]
    var tokenType: MLMultiArrayDataType
    var positionShape: [Int]
    var positionType: MLMultiArrayDataType

    /// The axis of `cache` that holds the slots.
    static let slotAxis = 3
    var length: Int { cache[Self.slotAxis] }

    init(cache: [Int], cacheType: MLMultiArrayDataType = .float32) {
        self.cache = cache
        self.cacheType = cacheType
        maskType = cacheType
        tokenShape = [1, 1]
        tokenType = .int32
        positionShape = [1]
        positionType = .int32
    }

    init(_ decoder: CoreMLModel) throws(ModelSignatureError) {
        let keys = try decoder.inputArray("k_cache_in", rank: 5)
        let values = try decoder.inputArray("v_cache_in", rank: 5)
        guard values.shape == keys.shape, values.type == keys.type else { throw .unexpectedShape("v_cache_in", values.shape) }
        let mask = try decoder.inputArray("past_mask", rank: 2)
        guard mask.shape == [1, keys.shape[Self.slotAxis]] else { throw .unexpectedShape("past_mask", mask.shape) }
        guard case let .multiArray(tokenShape, tokenType) = decoder.inputs["input_ids"] else { throw .missingInput("input_ids") }
        guard case let .multiArray(positionShape, positionType) = decoder.inputs["position_id"] else {
            throw .missingInput("position_id")
        }
        _ = try decoder.outputShape("k_new", rank: 5)
        _ = try decoder.outputShape("v_new", rank: 5)
        guard decoder.outputs["next"] != nil else { throw .missingOutput("next") }
        for type in [keys.type, mask.type] where type != .float16 && type != .float32 { throw .unexpectedType("k_cache_in") }
        cache = keys.shape
        cacheType = keys.type
        maskType = mask.type
        self.tokenShape = tokenShape
        self.tokenType = tokenType
        self.positionShape = positionShape
        self.positionType = positionType
    }
}

/// The decode step's inputs for one crop, changed in place from step to step. The prefill
/// fills the first slots: the crop's visual tokens, open where the prefill says they are real,
/// and the start of the text, always open. Each step's keys and values go into the next slot,
/// which is then opened.
///
/// Not `Sendable`: it lives in one read, and each step changes it only after the last
/// prediction that read it has returned.
final class HayaiDecoderState {
    let shape: HayaiCacheShape
    let token: MLMultiArray
    let position: MLMultiArray
    let mask: MLMultiArray
    let keys: MLMultiArray
    let values: MLMultiArray
    let inputs: MLDictionaryFeatureProvider
    /// The slot the next step's keys and values go into.
    private(set) var nextSlot: Int

    /// - Parameters:
    ///   - prefill: the prefill's output: `k_cache` and `v_cache` with at least `filled`
    ///     slots, and `vis_valid`, which visual token is real.
    ///   - filled: the slots the prefill fills, its visual tokens and the start of the text.
    init(_ shape: HayaiCacheShape, prefill: any MLFeatureProvider, filled: Int) throws {
        self.shape = shape
        func array(_ dimensions: [Int], _ type: MLMultiArrayDataType) throws -> MLMultiArray {
            try MLMultiArray(shape: dimensions.map { NSNumber(value: $0) }, dataType: type)
        }
        token = try array(shape.tokenShape, shape.tokenType)
        position = try array(shape.positionShape, shape.positionType)
        mask = try array([1, shape.length], shape.maskType)
        keys = try array(shape.cache, shape.cacheType)
        values = try array(shape.cache, shape.cacheType)
        // Masked slots still enter attention: they must hold zeros, not a new array's leftovers.
        for array in [token, position, mask, keys, values] { DecoderArrays.zero(array) }
        let prefillKeys = try prefill.multiArray("k_cache"), prefillValues = try prefill.multiArray("v_cache")
        let valid = try prefill.multiArray("vis_valid")
        guard filled >= 1, filled < shape.length, valid.count >= filled - 1 else {
            throw ModelSignatureError.unexpectedShape("vis_valid", valid.shape.map(\.intValue))
        }
        for slot in 0..<(filled - 1) where valid[slot].floatValue > 0.5 { DecoderArrays.set(mask, at: slot, to: 1) }
        DecoderArrays.set(mask, at: filled - 1, to: 1)
        for slot in 0..<filled {
            try DecoderArrays.copy(prefillKeys, position: slot, into: keys, at: slot, axis: HayaiCacheShape.slotAxis, name: "k_cache")
            try DecoderArrays.copy(prefillValues, position: slot, into: values, at: slot, axis: HayaiCacheShape.slotAxis, name: "v_cache")
        }
        nextSlot = filled
        inputs = try MLDictionaryFeatureProvider(dictionary: [
            "input_ids": token, "past_mask": mask, "position_id": position, "k_cache_in": keys, "v_cache_in": values
        ])
    }

    /// Sets the inputs for the step that feeds `token` at text position `step`.
    func prepare(token value: Int, position step: Int) {
        DecoderArrays.setInteger(token, value)
        DecoderArrays.setInteger(position, step)
    }

    /// Copies the step's keys and values, one slot with any strides, into the next slot of the
    /// cache and opens it.
    func store(keys newKeys: MLMultiArray, values newValues: MLMultiArray) throws {
        try DecoderArrays.copy(newKeys, position: 0, into: keys, at: nextSlot, axis: HayaiCacheShape.slotAxis, name: "k_new")
        try DecoderArrays.copy(newValues, position: 0, into: values, at: nextSlot, axis: HayaiCacheShape.slotAxis, name: "v_new")
        DecoderArrays.set(mask, at: nextSlot, to: 1)
        nextSlot += 1
    }
}
