import Dependencies
import EhCore
import EhFeatures
import EhModels
import SwiftUI

/// App root: shows launch status until the database is ready, then hands off to `ShellRoot`.
/// Owns global look/accent environment, scene lifecycle, external links, and privacy lock bridge.
struct AppShellView: View {
    @State private var model: AppModel = {
        let model = AppModel()
        model.lock.localizedReason = L10n.Localizable.LocalAuthorization.reason
        // Restore remembered place before first render so frame 0 lands on the right screen.
        ShellLaunch.restorePlace(in: model.router)
        return model
    }()

    @State private var launchRetry = 0
    @Environment(\.scenePhase) private var scenePhase
    @Dependency(\.settings) private var settings

    var body: some View {
        ZStack {
            if model.launchState == .ready {
                ShellRoot(model: model)
                    .transition(.opacity)
            } else {
                LaunchStatusView(model: model) {
                    launchRetry += 1
                }
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.25), value: model.launchState == .ready)
        .lookEnvironment(Look(settings.look), accent: settings.accentColor)
        .windowLook(Look(settings.look))
        .environment(model.router)
        .environment(settings)
        .background {
            SceneWindowBridgeHost(model: model, settings: settings)
        }
        .onAppear { PerformanceSignposts.rootAppeared() }
        .onOpenURL { model.links.open($0) }
        .harnessLaunchActions { model.links.open($0) }
        .onChange(of: scenePhase, initial: true) { _, phase in
            model.scenePhaseChanged(to: AppModel.ScenePhase(phase))
        }
        .task(id: LaunchAttemptKey(attempt: model.launchAttempt, retry: launchRetry)) {
            await model.launch(firstLists: StartStructure.firstLists(settings))
        }
        .task { await model.followTagExtensionSetting() }
    }
}

private nonisolated struct LaunchAttemptKey: Hashable {
    let attempt: Int
    let retry: Int
}

/// Isolated background host so `AppShellView.body` does not subscribe to privacy lock or color scheme updates.
private struct SceneWindowBridgeHost: View {
    let model: AppModel
    let settings: SettingsStore

    var body: some View {
        SceneWindowBridge(
            colorScheme: settings.preferredColorScheme,
            look: Look(settings.look),
            accentColor: settings.accentColor,
            lock: model.lock,
            isPrivacyOverlayVisible: model.lock.blurRadius > 0 || model.lock.isLocked,
            unlock: model.unlock
        )
    }
}

private extension AppModel.ScenePhase {
    init(_ phase: SwiftUI.ScenePhase) {
        switch phase {
        case .active: self = .active
        case .background: self = .background
        default: self = .inactive
        }
    }
}

// MARK: - Shell Root & Place Memory

/// Bar switch point (`TabsShell` vs `CommandShell`) with global presentations and services above it.
/// Keeping presentations above the switch preserves open sheets/readers when design choices change.
struct ShellRoot: View {
    let model: AppModel

    @State private var continueModel = ContinueModel()
    @Namespace private var zoom
    @Environment(SettingsStore.self) private var settings

    @Dependency(\.filterStore) private var filterStore
    @Dependency(\.userStore) private var userStore
    @Dependency(\.tagTranslationService) private var tagTranslationService
    @Dependency(\.accountSession) private var accountSession

    var body: some View {
        let router = model.router
        bars
            .modifier(ShellPresentations(model: model, bar: settings.designBar))
            .modifier(ShellPlaceMemory(router: router))
            .onChange(of: settings.designBar) { router.resetNavigation() }
            .onChange(of: StartStructure.style(settings)) { router.resetNavigation() }
            .task { await continueModel.observe() }
            // TipKit opens off-main-actor after launch so it never blocks first frame.
            .task { await TipsConfiguration.configure() }
            .environment(\.zoomNamespace, zoom)
            .environment(continueModel)
            .environment(filterStore)
            .environment(userStore)
            .environment(tagTranslationService)
            .environment(accountSession)
    }

    @ViewBuilder
    private var bars: some View {
        switch settings.designBar {
        case .tabs:
            TabsShell(model: model)
                .environment(\.chrome, ChromeContext(bar: .tabs))
        case .command:
            CommandShell(model: model)
                .environment(\.chrome, ChromeContext(bar: .command))
        }
    }
}

/// Isolated modifier so place navigation updates only this observer, never `ShellRoot.body`.
private struct ShellPlaceMemory: ViewModifier {
    let router: AppRouter
    @Environment(SettingsStore.self) private var settings

    func body(content: Content) -> some View {
        content.onChange(of: router.place) { _, place in
            ShellLaunch.remember(place, in: settings)
        }
    }
}

enum ShellLaunch {
    static func restorePlace(in router: AppRouter) {
        @Dependency(\.settings) var settings
        guard StartStructure.style(settings) == .ledger, let place = settings.lastPlace else { return }
        router.home.path = [.galleryList(place)]
    }

    static func remember(_ place: Place, in settings: SettingsStore) {
        guard StartStructure.style(settings) == .ledger else { return }
        let kind: GalleryListKind? = if case .list(let kind) = place { kind } else { nil }
        if settings.lastPlace != kind {
            settings.lastPlace = kind
        }
    }
}

// MARK: - Launch Status

struct LaunchStatusView: View {
    @Bindable var model: AppModel
    var retry: () -> Void = {}
    @Environment(\.look) private var look

    private static let progressDelay: Duration = .milliseconds(400)
    @State private var showsProgress = false
    @State private var dropConfirmations = 0

    var body: some View {
        ZStack {
            // Matches the empty launch storyboard until a slow load or error needs status UI.
            Color(.systemBackground).ignoresSafeArea()
            look.background
                .ignoresSafeArea()
                .opacity(showsStatus ? 1 : 0)
            switch model.launchState {
            case .launching:
                if showsProgress {
                    LoadingStateView(title: L10n.Localizable.LoadingView.Title.preparingDatabase)
                        .transition(.opacity)
                }
            case .failed(let error):
                failure(error)
                    .transition(.opacity)
            case .ready:
                EmptyView()
            }
        }
        .animation(.default, value: model.launchState)
        .animation(.default, value: showsProgress)
        .sensoryFeedback(.warning, trigger: dropConfirmations)
        .task(id: model.launchAttempt) {
            showsProgress = model.launchAttempt > 0
            guard (try? await Task.sleep(for: Self.progressDelay)) != nil else { return }
            showsProgress = true
        }
    }

    private var showsStatus: Bool {
        switch model.launchState {
        case .launching: showsProgress
        case .failed: true
        case .ready: false
        }
    }

    private func failure(_ error: AppError) -> some View {
        ErrorStateView(
            error: error,
            actionTitle: L10n.Localizable.ErrorView.Button.retry,
            secondaryAction: .init(title: L10n.Localizable.ErrorView.Button.dropDatabase) {
                model.isConfirmingDatabaseDrop = true
            },
            retry: {
                showsProgress = true
                retry()
            }
        )
        .confirmationDialog(
            Text(verbatim: ""), isPresented: $model.isConfirmingDatabaseDrop, titleVisibility: .hidden
        ) {
            Button(L10n.Localizable.ConfirmationDialog.Button.dropDatabase, role: .destructive) {
                dropConfirmations += 1
                model.dropDatabase()
            }
        } message: {
            Text(L10n.Localizable.ConfirmationDialog.Title.dropDatabase)
        }
    }
}
