import Foundation
import Testing
@testable import EhCore

/// A whole build from a tiny made-up file and recipe: the package comes out with the
/// checksums asked for, or nothing comes out at all.
@Suite struct ModelBuilderTests {
    private let scratch: BuildScratch
    private let work: URL
    private let manifest = Data(#"{"made-up":true}"#.utf8)

    init() throws {
        scratch = try BuildScratch()
        work = try scratch.workFolder()
    }

    private static let package = "MadeUp.mlpackage"

    private func recipe() throws -> ModelRecipe {
        var recipe = try JSONDecoder().decode(ModelRecipe.self, from: Data(ModelRecipeVectors.recipe.utf8))
        recipe.source.bytes = try Int64(SafetensorsSample.data(MadeUpTensors.small).count)
        return recipe
    }

    /// The package's files as a catalog would list them: what the reference says the build gives.
    private var files: [ModelFile] {
        [
            ModelFile("\(Self.package)/Manifest.json", Int64(manifest.count), BuildSamples.sha256(manifest)),
            ModelFile(
                "\(Self.package)/Data/com.apple.CoreML/model.mlmodel", Int64(ModelRecipeVectors.description.count),
                BuildSamples.sha256(Data(ModelRecipeVectors.description))
            ),
            ModelFile(
                "\(Self.package)/Data/com.apple.CoreML/weights/weight.bin", Int64(ModelRecipeVectors.weightFileSize),
                ModelRecipeVectors.weightFileSHA256
            )
        ]
    }

    /// A request over files the test writes. `change` sees it before it is used.
    private func request(_ change: ((inout ModelBuildRequest) throws -> Void)? = nil) throws -> ModelBuildRequest {
        let template = scratch.url("model.mlmodel.template")
        let manifestURL = scratch.url("Manifest.json")
        try Data(ModelRecipeVectors.template).write(to: template)
        try manifest.write(to: manifestURL)
        var request = try ModelBuildRequest(
            recipe: recipe(), source: scratch.writeSafetensors(MadeUpTensors.small), template: template,
            manifest: manifestURL, files: files, temporaryFolder: work
        )
        try change?(&request)
        return request
    }

    /// The error a build ends with, after checking that it left nothing in its folder.
    private func failure(of request: ModelBuildRequest) async throws -> any Error {
        let result = await Task { try await ModelBuilder.recipes.build(request) }.result
        #expect(try scratch.names(in: work).isEmpty, "A build that failed left something behind")
        switch result {
        case .success(let url):
            Issue.record("The build gave \(url.lastPathComponent)")
            throw CocoaError(.featureUnsupported)
        case .failure(let error):
            return error
        }
    }

    private func isInvalidRecipe(_ error: any Error) -> Bool {
        if case .invalidRecipe = error as? ModelBuildError { return true }
        return false
    }

    // MARK: A build

    @Test func aPackageIsBuiltWithTheFilesTheCatalogLists() async throws {
        defer { scratch.remove() }

        let package = try await ModelBuilder.recipes.build(request())

        #expect(package.pathExtension == "mlpackage")
        #expect(try scratch.names(in: work) == [package.lastPathComponent])
        let description = try Data(contentsOf: package.appending(path: "Data/com.apple.CoreML/model.mlmodel"))
        let weights = try Data(contentsOf: package.appending(path: "Data/com.apple.CoreML/weights/weight.bin"))
        #expect(try Data(contentsOf: package.appending(path: "Manifest.json")) == manifest)
        #expect(description == Data(ModelRecipeVectors.description))
        #expect(BuildSamples.sha256(weights) == ModelRecipeVectors.weightFileSHA256)
        #expect(try WeightFileSample.records(of: weights).map(\.values) == ModelRecipeVectors.blocks)
        // Three files and nothing else.
        let inside = try FileManager.default.subpathsOfDirectory(atPath: package.path(percentEncoded: false))
        #expect(inside.sorted() == [
            "Data", "Data/com.apple.CoreML", "Data/com.apple.CoreML/model.mlmodel", "Data/com.apple.CoreML/weights",
            "Data/com.apple.CoreML/weights/weight.bin", "Manifest.json"
        ])
    }

    /// What the installer does next: the package is a folder it can move into place.
    @Test func theBuiltPackageCanBeMovedIntoPlace() async throws {
        defer { scratch.remove() }
        let package = try await ModelBuilder.recipes.build(request())
        let place = scratch.root.appending(path: "store/\(Self.package)", directoryHint: .isDirectory)

        try ModelFiles.move(package, to: place)

        #expect(try scratch.names(in: work).isEmpty)
        #expect(ModelFiles.size(of: place.appending(path: "Manifest.json")) == Int64(manifest.count))
    }

    @Test func theBuildIsDoneOffTheMainThread() async throws {
        defer { scratch.remove() }
        let onMain = Shared(false)
        let request = try request { $0.progress = { _ in if isOnMainThread() { onMain.set(true) } } }

        _ = try await Task { @MainActor in try await ModelBuilder.recipes.build(request) }.value

        #expect(!onMain.get())
    }

    @Test func progressRisesToOne() async throws {
        defer { scratch.remove() }
        let seen = Shared<[Double]>([])
        let request = try request { $0.progress = { fraction in seen.update { $0.append(fraction) } } }

        _ = try await ModelBuilder.recipes.build(request)

        let fractions = seen.get()
        #expect(fractions.count == 10)
        #expect(fractions == fractions.sorted())
        // The first block is 24 of the recipe's 245 values.
        #expect(fractions.first == 24.0 / 245)
        #expect(fractions.last == 1)
    }

    // MARK: Nothing is left behind

    /// One wrong number anywhere and the package is not what the catalog lists.
    @Test(arguments: [0, 1, 2])
    func aChecksumThatDoesNotMatchLeavesNothingBehind(file: Int) async throws {
        defer { scratch.remove() }
        let request = try request { $0.files[file].sha256 = String(repeating: "0", count: 64) }

        let error = try await failure(of: request)

        #expect(error as? ModelBuildError == .mismatch(path: request.files[file].path))
    }

    /// A tensor that differs in one value gives a file of the right size and the wrong bytes.
    @Test func anotherFileOfTheSameSizeLeavesNothingBehind() async throws {
        defer { scratch.remove() }
        var tensors = MadeUpTensors.small
        tensors[0].values[3] += 1
        let request = try request()
        try SafetensorsSample.data(tensors).write(to: request.source)

        let error = try await failure(of: request)

        #expect(error as? ModelBuildError == .mismatch(path: request.files[2].path))
    }

    /// A download that stopped early: the table promises tensors the file does not hold.
    @Test(arguments: [1, 100, 400])
    func aFileCutShortLeavesNothingBehind(missing: Int) async throws {
        defer { scratch.remove() }
        let whole = try SafetensorsSample.data(MadeUpTensors.small)
        let request = try request { $0.recipe.source.bytes = Int64(whole.count - missing) }
        try whole.dropLast(missing).write(to: request.source)

        let error = try await failure(of: request)

        guard case .unreadableSource = error as? ModelBuildError else {
            Issue.record("\(error)")
            return
        }
    }

    @Test func aFileOfAnotherSizeIsNotTheRecipes() async throws {
        defer { scratch.remove() }
        let request = try request { $0.recipe.source.bytes += 4 }

        let error = try await failure(of: request)

        guard case .wrongSource = error as? ModelBuildError else {
            Issue.record("\(error)")
            return
        }
    }

    /// Cancelled while the weight file is being written: the progress report cancels the
    /// task it is called on, so the cancellation falls after a known block and not at a time.
    @Test(arguments: [1, 5, 10])
    func aCancelledBuildLeavesNothingBehind(afterBlocks: Int) async throws {
        defer { scratch.remove() }
        let reports = Shared(0)
        let request = try request {
            $0.progress = { _ in
                reports.update { $0 += 1 }
                if reports.get() == afterBlocks { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }

        let error = try await failure(of: request)

        #expect(error is CancellationError)
        #expect(reports.get() == afterBlocks)
    }

    @Test func aBuildCancelledBeforeItStartsWritesNothing() async throws {
        defer { scratch.remove() }
        let request = try request()
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await ModelBuilder.recipes.build(request)
        }

        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(try scratch.names(in: work).isEmpty)
    }

    // MARK: A recipe that is not right

    @Test func aRecipeOfAnotherFormatIsRefused() async throws {
        defer { scratch.remove() }
        let request = try request { $0.recipe.format = 2 }

        let error = try await failure(of: request)

        #expect(isInvalidRecipe(error))
    }

    /// The weight file's size follows from the recipe alone, so a recipe that cannot give
    /// the catalog's file is refused before anything is written.
    @Test func aRecipeForAFileOfAnotherSizeIsRefusedBeforeItIsWritten() async throws {
        defer { scratch.remove() }
        let reports = Shared(0)
        let request = try request {
            $0.recipe.blobs.removeLast()
            $0.progress = { _ in reports.update { $0 += 1 } }
        }

        let error = try await failure(of: request)

        #expect(isInvalidRecipe(error))
        #expect(reports.get() == 0)
    }

    /// The sizes add up, but a rule gives more values than its block says.
    @Test func aBlockThatIsNotAsLongAsItsRuleIsRefused() async throws {
        defer { scratch.remove() }
        let request = try request {
            // Blocks 5 and 6 are 50 values each: 49 and 51 give the same file size.
            $0.recipe.blobs[5].count = 51
            $0.recipe.blobs[6].count = 49
        }

        let error = try await failure(of: request)

        #expect(isInvalidRecipe(error))
    }

    @Test func correctionsOutOfOrderOrOutsideTheirBlockAreRefused() async throws {
        defer { scratch.remove() }
        let wrong: [[ModelRecipe.Correction]] = [
            [.init(index: 7, steps: 1), .init(index: 0, steps: 1)],
            [.init(index: 7, steps: 1), .init(index: 7, steps: 1)],
            [.init(index: 16, steps: 1)],
            [.init(index: -1, steps: 1)]
        ]

        for corrections in wrong {
            let request = try request { $0.recipe.blobs[9].corrections = corrections }
            let error = try await failure(of: request)
            #expect(isInvalidRecipe(error), "\(corrections)")
        }
    }

    /// The description is filled only where it is empty: a recipe that points anywhere else
    /// would write over the network's wiring.
    @Test func aTrainedNumberIsOnlyWrittenWhereTheTemplateIsEmpty() async throws {
        defer { scratch.remove() }
        let overWiring = try request { $0.recipe.inline[0].offset = 2 }
        let pastTheEnd = try request { $0.recipe.inline[0].offset = ModelRecipeVectors.template.count - 2 }
        let negative = try request { $0.recipe.inline[0].offset = -4 }
        let wrongCount = try request { $0.recipe.inline[0].count = 2 }

        for request in [overWiring, pastTheEnd, negative, wrongCount] {
            let error = try await failure(of: request)
            #expect(isInvalidRecipe(error), "\(request.recipe.inline)")
        }
    }

    @Test func filesThatAreNotOnePackageAreRefused() async throws {
        defer { scratch.remove() }
        let twoFiles = try request { $0.files.removeLast() }
        let twoPackages = try request { $0.files[0].path = "Other.mlpackage/Manifest.json" }
        let notAPackage = try request { $0.files[0].path = "LICENSE" }
        let another = try request { $0.files[0].path = "\(Self.package)/Data/extra.bin" }
        let none = try request { $0.files = [] }

        for request in [twoFiles, twoPackages, notAPackage, another, none] {
            let error = try await failure(of: request)
            #expect(isInvalidRecipe(error), "\(request.files.map(\.path))")
        }
    }

    // MARK: In the store's tests

    /// Like the compiler, the builder is a value a test replaces.
    @Test func aTestReplacesTheBuilder() async throws {
        defer { scratch.remove() }
        let asked = Shared<[URL]>([])
        let built = scratch.url("Built.mlpackage")
        let builder = ModelBuilder { request in
            asked.update { $0.append(request.source) }
            return built
        }

        let request = try request()
        let result = try await builder.build(request)

        #expect(result == built)
        #expect(asked.get() == [request.source])
    }
}
