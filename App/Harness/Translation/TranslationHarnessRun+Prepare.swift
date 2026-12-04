#if DEBUG || HARNESS
import EhCore
import EhModels
import Foundation

/// Folders made by `devicectl device copy to` cannot be written to by the app on a phone:
/// nothing can be created in them, renamed into them or deleted from them. The store moves a
/// compiled model into the artifact's folder and the harness writes its results into its
/// own, so on a phone the app makes every folder first and `devicectl` only adds files.
extension TranslationHarnessRun {
    func runPrepare() async throws {
        let ids = options.artifacts.isEmpty ? neededArtifacts : options.artifacts.map(ModelArtifactID.init(rawValue:))
        let notes = try await Self.prepareFolders(of: ids)
        result.notes.append(contentsOf: notes)
    }

    @concurrent
    nonisolated static func prepareFolders(of ids: [ModelArtifactID]) async throws -> [String] {
        let manager = FileManager.default
        var notes: [String] = []
        for path in ["Pages", "Results"] {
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
