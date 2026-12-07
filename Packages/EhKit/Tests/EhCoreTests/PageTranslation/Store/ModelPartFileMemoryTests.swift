import Darwin
import Foundation
import Testing
@testable import EhCore

/// What putting a large file together holds in memory: a part file is hashed again from
/// its start when a download goes on, and each range is read into it block by block.
///
/// The blocks a file handle gives stay alive until a pool is emptied. Without a pool for
/// each block they add up to everything that was read: 386 MB for a part file of 384 MB,
/// measured here before the pools were added, and 6 MB with them. The memory is the whole
/// process's, and other tests run beside these, so the limit is half of what is read: far
/// above what the other tests take in a second or two, far below what the blocks would.
@Suite(.serialized) struct ModelPartFileMemoryTests {
    private static let megabyte: Int64 = 1 << 20
    private static let read: Int64 = 512
    private static let limit: Int64 = 256

    /// The memory the process holds now, as the system counts it against an app's limit.
    private static func footprint() -> Int64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Int64(info.phys_footprint) : 0
    }

    /// A file of zeros that takes no room on disk until it is read.
    private static func sparseFile(_ url: URL, megabytes: Int64) throws {
        FileManager.default.createFile(atPath: url.path(percentEncoded: false), contents: nil)
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: UInt64(megabytes * megabyte))
        try handle.close()
    }

    @Test func hashingAPartFileAgainHoldsNoMoreThanAFewBlocks() throws {
        let folder = StoreSamples.temporaryFolder()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "model.gguf.part")
        try Self.sparseFile(url, megabytes: Self.read)

        let before = Self.footprint()
        let part = try ModelPartFile(url: url, chunkSize: 32 * Self.megabyte, fileSize: 1024 * Self.megabyte)
        let after = Self.footprint()
        part.close()

        #expect(part.length == Self.read * Self.megabyte)
        #expect(after - before < Self.limit * Self.megabyte, "\((after - before) / Self.megabyte) MB more")
    }

    @Test func appendingRangesHoldsNoMoreThanAFewBlocks() throws {
        let folder = StoreSamples.temporaryFolder()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let chunk = folder.appending(path: "model.gguf.chunk-0")
        try Self.sparseFile(chunk, megabytes: 32)
        let part = try ModelPartFile(
            url: folder.appending(path: "model.gguf.part"), chunkSize: 32 * Self.megabyte, fileSize: 1024 * Self.megabyte
        )

        let before = Self.footprint()
        for _ in 0..<Self.read / 32 { try part.append(contentsOf: chunk) }
        let after = Self.footprint()
        part.close()

        #expect(part.length == Self.read * Self.megabyte)
        #expect(after - before < Self.limit * Self.megabyte, "\((after - before) / Self.megabyte) MB more")
    }
}
