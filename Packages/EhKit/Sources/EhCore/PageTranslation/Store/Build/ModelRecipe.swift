import Foundation

/// How a Core ML package follows from the weights its author publishes.
///
/// A model the project may not pass on can still be built on the device: the app downloads
/// the author's own file and writes the package from it. The recipe says how, block by block
/// of the package's weight file. It holds names, sizes and positions and no trained number;
/// `Scripts/translation_recipe.py` makes it from a package we converted and proves that it
/// gives that package's bytes. It is not part of the app: it is downloaded like a model file
/// and checked against the catalog.
///
/// With it come two more files that hold no weights: the package's description with the few
/// trained numbers it holds set to zero (`inline` says where they go), and the package's
/// list of files.
public struct ModelRecipe: Sendable, Hashable, Codable {
    /// The format this build reads. A recipe of another format is refused.
    public static let supportedFormat = 1

    public var format: Int
    /// The catalog's name of what is built.
    public var artifact: String
    /// The package's name, as the catalog has it.
    public var package: String
    public var source: Source
    /// The trained numbers the description itself holds.
    public var inline: [Inline]
    /// The blocks of the weight file, in the file's order.
    public var blobs: [Blob]

    public init(
        format: Int = ModelRecipe.supportedFormat, artifact: String, package: String, source: Source,
        inline: [Inline] = [], blobs: [Blob]
    ) {
        self.format = format
        self.artifact = artifact
        self.package = package
        self.source = source
        self.inline = inline
        self.blobs = blobs
    }

    /// The author's file the recipe was made for.
    public struct Source: Sendable, Hashable, Codable {
        public var file: String
        public var bytes: Int64
        /// Lowercase hexadecimal.
        public var sha256: String

        public init(file: String, bytes: Int64, sha256: String) {
            self.file = file
            self.bytes = bytes
            self.sha256 = sha256
        }
    }

    /// A whole tensor written into the description as 16-bit floats.
    public struct Inline: Sendable, Hashable, Codable {
        /// The byte of the description where the first value goes.
        public var offset: Int
        public var source: String
        public var count: Int

        public init(offset: Int, source: String, count: Int) {
            self.offset = offset
            self.source = source
            self.count = count
        }

        enum CodingKeys: String, CodingKey {
            case offset = "at"
            case source
            case count = "n"
        }
    }

    /// One block of the weight file: 16-bit floats.
    public struct Blob: Sendable, Hashable {
        /// The number of values.
        public var count: Int
        public var rule: Rule
        /// In rising order of their index.
        public var corrections: [Correction]

        public init(count: Int, rule: Rule, corrections: [Correction] = []) {
            self.count = count
            self.rule = rule
            self.corrections = corrections
        }
    }

    /// One value that the rule gives a few steps away from the package's.
    ///
    /// Where the converter worked something out ahead of time, its linear-algebra library
    /// added in an order of its own, and a few results differ in the last place. No rule
    /// gives a library's order of additions, so the recipe lists those values.
    public struct Correction: Sendable, Hashable {
        public var index: Int
        /// Added to the value's 16-bit pattern: +1 is the next number away from zero.
        public var steps: Int

        public init(index: Int, steps: Int) {
            self.index = index
            self.steps = steps
        }
    }

    /// How a block follows from the author's tensors. Each is `ModelRecipeRules`' to carry
    /// out, in the order of operations of the script's reference.
    public enum Rule: Sendable, Hashable {
        /// A whole tensor.
        case cast(source: String)
        /// One of `of` equal parts of a tensor's values in their order.
        case part(source: String, part: Int, of: Int)
        /// `count` columns from `first` of the first `rows` rows of a table.
        case columns(Columns)
        /// e to each value of such a cut.
        case expColumns(Columns)
        /// A square table of positions made smaller, its first row kept.
        case positionTable(source: String, gridIn: Int, gridOut: Int)
        /// The centres of a square grid's cells: a table of the network's description.
        case proposalCentres(grid: Int)
        /// The sizes that go with those centres.
        case proposalSizes(grid: Int)
        /// The divisors of the sine position code.
        case sineDivisors(count: Int)
        /// Fixed queries through a part of a packed attention weight.
        case valueProjection(ValueProjection)
    }

    public struct Columns: Sendable, Hashable {
        public var source: String
        public var rows: Int
        public var first: Int
        public var count: Int

        public init(source: String, rows: Int, first: Int, count: Int) {
            self.source = source
            self.rows = rows
            self.first = first
            self.count = count
        }
    }

    public struct ValueProjection: Sendable, Hashable {
        public var queries: String
        /// The first rows of `queries` are used.
        public var rows: Int
        public var weight: String
        public var bias: String
        /// Which of `of` equal parts of the weight's rows, and of the bias.
        public var part: Int
        public var of: Int
        public var heads: Int

        public init(queries: String, rows: Int, weight: String, bias: String, part: Int, of: Int, heads: Int) {
            self.queries = queries
            self.rows = rows
            self.weight = weight
            self.bias = bias
            self.part = part
            self.of = of
            self.heads = heads
        }
    }
}

// A block is written flat: `{"n": 600, "op": "columns", "source": …, "rows": 300, …}`, with
// its corrections as pairs `[index, steps]`.

extension ModelRecipe.Blob: Codable {
    private enum CodingKeys: String, CodingKey {
        case count = "n"
        case rule = "op"
        case corrections
        case source, part, of, rows, first
        case columns = "count"
        case gridIn = "grid_in"
        case gridOut = "grid_out"
        case grid, queries, weight, bias, heads
    }

    private enum Name: String, Codable {
        case cast, part, columns
        case expColumns = "exp_columns"
        case positionTable = "position_table"
        case proposalCentres = "proposal_centres"
        case proposalSizes = "proposal_sizes"
        case sineDivisors = "sine_divisors"
        case valueProjection = "value_projection"
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        count = try values.decode(Int.self, forKey: .count)
        corrections = try (values.decodeIfPresent([[Int]].self, forKey: .corrections) ?? []).map { pair in
            guard pair.count == 2 else {
                throw DecodingError.dataCorruptedError(
                    forKey: .corrections, in: values, debugDescription: "A correction is an index and its steps"
                )
            }
            return ModelRecipe.Correction(index: pair[0], steps: pair[1])
        }
        func columns() throws -> ModelRecipe.Columns {
            try ModelRecipe.Columns(
                source: values.decode(String.self, forKey: .source), rows: values.decode(Int.self, forKey: .rows),
                first: values.decode(Int.self, forKey: .first), count: values.decode(Int.self, forKey: .columns)
            )
        }
        switch try values.decode(Name.self, forKey: .rule) {
        case .cast:
            rule = try .cast(source: values.decode(String.self, forKey: .source))
        case .part:
            rule = try .part(
                source: values.decode(String.self, forKey: .source), part: values.decode(Int.self, forKey: .part),
                of: values.decode(Int.self, forKey: .of)
            )
        case .columns:
            rule = try .columns(columns())
        case .expColumns:
            rule = try .expColumns(columns())
        case .positionTable:
            rule = try .positionTable(
                source: values.decode(String.self, forKey: .source), gridIn: values.decode(Int.self, forKey: .gridIn),
                gridOut: values.decode(Int.self, forKey: .gridOut)
            )
        case .proposalCentres:
            rule = try .proposalCentres(grid: values.decode(Int.self, forKey: .grid))
        case .proposalSizes:
            rule = try .proposalSizes(grid: values.decode(Int.self, forKey: .grid))
        case .sineDivisors:
            rule = try .sineDivisors(count: values.decode(Int.self, forKey: .columns))
        case .valueProjection:
            rule = try .valueProjection(ModelRecipe.ValueProjection(
                queries: values.decode(String.self, forKey: .queries), rows: values.decode(Int.self, forKey: .rows),
                weight: values.decode(String.self, forKey: .weight), bias: values.decode(String.self, forKey: .bias),
                part: values.decode(Int.self, forKey: .part), of: values.decode(Int.self, forKey: .of),
                heads: values.decode(Int.self, forKey: .heads)
            ))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(count, forKey: .count)
        if !corrections.isEmpty {
            try values.encode(corrections.map { [$0.index, $0.steps] }, forKey: .corrections)
        }
        func encode(_ columns: ModelRecipe.Columns, as name: Name) throws {
            try values.encode(name, forKey: .rule)
            try values.encode(columns.source, forKey: .source)
            try values.encode(columns.rows, forKey: .rows)
            try values.encode(columns.first, forKey: .first)
            try values.encode(columns.count, forKey: .columns)
        }
        switch rule {
        case .cast(let source):
            try values.encode(Name.cast, forKey: .rule)
            try values.encode(source, forKey: .source)
        case .part(let source, let part, let of):
            try values.encode(Name.part, forKey: .rule)
            try values.encode(source, forKey: .source)
            try values.encode(part, forKey: .part)
            try values.encode(of, forKey: .of)
        case .columns(let columns):
            try encode(columns, as: .columns)
        case .expColumns(let columns):
            try encode(columns, as: .expColumns)
        case .positionTable(let source, let gridIn, let gridOut):
            try values.encode(Name.positionTable, forKey: .rule)
            try values.encode(source, forKey: .source)
            try values.encode(gridIn, forKey: .gridIn)
            try values.encode(gridOut, forKey: .gridOut)
        case .proposalCentres(let grid):
            try values.encode(Name.proposalCentres, forKey: .rule)
            try values.encode(grid, forKey: .grid)
        case .proposalSizes(let grid):
            try values.encode(Name.proposalSizes, forKey: .rule)
            try values.encode(grid, forKey: .grid)
        case .sineDivisors(let count):
            try values.encode(Name.sineDivisors, forKey: .rule)
            try values.encode(count, forKey: .columns)
        case .valueProjection(let projection):
            try values.encode(Name.valueProjection, forKey: .rule)
            try values.encode(projection.queries, forKey: .queries)
            try values.encode(projection.rows, forKey: .rows)
            try values.encode(projection.weight, forKey: .weight)
            try values.encode(projection.bias, forKey: .bias)
            try values.encode(projection.part, forKey: .part)
            try values.encode(projection.of, forKey: .of)
            try values.encode(projection.heads, forKey: .heads)
        }
    }
}
