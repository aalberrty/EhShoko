import Foundation

/// The rules of a recipe: how one block of a package's weight file follows from the
/// author's tensors.
///
/// The result must be the bytes the converter wrote, so every rule is single IEEE operations
/// in the order and type of the reference (`Scripts/translation_recipe.py`, which is
/// NumPy's arithmetic): no library function, no linear-algebra routine, no fused
/// multiply-add. Swift fuses nothing by itself, so `a + b * c` here is two rounded
/// operations, as it is there.
///
/// A rule hands its values on in pieces, in the block's order, and never holds more of the
/// author's file than it works on.
enum ModelRecipeRules {
    /// Takes the next values of a block.
    typealias Emit = ([UInt16]) throws -> Void

    /// How many values are read and handed on at a time: a megabyte of the author's file.
    static let pieceSize = 1 << 18
    /// A table of the description is made for a grid or a count up to this, which keeps
    /// every whole number exact in a 32-bit float and a wrong recipe from asking for more.
    static let sizeLimit = 4096

    static func run(_ rule: ModelRecipe.Rule, source: SafetensorsFile, emit: Emit) throws {
        switch rule {
        case .cast(let name):
            let tensor = try source.tensor(named: name)
            try cast(tensor, from: 0, count: tensor.count, source: source, emit: emit)
        case .part(let name, let part, let of):
            let tensor = try source.tensor(named: name)
            guard of > 0, part >= 0, part < of, tensor.count.isMultiple(of: of) else {
                throw ModelBuildError.invalidRecipe(
                    "part \(part) of \(of) of \(name), which has \(tensor.count) values"
                )
            }
            let count = tensor.count / of
            try cast(tensor, from: part * count, count: count, source: source, emit: emit)
        case .columns(let columns):
            try cut(columns, source: source, emit: emit) { HalfFloat.bits($0) }
        case .expColumns(let columns):
            // e to the value in 64-bit floats, rounded once.
            try cut(columns, source: source, emit: emit) { HalfFloat.bits(ExactMath.exp(Double($0))) }
        case .positionTable(let name, let gridIn, let gridOut):
            try positionTable(source.tensor(named: name), gridIn: gridIn, gridOut: gridOut, source: source, emit: emit)
        case .proposalCentres(let grid):
            try proposals(grid: grid, emit: emit) { centre, _ in centre }
        case .proposalSizes(let grid):
            try proposals(grid: grid, emit: emit) { _, size in size }
        case .sineDivisors(let count):
            try emit(sineDivisors(count: count))
        case .valueProjection(let projection):
            try valueProjection(projection, source: source, emit: emit)
        }
    }

    /// Everything a rule gives, for a block small enough to hold.
    static func values(of rule: ModelRecipe.Rule, source: SafetensorsFile) throws -> [UInt16] {
        var values: [UInt16] = []
        try run(rule, source: source) { values += $0 }
        return values
    }

    // MARK: Rounding and cutting

    /// `count` values of a tensor from `first`, each rounded to 16 bits.
    private static func cast(
        _ tensor: SafetensorsFile.Tensor, from first: Int, count: Int, source: SafetensorsFile, emit: Emit
    ) throws {
        var done = 0
        while done < count {
            let piece = min(pieceSize, count - done)
            let data = try source.bytes(of: tensor, from: first + done, count: piece)
            let halves = [UInt16](unsafeUninitializedCapacity: piece) { buffer, initialized in
                data.withUnsafeBytes { raw in
                    for index in 0..<piece {
                        let pattern = raw.loadUnaligned(fromByteOffset: index * 4, as: UInt32.self)
                        buffer.initializeElement(at: index, to: HalfFloat.bits(float32: UInt32(littleEndian: pattern)))
                    }
                }
                initialized = piece
            }
            try emit(halves)
            done += piece
        }
    }

    /// Columns of the first rows of a table, row by row, each value through `convert`.
    private static func cut(
        _ columns: ModelRecipe.Columns, source: SafetensorsFile, emit: Emit, convert: (Float) -> UInt16
    ) throws {
        let tensor = try source.tensor(named: columns.source)
        guard tensor.shape.count == 2, columns.rows >= 0, columns.rows <= tensor.shape[0], columns.first >= 0,
              columns.count > 0, columns.first <= tensor.shape[1] - columns.count
        else {
            throw ModelBuildError.invalidRecipe(
                "columns \(columns.first) and \(columns.count) more of \(columns.rows) rows of \(columns.source), "
                    + "whose shape is \(tensor.shape)"
            )
        }
        let width = tensor.shape[1]
        let rowsAtATime = max(1, pieceSize / width)
        var row = 0
        while row < columns.rows {
            let rows = min(rowsAtATime, columns.rows - row)
            let values = try source.floats(of: tensor, from: row * width, count: rows * width)
            var halves: [UInt16] = []
            halves.reserveCapacity(rows * columns.count)
            for index in 0..<rows {
                for column in columns.first..<columns.first + columns.count {
                    halves.append(convert(values[index * width + column]))
                }
            }
            try emit(halves)
            row += rows
        }
    }

    // MARK: Tables of the description

    /// The centres of the cells of a square grid, and the size that goes with each: zero
    /// for a cell too near the edge. Two numbers for each cell, x before y, row by row.
    private static func proposals(grid: Int, emit: Emit, pick: (Float, Float) -> Float) throws {
        guard grid > 0, grid <= sizeLimit else { throw ModelBuildError.invalidRecipe("a grid of \(grid)") }
        let centres = (0..<grid).map { (Float($0) + Float(0.5)) / Float(grid) }
        let inside = centres.map { $0 > Float(0.01) && $0 < Float(0.99) }
        let size = Float(0.05)
        for row in 0..<grid {
            var halves: [UInt16] = []
            halves.reserveCapacity(grid * 2)
            for column in 0..<grid {
                let valid = inside[column] && inside[row]
                halves.append(HalfFloat.bits(valid ? pick(centres[column], size) : 0))
                halves.append(HalfFloat.bits(valid ? pick(centres[row], size) : 0))
            }
            try emit(halves)
        }
    }

    /// `1 / 10000^(2 ⌊i / 2⌋ / count)`: the exponent in 32-bit floats, the power as
    /// `ExactMath.exp` of the exponent times ln 10000 rounded once to 32 bits, the division
    /// in 32-bit floats.
    private static func sineDivisors(count: Int) throws -> [UInt16] {
        guard count > 0, count <= sizeLimit else { throw ModelBuildError.invalidRecipe("\(count) sine divisors") }
        return (0..<count).map { index in
            let exponent = Float(2) * Float(index / 2) / Float(count)
            let power = Float(ExactMath.exp(Double(exponent) * ExactMath.ln10000))
            return HalfFloat.bits(Float(1) / power)
        }
    }

    // MARK: What the converter worked out ahead of time

    /// `queries · weightᵀ + bias` for the first rows of the queries and one part of a
    /// packed attention weight: for each output the sum over the input index in rising
    /// order in 64-bit floats, then the bias, rounded once to 16 bits. Laid out as
    /// (heads, queries, width / heads).
    private static func valueProjection(
        _ projection: ModelRecipe.ValueProjection, source: SafetensorsFile, emit: Emit
    ) throws {
        let queries = try source.tensor(named: projection.queries)
        let weight = try source.tensor(named: projection.weight)
        let bias = try source.tensor(named: projection.bias)
        guard queries.shape.count == 2, weight.shape.count == 2, bias.shape == [weight.shape[0]],
              queries.shape[1] == weight.shape[1], projection.rows >= 0, projection.rows <= queries.shape[0],
              projection.of > 0, projection.part >= 0, projection.part < projection.of,
              weight.shape[0].isMultiple(of: projection.of), projection.heads > 0,
              (weight.shape[0] / projection.of).isMultiple(of: projection.heads)
        else {
            throw ModelBuildError.invalidRecipe(
                "a value projection of \(projection.queries) \(queries.shape) through \(projection.weight) "
                    + "\(weight.shape) and \(projection.bias) \(bias.shape)"
            )
        }
        let inputs = weight.shape[1]
        let outputs = weight.shape[0] / projection.of
        let rows = projection.rows
        let query = try source.floats(of: queries, from: 0, count: rows * inputs)
        let weights = try source.floats(of: weight, from: projection.part * outputs * inputs, count: outputs * inputs)
        let biases = try source.floats(of: bias, from: projection.part * outputs, count: outputs)

        var halves = [UInt16](repeating: 0, count: rows * outputs)
        try query.withUnsafeBufferPointer { query in
            try weights.withUnsafeBufferPointer { weights in
                for row in 0..<rows {
                    try Task.checkCancellation()
                    for output in 0..<outputs {
                        // From zero, as the reference's array of sums starts.
                        var sum = 0.0
                        for input in 0..<inputs {
                            sum += Double(query[row * inputs + input]) * Double(weights[output * inputs + input])
                        }
                        sum += Double(biases[output])
                        halves[row * outputs + output] = HalfFloat.bits(sum)
                    }
                }
            }
        }

        let perHead = outputs / projection.heads
        for head in 0..<projection.heads {
            var piece: [UInt16] = []
            piece.reserveCapacity(rows * perHead)
            for row in 0..<rows {
                let start = row * outputs + head * perHead
                piece += halves[start..<start + perHead]
            }
            try emit(piece)
        }
    }
}
