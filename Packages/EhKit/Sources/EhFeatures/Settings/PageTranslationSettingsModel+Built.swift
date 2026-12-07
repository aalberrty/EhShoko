import EhCore
import EhModels
import Foundation

// A model whose package is built on this device from the file its author publishes: what
// the user is told before that file is downloaded, and what Models and licences shows for it.

/// What choosing a model that is built on this device means, shown before anything is
/// downloaded.
nonisolated public struct BuiltModelOffer: Identifiable, Equatable, Sendable {
    public var choice: PageTranslationChoice
    /// What is left to download: the author's file and what turns it into the model.
    public var bytes: Int64
    /// What the author says about the terms of the file, in the author's words.
    public var authorsTerms: String

    public init(choice: PageTranslationChoice, bytes: Int64, authorsTerms: String) {
        self.choice = choice
        self.bytes = bytes
        self.authorsTerms = authorsTerms
    }

    public var id: PageTranslationChoice { choice }
}

extension PageTranslationSettingsModel {
    /// Whether a model is one built on this device: the installed copy was, or building is
    /// this user's way to it.
    func isBuiltOnDevice(_ id: ModelArtifactID) -> Bool {
        store.isInstalledBuilt(id) || store.isBuiltOnDevice(id)
    }

    /// The question to ask before `choice` is downloaded: only for a model that is built on
    /// this device and is neither installed nor under way.
    func offer(forBuilding choice: PageTranslationChoice) -> BuiltModelOffer? {
        guard let id = choice.artifact, store.isBuiltOnDevice(id), let plan = store.catalog.artifact(id)?.build
        else { return nil }
        switch store.state(of: id) {
        case .missing, .failed:
            return BuiltModelOffer(
                choice: choice, bytes: store.bytesToDownload(for: [id]), authorsTerms: plan.authorsTerms
            )
        case .waiting, .downloading, .paused, .installing, .preparing, .installed:
            return nil
        }
    }

    /// The user said yes to an offer: its model is downloaded, built, and used once it is
    /// installed.
    public func accept(_ offer: BuiltModelOffer) async {
        builtOffer = nil
        guard canChoose(offer.choice) else { return }
        await take(offer.choice)
    }

    /// Shows the notices that came with what a model was built by, from the files kept
    /// beside it. Read off the main actor; nothing is shown when they cannot be read.
    public func showBuildNotices(of id: ModelArtifactID) async {
        guard store.isInstalledBuilt(id), let files = store.installedFiles(of: id),
              let plan = files.artifact.build
        else { return }
        let urls = plan.notices.map { files.file($0.path) }
        guard let text = await Self.readTexts(urls) else { return }
        licence = LicenceText(id: id, name: files.artifact.credit.name, text: text)
    }

    @concurrent
    nonisolated private static func readTexts(_ urls: [URL]) async -> String? {
        let texts = urls.compactMap { try? String(contentsOf: $0, encoding: .utf8) }
        return texts.count == urls.count && !texts.isEmpty ? texts.joined(separator: "\n\n") : nil
    }
}
