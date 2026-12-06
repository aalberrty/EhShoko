import CryptoKit
import Foundation
import Testing
@testable import EhCore

/// Made-up tensors for the builder's tests: no model's numbers. The same numbers come out of
/// `made_up` in `Scripts/translation_recipe.py`, which is how `ModelRecipeVectors` knows
/// what the rules give on them.
enum MadeUpTensors {
    struct Tensor: Sendable {
        var name: String
        var shape: [Int]
        var values: [Float]

        init(_ name: String, seed: UInt64, _ shape: [Int]) {
            self.name = name
            self.shape = shape
            values = MadeUpTensors.values(seed: seed, count: shape.reduce(1, *))
        }
    }

    /// Numbers between -2 and 2 in steps of a thousandth, in an order that looks random.
    static func values(seed: UInt64, count: Int) -> [Float] {
        var state = seed
        return (0..<count).map { _ in
            state = (state &* 1_103_515_245 &+ 12345) & 0x7FFF_FFFF
            return Float(Int(state >> 8) % 4001 - 2000) / Float(1000)
        }
    }

    /// The tensors the recipe of `ModelRecipeVectors` reads.
    static let small: [Tensor] = [
        Tensor("table", seed: 1, [6, 4]),
        Tensor("positions", seed: 2, [1, 1 + 6 * 6, 3]),
        Tensor("queries", seed: 3, [5, 6]),
        Tensor("attention.in_proj_weight", seed: 4, [12, 6]),
        Tensor("attention.in_proj_bias", seed: 5, [12]),
        Tensor("small", seed: 6, [3])
    ]

    /// With the tensors of a real model's sizes, which only `ModelRecipeVectors.larger` reads.
    static let all: [Tensor] = small + [
        Tensor("grid", seed: 7, [1, 1 + 96 * 96, 2]),
        Tensor("long", seed: 8, [300_000])
    ]
}

/// A folder of a test's own, removed when the test is over.
struct BuildScratch {
    let root: URL

    init() throws {
        root = URL.temporaryDirectory.appending(path: "ModelBuildTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }

    func url(_ name: String) -> URL {
        root.appending(path: name, directoryHint: .notDirectory)
    }

    /// An empty folder for a builder to work in, so a test can see what a build left there.
    func workFolder() throws -> URL {
        let folder = root.appending(path: "work", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    func names(in folder: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)).sorted()
    }

    /// Writes a safetensors file of 32-bit floats and returns where.
    @discardableResult
    func writeSafetensors(_ tensors: [MadeUpTensors.Tensor], named name: String = "model.safetensors") throws -> URL {
        let url = url(name)
        try SafetensorsSample.data(tensors).write(to: url)
        return url
    }
}

/// A safetensors file in memory, written by the format's description.
enum SafetensorsSample {
    static func data(_ tensors: [MadeUpTensors.Tensor], otherEntries: [String: Any] = [:]) throws -> Data {
        var table: [String: Any] = ["__metadata__": ["format": "pt"]]
        var body = Data()
        for tensor in tensors {
            let start = body.count
            for value in tensor.values {
                withUnsafeBytes(of: value.bitPattern.littleEndian) { body.append(contentsOf: $0) }
            }
            table[tensor.name] = ["dtype": "F32", "shape": tensor.shape, "data_offsets": [start, body.count]]
        }
        table.merge(otherEntries) { _, other in other }
        return try file(table: JSONSerialization.data(withJSONObject: table, options: .sortedKeys), body: body)
    }

    /// Eight bytes of the table's length, the table, the numbers.
    static func file(table: Data, body: Data, statedLength: UInt64? = nil) -> Data {
        var data = Data()
        withUnsafeBytes(of: (statedLength ?? UInt64(table.count)).littleEndian) { data.append(contentsOf: $0) }
        return data + table + body
    }
}

/// A weight file as a test reads it back: by the format's description, not by the writer.
enum WeightFileSample {
    struct Record: Equatable {
        var offset: Int
        var type: UInt32
        var values: [UInt16]
    }

    static func integer<Value: FixedWidthInteger>(_ type: Value.Type, in data: Data, at offset: Int) -> Value {
        Value(littleEndian: data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: Value.self) })
    }

    /// The blocks of a weight file. Every record must be where the format puts it and every
    /// byte that is not a record or data must be zero.
    static func records(of data: Data) throws -> [Record] {
        let data = Data(data)
        try #require(data.count >= 64)
        let count = Int(integer(UInt32.self, in: data, at: 0))
        #expect(integer(UInt32.self, in: data, at: 4) == 2)
        #expect(data[8..<64].allSatisfy { $0 == 0 })
        var records: [Record] = []
        var position = 64
        for _ in 0..<count {
            let start = (position + 63) / 64 * 64
            try #require(data.count >= start + 64)
            #expect(data[position..<start].allSatisfy { $0 == 0 })
            #expect(integer(UInt32.self, in: data, at: start) == 0xDEAD_BEEF)
            let size = Int(integer(UInt64.self, in: data, at: start + 8))
            #expect(integer(UInt64.self, in: data, at: start + 16) == UInt64(start + 64))
            #expect(data[(start + 24)..<(start + 64)].allSatisfy { $0 == 0 })
            try #require(data.count >= start + 64 + size)
            let values = (0..<size / 2).map { integer(UInt16.self, in: data, at: start + 64 + $0 * 2) }
            records.append(Record(offset: start, type: integer(UInt32.self, in: data, at: start + 4), values: values))
            position = start + 64 + size
        }
        #expect(position == data.count)
        return records
    }
}

enum BuildSamples {
    static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { byte in
            let text = String(byte, radix: 16)
            return byte < 16 ? "0" + text : text
        }.joined()
    }

    /// 16-bit values as they are in a weight file.
    static func bytes(of values: [UInt16]) -> Data {
        var data = Data()
        for value in values {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        return data
    }
}
