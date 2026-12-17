import Darwin
import EhModels
import Foundation
import Testing
@testable import EhCore

/// The opt-in tier: the author's real file and the real recipe, which only the development
/// Mac has (`PAGE_TRANSLATION_PRIVATE`). Neither is in the repository, and never on GitHub.
///
///     PAGE_TRANSLATION_PRIVATE=/path/to/folder swift test --filter ModelBuilderPrivateTests
///
/// The folder holds the author's file as it was downloaded, at
/// `models/authors/koharu-layout-rfdetr-seg-2xl-1152/model.safetensors`, and what
/// `Scripts/translation_recipe.py make` wrote, at `models/recipes/det-k2xl-768/1`.
@Suite struct ModelBuilderPrivateTests {
    private static let source = "models/authors/koharu-layout-rfdetr-seg-2xl-1152/model.safetensors"
    private static let recipeFolder = "models/recipes/det-k2xl-768/1"

    /// The memory the process holds now, as the system counts it against an app's limit,
    /// and the most it has held since it started.
    private static func footprint() -> (now: UInt64, highest: UInt64) {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return (0, 0) }
        return (info.phys_footprint, UInt64(max(0, info.ledger_phys_footprint_peak)))
    }

    /// The package built from the author's file is the catalog's `det-k2xl-768`, to the
    /// byte: every file has the size and the SHA-256 the app already checks a download
    /// against. The time and the memory of the build are written beside the reports.
    @Test(.privateTranslationFolder, .timeLimit(.minutes(20)))
    func theAuthorsFileAndTheRealRecipeGiveTheCatalogsPackage() async throws {
        let folder = try PrivateTranslationFolder.url(Self.recipeFolder)
        let recipe = try JSONDecoder().decode(
            ModelRecipe.self, from: Data(contentsOf: folder.appending(path: "recipe.json"))
        )
        let artifact = try #require(ModelCatalog.generated.artifact(.k2xl))
        let files = artifact.files.filter { $0.package != nil }
        let work = URL.temporaryDirectory.appending(path: "ModelBuildPrivate-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work) }
        let before = Self.footprint()
        let highest = Shared(before.now)
        let request = try ModelBuildRequest(
            recipe: recipe, source: PrivateTranslationFolder.url(Self.source),
            template: folder.appending(path: "model.mlmodel.template"),
            manifest: folder.appending(path: "Manifest.json"), files: files, temporaryFolder: work,
            progress: { _ in
                let now = Self.footprint().now
                highest.update { $0 = max($0, now) }
            }
        )

        let clock = ContinuousClock()
        let start = clock.now
        let package = try await ModelBuilder.recipes.build(request)
        let elapsed = clock.now - start
        let after = Self.footprint()

        #expect(recipe.artifact == artifact.id.rawValue)
        #expect(files.count == 3)
        for file in files {
            let url = package.appending(path: String(file.path.dropFirst(recipe.package.count + 1)))
            #expect(ModelFiles.size(of: url) == file.size)
            #expect(try await ModelChecksum.sha256(of: url) == file.sha256, "\(file.path)")
        }

        #if DEBUG
        let configuration = "debug"
        #else
        let configuration = "release"
        #endif
        let megabyte = 1_048_576.0
        let figures = """
            configuration: \(configuration)
            build: \(elapsed)
            footprint before: \(Double(before.now) / megabyte) MiB
            highest footprint seen after a block: \(Double(highest.get()) / megabyte) MiB
            footprint when the build returned: \(Double(after.now) / megabyte) MiB
            added by the build, by that: \(Double(highest.get() - before.now) / megabyte) MiB
            highest footprint of the process, before the build: \(Double(before.highest) / megabyte) MiB
            highest footprint of the process, after the build: \(Double(after.highest) / megabyte) MiB
            """
        try figures.write(
            to: PrivateTranslationFolder.reports("MT33").appending(path: "build-figures-\(configuration).txt"),
            atomically: true, encoding: .utf8
        )
    }

    /// The real recipe is the one the research found: 477 blocks of 35,027,440 values, 56
    /// corrections, 19 trained numbers in the description, for a file of 600 tensors.
    @Test(.privateTranslationFolder)
    func theRealRecipeIsWhatTheReportSays() throws {
        let folder = try PrivateTranslationFolder.url(Self.recipeFolder)
        let recipe = try JSONDecoder().decode(
            ModelRecipe.self, from: Data(contentsOf: folder.appending(path: "recipe.json"))
        )
        let source = try SafetensorsFile(url: PrivateTranslationFolder.url(Self.source))

        #expect(recipe.format == ModelRecipe.supportedFormat)
        #expect(recipe.blobs.count == 477)
        #expect(recipe.blobs.reduce(0) { $0 + $1.count } == 35_027_440)
        #expect(recipe.blobs.reduce(0) { $0 + $1.corrections.count } == 56)
        #expect(recipe.inline.reduce(0) { $0 + $1.count } == 19)
        #expect(Int64(source.size) == recipe.source.bytes)
        #expect(source.tensors.count == 600)
        // The template holds nothing where a trained number goes.
        let template = try Data(contentsOf: folder.appending(path: "model.mlmodel.template"))
        for entry in recipe.inline {
            #expect(template[entry.offset..<entry.offset + entry.count * 2].allSatisfy { $0 == 0 })
        }
    }
}
