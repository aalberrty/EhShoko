import Foundation
import Testing
@testable import EhCore

/// The reader of the author's file, against files the tests write by the format's
/// description.
@Suite struct SafetensorsFileTests {
    private let scratch: BuildScratch

    init() throws {
        scratch = try BuildScratch()
    }

    private func file(_ data: Data) throws -> SafetensorsFile {
        let url = scratch.url("\(UUID().uuidString).safetensors")
        try data.write(to: url)
        return try SafetensorsFile(url: url)
    }

    /// The error opening `data` as a safetensors file ends with.
    private func refusal(of data: Data) -> ModelBuildError? {
        do {
            _ = try file(data)
            return nil
        } catch {
            return error as? ModelBuildError
        }
    }

    private func isUnreadable(_ data: Data) -> Bool {
        if case .unreadableSource = refusal(of: data) { return true }
        return false
    }

    @Test func tensorsAreFoundByNameWithTheirShapes() throws {
        defer { scratch.remove() }
        let file = try file(SafetensorsSample.data(MadeUpTensors.small))

        #expect(Set(file.names) == Set(MadeUpTensors.small.map(\.name)))
        for sample in MadeUpTensors.small {
            let tensor = try file.tensor(named: sample.name)
            #expect(tensor.shape == sample.shape)
            #expect(tensor.count == sample.values.count)
            #expect(try file.floats(of: tensor) == sample.values)
        }
    }

    @Test func aPartOfATensorIsReadWithoutTheRest() throws {
        defer { scratch.remove() }
        let file = try file(SafetensorsSample.data(MadeUpTensors.small))
        let table = try file.tensor(named: "table")
        let values = MadeUpTensors.small[0].values

        #expect(try file.floats(of: table, from: 5, count: 7) == Array(values[5..<12]))
        #expect(try file.floats(of: table, from: 23, count: 1) == [values[23]])
        #expect(try file.floats(of: table, from: 24, count: 0).isEmpty)
    }

    /// The table is checked when the file is opened; a file that loses its end afterwards
    /// is found when the tensor is read.
    @Test func aFileThatShrinksAfterItWasOpenedIsUnreadable() throws {
        defer { scratch.remove() }
        let data = try SafetensorsSample.data(MadeUpTensors.small)
        let url = scratch.url("shrinks.safetensors")
        try data.write(to: url)
        let file = try SafetensorsFile(url: url)
        let last = try #require(MadeUpTensors.small.last)

        let other = try FileHandle(forWritingTo: url)
        try other.truncate(atOffset: UInt64(data.count - 2))
        try other.close()

        #expect(throws: ModelBuildError.self) { try file.floats(of: file.tensor(named: last.name)) }
    }

    @Test func readingPastATensorIsRefused() throws {
        defer { scratch.remove() }
        let file = try file(SafetensorsSample.data(MadeUpTensors.small))
        let table = try file.tensor(named: "table")

        #expect(throws: ModelBuildError.self) { try file.floats(of: table, from: 20, count: 5) }
        #expect(throws: ModelBuildError.self) { try file.floats(of: table, from: -1, count: 2) }
        #expect(throws: ModelBuildError.self) { try file.floats(of: table, from: 0, count: -1) }
        #expect(throws: ModelBuildError.self) { try file.floats(of: table, from: 1, count: .max) }
    }

    @Test func aTensorThatIsNotThereIsTheWrongFile() throws {
        defer { scratch.remove() }
        let file = try file(SafetensorsSample.data(MadeUpTensors.small))

        #expect(throws: ModelBuildError.wrongSource("there is no tensor missing")) {
            try file.tensor(named: "missing")
        }
    }

    /// The free text some writers add is not a tensor, and a tensor of whole numbers is one
    /// a recipe cannot read.
    @Test func whatIsNot32BitFloatsIsNotOffered() throws {
        defer { scratch.remove() }
        let steps: [String: Any] = ["steps": ["dtype": "I64", "shape": [2], "data_offsets": [0, 16]]]
        let file = try file(SafetensorsSample.data(MadeUpTensors.small, otherEntries: steps))

        #expect(!file.names.contains("__metadata__"))
        #expect(!file.names.contains("steps"))
        #expect(throws: ModelBuildError.wrongSource("steps holds I64, not 32-bit floats")) {
            try file.tensor(named: "steps")
        }
    }

    // MARK: Files that are not what they say

    /// What a download that stopped early leaves: the table promises more than is there.
    @Test func aFileCutShortIsRefusedWhenItIsOpened() throws {
        defer { scratch.remove() }
        let whole = try SafetensorsSample.data(MadeUpTensors.small)

        #expect(isUnreadable(whole.dropLast(1)))
        #expect(isUnreadable(whole.prefix(whole.count / 2)))
        #expect(isUnreadable(whole.prefix(40)))
        #expect(isUnreadable(whole.prefix(7)))
        #expect(isUnreadable(Data()))
    }

    @Test func aTableThatIsNotOneIsRefused() {
        defer { scratch.remove() }
        #expect(isUnreadable(SafetensorsSample.file(table: Data("not a table".utf8), body: Data(count: 64))))
        #expect(isUnreadable(SafetensorsSample.file(table: Data("[1, 2]".utf8), body: Data(count: 64))))
        #expect(isUnreadable(SafetensorsSample.file(table: Data(), body: Data(count: 64))))
    }

    /// The first eight bytes may say anything: a length beyond the file, or beyond any table.
    @Test func aLengthThatCannotBeIsRefused() {
        defer { scratch.remove() }
        let table = Data(#"{"a":{"dtype":"F32","shape":[1],"data_offsets":[0,4]}}"#.utf8)

        #expect(!isUnreadable(SafetensorsSample.file(table: table, body: Data(count: 4))))
        #expect(isUnreadable(SafetensorsSample.file(table: table, body: Data(count: 4), statedLength: 1 << 40)))
        #expect(isUnreadable(SafetensorsSample.file(table: table, body: Data(count: 4), statedLength: .max)))
        #expect(isUnreadable(SafetensorsSample.file(table: table, body: Data(count: 4), statedLength: 0)))
    }

    @Test(arguments: [
        // Ends after the file does.
        #"{"a":{"dtype":"F32","shape":[4],"data_offsets":[0,16]}}"#,
        // Its bytes are not its shape's.
        #"{"a":{"dtype":"F32","shape":[3],"data_offsets":[0,8]}}"#,
        // Ends before it starts.
        #"{"a":{"dtype":"F32","shape":[1],"data_offsets":[8,4]}}"#,
        // A shape no file could hold.
        #"{"a":{"dtype":"F32","shape":[4294967296,4294967296,4294967296],"data_offsets":[0,8]}}"#,
        #"{"a":{"dtype":"F32","shape":[-2],"data_offsets":[0,8]}}"#,
        #"{"a":{"dtype":"F32","shape":[2],"data_offsets":[0]}}"#,
        #"{"a":{"dtype":"F32","shape":[2]}}"#
    ])
    func aTensorThatIsNotInsideTheFileIsRefused(table: String) {
        defer { scratch.remove() }
        #expect(isUnreadable(SafetensorsSample.file(table: Data(table.utf8), body: Data(count: 8))))
    }
}
