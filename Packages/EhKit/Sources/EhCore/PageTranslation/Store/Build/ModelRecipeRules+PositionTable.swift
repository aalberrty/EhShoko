import Foundation

// The position table: the one block that is a picture resize.
//
// The author's network takes 1152-pixel pictures and has a learned position for each cell of
// a square grid, plus one for the whole picture. The package runs at a smaller size, so the
// converter resized the grid once, with PyTorch's bicubic resize with antialiasing. Written
// out, that is: for each output cell a few neighbouring input cells with fixed weights, the
// width first and then the height, each output `s0 w0`, then `+ s1 w1` and so on from left
// to right, all in 32-bit floats.

extension ModelRecipeRules {
    /// The input cells one output cell is made of, along one axis.
    struct Taps: Equatable {
        var first: Int
        var weights: [Float]
    }

    /// The taps of every output cell for a grid made smaller (the cubic kernel with
    /// a = -0.5, widened by the scale). Only what the reference's arithmetic gives: every
    /// operation is a single one in 32-bit floats, but the inverse of the scale, which is
    /// divided in 64 bits and rounded.
    static func taps(gridIn: Int, gridOut: Int) -> [Taps] {
        let scale = Float(gridIn) / Float(gridOut)
        let support = Float(2) * scale
        let inverse = Float(1.0 / Double(scale))
        let sharpness = Float(-0.5)
        return (0..<gridOut).map { output in
            let centre = scale * Float(Double(output) + 0.5)
            let first = max(Int(centre - support + Float(0.5)), 0)
            let count = min(Int(centre + support + Float(0.5)), gridIn) - first
            var weights: [Float] = (0..<max(count, 0)).map { tap in
                let distance = abs((Float(tap + first) - centre + Float(0.5)) * inverse)
                if distance < 1 {
                    return ((sharpness + 2) * distance - (sharpness + 3)) * distance * distance + 1
                }
                if distance < 2 {
                    let inner = (sharpness * distance - 5 * sharpness) * distance + 8 * sharpness
                    return inner * distance - 4 * sharpness
                }
                return 0
            }
            var total = Float(0)
            for weight in weights {
                total += weight
            }
            for index in weights.indices {
                weights[index] /= total
            }
            return Taps(first: first, weights: weights)
        }
    }

    /// A table of `1 + gridIn²` rows resized to `1 + gridOut²` rows: the first row as it
    /// is, then the grid row by row.
    ///
    /// Only the input rows an output row needs are held, each already resized in width, so
    /// the memory is a few rows of the grid however large the table is.
    static func positionTable(
        _ tensor: SafetensorsFile.Tensor, gridIn: Int, gridOut: Int, source: SafetensorsFile, emit: Emit
    ) throws {
        guard gridOut > 0, gridOut <= gridIn, gridIn <= sizeLimit, tensor.shape.count == 3, tensor.shape[0] == 1,
              tensor.shape[1] == 1 + gridIn * gridIn, tensor.shape[2] > 0
        else {
            throw ModelBuildError.invalidRecipe(
                "a position table of \(gridIn) to \(gridOut) from \(tensor.name), whose shape is \(tensor.shape)"
            )
        }
        let width = tensor.shape[2]
        let taps = Self.taps(gridIn: gridIn, gridOut: gridOut)
        guard taps.allSatisfy({ !$0.weights.isEmpty }) else {
            throw ModelBuildError.invalidRecipe("a position table of \(gridIn) to \(gridOut)")
        }
        try emit(source.floats(of: tensor, from: 0, count: width).map { HalfFloat.bits($0) })

        // Input rows resized in width, by their row number.
        var resized: [Int: [Float]] = [:]
        for tap in taps {
            try Task.checkCancellation()
            let needed = tap.first..<tap.first + tap.weights.count
            resized = resized.filter { needed.contains($0.key) }
            let rows: [[Float]] = try needed.map { row in
                if let held = resized[row] { return held }
                let cells = try source.floats(of: tensor, from: (1 + row * gridIn) * width, count: gridIn * width)
                let inWidth = combine((0..<gridIn).map { cells[$0 * width..<($0 + 1) * width] }, taps: taps)
                resized[row] = inWidth
                return inWidth
            }
            var halves: [UInt16] = []
            halves.reserveCapacity(gridOut * width)
            for column in 0..<gridOut {
                let cells = rows.map { $0[column * width..<(column + 1) * width] }
                halves += combine(cells, taps: [Taps(first: 0, weights: tap.weights)]).map { HalfFloat.bits($0) }
            }
            try emit(halves)
        }
    }

    /// For each of `taps`, the weighted sum of the cells it names: `cells[first] × w0`, then
    /// `+ cells[first + 1] × w1` and so on. A cell is `width` numbers, and so is each sum.
    private static func combine(_ cells: [ArraySlice<Float>], taps: [Taps]) -> [Float] {
        var sums: [Float] = []
        sums.reserveCapacity(taps.count * (cells.first?.count ?? 0))
        for tap in taps {
            let start = sums.count
            sums += cells[tap.first].map { $0 * tap.weights[0] }
            for index in 1..<tap.weights.count {
                let weight = tap.weights[index]
                var position = start
                for value in cells[tap.first + index] {
                    sums[position] = sums[position] + value * weight
                    position += 1
                }
            }
        }
        return sums
    }
}
