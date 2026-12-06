import Foundation

/// A safetensors file, read in pieces.
///
/// The format: eight bytes holding a length, that many bytes of JSON naming each tensor with
/// its type, its shape and where its bytes begin and end (counted from the end of the JSON),
/// then the numbers themselves, little-endian. No compression and no code.
///
/// The file is never read whole, nor mapped: a model's weights are far larger than what a
/// build needs at one time. Everything the table says is checked against the file's size when
/// it is opened, so a file that was cut short is refused before anything is written.
///
/// Used by one task at a time.
final class SafetensorsFile {
    /// One tensor of 32-bit floats.
    struct Tensor: Equatable {
        var name: String
        var shape: [Int]
        /// The number of values.
        var count: Int
        /// Where its first byte is in the file.
        var offset: UInt64
    }

    /// The format allows a table of 100 MB; a real one is a few hundred bytes for each tensor.
    static let tableLimit: UInt64 = 16 << 20
    static let bytesPerValue = 4

    /// The file's size in bytes.
    let size: UInt64
    private let tensors: [String: Tensor]
    /// Tensors of another type than 32-bit floats, which a recipe cannot read.
    private let otherTypes: [String: String]
    private let handle: FileHandle

    init(url: URL) throws {
        let handle = try FileHandle(forReadingFrom: url)
        do {
            let size = try handle.seekToEnd()
            let table = try Self.table(of: handle, size: size)
            var tensors: [String: Tensor] = [:]
            var otherTypes: [String: String] = [:]
            for (name, entry) in table.entries {
                guard entry.dtype == "F32" else {
                    otherTypes[name] = entry.dtype
                    continue
                }
                tensors[name] = try Self.tensor(name, entry, dataStart: table.dataStart, size: size)
            }
            self.size = size
            self.tensors = tensors
            self.otherTypes = otherTypes
            self.handle = handle
        } catch {
            try? handle.close()
            throw error
        }
    }

    deinit {
        try? handle.close()
    }

    var names: [String] {
        Array(tensors.keys)
    }

    func tensor(named name: String) throws -> Tensor {
        if let tensor = tensors[name] { return tensor }
        if let type = otherTypes[name] {
            throw ModelBuildError.wrongSource("\(name) holds \(type), not 32-bit floats")
        }
        throw ModelBuildError.wrongSource("there is no tensor \(name)")
    }

    /// The bytes of `count` values of `tensor`, the first of them its value number `first`.
    func bytes(of tensor: Tensor, from first: Int, count: Int) throws -> Data {
        guard first >= 0, count >= 0, first <= tensor.count - count else {
            throw ModelBuildError.invalidRecipe(
                "\(count) values from \(first) of \(tensor.name), which has \(tensor.count)"
            )
        }
        guard count > 0 else { return Data() }
        let length = count * Self.bytesPerValue
        try handle.seek(toOffset: tensor.offset + UInt64(first * Self.bytesPerValue))
        var data = Data()
        // One read may return less than was asked for; only the end of the file ends it.
        while data.count < length, let more = try handle.read(upToCount: length - data.count), !more.isEmpty {
            data.append(more)
        }
        guard data.count == length else {
            throw ModelBuildError.unreadableSource("the file ends inside \(tensor.name)")
        }
        return data
    }

    func floats(of tensor: Tensor, from first: Int, count: Int) throws -> [Float] {
        let data = try bytes(of: tensor, from: first, count: count)
        return [Float](unsafeUninitializedCapacity: count) { buffer, initialized in
            data.withUnsafeBytes { raw in
                for index in 0..<count {
                    let pattern = raw.loadUnaligned(fromByteOffset: index * Self.bytesPerValue, as: UInt32.self)
                    buffer.initializeElement(at: index, to: Float(bitPattern: UInt32(littleEndian: pattern)))
                }
            }
            initialized = count
        }
    }

    func floats(of tensor: Tensor) throws -> [Float] {
        try floats(of: tensor, from: 0, count: tensor.count)
    }

    // MARK: The table

    private struct Entry: Decodable {
        var dtype: String
        var shape: [Int]
        var offsets: [UInt64]

        enum CodingKeys: String, CodingKey {
            case dtype
            case shape
            case offsets = "data_offsets"
        }
    }

    /// The table as it is written: a tensor for each key but `__metadata__`, which holds
    /// free text.
    private struct Table: Decodable {
        var entries: [String: Entry] = [:]
        var dataStart: UInt64 = 0

        private struct Name: CodingKey {
            var stringValue: String
            var intValue: Int? { nil }

            init?(stringValue: String) {
                self.stringValue = stringValue
            }

            init?(intValue: Int) {
                nil
            }
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: Name.self)
            for key in container.allKeys where key.stringValue != "__metadata__" {
                entries[key.stringValue] = try container.decode(Entry.self, forKey: key)
            }
        }
    }

    private static func table(of handle: FileHandle, size: UInt64) throws -> Table {
        try handle.seek(toOffset: 0)
        guard let prefix = try handle.read(upToCount: 8), prefix.count == 8 else {
            throw ModelBuildError.unreadableSource("the file is shorter than its first eight bytes")
        }
        let length = prefix.withUnsafeBytes { UInt64(littleEndian: $0.loadUnaligned(as: UInt64.self)) }
        guard length > 0, length <= tableLimit, length <= size - 8 else {
            throw ModelBuildError.unreadableSource("a table of \(length) bytes in a file of \(size)")
        }
        var json = Data()
        while json.count < Int(length), let more = try handle.read(upToCount: Int(length) - json.count), !more.isEmpty {
            json.append(more)
        }
        guard json.count == Int(length), var table = try? JSONDecoder().decode(Table.self, from: json) else {
            throw ModelBuildError.unreadableSource("the table of tensors cannot be read")
        }
        table.dataStart = 8 + length
        return table
    }

    private static func tensor(_ name: String, _ entry: Entry, dataStart: UInt64, size: UInt64) throws -> Tensor {
        var count = 1
        for dimension in entry.shape {
            let (product, overflow) = count.multipliedReportingOverflow(by: dimension)
            guard dimension >= 0, !overflow else {
                throw ModelBuildError.unreadableSource("the shape of \(name)")
            }
            count = product
        }
        let available = size - dataStart
        guard entry.offsets.count == 2, entry.offsets[0] <= entry.offsets[1], entry.offsets[1] <= available,
              UInt64(count) <= available / UInt64(bytesPerValue),
              entry.offsets[1] - entry.offsets[0] == UInt64(count * bytesPerValue)
        else {
            throw ModelBuildError.unreadableSource(
                "\(name) is not inside the file: it was cut short, or is not what it says"
            )
        }
        return Tensor(name: name, shape: entry.shape, count: count, offset: dataStart + entry.offsets[0])
    }
}
