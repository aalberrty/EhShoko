import Foundation

/// Builds a Core ML package from the weights its author publishes. Tests replace it.
///
/// It stands between checking a download and compiling: what it returns is a package like
/// one that was downloaded, to be moved into place and handed to `ModelCompiler`.
public struct ModelBuilder: Sendable {
    /// Builds the package and returns where it was put: a folder in the request's temporary
    /// place that is the package itself, whatever its name, for the caller to move.
    ///
    /// It succeeds only when every file of the package has the size and the SHA-256 the
    /// request lists. Anything else throws, a cancellation included, and leaves nothing
    /// behind. The work is done off the caller's actor.
    public var build: @Sendable (ModelBuildRequest) async throws -> URL

    public init(build: @escaping @Sendable (ModelBuildRequest) async throws -> URL) {
        self.build = build
    }

    /// By a recipe: `ModelRecipeRules` on the author's file, into the package's three files.
    public static let recipes = ModelBuilder { try await ModelPackageBuild.run($0) }
}

/// What a build is made from, and what it has to give.
public struct ModelBuildRequest: Sendable {
    public var recipe: ModelRecipe
    /// The author's file. Whoever asks has checked it against the catalog: the builder only
    /// compares its size with the recipe's, and the result's checksums say the rest.
    public var source: URL
    /// The package's description with its trained numbers set to zero.
    public var template: URL
    /// The package's list of files, which is copied.
    public var manifest: URL
    /// The package's files as the catalog lists them, their paths relative to the
    /// artifact's folder: all of one package, and all of that package.
    public var files: [ModelFile]
    /// Where the package is built. On the volume it will be kept on, moving it is a rename.
    public var temporaryFolder: URL
    /// Told how far the build is after each block of the weight file, as the share of its
    /// values that are written, which ends at 1. Called on the task that builds.
    public var progress: (@Sendable (Double) -> Void)?

    public init(
        recipe: ModelRecipe, source: URL, template: URL, manifest: URL, files: [ModelFile],
        temporaryFolder: URL = .temporaryDirectory, progress: (@Sendable (Double) -> Void)? = nil
    ) {
        self.recipe = recipe
        self.source = source
        self.template = template
        self.manifest = manifest
        self.files = files
        self.temporaryFolder = temporaryFolder
        self.progress = progress
    }
}

/// Why a package was not built. The text is for the log, never for a screen.
public enum ModelBuildError: Error, Equatable, Sendable {
    /// The author's file is not a safetensors file, or was cut short.
    case unreadableSource(String)
    /// The author's file is not the one the recipe was made for.
    case wrongSource(String)
    /// The recipe asks for something that cannot be done, or does not fit what was asked for.
    case invalidRecipe(String)
    /// A built file is not what the catalog lists. The path is the catalog's.
    case mismatch(path: String)
}

/// One build by a recipe.
enum ModelPackageBuild {
    static let manifestPath = "Manifest.json"
    static let descriptionPath = "Data/com.apple.CoreML/model.mlmodel"
    static let weightsPath = "Data/com.apple.CoreML/weights/weight.bin"

    /// The catalog's entry of each of the package's three files, by its path in the package.
    typealias Expected = [String: ModelFile]

    @concurrent
    static func run(_ request: ModelBuildRequest) async throws -> URL {
        try Task.checkCancellation()
        let expected = try expectedFiles(of: request)
        let package = request.temporaryFolder.appending(
            path: "ModelBuild-\(UUID().uuidString)\(ModelFile.packageExtension)", directoryHint: .isDirectory
        )
        do {
            try write(request, expected: expected, to: package)
            for (path, file) in expected.sorted(by: { $0.key < $1.key }) {
                let url = package.appending(path: path, directoryHint: .notDirectory)
                guard ModelFiles.size(of: url) == file.size, try await ModelChecksum.sha256(of: url) == file.sha256
                else { throw ModelBuildError.mismatch(path: file.path) }
            }
            try Task.checkCancellation()
            return package
        } catch {
            ModelFiles.remove(package)
            throw error
        }
    }

    private static func expectedFiles(of request: ModelBuildRequest) throws -> Expected {
        guard request.recipe.format == ModelRecipe.supportedFormat else {
            throw ModelBuildError.invalidRecipe(
                "format \(request.recipe.format), this build reads \(ModelRecipe.supportedFormat)"
            )
        }
        guard let package = request.files.first?.package, request.files.allSatisfy({ $0.package == package }) else {
            throw ModelBuildError.invalidRecipe("the files asked for are not those of one package")
        }
        var expected: Expected = [:]
        for file in request.files {
            expected[String(file.path.dropFirst(package.count + 1))] = file
        }
        guard expected.count == request.files.count,
              Set(expected.keys) == [manifestPath, descriptionPath, weightsPath]
        else {
            throw ModelBuildError.invalidRecipe("a package is three files, not \(request.files.map(\.path))")
        }
        return expected
    }

    /// Writes the three files. Whatever can be known to be wrong before the first byte is
    /// written is found before it: a source of another size, a recipe whose weight file
    /// would not have the catalog's size.
    private static func write(_ request: ModelBuildRequest, expected: Expected, to package: URL) throws {
        let recipe = request.recipe
        let source = try SafetensorsFile(url: request.source)
        guard Int64(clamping: source.size) == recipe.source.bytes else {
            throw ModelBuildError.wrongSource(
                "a file of \(source.size) bytes, the recipe is for one of \(recipe.source.bytes)"
            )
        }
        try check(recipe.blobs)
        let weightsSize = WeightBlobWriter.fileSize(ofBlocks: recipe.blobs.map { $0.count * 2 })
        guard Int64(weightsSize) == expected[weightsPath]?.size,
              ModelFiles.size(of: request.template) == expected[descriptionPath]?.size,
              ModelFiles.size(of: request.manifest) == expected[manifestPath]?.size
        else {
            throw ModelBuildError.invalidRecipe("the recipe's files do not give files of the sizes asked for")
        }

        let weights = package.appending(path: weightsPath, directoryHint: .notDirectory)
        try ModelFiles.createFolder(weights.deletingLastPathComponent())
        try writeWeights(recipe.blobs, from: source, to: weights, size: weightsSize, progress: request.progress)
        try description(from: request.template, inline: recipe.inline, source: source)
            .write(to: package.appending(path: descriptionPath, directoryHint: .notDirectory))
        try FileManager.default.copyItem(
            at: request.manifest, to: package.appending(path: manifestPath, directoryHint: .notDirectory)
        )
    }

    /// The sizes and corrections a recipe may state. The limits keep every later sum inside
    /// a whole number, whatever a recipe says.
    private static func check(_ blobs: [ModelRecipe.Blob]) throws {
        for (number, blob) in blobs.enumerated() {
            guard blob.count >= 0, blob.count <= 1 << 31 else {
                throw ModelBuildError.invalidRecipe("block \(number) of \(blob.count) values")
            }
            var last = -1
            for correction in blob.corrections {
                guard correction.index > last, correction.index < blob.count else {
                    throw ModelBuildError.invalidRecipe(
                        "block \(number): its corrections are not in rising order inside it"
                    )
                }
                last = correction.index
            }
        }
    }

    private static func writeWeights(
        _ blobs: [ModelRecipe.Blob], from source: SafetensorsFile, to url: URL, size: Int,
        progress: (@Sendable (Double) -> Void)?
    ) throws {
        let writer = try WeightBlobWriter(url: url, blockCount: blobs.count)
        let allValues = blobs.reduce(0) { $0 + $1.count }
        var valuesWritten = 0
        for (number, blob) in blobs.enumerated() {
            try Task.checkCancellation()
            try writer.beginBlock(byteCount: blob.count * 2)
            var written = 0
            var corrections = blob.corrections[...]
            try ModelRecipeRules.run(blob.rule, source: source) { piece in
                try Task.checkCancellation()
                var piece = piece
                while let correction = corrections.first, correction.index < written + piece.count {
                    piece[correction.index - written] &+= UInt16(truncatingIfNeeded: correction.steps)
                    corrections.removeFirst()
                }
                try writer.append(piece)
                written += piece.count
            }
            guard written == blob.count else {
                throw ModelBuildError.invalidRecipe(
                    "block \(number): its rule gives \(written) values, not \(blob.count)"
                )
            }
            valuesWritten += blob.count
            progress?(allValues > 0 ? Double(valuesWritten) / Double(allValues) : 1)
        }
        guard try writer.finish() == size else { throw ModelBuildError.invalidRecipe("the weight file's size") }
    }

    /// The description: the template with each trained number it holds written in at its
    /// place, which must be empty.
    private static func description(
        from template: URL, inline: [ModelRecipe.Inline], source: SafetensorsFile
    ) throws -> Data {
        var description = try Data(contentsOf: template)
        for entry in inline {
            let tensor = try source.tensor(named: entry.source)
            guard entry.count == tensor.count, entry.offset >= 0, entry.count <= description.count / 2,
                  entry.offset <= description.count - entry.count * 2
            else {
                throw ModelBuildError.invalidRecipe(
                    "\(entry.count) values of \(entry.source) at \(entry.offset) of the description"
                )
            }
            let place = entry.offset..<entry.offset + entry.count * 2
            guard description[place].allSatisfy({ $0 == 0 }) else {
                throw ModelBuildError.invalidRecipe("the description is not empty at \(entry.offset)")
            }
            let halves = try source.floats(of: tensor).map { HalfFloat.bits($0) }
            halves.withUnsafeBytes { description.replaceSubrange(place, with: $0) }
        }
        return description
    }
}
