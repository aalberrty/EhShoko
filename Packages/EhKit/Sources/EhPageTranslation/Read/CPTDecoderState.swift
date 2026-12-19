import CoreML

/// The shapes of the CPT decoder's inputs, read from its description: a cache of `length`
/// positions, each holding `layers` × `heads` keys and values of `width` numbers.
struct CPTCacheShape: Sendable, Equatable {
    var layers: Int
    var heads: Int
    var length: Int
    var width: Int
    var cacheType: MLMultiArrayDataType
    var maskType: MLMultiArrayDataType
    var tokenShape: [Int]
    var tokenType: MLMultiArrayDataType
    var positionShape: [Int]
    var positionType: MLMultiArrayDataType

    init(layers: Int, heads: Int, length: Int, width: Int, cacheType: MLMultiArrayDataType = .float32) {
        self.layers = layers
        self.heads = heads
        self.length = length
        self.width = width
        self.cacheType = cacheType
        maskType = cacheType
        tokenShape = [1, 1]
        tokenType = .int32
        positionShape = [1]
        positionType = .int32
    }

    init(_ decoder: CoreMLModel) throws(ModelSignatureError) {
        let keys = try decoder.inputArray("kcache", rank: 4)
        let values = try decoder.inputArray("vcache", rank: 4)
        guard values.shape == keys.shape, values.type == keys.type else { throw .unexpectedShape("vcache", values.shape) }
        let mask = try decoder.inputArray("mask", rank: 2)
        guard mask.shape == [1, keys.shape[2]] else { throw .unexpectedShape("mask", mask.shape) }
        guard case let .multiArray(tokenShape, tokenType) = decoder.inputs["token"] else { throw .missingInput("token") }
        guard case let .multiArray(positionShape, positionType) = decoder.inputs["pos"] else { throw .missingInput("pos") }
        for name in ["cross_k", "cross_v"] where decoder.inputs[name] == nil { throw .missingInput(name) }
        _ = try decoder.outputShape("k_new", rank: 4)
        _ = try decoder.outputShape("v_new", rank: 4)
        guard decoder.outputs["next"] != nil else { throw .missingOutput("next") }
        for type in [keys.type, mask.type] where type != .float16 && type != .float32 { throw .unexpectedType("kcache") }
        layers = keys.shape[0]
        heads = keys.shape[1]
        length = keys.shape[2]
        width = keys.shape[3]
        cacheType = keys.type
        maskType = mask.type
        self.tokenShape = tokenShape
        self.tokenType = tokenType
        self.positionShape = positionShape
        self.positionType = positionType
    }
}

/// The decoder's inputs for one crop, changed in place from step to step: the token and its
/// position, the mask that opens the cache one position a step, and the cache itself.
///
/// Not `Sendable`: it lives in one read, and each step changes it only after the last
/// prediction that read it has returned.
final class CPTDecoderState {
    static let closed: Float = -1e4

    let shape: CPTCacheShape
    let token: MLMultiArray
    let position: MLMultiArray
    let mask: MLMultiArray
    let keys: MLMultiArray
    let values: MLMultiArray
    let inputs: MLDictionaryFeatureProvider

    init(_ shape: CPTCacheShape, crossKeys: MLMultiArray, crossValues: MLMultiArray) throws {
        self.shape = shape
        func array(_ dimensions: [Int], _ type: MLMultiArrayDataType) throws -> MLMultiArray {
            try MLMultiArray(shape: dimensions.map { NSNumber(value: $0) }, dataType: type)
        }
        let cache = [shape.layers, shape.heads, shape.length, shape.width]
        token = try array(shape.tokenShape, shape.tokenType)
        position = try array(shape.positionShape, shape.positionType)
        mask = try array([1, shape.length], shape.maskType)
        keys = try array(cache, shape.cacheType)
        values = try array(cache, shape.cacheType)
        DecoderArrays.zero(keys)
        DecoderArrays.zero(values)
        DecoderArrays.fill(mask, with: Self.closed)
        inputs = try MLDictionaryFeatureProvider(dictionary: [
            "token": token, "pos": position, "mask": mask, "kcache": keys, "vcache": values,
            "cross_k": crossKeys, "cross_v": crossValues
        ])
    }

    /// Sets the inputs for the step at `position`, which feeds `token`: the positions before it
    /// are open.
    func prepare(token value: Int, position step: Int) throws {
        DecoderArrays.setInteger(token, value)
        DecoderArrays.setInteger(position, step)
        if step > 0 { DecoderArrays.set(mask, at: step - 1, to: 0) }
    }

    /// Copies one step's keys and values, (layers, heads, 1, width) with any strides, into
    /// position `step` of the cache.
    func store(keys newKeys: MLMultiArray, values newValues: MLMultiArray, at step: Int) throws {
        try DecoderArrays.copy(newKeys, position: 0, into: keys, at: step, axis: 2, name: "k_new")
        try DecoderArrays.copy(newValues, position: 0, into: values, at: step, axis: 2, name: "v_new")
    }
}
