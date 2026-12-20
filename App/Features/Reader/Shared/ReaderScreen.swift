import EhCore
import EhFeatures
import EhModels
import SwiftUI

/// Full-screen reader hosting background, UIKit reading engine, compare wipe, and design controls.
struct ReaderScreen: View {
    @State private var session: ReaderSession
    @Environment(\.dismiss) private var dismiss

    init(gallery: Gallery, initialPage: Int? = nil, detail: GalleryDetail? = nil) {
        _session = State(initialValue: ReaderSession(gallery: gallery, initialPage: initialPage, detail: detail))
    }

    var body: some View {
        let model = session.model
        ZStack {
            Color(uiColor: .readerBackground).ignoresSafeArea()
            ReaderEngineFrame(viewport: session.viewport) {
                ReaderEngineHost(model: model, bridge: session.bridge)
            }
            .gesture(ReaderWipeDividerGesture(viewport: session.viewport))
            ReaderTranslationWipe(model: model, viewport: session.viewport)
                .accessibilityElement(children: .contain)
                .accessibilitySortPriority(-1)
            ReaderControls(model: model, viewport: session.viewport)
        }
        .modifier(ReaderChrome(model: model))
        .background { ReaderTranslationAnnouncements(translation: model.translation) }
        .accessibilityAction(.escape) { dismiss() }
        .task { await model.start() }
        .onDisappear { model.close() }
    }
}

private final class ReaderSession {
    private let gallery: Gallery
    private let initialPage: Int?
    private let detail: GalleryDetail?

    private(set) lazy var model = ReaderModel(gallery: gallery, initialPage: initialPage, detail: detail)
    private(set) lazy var bridge = ReaderEngineBridge(model: model, viewport: viewport)
    let viewport = ReaderViewport()

    init(gallery: Gallery, initialPage: Int?, detail: GalleryDetail?) {
        self.gallery = gallery
        self.initialPage = initialPage
        self.detail = detail
    }
}

private struct ReaderControls: View {
    let model: ReaderModel
    let viewport: ReaderViewport

    @Environment(SettingsStore.self) private var settings

    var body: some View {
        switch settings.designReader {
        case .shelf: ShelfReaderControls(model: model, viewport: viewport)
        case .wall: WallReaderControls(model: model, viewport: viewport)
        case .ledger: LedgerReaderControls(model: model, viewport: viewport)
        }
    }
}

private struct ReaderEngineFrame<Content: View>: View {
    let viewport: ReaderViewport
    @ViewBuilder let content: Content

    @Environment(\.look) private var look
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        content
            .padding(.bottom, viewport.bottomInset)
            .ignoresSafeArea()
            .environment(\.readerPageStyle, ReaderPageStyle(look: look, accent: settings.accentColor))
    }
}

private struct ReaderEngineHost: View {
    let model: ReaderModel
    let bridge: ReaderEngineBridge

    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if !model.isReady {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.pageCount == 0 {
            ErrorStateView(
                title: L10n.Localizable.ErrorView.Headline.notFound,
                message: L10n.Localizable.ErrorView.Title.galleryUnavailable,
                systemImage: "book.closed",
                actionTitle: L10n.Localizable.ErrorView.Button.retry,
                secondaryAction: .init(title: L10n.Localizable.Common.close) { dismiss() },
                retry: { model.reloadAllImages() }
            )
            .onAppear {
                if !model.showsPanel { model.showsPanel = true }
            }
        } else {
            ReaderEngineView(
                configuration: configuration, initialPage: model.initialPage,
                proxy: bridge.proxy, dataSource: bridge, delegate: bridge
            )
        }
    }

    private var configuration: ReaderConfiguration {
        ReaderConfiguration(
            direction: direction,
            allowsDualPage: settings.enablesDualPageMode,
            exceptCover: settings.exceptCover,
            pageGap: settings.contentDividerHeight,
            maximumZoomScale: settings.maximumScaleFactor,
            doubleTapZoomScale: settings.doubleTapScaleFactor,
            prefetchLimit: settings.prefetchLimit,
            isLiveTextEnabled: model.isLiveTextEnabled
        )
    }

    private var direction: ReaderDirection {
        switch settings.readingDirection {
        case .vertical: .vertical
        case .rightToLeft: .rightToLeft
        case .leftToRight: .leftToRight
        }
    }
}

private struct ReaderChrome: ViewModifier {
    let model: ReaderModel
    @Environment(SettingsStore.self) private var settings

    func body(content: Content) -> some View {
        content
            .statusBarHidden(!model.showsPanel)
            .hud(model.notice?.hud) { model.notice = nil }
            .sensoryFeedback(.impact(flexibility: .soft), trigger: model.showsSliderPreview)
            .sensoryFeedback(.impact(weight: .light), trigger: model.destination) { _, destination in
                destination != nil
            }
            .onChange(of: settings.enablesLandscape) { _, isEnabled in
                model.enablesLandscapeDidChange(isEnabled)
            }
    }
}
