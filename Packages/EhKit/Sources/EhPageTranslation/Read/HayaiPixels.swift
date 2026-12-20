import CoreGraphics
import CoreML
import Foundation

/// Hayai OCR's prefill inputs for one crop, as the publisher's `inference_onnx.py` makes them:
/// the crop resized as PIL's bilinear filter resizes, cut into 16 × 16 patches scaled to −1…1,
/// and the model's 16 × 16 grid of position embeddings resized to the patches' grid.
///
/// The resize is not `BilinearResize`, which is OpenCV's two-tap filter: PIL widens its
/// triangle when it shrinks, so a crop brought down to its patches is averaged over every pixel
/// it covers, and the model was trained on that. The arithmetic is the research reader's,
/// which read every truth crop as the ONNX files do.
enum HayaiPixels {
    /// Red, green and blue of `crop` resized to `width` × `height`; `nil` when the crop cannot
    /// be drawn. The crop is drawn in its own colour space, so its values are not converted.
    static func resized(_ crop: CGImage, width: Int, height: Int) -> [UInt8]? {
        let sourceWidth = crop.width, sourceHeight = crop.height
        guard sourceWidth > 0, sourceHeight > 0, width > 0, height > 0 else { return nil }
        var source = [UInt8](repeating: 0, count: sourceWidth * sourceHeight * 4)
        let drawn = source.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(
                data: raw.baseAddress, width: sourceWidth, height: sourceHeight, bitsPerComponent: 8,
                bytesPerRow: sourceWidth * 4, space: PageBitmap.colorSpace(for: crop),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) else { return false }
            context.draw(crop, in: CGRect(x: 0, y: 0, width: sourceWidth, height: sourceHeight))
            return true
        }
        guard drawn else { return nil }
        guard width != sourceWidth || height != sourceHeight else {
            return source.enumerated().filter { $0.offset % 4 != 3 }.map(\.element)
        }
        // Horizontally, then vertically, each pass rounded to bytes, as PIL does. A pass that
        // keeps its size has one tap of weight one.
        let columns = weights(output: width, input: sourceWidth)
        var middle = [UInt8](repeating: 0, count: width * sourceHeight * 3)
        for y in 0..<sourceHeight {
            for x in 0..<width {
                let (first, taps) = columns[x]
                for channel in 0..<3 {
                    var sum: Float = 0
                    for (k, weight) in taps.enumerated() {
                        sum += weight * Float(source[(y * sourceWidth + first + k) * 4 + channel])
                    }
                    middle[(y * width + x) * 3 + channel] = byte(sum)
                }
            }
        }
        let rows = weights(output: height, input: sourceHeight)
        var output = [UInt8](repeating: 0, count: width * height * 3)
        for y in 0..<height {
            let (first, taps) = rows[y]
            for x in 0..<width {
                for channel in 0..<3 {
                    var sum: Float = 0
                    for (k, weight) in taps.enumerated() {
                        sum += weight * Float(middle[((first + k) * width + x) * 3 + channel])
                    }
                    output[(y * width + x) * 3 + channel] = byte(sum)
                }
            }
        }
        return output
    }

    private static func byte(_ value: Float) -> UInt8 {
        UInt8(max(0, min(255, value.rounded())))
    }

    /// PIL's bilinear taps for each output position: the first input index and the weights,
    /// a triangle as wide as the scale when shrinking, normalised to one.
    static func weights(output: Int, input: Int) -> [(first: Int, weights: [Float])] {
        let scale = Double(input) / Double(output)
        let support = max(scale, 1)
        return (0..<output).map { position in
            let centre = (Double(position) + 0.5) * scale
            let low = max(Int(centre - support + 0.5), 0), high = min(Int(centre + support + 0.5), input)
            var taps = (low..<high).map { j in Float(max(0, 1 - abs((Double(j) - centre + 0.5) / support))) }
            let sum = taps.reduce(0, +)
            if sum > 0 { taps = taps.map { $0 / sum } }
            return (low, taps)
        }
    }

    /// Writes the patches of `pixels` (the crop at the input's size) into `array`, one row of
    /// 16 × 16 × 3 values a patch, row by row, each value scaled to −1…1. Rows past the crop's
    /// patches are zero.
    static func writePatches(of pixels: [UInt8], input: HayaiInput, into array: MLMultiArray) {
        let patch = HayaiInput.patch, features = patch * patch * 3
        writeFloats(array) { set in
            for row in 0..<input.rows {
                for column in 0..<input.columns {
                    let base = (row * input.columns + column) * features
                    var k = 0
                    for y in 0..<patch {
                        for x in 0..<patch {
                            let offset = ((row * patch + y) * input.width + column * patch + x) * 3
                            for channel in 0..<3 {
                                set(base + k, Float(pixels[offset + channel]) * (2 / 255) - 1)
                                k += 1
                            }
                        }
                    }
                }
            }
        }
    }

    /// Zeroes `array` (a half- or single-precision multi-array, laid out contiguously) and
    /// calls `body` with a function that sets its element `index` to a value.
    static func writeFloats(_ array: MLMultiArray, _ body: ((_ index: Int, _ value: Float) -> Void) -> Void) {
        DecoderArrays.zero(array)
        array.withUnsafeMutableBytes { raw, _ in
            if array.dataType == .float16 {
                let half = raw.bindMemory(to: UInt16.self)
                body { half[$0] = Half.fromFloat($1) }
            } else {
                let single = raw.bindMemory(to: Float.self)
                body { single[$0] = $1 }
            }
        }
    }
}

/// Hayai OCR's position embeddings: a 16 × 16 grid of 768 values (`hayai-pos.f32`, raw
/// little-endian single precision), resized for each crop to its grid of patches with an
/// antialiased triangle filter, as the publisher's script does.
struct HayaiPositions: Sendable {
    static let side = 16
    static let width = 768
    let table: [Float]

    init(table: [Float]) throws(TextReaderError) {
        guard table.count == Self.side * Self.side * Self.width else { throw .positions }
        self.table = table
    }

    init(contentsOf url: URL) throws {
        let data = try Data(contentsOf: url)
        guard data.count % 4 == 0 else { throw TextReaderError.positions }
        try self.init(table: data.withUnsafeBytes { raw in
            (0..<(data.count / 4)).map { Float(bitPattern: UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self))) }
        })
    }

    /// The weights from the grid's 16 positions to each of `count` positions.
    static func weights(_ count: Int) -> [[Float]] {
        let scale = Float(side) / Float(count), inverse: Float = scale > 1 ? 1 / scale : 1
        return (0..<count).map { position in
            let centre = scale * (Float(position) + 0.5)
            let taps = (0..<side).map { j in max(0, 1 - abs(Float(j) + 0.5 - centre) * inverse) }
            let sum = max(taps.reduce(0, +), 1e-12)
            return taps.map { $0 / sum }
        }
    }

    /// Writes the embeddings of the input's grid into `array`, one row a patch; rows past the
    /// crop's patches are zero.
    func write(for input: HayaiInput, into array: MLMultiArray) {
        let side = Self.side, width = Self.width
        let down = Self.weights(input.rows), across = Self.weights(input.columns)
        var row = [Float](repeating: 0, count: width)
        table.withUnsafeBufferPointer { table in
            HayaiPixels.writeFloats(array) { set in
                for i in 0..<input.rows {
                    for j in 0..<input.columns {
                        for d in 0..<width { row[d] = 0 }
                        for y in 0..<side where down[i][y] > 0 {
                            for x in 0..<side where across[j][x] > 0 {
                                let weight = down[i][y] * across[j][x], base = (y * side + x) * width
                                for d in 0..<width { row[d] += weight * table[base + d] }
                            }
                        }
                        let patch = i * input.columns + j
                        for d in 0..<width { set(patch * width + d, row[d]) }
                    }
                }
            }
        }
    }
}
