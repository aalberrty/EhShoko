import CoreGraphics
import CoreML
@testable import EhPageTranslation
import Foundation
import Testing

/// Hayai OCR's preparation and decoding state without its model. The expected values are the
/// publisher's `inference_onnx.py` and PIL's, worked out once; the opt-in tier reads the 316
/// truth crops with the model.
@Suite struct HayaiReaderTests {
    // MARK: The size a crop is read at

    /// Width, height, then the budget and the size the publisher's script chooses.
    @Test(arguments: [
        (40, 200, 256, 112, 560), (300, 60, 384, 672, 144), (64, 64, 256, 256, 256), (120, 118, 384, 320, 304),
        (25, 500, 384, 64, 1280), (800, 40, 384, 1280, 64), (10, 10, 128, 128, 128), (200, 900, 384, 144, 656),
        (33, 47, 128, 144, 192), (1000, 1000, 384, 304, 304),
    ])
    func aCropIsReadAtThePublishersSize(crop: (Int, Int, Int, Int, Int)) {
        let input = HayaiInput(cropWidth: crop.0, cropHeight: crop.1)
        #expect(input == HayaiInput(budget: crop.2, width: crop.3, height: crop.4))
        #expect(input.rows * input.columns <= input.budget)
        #expect(input.width % HayaiInput.patch == 0 && input.height % HayaiInput.patch == 0)
    }

    // MARK: Pixels

    /// A 7 × 5 picture whose every value differs.
    private static func picture() throws -> CGImage {
        var bytes: [UInt8] = []
        for y in 0..<5 {
            for x in 0..<7 {
                bytes += [UInt8((x * 37 + y * 11) % 256), UInt8((x * 5 + y * 53) % 256), UInt8((x * y * 29 + 7) % 256), 255]
            }
        }
        let provider = try #require(CGDataProvider(data: Data(bytes) as CFData))
        return try #require(CGImage(
            width: 7, height: 5, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 28,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        ))
    }

    /// Smaller one way and larger the other, as PIL's bilinear filter gives it, value for value.
    @Test func aCropIsResizedAsPILResizesIt() throws {
        let shrunk = try #require(HayaiPixels.resized(Self.picture(), width: 3, height: 4))
        #expect(shrunk == [
            35, 17, 13, 114, 28, 29, 193, 39, 44, 48, 79, 42, 127, 90, 124, 206, 101, 134,
            60, 141, 72, 139, 152, 120, 218, 163, 106, 73, 203, 100, 152, 214, 141, 163, 225, 136,
        ])
        let grown = try #require(HayaiPixels.resized(Self.picture(), width: 12, height: 9))
        #expect(grown.count == 12 * 9 * 3)
        #expect(grown.reduce(0) { $0 + Int($1) } == 36003)
        #expect(Array(grown[0..<3]) == [0, 0, 7])
        #expect(Array(grown[(4 * 12 + 6) * 3..<(4 * 12 + 7) * 3]) == [144, 122, 198])
        #expect(Array(grown.suffix(3)) == [10, 242, 191])
    }

    @Test func aCropOfTheRightSizeIsTakenAsItIs() throws {
        let same = try #require(HayaiPixels.resized(Self.picture(), width: 7, height: 5))
        #expect(Array(same.prefix(6)) == [0, 0, 7, 37, 5, 7])
    }

    /// The patches go in one row each, scaled to −1…1; the rows past the crop's are zero.
    @Test func thePatchesAreWrittenRowByRow() throws {
        let input = HayaiInput(budget: 128, width: 32, height: 16)
        var pixels = [UInt8](repeating: 0, count: 32 * 16 * 3)
        pixels[(0 * 32 + 16) * 3] = 255
        let array = try MLMultiArray(shape: [1, 128, 768], dataType: .float32)
        DecoderArrays.fill(array, with: 7)
        HayaiPixels.writePatches(of: pixels, input: input, into: array)
        #expect(array[0].floatValue == -1)
        #expect(array[768].floatValue == 1, "the second patch starts at the 17th pixel of the first row")
        #expect(array[2 * 768].floatValue == 0, "past the crop's two patches")
    }

    // MARK: Position embeddings

    @Test func thePositionGridIsResizedWithATriangleFilter() throws {
        let shrunk = HayaiPositions.weights(5)[1]
        let expected: [Float] = [0, 0, 0.088235, 0.186274, 0.284314, 0.245098, 0.147059, 0.04902, 0, 0, 0, 0, 0, 0, 0, 0]
        #expect(zip(shrunk, expected).allSatisfy { abs($0 - $1) < 1e-5 })
        #expect(HayaiPositions.weights(24)[1] == [0.5, 0.5] + [Float](repeating: 0, count: 14))
        #expect(HayaiPositions.weights(16).enumerated().allSatisfy { index, row in row[index] == 1 })
        #expect(throws: TextReaderError.positions) { try HayaiPositions(table: [1, 2, 3]) }
    }

    /// At the grid's own size each patch gets its own embedding.
    @Test func theEmbeddingsOfAPatchAreItsGridsAtTheGridsSize() throws {
        let table = (0..<(16 * 16 * 768)).map { Float($0 % 1000) / 1000 }
        let positions = try HayaiPositions(table: table)
        let array = try MLMultiArray(shape: [1, 384, 768], dataType: .float32)
        positions.write(for: HayaiInput(budget: 384, width: 256, height: 256), into: array)
        for (patch, d) in [(0, 0), (17, 5), (255, 767)] {
            #expect(abs(array[patch * 768 + d].floatValue - table[patch * 768 + d]) < 1e-6)
        }
        #expect(array[256 * 768].floatValue == 0)
    }

    // MARK: Text

    @Test func theBytesTableIsGPT2s() {
        let table = HayaiText.byteTable()
        #expect(table.count == 256 && Set(table.values).count == 256)
        #expect(table[UInt32(("!" as Unicode.Scalar).value)] == 0x21)
        #expect(table[0x120] == 0x20, "Ġ is the space")
        #expect(table[0x100] == 0x00)
    }

    @Test func tokensBecomeTheirBytesAsUTF8() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "HayaiReaderTests-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: url) }
        // A special token, "!", " a", the three bytes of U+3042 spelled with GPT-2's stand-ins.
        try "\n!\nĠa\nãģĤ\n".write(to: url, atomically: true, encoding: .utf8)
        let text = try HayaiText(contentsOf: url)
        #expect(text.pieces.count == 5 && text.pieces[0] == nil && text.pieces[4] == nil)
        #expect(text.text([1, 2, 3, 0, 4, 99, -1]) == "! a\u{3042}")
    }

    // MARK: Decoding

    /// Layers 2, heads 2, 8 slots of 4 values; every value of the prefill's cache says its slot.
    private static let shape = HayaiCacheShape(cache: [2, 1, 2, 8, 4])

    private static func prefill(valid: [Float]) throws -> MLDictionaryFeatureProvider {
        let keys = try MLMultiArray(shape: [2, 1, 2, 8, 4], dataType: .float32)
        let values = try MLMultiArray(shape: [2, 1, 2, 8, 4], dataType: .float32)
        for index in 0..<keys.count {
            let slot = (index / 4) % 8
            keys[index] = NSNumber(value: Float(slot + 1))
            values[index] = NSNumber(value: Float(-slot - 1))
        }
        let visible = try MLMultiArray(shape: [1, NSNumber(value: valid.count)], dataType: .float32)
        for (index, value) in valid.enumerated() { visible[index] = NSNumber(value: value) }
        return try MLDictionaryFeatureProvider(dictionary: ["k_cache": keys, "v_cache": values, "vis_valid": visible])
    }

    /// The prefill's slots, the real visual tokens and the start of the text open, the rest
    /// zero and shut; each step's keys and values then fill the next slot and open it.
    @Test func theCacheStartsWithThePrefillsSlotsAndGrowsAStepAtATime() throws {
        let state = try HayaiDecoderState(Self.shape, prefill: Self.prefill(valid: [1, 0, 1]), filled: 4)
        #expect((0..<8).map { state.mask[$0].floatValue } == [1, 0, 1, 1, 0, 0, 0, 0])
        func slot(_ array: MLMultiArray, _ slot: Int) -> [Float] {
            var values: [Float] = []
            for layer in 0..<2 {
                for head in 0..<2 {
                    let base = ((layer * 2 + head) * 8 + slot) * 4
                    for index in base..<(base + 4) { values.append(array[index].floatValue) }
                }
            }
            return values
        }
        #expect(slot(state.keys, 3) == [Float](repeating: 4, count: 16))
        #expect(slot(state.values, 0) == [Float](repeating: -1, count: 16))
        #expect(slot(state.keys, 4) == [Float](repeating: 0, count: 16), "a slot past the prefill holds zeros")

        state.prepare(token: 16001, position: 1)
        #expect(state.token[0].intValue == 16001 && state.position[0].intValue == 1)
        let new = try MLMultiArray(shape: [2, 1, 2, 1, 4], dataType: .float32)
        DecoderArrays.fill(new, with: 9)
        try state.store(keys: new, values: new)
        #expect(slot(state.keys, 4) == [Float](repeating: 9, count: 16))
        #expect(state.mask[4].floatValue == 1 && state.mask[5].floatValue == 0)
    }

    @Test func aPrefillThatDoesNotFitIsRefused() throws {
        #expect(throws: (any Error).self) { try HayaiDecoderState(Self.shape, prefill: Self.prefill(valid: [1]), filled: 4) }
        #expect(throws: (any Error).self) { try HayaiDecoderState(Self.shape, prefill: Self.prefill(valid: [1, 1, 1]), filled: 8) }
    }

    /// The padding token ends a reading as the end token does.
    @Test func paddingEndsTheText() {
        #expect(HayaiReader.ending(HayaiReader.paddingToken) == HayaiReader.endToken)
        #expect(HayaiReader.ending(42) == 42)
    }
}
