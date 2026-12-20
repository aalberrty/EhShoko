import EhFeatures
import EhModels
import SwiftUI
import UIKit

/// Bridges scene-level appearance (color scheme, tint) and hosts the privacy blur/lock overlay in
/// a dedicated window above sheets, alerts, and full-screen covers.
struct SceneWindowBridge: UIViewRepresentable {
    let colorScheme: PreferredColorScheme
    let look: Look
    let accentColor: RGBColor
    let lock: AppLockModel
    let isPrivacyOverlayVisible: Bool
    let unlock: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(lock: lock, unlock: unlock)
    }

    func makeUIView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        let coordinator = context.coordinator
        view.onMoveToWindow = { [weak coordinator] window in coordinator?.attach(to: window) }
        return view
    }

    func updateUIView(_ view: AnchorView, context: Context) {
        context.coordinator.update(
            style: colorScheme.userInterfaceStyle,
            tint: look.tint(for: accentColor).uiTint,
            look: look,
            accentColor: accentColor,
            showsPrivacyOverlay: isPrivacyOverlayVisible
        )
    }

    static func dismantleUIView(_ view: AnchorView, coordinator: Coordinator) {
        view.onMoveToWindow = nil
        coordinator.tearDown()
    }

    final class AnchorView: UIView {
        var onMoveToWindow: ((UIWindow?) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            onMoveToWindow?(window)
        }
    }

    final class Coordinator {
        private static let overlayLevel = UIWindow.Level.alert + 1
        private static let hideDelay: Duration = .milliseconds(150)

        private let lock: AppLockModel
        private let unlock: () -> Void
        private let snapshot = PrivacySnapshot()
        private weak var hostWindow: UIWindow?
        private var overlayWindow: UIWindow?
        private weak var overlayController: PrivacyOverlayController?
        private var pendingHide: Task<Void, Never>?

        private var style: UIUserInterfaceStyle = .unspecified
        private var tint: UIColor?
        private var look: Look = .shelf
        private var accentColor = RGBColor.systemBlue
        private var showsOverlay = false
        private var wasLocked = false

        init(lock: AppLockModel, unlock: @escaping () -> Void) {
            self.lock = lock
            self.unlock = unlock
        }

        func attach(to window: UIWindow?) {
            guard let window, window !== hostWindow else { return }
            hostWindow?.accessibilityElementsHidden = false
            hostWindow = window
            apply()
        }

        func tearDown() {
            pendingHide?.cancel()
            pendingHide = nil
            clearOverlayWindow()
            hostWindow?.accessibilityElementsHidden = false
            hostWindow = nil
            snapshot.clear()
        }

        func update(
            style: UIUserInterfaceStyle, tint: UIColor, look: Look, accentColor: RGBColor, showsPrivacyOverlay: Bool
        ) {
            self.style = style
            self.tint = tint
            if look != self.look || accentColor != self.accentColor {
                self.look = look
                self.accentColor = accentColor
                overlayController?.rootView = overlayView
            }
            showsOverlay = showsPrivacyOverlay
            apply()
        }

        private var overlayView: PrivacyOverlayView {
            PrivacyOverlayView(lock: lock, snapshot: snapshot, unlock: unlock, look: look, accentColor: accentColor)
        }

        private func apply() {
            guard let hostWindow, let scene = hostWindow.windowScene else { return }
            if let existing = overlayWindow, existing.windowScene !== scene {
                pendingHide?.cancel()
                pendingHide = nil
                clearOverlayWindow()
            }
            for window in [hostWindow, overlayWindow].compactMap(\.self) {
                if window.overrideUserInterfaceStyle != style { window.overrideUserInterfaceStyle = style }
                if window.tintColor != tint { window.tintColor = tint }
            }
            if showsOverlay {
                showOverlay(in: scene, over: hostWindow)
            } else {
                hideOverlay()
            }
            if lock.isLocked && !wasLocked {
                hostWindow.endEditing(true)
            }
            wasLocked = lock.isLocked
        }

        private func showOverlay(in scene: UIWindowScene, over host: UIWindow) {
            pendingHide?.cancel()
            pendingHide = nil
            if let existing = overlayWindow, existing.windowScene !== scene {
                clearOverlayWindow()
            }
            let window = overlayWindow ?? makeOverlayWindow(in: scene)
            guard window.isHidden else { return }
            snapshot.capture(host)
            window.isHidden = false
            host.accessibilityElementsHidden = true
        }

        private func hideOverlay() {
            guard let window = overlayWindow, !window.isHidden, pendingHide == nil else { return }
            pendingHide = Task { [weak self] in
                guard (try? await Task.sleep(for: Self.hideDelay)) != nil, let self else { return }
                guard !Task.isCancelled, !showsOverlay else { return }
                window.isHidden = true
                hostWindow?.accessibilityElementsHidden = false
                snapshot.clear()
                pendingHide = nil
            }
        }

        private func clearOverlayWindow() {
            overlayWindow?.isHidden = true
            overlayWindow?.rootViewController = nil
            overlayWindow = nil
            overlayController = nil
        }

        private func makeOverlayWindow(in scene: UIWindowScene) -> UIWindow {
            let window = UIWindow(windowScene: scene)
            window.windowLevel = Self.overlayLevel
            window.overrideUserInterfaceStyle = style
            window.tintColor = tint
            let root = PrivacyOverlayController(rootView: overlayView, snapshot: snapshot)
            root.view.backgroundColor = .clear
            window.rootViewController = root
            overlayController = root
            window.isHidden = true
            overlayWindow = window
            return window
        }
    }
}

@Observable
final class PrivacySnapshot {
    private(set) var view: UIView?

    func capture(_ window: UIWindow) {
        view = window.snapshotView(afterScreenUpdates: false)
    }

    func clear() {
        view = nil
    }
}

/// Drops the snapshot on resize/rotation so the overlay falls back to live material blur.
private final class PrivacyOverlayController: UIHostingController<PrivacyOverlayView> {
    private let snapshot: PrivacySnapshot

    init(rootView: PrivacyOverlayView, snapshot: PrivacySnapshot) {
        self.snapshot = snapshot
        super.init(rootView: rootView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewWillTransition(to size: CGSize, with coordinator: any UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        snapshot.clear()
    }
}

// MARK: - Privacy Overlay

struct PrivacyOverlayView: View {
    let lock: AppLockModel
    let snapshot: PrivacySnapshot
    let unlock: () -> Void
    let look: Look
    let accentColor: RGBColor

    var body: some View {
        ZStack {
            if let view = snapshot.view {
                look.background
                SnapshotView(view: view)
                    .id(ObjectIdentifier(view))
                    .blur(radius: lock.blurRadius)
                    .allowsHitTesting(lock.blurRadius < 1)
                    .accessibilityHidden(lock.blurRadius >= 1)
                    .animation(.linear(duration: 0.1), value: lock.blurRadius)
            } else {
                Rectangle()
                    .fill(.ultraThickMaterial)
                    .opacity(lock.blurRadius > 0 || lock.isLocked ? 1 : 0)
                    .animation(.linear(duration: 0.1), value: lock.blurRadius)
            }
            if lock.isLocked {
                LockControl(isAuthenticating: lock.isAuthenticating, action: unlock)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
        }
        .ignoresSafeArea()
        .animation(.default, value: lock.isLocked)
        .lookEnvironment(look, accent: accentColor)
    }
}

private struct SnapshotView: UIViewRepresentable {
    let view: UIView

    func makeUIView(context: Context) -> UIView {
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}

private struct LockControl: View {
    let isAuthenticating: Bool
    let action: () -> Void

    @State private var taps = 0
    @Environment(\.look) private var look

    var body: some View {
        Button {
            taps += 1
            action()
        } label: {
            VStack(spacing: Tokens.Spacing.medium) {
                ZStack {
                    if isAuthenticating {
                        ProgressView()
                            .controlSize(.large)
                    } else {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 44, weight: .regular))
                            .foregroundStyle(look.label)
                    }
                }
                .frame(width: 96, height: 96)
                .background(look.fill, in: .circle)
                Text(L10n.Localizable.LocalAuthorization.tapToUnlock)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(look.secondaryLabel)
            }
            .opacity(isAuthenticating ? 0.6 : 1)
            .animation(.easeInOut(duration: 0.2), value: isAuthenticating)
            .contentShape(.rect)
        }
        .buttonStyle(.cardPress)
        .disabled(isAuthenticating)
        .sensoryFeedback(.impact(flexibility: .soft), trigger: taps)
        .accessibilityLabel(L10n.Localizable.LocalAuthorization.reason)
        .accessibilityHint(L10n.Localizable.LocalAuthorization.tapToUnlock)
    }
}
