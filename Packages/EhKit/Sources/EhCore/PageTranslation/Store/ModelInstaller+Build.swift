import EhModels
import Foundation

// The step between checking a download and compiling, for an artifact whose package is
// built on the device: its author's file and the recipe are in place and checked, and what
// comes out is the package a download would have put there.

extension ModelInstaller {
    /// Builds the artifact's package from its author's file and puts it in place, then
    /// removes what it was built from: the package is all that is needed from here on, and
    /// the author's file is more than twice its size.
    ///
    /// A build that fails throws `ModelBuildError` and leaves neither a package nor what it
    /// was built from: the same files would fail the same way, so nothing is tried again by
    /// itself. A cancelled one keeps the downloads for the next attempt.
    func build(_ artifact: ModelArtifact) async throws {
        try await heavyWork.withSlot { try await self.buildPackage(of: artifact) }
    }

    private func buildPackage(of artifact: ModelArtifact) async throws {
        guard let plan = artifact.build, let package = artifact.packages.first, artifact.packages.count == 1 else {
            throw ModelBuildError.invalidRecipe("\(artifact.id) has no plan for one package")
        }
        // Built by a run that was cut short after it: only the clearing up is left.
        guard !isPackageInPlace(of: artifact) else { return removeInputs(of: plan, in: artifact.id) }
        let folder = layout.folder(of: artifact.id)
        do {
            try Task.checkCancellation()
            let request = try ModelBuildRequest(
                recipe: recipe(of: artifact, plan: plan),
                source: layout.url(of: plan.source, in: artifact.id),
                template: layout.url(of: plan.template, in: artifact.id),
                manifest: layout.url(of: plan.manifest, in: artifact.id),
                files: artifact.files.filter { $0.package == package },
                temporaryFolder: layout.buildFolder
            )
            let built = try await builder.build(request)
            do {
                try Task.checkCancellation()
                try ModelFiles.move(built, to: folder.appending(path: package, directoryHint: .isDirectory))
            } catch {
                ModelFiles.remove(built)
                throw error
            }
        } catch let error as ModelBuildError {
            removeInputs(of: plan, in: artifact.id)
            throw error
        }
        removeInputs(of: plan, in: artifact.id)
    }

    /// The recipe as it was downloaded, which must be the one for this artifact and for the
    /// author's file the catalog lists.
    private func recipe(of artifact: ModelArtifact, plan: ModelBuildPlan) throws -> ModelRecipe {
        let recipe: ModelRecipe
        do {
            let data = try Data(contentsOf: layout.url(of: plan.recipe, in: artifact.id))
            recipe = try JSONDecoder().decode(ModelRecipe.self, from: data)
        } catch {
            throw ModelBuildError.invalidRecipe("the recipe cannot be read: \(error)")
        }
        guard recipe.artifact == artifact.id.rawValue, recipe.source.bytes == plan.source.size,
              recipe.source.sha256 == plan.source.sha256
        else {
            throw ModelBuildError.invalidRecipe(
                "a recipe for \(recipe.artifact) and a file of \(recipe.source.bytes) bytes, not for \(artifact.id)"
            )
        }
        return recipe
    }

    /// Removes what a package is built from. Nothing happens when it is not there.
    func removeInputs(of plan: ModelBuildPlan, in artifact: ModelArtifactID) {
        for file in plan.inputs {
            ModelFiles.remove(layout.url(of: file, in: artifact))
        }
        // The author's file has a folder of its own, which holds nothing else.
        guard plan.source.path.contains("/") else { return }
        let folder = layout.url(of: plan.source, in: artifact).deletingLastPathComponent()
        let left = try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
        if left?.isEmpty == true { ModelFiles.remove(folder) }
    }
}
