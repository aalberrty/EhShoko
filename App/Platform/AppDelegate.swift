import Dependencies
import EhCore
import UIKit

/// Owns the interface orientation mask, background model-download handoff, and memory warnings.
final class AppDelegate: NSObject, UIApplicationDelegate {
    private static var orientationMask: UIInterfaceOrientationMask =
        UIDevice.current.userInterfaceIdiom == .pad ? .all : [.portrait, .portraitUpsideDown]

    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        Self.orientationMask
    }

    func application(
        _ application: UIApplication,
        handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        @Dependency(\.pageTranslationModelStore) var modelStore
        let backgroundTask = BackgroundTime(named: "PageTranslationModels")
        modelStore.handleBackgroundSessionEvents(identifier: identifier) {
            completionHandler()
            backgroundTask.end()
        }
    }

    func applicationDidReceiveMemoryWarning(_ application: UIApplication) {
        PageTranslationService.memoryWarningReceived()
    }

    static func setOrientationLock(_ lock: OrientationLock) {
        let newMask: UIInterfaceOrientationMask = lock == .portrait ? [.portrait, .portraitUpsideDown] : .all
        guard newMask != orientationMask else { return }
        orientationMask = newMask
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows {
                window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            }
            if lock == .portrait {
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait))
            }
        }
    }
}

private final class BackgroundTime {
    private var identifier = UIBackgroundTaskIdentifier.invalid

    init(named name: String) {
        identifier = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in self?.end() }
    }

    func end() {
        guard identifier != .invalid else { return }
        UIApplication.shared.endBackgroundTask(identifier)
        identifier = .invalid
    }
}
