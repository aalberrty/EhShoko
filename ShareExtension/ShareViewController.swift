import UIKit
import UniformTypeIdentifiers

/// Forwards a shared web link to the main app by rewriting its scheme to `ehshoko://`.
final class ShareViewController: UIViewController {
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        Task { await forwardSharedLink() }
    }

    private func forwardSharedLink() async {
        let appURL = await sharedLink().flatMap { link -> URL? in
            guard var components = URLComponents(url: link, resolvingAgainstBaseURL: false) else { return nil }
            components.scheme = "ehshoko"
            return components.url
        }
        extensionContext?.completeRequest(returningItems: nil) { [weak self] _ in
            guard let appURL else { return }
            Task { @MainActor in self?.openInMainApp(appURL) }
        }
    }

    private func sharedLink() async -> URL? {
        let typeID = UTType.url.identifier
        guard let item = extensionContext?.inputItems.first as? NSExtensionItem,
              let provider = item.attachments?.first(where: { $0.hasItemConformingToTypeIdentifier(typeID) })
        else { return nil }
        return await withCheckedContinuation { continuation in
            _ = provider.loadObject(ofClass: URL.self) { url, _ in continuation.resume(returning: url) }
        }
    }

    private func openInMainApp(_ url: URL) {
        var responder: UIResponder? = self
        while let current = responder {
            if let application = current as? UIApplication {
                application.open(url, options: [:], completionHandler: nil)
                return
            }
            responder = current.next
        }
    }
}
