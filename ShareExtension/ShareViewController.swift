import UIKit
import UniformTypeIdentifiers

/// Forwards a shared web link to the main app by rewriting its scheme to `ehshoko://`.
final class ShareViewController: UIViewController {
    private var hasStarted = false

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !hasStarted else { return }
        hasStarted = true
        Task { await forwardSharedLink() }
    }

    private func forwardSharedLink() async {
        let appURL = await sharedLink().flatMap { link -> URL? in
            guard var components = URLComponents(url: link, resolvingAgainstBaseURL: false) else { return nil }
            components.scheme = "ehshoko"
            return components.url
        }
        guard let appURL, let application = findApplication() else {
            extensionContext?.completeRequest(returningItems: nil)
            return
        }
        // Open the main app BEFORE completing the extension so iOS does not tear down the
        // extension process before the URL handoff is delivered.
        application.open(appURL, options: [:]) { [weak self] _ in
            Task { @MainActor in self?.extensionContext?.completeRequest(returningItems: nil) }
        }
    }

    private func sharedLink() async -> URL? {
        let typeID = UTType.url.identifier
        let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
        for item in items {
            for provider in item.attachments ?? [] where provider.hasItemConformingToTypeIdentifier(typeID) {
                let url: URL? = await withCheckedContinuation { continuation in
                    _ = provider.loadObject(ofClass: URL.self) { url, _ in continuation.resume(returning: url) }
                }
                if let url { return url }
            }
        }
        return nil
    }

    private func findApplication() -> UIApplication? {
        var responder: UIResponder? = self
        while let current = responder {
            if let application = current as? UIApplication { return application }
            responder = current.next
        }
        return nil
    }
}
