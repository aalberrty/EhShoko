import Foundation
import Testing
@testable import EhCore

/// The writer of a package's weight file, read back by the format's description.
@Suite struct WeightBlobWriterTests {
    private let scratch: BuildScratch

    init() throws {
        scratch = try BuildScratch()
    }

    /// Writes blocks of these values, each in the pieces given, and returns the file.
    private func file(_ blocks: [[UInt16]], pieces: Int = 1) throws -> Data {
        let url = scratch.url("weight.bin")
        let writer = try WeightBlobWriter(url: url, blockCount: blocks.count)
        for block in blocks {
            try writer.beginBlock(byteCount: block.count * 2)
            let size = max(1, (block.count + pieces - 1) / pieces)
            for start in stride(from: 0, to: block.count, by: size) {
                try writer.append(Array(block[start..<min(start + size, block.count)]))
            }
        }
        #expect(try writer.finish() == WeightBlobWriter.fileSize(ofBlocks: blocks.map { $0.count * 2 }))
        return try Data(contentsOf: url)
    }

    private func values(_ count: Int, from first: UInt16) -> [UInt16] {
        (0..<count).map { first &+ UInt16(truncatingIfNeeded: $0) }
    }

    @Test func aFileWithoutBlocksIsItsHeader() throws {
        defer { scratch.remove() }
        let data = try file([])

        #expect(data == Data([0, 0, 0, 0, 2, 0, 0, 0]) + Data(count: 56))
    }

    /// The first block of a file, byte for byte: the header with the count and the
    /// version, the record with the marker, the type of 16-bit floats, the size in bytes and
    /// where the data starts, then the data.
    @Test func aBlockIsItsRecordAndItsData() throws {
        defer { scratch.remove() }
        let data = try file([[0x3C00, 0xBC00, 0x0001]])

        var expected = Data([1, 0, 0, 0, 2, 0, 0, 0]) + Data(count: 56)
        expected += Data([0xEF, 0xBE, 0xAD, 0xDE, 1, 0, 0, 0])
        expected += Data([6, 0, 0, 0, 0, 0, 0, 0])
        expected += Data([128, 0, 0, 0, 0, 0, 0, 0])
        expected += Data(count: 40)
        expected += Data([0x00, 0x3C, 0x00, 0xBC, 0x01, 0x00])
        #expect(data == expected)
    }

    /// Every record starts on a 64-byte boundary, whatever the block before it held, and
    /// nothing follows the last block.
    @Test(arguments: [0, 1, 31, 32, 33, 64, 1000])
    func recordsAreAlignedAndTheGapsAreZero(count: Int) throws {
        defer { scratch.remove() }
        let blocks = [values(count, from: 0x1000), values(5, from: 0x2000), values(count, from: 0x3000)]

        let records = try WeightFileSample.records(of: file(blocks))

        #expect(records.map(\.values) == blocks)
        #expect(records.allSatisfy { $0.offset.isMultiple(of: 64) && $0.type == 1 })
    }

    /// A block comes in pieces, and the pieces are gathered before they reach the disk: a
    /// block larger than what is gathered must still be whole.
    @Test func aBlockWrittenInPiecesIsTheSameFile() throws {
        defer { scratch.remove() }
        let large = values(WeightBlobWriter.bufferSize + 12345, from: 7)
        let blocks = [values(100, from: 1), large, values(3, from: 9)]

        let whole = try file(blocks)
        let pieces = try file(blocks, pieces: 7)

        #expect(whole == pieces)
        #expect(try WeightFileSample.records(of: whole).map(\.values) == blocks)
    }

    // MARK: What a wrong recipe would do

    @Test func aBlockLongerThanItSaidIsRefused() throws {
        defer { scratch.remove() }
        let writer = try WeightBlobWriter(url: scratch.url("weight.bin"), blockCount: 1)
        try writer.beginBlock(byteCount: 4)

        #expect(throws: ModelBuildError.self) { try writer.append([1, 2, 3]) }
    }

    @Test func aBlockShorterThanItSaidIsRefused() throws {
        defer { scratch.remove() }
        let writer = try WeightBlobWriter(url: scratch.url("weight.bin"), blockCount: 2)
        try writer.beginBlock(byteCount: 4)
        try writer.append([1])

        #expect(throws: ModelBuildError.self) { try writer.beginBlock(byteCount: 2) }
        #expect(throws: ModelBuildError.self) { try writer.finish() }
    }

    @Test func moreOrFewerBlocksThanAnnouncedAreRefused() throws {
        defer { scratch.remove() }
        let writer = try WeightBlobWriter(url: scratch.url("weight.bin"), blockCount: 1)

        #expect(throws: ModelBuildError.self) { try writer.finish() }
        try writer.beginBlock(byteCount: 0)
        #expect(throws: ModelBuildError.self) { try writer.beginBlock(byteCount: 0) }
        #expect(try writer.finish() == 128)
    }

    /// The file of the made-up recipe is the one the reference writes.
    @Test func theFileIsTheOneTheReferenceWrites() throws {
        defer { scratch.remove() }
        let data = try file(ModelRecipeVectors.blocks)

        #expect(data.count == ModelRecipeVectors.weightFileSize)
        #expect(BuildSamples.sha256(data) == ModelRecipeVectors.weightFileSHA256)
    }
}
