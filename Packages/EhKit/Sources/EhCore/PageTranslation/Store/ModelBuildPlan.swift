import EhModels
import Foundation

/// How a device makes an artifact's package itself: from the file its author publishes and a
/// recipe that holds no trained number (`ModelBuilder`).
///
/// It is the second way to an artifact no store may pass on. What it gives is the package
/// the catalog lists, to the byte, so it is checked exactly as a download is. The paths are
/// relative to the artifact's folder, on the device and (but for the author's file) in the
/// public store.
public struct ModelBuildPlan: Sendable, Hashable, Codable {
    /// The author's own file, at the size and checksum the recipe was made for.
    public var source: ModelFile
    /// That file's own address, at a pinned revision.
    public var sourceAddress: URL
    /// The rules that turn the author's numbers into the package's.
    public var recipe: ModelFile
    /// The package's description with every trained number set to zero.
    public var template: ModelFile
    /// The package's list of files.
    public var manifest: ModelFile
    /// The notices of the software the description follows. They come with the recipe and
    /// stay beside the installed model.
    public var notices: [ModelFile]
    /// Whose software the description follows and under which licence, as Models and
    /// licences names it. Data, never translated.
    public var noticeName: String
    /// What the author says about the terms of the file, in the author's words, shown before
    /// it is downloaded. Data, never translated.
    public var authorsTerms: String

    public init(
        source: ModelFile, sourceAddress: URL, recipe: ModelFile, template: ModelFile, manifest: ModelFile,
        notices: [ModelFile], noticeName: String, authorsTerms: String
    ) {
        self.source = source
        self.sourceAddress = sourceAddress
        self.recipe = recipe
        self.template = template
        self.manifest = manifest
        self.notices = notices
        self.noticeName = noticeName
        self.authorsTerms = authorsTerms
    }

    /// What a build is made from and is not needed after it.
    public var inputs: [ModelFile] {
        [source, recipe, template, manifest]
    }

    /// Everything this way downloads that the other does not.
    public var files: [ModelFile] {
        inputs + notices
    }
}

extension ModelArtifact {
    /// The files of the artifact that a build does not give and both ways download: its
    /// licence and its credits.
    public var filesNotBuilt: [ModelFile] {
        files.filter { $0.package == nil }
    }

    /// What there is to download when the package is built on the device, in bytes; `nil`
    /// for an artifact that cannot be built.
    public var builtDownloadSize: Int64? {
        build.map { plan in (plan.files + filesNotBuilt).reduce(0) { $0 + $1.size } }
    }
}
