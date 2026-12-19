import CoreML

/// What the readers' decoders do to their arrays between steps: a step's keys and values into
/// its position of the cache, a value of the mask, the token and its position. The arrays are
/// half or single precision, with whatever strides Core ML gave them.
enum DecoderArrays {
    /// Copies position `from` of `source` along `axis` into position `to` of `cache` along the
    /// same axis. Every other axis has the same size in both, and `axis` is not the last.
    ///
    /// - Parameter name: the output named in the error when the shapes do not fit.
    static func copy(
        _ source: MLMultiArray, position from: Int, into cache: MLMultiArray, at to: Int, axis: Int, name: String
    ) throws {
        let sourceShape = source.shape.map(\.intValue), cacheShape = cache.shape.map(\.intValue)
        let rank = sourceShape.count
        guard rank >= 2, cacheShape.count == rank, axis >= 0, axis < rank - 1,
              (0..<rank).allSatisfy({ $0 == axis || sourceShape[$0] == cacheShape[$0] }),
              from >= 0, from < sourceShape[axis], to >= 0, to < cacheShape[axis]
        else { throw ModelSignatureError.unexpectedShape(name, sourceShape) }
        let sourceIsHalf = source.dataType == .float16, cacheIsHalf = cache.dataType == .float16
        guard sourceIsHalf || source.dataType == .float32 else { throw ModelSignatureError.unexpectedType(name) }
        let width = sourceShape[rank - 1]
        // Every axis but the copied one and the last: each combination of them is one row.
        let outer = (0..<(rank - 1)).filter { $0 != axis }
        let rows = outer.reduce(1) { $0 * sourceShape[$1] }
        let sourceStrides = source.strides.map(\.intValue)
        source.withUnsafeBytes { sourceBytes in
            cache.withUnsafeMutableBytes { cacheBytes, cacheStrides in
                guard let input = sourceBytes.baseAddress, let output = cacheBytes.baseAddress else { return }
                let sourceStep = sourceStrides[rank - 1], cacheStep = cacheStrides[rank - 1]

                func copyRow(_ sourceBase: Int, _ cacheBase: Int) {
                    if sourceIsHalf == cacheIsHalf, sourceStep == 1, cacheStep == 1 {
                        let size = sourceIsHalf ? 2 : 4
                        (output + cacheBase * size).copyMemory(from: input + sourceBase * size, byteCount: width * size)
                        return
                    }
                    for k in 0..<width {
                        let s = sourceBase + k * sourceStep, c = cacheBase + k * cacheStep
                        let value = sourceIsHalf
                            ? Half.toFloat(input.load(fromByteOffset: s * 2, as: UInt16.self))
                            : input.load(fromByteOffset: s * 4, as: Float.self)
                        if cacheIsHalf {
                            output.storeBytes(of: Half.fromFloat(value), toByteOffset: c * 2, as: UInt16.self)
                        } else {
                            output.storeBytes(of: value, toByteOffset: c * 4, as: Float.self)
                        }
                    }
                }

                var index = [Int](repeating: 0, count: outer.count)
                for _ in 0..<rows {
                    var sourceBase = from * sourceStrides[axis], cacheBase = to * cacheStrides[axis]
                    for (k, dimension) in outer.enumerated() {
                        sourceBase += index[k] * sourceStrides[dimension]
                        cacheBase += index[k] * cacheStrides[dimension]
                    }
                    copyRow(sourceBase, cacheBase)
                    var k = outer.count - 1
                    while k >= 0 {
                        index[k] += 1
                        if index[k] < sourceShape[outer[k]] { break }
                        index[k] = 0
                        k -= 1
                    }
                }
            }
        }
    }

    /// Sets every byte to zero. A new array's memory is not cleared, and a closed position of a
    /// cache still enters attention with a weight of zero: zero times a stale NaN or infinity
    /// (likely in half precision) is NaN.
    static func zero(_ array: MLMultiArray) {
        array.withUnsafeMutableBytes { raw, _ in _ = raw.initializeMemory(as: UInt8.self, repeating: 0) }
    }

    static func fill(_ array: MLMultiArray, with value: Float) {
        for index in 0..<array.count { set(array, at: index, to: value) }
    }

    /// Element `index` of a one-row floating-point array (a mask).
    static func set(_ array: MLMultiArray, at index: Int, to value: Float) {
        array.withUnsafeMutableBytes { raw, strides in
            let offset = index * (strides.last ?? 1)
            if array.dataType == .float16 {
                raw.storeBytes(of: Half.fromFloat(value), toByteOffset: offset * 2, as: UInt16.self)
            } else {
                raw.storeBytes(of: value, toByteOffset: offset * 4, as: Float.self)
            }
        }
    }

    /// The single element of a token or position array.
    static func setInteger(_ array: MLMultiArray, _ value: Int) {
        if array.dataType == .int32 {
            array.withUnsafeMutableBytes { raw, _ in raw.storeBytes(of: Int32(value), as: Int32.self) }
        } else {
            array[0] = NSNumber(value: value)
        }
    }

    /// A decoder's choice: its argmax, as an integer of any type.
    static func token(_ array: MLMultiArray) throws -> Int {
        guard array.count > 0 else { throw ModelSignatureError.unexpectedShape("next", array.shape.map(\.intValue)) }
        switch array.dataType {
        case .int32:
            return array.withUnsafeBytes { Int($0.load(as: Int32.self)) }
        default:
            return array[0].intValue
        }
    }
}
