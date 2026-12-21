import EhCore
import EhFeatures
import EhModels
import EhNetworking
import SwiftUI

/// Global modal presentations above the bar switch: Settings, deep-link gallery sheet, daily
/// greeting, sign-in, Continue reader, post-install offer, and link HUD.
/// Static environment openers and background tasks live here so modal state updates never invalidate them.
struct ShellPresentations: ViewModifier {
    let model: AppModel
    let bar: BarStyle

    @State private var continueOrigin = ContinueReaderOrigin()

    func body(content: Content) -> some View {
        content
            .modifier(ShellModalPresentations(model: model, bar: bar, continueOrigin: continueOrigin))
            .background { ShellBackgroundTasks(model: model) }
            // Attached outside sheets so screens inside sheets inherit both openers too.
            .environment(\.openContinueReader, ContinueReaderOpener(router: model.router, origin: continueOrigin))
            .environment(\.openURL, OpenURLAction { [links = model.links] url in
                guard url.scheme == EhURL.appScheme else { return .systemAction }
                links.open(url)
                return .handled
            })
    }
}

/// Zero-content background runner isolating activation and deep-link tasks from presentation bodies.
private struct ShellBackgroundTasks: View {
    let model: AppModel

    var body: some View {
        Color.clear
            .task(id: model.links.request) { await model.links.handleRequest() }
            .task(id: model.activationRequest) { await model.performActivationWork() }
    }
}

/// Whichever of Settings and the gallery sheet opened second stays stacked above (`ShellSheetOrder`).
private struct ShellModalPresentations: ViewModifier {
    let model: AppModel
    let bar: BarStyle
    let continueOrigin: ContinueReaderOrigin

    @State private var lastRead: Gallery?
    @State private var sheetOrder = ShellSheetOrder()

    func body(content: Content) -> some View {
        let router = model.router
        let order = sheetOrder.next(
            isSettingsUp: router.isSettingsPresented, isGalleryUp: router.presentedGallery != nil
        )
        content
            .sheet(isPresented: settingsBinding(isAtRoot: order.settingsAtRoot)) {
                SettingsSheet(router: router)
                    .modifier(GallerySheet(router: router, isActive: true))
                    .topmostSheets(router: router, isTopmost: router.presentedGallery == nil)
            }
            .modifier(GallerySheet(
                router: router, isActive: order.galleryAtRoot, holdsSettings: order.settingsOverGallery
            ))
            .topmostSheets(
                router: router, isTopmost: router.presentedGallery == nil && !router.isSettingsPresented
            )
            .onChange(of: order) { _, order in sheetOrder = order }
            .readerCover(item: reading, source: continueSource, onExit: leaveReader, onDismiss: continueOrigin.clear)
            .onChange(of: router.reading) { _, request in
                if let request { lastRead = request.gallery }
            }
            .modifier(ExperienceOfferSlot(offer: model.experienceOffer, router: router))
            .modifier(ShellLinkHUD(links: model.links))
            .sensoryFeedback(.impact(weight: .light), trigger: router.presentedGallery?.gid) { _, new in new != nil }
    }

    private func continueSource(_ request: ReadingRequest) -> ReaderSourceID {
        let gid = request.gallery.gid
        switch continueOrigin.control(for: gid) ?? (bar == .tabs ? .bar : .card) {
        case .bar: return .continueBar(gid: gid)
        case .card: return .continueCard(gid: gid)
        }
    }

    private func leaveReader(_ exit: ReaderExit) {
        let router = model.router
        switch exit {
        case .gallery:
            if let lastRead { router.selectedStack.push(.detail(lastRead)) }
        case .comments:
            if let lastRead { router.selectedStack.push(.detail(lastRead, intent: .comments(scrollTo: nil))) }
        case .search(let keyword):
            router.selectedStack.push(.search(keyword: keyword))
        case .signIn:
            router.presentSignIn()
        }
    }

    private func settingsBinding(isAtRoot: Bool) -> Binding<Bool> {
        Binding(
            get: { isAtRoot },
            set: { if !$0, isAtRoot { model.router.dismissSettings() } }
        )
    }

    private var reading: Binding<ReadingRequest?> {
        Binding(get: { model.router.reading }, set: { model.router.reading = $0 })
    }
}

private struct ShellLinkHUD: ViewModifier {
    let links: DeepLinkModel

    func body(content: Content) -> some View {
        content.hud(configuration) { links.progress = nil }
    }

    private var configuration: HUDConfiguration? {
        switch links.progress {
        case .loading: .loading
        case .failed: .error(caption: L10n.Localizable.Hud.Error.openLink)
        case nil: nil
        }
    }
}

struct SettingsSheet: View {
    let router: AppRouter

    var body: some View {
        RoutedStack(router: router.settings) {
            SettingsScreen()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        SheetConfirmButton { router.dismissSettings() }
                    }
                }
        }
        .pushesGalleries(on: router.settings)
    }
}

// MARK: - Deep-Link Gallery Sheet & Sheet Ordering

struct GallerySheet: ViewModifier {
    let router: AppRouter
    let isActive: Bool
    var holdsSettings = false

    @Environment(\.chrome) private var chrome

    func body(content: Content) -> some View {
        content.sheet(item: presentedGallery) { gallery in
            GallerySheetStack(router: router, gallery: gallery)
                .environment(\.chrome, chrome.presented(isSheet: true))
                .sheet(isPresented: settings) {
                    SettingsSheet(router: router)
                        .topmostSheets(router: router, isTopmost: true)
                }
                .topmostSheets(router: router, isTopmost: !holdsSettings)
        }
    }

    private var presentedGallery: Binding<Gallery?> {
        Binding(
            get: { isActive ? router.presentedGallery : nil },
            set: { if $0 == nil, isActive { router.dismissPresentedGallery() } }
        )
    }

    private var settings: Binding<Bool> {
        Binding(
            get: { holdsSettings && router.isSettingsPresented },
            set: { if !$0, holdsSettings { router.dismissSettings() } }
        )
    }
}

private struct GallerySheetStack: View {
    let router: AppRouter
    let gallery: Gallery

    var body: some View {
        BottomChrome(router: router.presented) {
            RoutedStack(router: router.presented) {
                GalleryPage(
                    gallery: gallery,
                    intent: router.takePresentedGalleryTarget(for: gallery.gid).map(DetailIntent.init)
                )
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        SheetCloseButton { router.dismissPresentedGallery() }
                    }
                }
            }
        }
        .pushesGalleries(on: router.presented)
    }
}

nonisolated struct ShellSheetOrder: Equatable, Sendable {
    var isSettingsUp = false
    var isGalleryUp = false
    var settingsOverGallery = false

    func next(isSettingsUp: Bool, isGalleryUp: Bool) -> ShellSheetOrder {
        let settingsOverGallery: Bool = if !isSettingsUp || !isGalleryUp {
            false
        } else if self.isSettingsUp, self.isGalleryUp {
            self.settingsOverGallery
        } else {
            self.isGalleryUp && !self.isSettingsUp
        }
        return ShellSheetOrder(
            isSettingsUp: isSettingsUp, isGalleryUp: isGalleryUp, settingsOverGallery: settingsOverGallery
        )
    }

    var settingsAtRoot: Bool { isSettingsUp && !settingsOverGallery }
    var galleryAtRoot: Bool { isGalleryUp && (!isSettingsUp || settingsOverGallery) }
}

// MARK: - Continue Reader Opener & Origin

nonisolated enum ContinueControl: Hashable, Sendable {
    case bar
    case card
}

nonisolated struct ContinueReaderOpener: Equatable {
    private weak var router: AppRouter?
    private weak var origin: ContinueReaderOrigin?

    init(router: AppRouter?, origin: ContinueReaderOrigin?) {
        self.router = router
        self.origin = origin
    }

    @MainActor
    func callAsFunction(_ item: ContinueItem, from control: ContinueControl) {
        origin?.record(control, for: item.gallery.gid)
        router?.reading = ReadingRequest(gallery: item.gallery, page: item.page)
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.router === rhs.router && lhs.origin === rhs.origin
    }
}

/// Non-observable box recording which Continue control opened the reader so its zoom matches.
final class ContinueReaderOrigin {
    private var gid: String?
    private var control: ContinueControl?

    func record(_ control: ContinueControl, for gid: String) {
        self.gid = gid
        self.control = control
    }

    func control(for gid: String) -> ContinueControl? {
        self.gid == gid ? control : nil
    }

    func clear() {
        gid = nil
        control = nil
    }
}

extension EnvironmentValues {
    @Entry var openContinueReader = ContinueReaderOpener(router: nil, origin: nil)
}

// MARK: - Experience Offer, New Dawn Greeting & Topmost Sheets

private struct ExperienceOfferSlot: ViewModifier {
    let offer: ExperienceOfferModel
    let router: AppRouter

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: isPresented, onDismiss: { offer.didDismiss() }) {
                ExperienceOfferSheet(model: offer)
            }
            .onChange(of: router.presentedGallery != nil) { _, isPresented in
                if isPresented { offer.linkPresented() }
            }
    }

    private var isPresented: Binding<Bool> {
        Binding(
            get: { offer.isPresented },
            // Only user swipe triggers "Not now"; suppression by lock/greeting keeps the offer queued.
            set: { if !$0, offer.isPresented { offer.notNow() } }
        )
    }
}

extension View {
    /// The sheets that rise over whichever surface is on top (a screen, Settings or the gallery
    /// sheet): the daily greeting and the sign-in.
    func topmostSheets(router: AppRouter, isTopmost: Bool) -> some View {
        modifier(NewDawnPresenter(router: router, isTopmost: isTopmost))
            .signInSheet(router: router, isTopmost: isTopmost)
    }
}

private struct NewDawnPresenter: ViewModifier {
    let router: AppRouter
    let isTopmost: Bool

    func body(content: Content) -> some View {
        content
            .sheet(item: greeting) { greeting in
                NewDawnSheet(greeting: greeting)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
            .sensoryFeedback(.impact(weight: .light), trigger: isTopmost ? router.presentedGreeting : nil) { _, new in
                new != nil
            }
    }

    private var greeting: Binding<Greeting?> {
        Binding(
            get: { isTopmost ? router.presentedGreeting : nil },
            set: { if $0 == nil, isTopmost { router.presentedGreeting = nil } }
        )
    }
}

struct NewDawnSheet: View {
    let greeting: Greeting

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.look) private var look
    @State private var width: CGFloat = 0

    private var sunWidth: CGFloat { width * 0.4 }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Sun(width: sunWidth, color: look.rating, showsRays: colorScheme == .light)
                .offset(x: sunWidth / 2, y: -sunWidth / 2)
                .accessibilityHidden(true)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    line(L10n.Localizable.NewDawnView.Title.first, font: .largeTitle, color: look.label)
                    line(L10n.Localizable.NewDawnView.Title.second, font: .title2, color: look.secondaryLabel)
                    line(greeting.gainContent ?? "", font: .title3, color: look.label)
                        .padding(.top, 40)
                }
                .padding(.horizontal, Tokens.Spacing.xLarge)
                .padding(.top, sunWidth * 0.8)
                .padding(.bottom, Tokens.Spacing.xLarge)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .safeAreaInset(edge: .bottom) {
            Button {
                dismiss()
            } label: {
                Text(L10n.Localizable.EhSettingView.ToolbarItem.Button.done)
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .glassProminentButtonStyle()
            .controlSize(.large)
            .buttonBorderShape(.capsule)
            .padding(.horizontal, Tokens.Spacing.xLarge)
            .padding(.vertical, Tokens.Spacing.medium)
        }
        .ignoresSafeArea(edges: .top)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    private func line(_ text: String, font: Font, color: Color) -> some View {
        Text(text)
            .font(font)
            .fontWeight(.bold)
            .fontDesign(look.titleDesign)
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct Sun: View {
    let width: CGFloat
    let color: Color
    let showsRays: Bool

    var body: some View {
        ZStack {
            Circle()
                .fill(color)
                .frame(width: width, height: width)
            if showsRays {
                ForEach(0..<8, id: \.self) { index in
                    ray(at: Double(index) * 45 + 22.5)
                }
            }
        }
    }

    private func ray(at degrees: Double) -> some View {
        let beam = width / 10
        let distance = width / 1.2
        let radians = degrees * .pi / 180
        return RoundedRectangle(cornerRadius: beam / 3)
            .fill(color)
            .frame(width: beam, height: beam * 5)
            .rotationEffect(.degrees(degrees))
            .offset(x: distance * sin(radians), y: -distance * cos(radians))
    }
}
