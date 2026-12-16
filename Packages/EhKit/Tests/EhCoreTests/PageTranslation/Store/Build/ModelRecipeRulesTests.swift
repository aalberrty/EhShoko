import Foundation
import Testing
@testable import EhCore

/// Each rule of a recipe against what the reference gives on the same made-up tensors
/// (`ModelRecipeVectors`, written by `Scripts/translation_recipe.py vectors`). On GitHub
/// these run on Apple silicon, the phone's kind of processor; on the development Mac on
/// Intel. The numbers must be the same on both.
@Suite struct ModelRecipeRulesTests {
    private let scratch: BuildScratch

    init() throws {
        scratch = try BuildScratch()
    }

    private func recipe() throws -> ModelRecipe {
        try JSONDecoder().decode(ModelRecipe.self, from: Data(ModelRecipeVectors.recipe.utf8))
    }

    private func source(_ tensors: [MadeUpTensors.Tensor] = MadeUpTensors.small) throws -> SafetensorsFile {
        try SafetensorsFile(url: scratch.writeSafetensors(tensors))
    }

    private func refusal(_ rule: ModelRecipe.Rule) throws -> ModelBuildError? {
        let source = try source()
        do {
            _ = try ModelRecipeRules.values(of: rule, source: source)
            return nil
        } catch {
            return error as? ModelBuildError
        }
    }

    private func isInvalid(_ rule: ModelRecipe.Rule) throws -> Bool {
        if case .invalidRecipe = try refusal(rule) { return true }
        return false
    }

    // MARK: Against the reference

    @Test(arguments: 0..<10)
    func aRuleGivesTheNumbersOfTheReference(block: Int) throws {
        defer { scratch.remove() }
        let blob = try recipe().blobs[block]
        let expected = ModelRecipeVectors.blocks[block]

        var values = try ModelRecipeRules.values(of: blob.rule, source: source())
        for correction in blob.corrections {
            values[correction.index] &+= UInt16(truncatingIfNeeded: correction.steps)
        }

        #expect(values.count == blob.count)
        #expect(values == expected)
    }

    /// The recipe of the vectors holds every rule there is, so none is left untested.
    @Test func theReferenceCoversEveryRule() throws {
        defer { scratch.remove() }
        let names = try Set(recipe().blobs.map { String(describing: $0.rule).prefix { $0 != "(" } })

        #expect(names == [
            "cast", "part", "columns", "expColumns", "positionTable", "proposalCentres", "proposalSizes",
            "sineDivisors", "valueProjection"
        ])
        #expect(ModelRecipeVectors.blocks.count == 10)
    }

    /// At a real model's sizes: the position table from 96 to 64 cells, the tables of a
    /// 64-cell grid, 128 sine divisors, and a tensor longer than one piece of the work.
    @Test(arguments: ModelRecipeVectors.larger.indices)
    func aLargerRuleGivesTheBytesOfTheReference(index: Int) throws {
        defer { scratch.remove() }
        let expected = ModelRecipeVectors.larger[index]
        let blob = try JSONDecoder().decode(ModelRecipe.Blob.self, from: Data(expected.blob.utf8))
        var pieces = 0

        var values: [UInt16] = []
        try ModelRecipeRules.run(blob.rule, source: source(MadeUpTensors.all)) { piece in
            #expect(piece.count <= ModelRecipeRules.pieceSize)
            pieces += 1
            values += piece
        }
        for correction in blob.corrections {
            values[correction.index] &+= UInt16(truncatingIfNeeded: correction.steps)
        }

        #expect(values.count == blob.count)
        #expect(BuildSamples.sha256(BuildSamples.bytes(of: values)) == expected.sha256)
        if blob.count > ModelRecipeRules.pieceSize { #expect(pieces > 1) }
    }

    // MARK: What each rule is, on numbers a reader can check

    private func tensor(_ name: String, _ shape: [Int], _ values: [Float]) -> MadeUpTensors.Tensor {
        var tensor = MadeUpTensors.Tensor(name, seed: 0, shape)
        tensor.values = values
        return tensor
    }

    private func values(_ rule: ModelRecipe.Rule, from tensors: [MadeUpTensors.Tensor]) throws -> [UInt16] {
        try ModelRecipeRules.values(of: rule, source: source(tensors))
    }

    @Test func aCutTakesColumnsOfTheFirstRows() throws {
        defer { scratch.remove() }
        let table = tensor("table", [3, 4], [0, 1, 2, 3, 10, 11, 12, 13, 20, 21, 22, 23])
        let halves = { (numbers: [Float]) in numbers.map { HalfFloat.bits($0) } }

        #expect(try values(.cast(source: "table"), from: [table]) == halves(table.values))
        #expect(try values(.part(source: "table", part: 2, of: 3), from: [table]) == halves([20, 21, 22, 23]))
        #expect(try values(.part(source: "table", part: 1, of: 6), from: [table]) == halves([2, 3]))
        let cut = ModelRecipe.Columns(source: "table", rows: 2, first: 1, count: 2)
        #expect(try values(.columns(cut), from: [table]) == halves([1, 2, 11, 12]))
    }

    @Test func expOfZeroIsOne() throws {
        defer { scratch.remove() }
        let table = tensor("table", [2, 2], [0, 0, 0, 0])
        let cut = ModelRecipe.Columns(source: "table", rows: 2, first: 0, count: 2)

        #expect(try values(.expColumns(cut), from: [table]) == [0x3C00, 0x3C00, 0x3C00, 0x3C00])
    }

    /// A table whose every cell is the same stays that: the weights of each output cell add
    /// up to one. And a table that is not made smaller is copied.
    @Test func aPositionTableKeepsWhatDoesNotChange() throws {
        defer { scratch.remove() }
        let flat = tensor("flat", [1, 1 + 6 * 6, 2], [Float](repeating: 0.5, count: 37 * 2))
        let same = MadeUpTensors.Tensor("same", seed: 9, [1, 1 + 4 * 4, 3])

        let flatTable = try values(.positionTable(source: "flat", gridIn: 6, gridOut: 4), from: [flat])
        let sameTable = try values(.positionTable(source: "same", gridIn: 4, gridOut: 4), from: [same])

        #expect(flatTable == [UInt16](repeating: 0x3800, count: 17 * 2))
        #expect(sameTable == same.values.map { HalfFloat.bits($0) })
    }

    /// From 96 cells to 64, a real model's sizes, an output cell is made of at most six
    /// input cells whose weights add up to one.
    @Test func theTapsOfARealGridAreSixAtMost() {
        let taps = ModelRecipeRules.taps(gridIn: 96, gridOut: 64)

        #expect(taps.count == 64)
        #expect(taps.allSatisfy { (1...6).contains($0.weights.count) && $0.first >= 0 })
        #expect(taps.allSatisfy { $0.first + $0.weights.count <= 96 })
        #expect(taps.allSatisfy { abs($0.weights.reduce(0, +) - 1) < 1e-6 })
        #expect(taps[0].first == 0)
    }

    /// The cells of a grid of 64, the size of a real model's: the outermost cells are too
    /// near the edge and are zero, with both of their numbers.
    @Test func theCellsAtTheEdgeOfAGridAreZero() throws {
        defer { scratch.remove() }
        let centres = try values(.proposalCentres(grid: 64), from: [])
        let sizes = try values(.proposalSizes(grid: 64), from: [])
        let cell = { (row: Int, column: Int) in (row * 64 + column) * 2 }

        #expect(centres.count == 64 * 64 * 2)
        #expect(centres[cell(0, 5)] == 0 && centres[cell(0, 5) + 1] == 0)
        #expect(centres[cell(5, 63)] == 0 && centres[cell(5, 63) + 1] == 0)
        // x before y: the centre of column 5 is 5.5 / 64, of row 9 is 9.5 / 64.
        #expect(centres[cell(9, 5)] == HalfFloat.bits(Float(5.5) / 64))
        #expect(centres[cell(9, 5) + 1] == HalfFloat.bits(Float(9.5) / 64))
        #expect(sizes[cell(9, 5)] == HalfFloat.bits(Float(0.05)))
        #expect(sizes[cell(9, 5) + 1] == HalfFloat.bits(Float(0.05)))
        #expect(sizes[cell(63, 9)] == 0 && sizes[cell(0, 0)] == 0)
        #expect(centres.filter { $0 != 0 }.count == 62 * 62 * 2)
    }

    /// The first two divisors are 1 / 10000⁰, and the power grows with each pair.
    @Test func sineDivisorsComeInPairsFromOne() throws {
        defer { scratch.remove() }
        let divisors = try values(.sineDivisors(count: 128), from: [])

        #expect(divisors.count == 128)
        #expect(divisors[0] == 0x3C00 && divisors[1] == 0x3C00)
        #expect(stride(from: 0, to: 128, by: 2).allSatisfy { divisors[$0] == divisors[$0 + 1] })
        #expect(stride(from: 2, to: 128, by: 2).allSatisfy { divisors[$0] < divisors[$0 - 2] })
        // 10000^(64 / 128) is 100.
        #expect(divisors[64] == HalfFloat.bits(Float(0.01)))
    }

    /// One query through a weight of whole numbers: each output is a sum a reader can make,
    /// and the outputs are laid out head by head.
    @Test func aValueProjectionIsTheQueriesThroughOnePartOfTheWeight() throws {
        defer { scratch.remove() }
        let queries = tensor("queries", [3, 2], [1, 2, 3, 4, 100, 100])
        // Three parts of two rows each; the last part is used.
        let weight = tensor("weight", [6, 2], [9, 9, 9, 9, 9, 9, 9, 9, 1, 0, 0, 10])
        let bias = tensor("bias", [6], [9, 9, 9, 9, 0.5, -1])
        let projection = ModelRecipe.ValueProjection(
            queries: "queries", rows: 2, weight: "weight", bias: "bias", part: 2, of: 3, heads: 2
        )

        let halves = try values(.valueProjection(projection), from: [queries, weight, bias])

        // Head 0 holds each query's first output (q · [1, 0] + 0.5), head 1 its second
        // (q · [0, 10] − 1).
        #expect(halves == [1.5, 3.5, 19, 39].map { HalfFloat.bits(Float($0)) })
    }

    // MARK: A recipe that does not fit the file

    @Test func aRuleThatDoesNotFitItsTensorIsRefused() throws {
        defer { scratch.remove() }
        let projection = ModelRecipe.ValueProjection(
            queries: "queries", rows: 4, weight: "attention.in_proj_weight", bias: "attention.in_proj_bias",
            part: 2, of: 3, heads: 2
        )
        var tooManyRows = projection
        tooManyRows.rows = 6
        var noSuchPart = projection
        noSuchPart.part = 3
        var unevenHeads = projection
        unevenHeads.heads = 3
        var notATable = projection
        notATable.queries = "small"

        #expect(try isInvalid(.part(source: "table", part: 0, of: 5)))
        #expect(try isInvalid(.part(source: "table", part: 3, of: 3)))
        #expect(try isInvalid(.part(source: "table", part: 0, of: 0)))
        #expect(try isInvalid(.columns(.init(source: "table", rows: 7, first: 0, count: 2))))
        #expect(try isInvalid(.columns(.init(source: "table", rows: 2, first: 3, count: 2))))
        #expect(try isInvalid(.columns(.init(source: "small", rows: 1, first: 0, count: 1))))
        #expect(try isInvalid(.expColumns(.init(source: "table", rows: 2, first: 0, count: 0))))
        #expect(try isInvalid(.positionTable(source: "positions", gridIn: 5, gridOut: 4)))
        #expect(try isInvalid(.positionTable(source: "positions", gridIn: 6, gridOut: 7)))
        #expect(try isInvalid(.positionTable(source: "positions", gridIn: 6, gridOut: 0)))
        #expect(try isInvalid(.positionTable(source: "table", gridIn: 6, gridOut: 4)))
        #expect(try isInvalid(.proposalCentres(grid: 0)))
        #expect(try isInvalid(.proposalSizes(grid: 1 << 20)))
        #expect(try isInvalid(.sineDivisors(count: -1)))
        #expect(try isInvalid(.valueProjection(tooManyRows)))
        #expect(try isInvalid(.valueProjection(noSuchPart)))
        #expect(try isInvalid(.valueProjection(unevenHeads)))
        #expect(try isInvalid(.valueProjection(notATable)))
    }

    @Test func aRuleThatNamesATensorTheFileLacksIsTheWrongFile() throws {
        defer { scratch.remove() }

        #expect(try refusal(.cast(source: "missing")) == .wrongSource("there is no tensor missing"))
    }
}

/// A recipe as JSON, the way the script writes it and the public store holds it.
@Suite struct ModelRecipeTests {
    @Test func aRecipeIsReadAsTheScriptWritesIt() throws {
        let recipe = try JSONDecoder().decode(ModelRecipe.self, from: Data(ModelRecipeVectors.recipe.utf8))

        #expect(recipe.format == ModelRecipe.supportedFormat)
        #expect(recipe.artifact == "made-up")
        #expect(recipe.package == "MadeUp.mlpackage")
        #expect(recipe.source == .init(file: "model.safetensors", bytes: 0, sha256: ""))
        #expect(recipe.inline == [.init(offset: 4, source: "small", count: 3)])
        #expect(recipe.blobs.count == 10)
        #expect(recipe.blobs[0] == .init(count: 24, rule: .cast(source: "table"), corrections: []))
        #expect(recipe.blobs[2].rule == .columns(.init(source: "table", rows: 5, first: 1, count: 2)))
        #expect(recipe.blobs[4].rule == .positionTable(source: "positions", gridIn: 6, gridOut: 4))
        #expect(recipe.blobs[4].count == 51)
        #expect(recipe.blobs[7] == .init(count: 10, rule: .sineDivisors(count: 10), corrections: []))
        #expect(recipe.blobs[9].corrections == [
            .init(index: 0, steps: 1), .init(index: 7, steps: -2), .init(index: 15, steps: 3)
        ])
    }

    @Test func aRecipeWrittenAndReadAgainIsTheSame() throws {
        let recipe = try JSONDecoder().decode(ModelRecipe.self, from: Data(ModelRecipeVectors.recipe.utf8))

        let again = try JSONDecoder().decode(ModelRecipe.self, from: JSONEncoder().encode(recipe))

        #expect(again == recipe)
    }

    @Test(arguments: [
        #"{"n":4,"op":"fold","source":"table"}"#,
        #"{"n":4,"op":"cast"}"#,
        #"{"op":"cast","source":"table"}"#,
        #"{"n":4,"op":"cast","source":"table","corrections":[[1]]}"#,
        #"{"n":4,"op":"cast","source":"table","corrections":[[1,2,3]]}"#,
        #"{"n":4,"op":"position_table","source":"table","grid_in":6}"#
    ])
    func aBlockTheBuildDoesNotKnowIsNotRead(json: String) {
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(ModelRecipe.Blob.self, from: Data(json.utf8))
        }
    }
}

private extension ModelRecipeRules {
    static func values(of rule: ModelRecipe.Rule, source: SafetensorsFile) throws -> [UInt16] {
        var values: [UInt16] = []
        try run(rule, source: source) { values += $0 }
        return values
    }
}
