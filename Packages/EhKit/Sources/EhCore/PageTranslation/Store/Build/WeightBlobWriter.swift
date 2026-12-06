import Foundation

// The numbers of a block are written from memory, so a 16-bit pattern is in the file as the
// host holds it. Every platform the app runs on is little-endian, as the format is.
#if _endian(big)
#error("WeightBlobWriter writes 16-bit values in the host's byte order, which must be little-endian")
#endif

/// Writes the weight file of a Core ML package (`weights/weight.bin`), block by block.
///
/// The format (coremltools 8.3, `MILBlob/Blob/StorageFormat.hpp`): a 64-byte header holding
/// the number of blocks and the version 2, then for each block a 64-byte record (a marker,
/// the type, the size in bytes, where the data begins) and its data. Every record starts on
/// a 64-byte boundary and every unused byte is zero; nothing follows the last block.
///
/// The number of blocks and the size of each are said before the data, so nothing is ever
/// gone back to, and a block that turns out longer or shorter than announced is an error.
///
/// Used by one task at a time.
final class WeightBlobWriter {
    static let alignment = 64
    static let marker: UInt32 = 0xDEAD_BEEF
    static let version: UInt32 = 2
    /// The type of a block of 16-bit floats, the only one a recipe makes.
    static let float16: UInt32 = 1
    /// Writes are gathered up to this size: most blocks are far smaller.
    static let bufferSize = 1 << 20

    private let handle: FileHandle
    private var pending: [UInt8] = []
    /// Where the next byte goes.
    private var position = 0
    private var blocksLeft: Int
    private var bytesLeftInBlock = 0

    init(url: URL, blockCount: Int) throws {
        guard blockCount >= 0, blockCount <= Int(UInt32.max) else {
            throw ModelBuildError.invalidRecipe("\(blockCount) blocks")
        }
        guard FileManager.default.createFile(atPath: url.path(percentEncoded: false), contents: nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        handle = try FileHandle(forWritingTo: url)
        blocksLeft = blockCount
        pending.reserveCapacity(Self.bufferSize)
        append(UInt32(blockCount))
        append(Self.version)
        appendZeros(Self.alignment - 8)
    }

    deinit {
        try? handle.close()
    }

    /// The size of the file that holds blocks of these sizes in bytes.
    static func fileSize(ofBlocks byteCounts: [Int]) -> Int {
        byteCounts.reduce(alignment) { size, bytes in
            aligned(size) + alignment + bytes
        }
    }

    private static func aligned(_ position: Int) -> Int {
        (position + alignment - 1) / alignment * alignment
    }

    /// Starts a block of `byteCount` bytes of 16-bit floats.
    func beginBlock(byteCount: Int) throws {
        guard bytesLeftInBlock == 0 else {
            throw ModelBuildError.invalidRecipe("a block ended \(bytesLeftInBlock) bytes short of its size")
        }
        guard blocksLeft > 0, byteCount >= 0 else {
            throw ModelBuildError.invalidRecipe("more blocks than were announced")
        }
        blocksLeft -= 1
        appendZeros(Self.aligned(position) - position)
        append(Self.marker)
        append(Self.float16)
        append(UInt64(byteCount))
        append(UInt64(position + Self.alignment - 16))
        // The number of unused bits, which only types smaller than a byte have, and four
        // words that are kept for later.
        appendZeros(Self.alignment - 24)
        bytesLeftInBlock = byteCount
        try flushIfFull()
    }

    /// Appends values to the block that was started.
    func append(_ values: [UInt16]) throws {
        let byteCount = values.count * MemoryLayout<UInt16>.size
        guard byteCount <= bytesLeftInBlock else {
            throw ModelBuildError.invalidRecipe("a block is longer than its size")
        }
        values.withUnsafeBytes { pending.append(contentsOf: $0) }
        position += byteCount
        bytesLeftInBlock -= byteCount
        try flushIfFull()
    }

    /// Writes what is left and closes the file. Returns its size.
    func finish() throws -> Int {
        guard bytesLeftInBlock == 0, blocksLeft == 0 else {
            throw ModelBuildError.invalidRecipe("the weight file ended with \(blocksLeft) blocks missing")
        }
        try flush()
        try handle.close()
        return position
    }

    private func append<Value: FixedWidthInteger>(_ value: Value) {
        withUnsafeBytes(of: value.littleEndian) { pending.append(contentsOf: $0) }
        position += MemoryLayout<Value>.size
    }

    private func appendZeros(_ count: Int) {
        pending.append(contentsOf: repeatElement(0, count: count))
        position += count
    }

    private func flushIfFull() throws {
        if pending.count >= Self.bufferSize { try flush() }
    }

    private func flush() throws {
        guard !pending.isEmpty else { return }
        let descriptor = handle.fileDescriptor
        // By the system's own call, from the one buffer: nothing else comes to hold the bytes.
        try pending.withUnsafeBytes { bytes in
            var done = 0
            while done < bytes.count {
                let written = write(descriptor, bytes.baseAddress.map { $0 + done }, bytes.count - done)
                if written < 0, errno == EINTR { continue }
                guard written > 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
                done += written
            }
        }
        pending.removeAll(keepingCapacity: true)
    }
}
