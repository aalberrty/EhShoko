#if DEBUG || HARNESS
import EhCore
import EhModels
import Foundation

/// Folders made by `devicectl device copy to` cannot be written to by the app on a phone:
/// nothing can be created in them, renamed into them or deleted from them. The store moves a
/// compiled model into the artifact's folder and the harness writes its results into its
/// own, so on a phone the app makes every folder first and `devicectl` only adds files.
extension TranslationHarnessRun {
    /// An artifact the store has installed is left as it is: its folders are the app's, and
    /// emptying them would delete the models. Only `-TranslationHarnessReinstall YES` has it
    /// deleted, by the store as Settings deletes a model, so that its files can be copied in
    /// again and the next run measures an install.
    func runPrepare() async throws {
        let asked = options.artifacts.isEmpty ? neededArtifacts : options.artifacts.map(ModelArtifactID.init(rawValue:))
        var installed = await Self.installedArtifacts(among: asked)
        if options.reinstalls, !installed.isEmpty {
            let deleted = asked.filter(installed.contains)
            await Self.delete(deleted)
            for id in deleted { result.notes.append("\(id.rawValue): was installed, deleted through the store") }
            installed = []
        }
        for id in asked where installed.contains(id) {
            result.notes.append("\(id.rawValue): installed, left as it is")
        }
        let notes = try await Self.prepareFolders(of: asked.filter { !installed.contains($0) })
        result.notes.append(contentsOf: notes)
    }

    @MainActor
    private static func installedArtifacts(among ids: [ModelArtifactID]) async -> Set<ModelArtifactID> {
        let store = PageTranslationModelStore.liveValue
        store.holdsDeviceCheck = true
        await store.refresh()
        return Set(ids.filter { store.state(of: $0) == .installed })
    }

    @MainActor
    private static func delete(_ ids: [ModelArtifactID]) async {
        await PageTranslationModelStore.liveValue.delete(ids)
    }

    @concurrent
    nonisolated static func prepareFolders(of ids: [ModelArtifactID]) async throws -> [String] {
        let manager = FileManager.default
        var notes: [String] = []
        for path in ["Pages", "Results", "Models"] {
            let folder = TranslationHarnessOptions.folder.appending(path: path, directoryHint: .isDirectory)
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            try checkWritable(folder)
        }
        let layout = ModelStoreLayout.applicationSupport
        try manager.createDirectory(at: layout.root, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var root = layout.root
        try root.setResourceValues(values)
        try checkWritable(layout.root)
        for id in ids {
            guard let artifact = ModelCatalog.generated.artifact(id) else {
                notes.append("\(id.rawValue): not in the catalog")
                continue
            }
            let folder = layout.folder(of: id)
            if manager.fileExists(atPath: folder.path) {
                do {
                    try manager.removeItem(at: folder)
                    notes.append("\(id.rawValue): an earlier folder was removed")
                } catch {
                    notes.append("\(id.rawValue): an earlier folder could not be removed: \(error)")
                }
            }
            var folders: Set<URL> = [folder]
            for file in artifact.files {
                folders.insert(layout.url(of: file, in: id).deletingLastPathComponent())
            }
            for made in folders.sorted(by: { $0.path.count < $1.path.count }) {
                try manager.createDirectory(at: made, withIntermediateDirectories: true)
            }
            try checkWritable(folder)
            notes.append("\(id.rawValue): \(folders.count) folders made")
        }
        return notes
    }

    /// Creates and deletes a file, so a folder the app cannot use fails here and not later.
    nonisolated static func checkWritable(_ folder: URL) throws {
        let probe = folder.appending(path: ".harness-probe", directoryHint: .notDirectory)
        try Data().write(to: probe)
        try FileManager.default.removeItem(at: probe)
    }
}
#endif
