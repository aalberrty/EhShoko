import EhCore
import EhFeatures
import EhModels
import SwiftUI
import UIKit

// MARK: - WallReaderControls

/// Wall's floating reader controls: top-leading Close and bottom cluster (Translate, scrub capsule,
/// More) with filmstrip and translation row. Dynamic observation is gated behind `isShown` so
/// hidden page turns do zero work while keeping glass containers and `reader.close` mounted.
struct WallReaderControls: View {
    let model: ReaderModel
    let viewport: ReaderViewport

    @Environment(SettingsStore.self) private var settings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shape = ReaderScreenShape()

    var body: some View {
        let isShown = model.showsPanel
        let direction = settings.readingDirection
        let slide = reduceMotion ? 0 : WallReaderMetrics.slide
        ReaderControlsLayer(isShown: isShown, spacing: WallReaderMetrics.clusterSpacing) {
            VStack(spacing: 0) {
                ReaderCloseControl()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, ReaderMetrics.edgeInset)
                    .padding(.top, ReaderMetrics.topInset)
                    // Slides above the safe area when hidden (checked by `TranslationWalks+Wipe`).
                    .offset(y: isShown ? 0 : -slide)

                Spacer(minLength: 0)

                WallReaderBottom(
                    model: model, isReversed: direction == .rightToLeft,
                    offersDualPage: shape.isLandscape && direction != .vertical, isShown: isShown
                )
                .padding(.bottom, shape.bottom(inset: WallReaderMetrics.clusterReach))
                .offset(y: isShown ? 0 : slide)
            }
        }
        .ignoresSafeArea(.container, edges: .bottom)
        .onGeometryChange(for: ReaderScreenShape.self) { ReaderScreenShape($0) } action: { shape = $0 }
        .animation(.smooth(duration: 0.3), value: isShown)
        .onAppear { model.previewStripLength = WallReaderMetrics.filmLength }
        .readerDestinationSheets(model)
    }
}

private struct WallReaderBottom: View {
    let model: ReaderModel
    let isReversed: Bool
    let offersDualPage: Bool
    let isShown: Bool

    var body: some View {
        VStack(spacing: WallReaderMetrics.filmGap) {
            WallReaderFilmstrip(model: model, isReversed: isReversed, isShown: isShown)
            VStack(spacing: Tokens.Spacing.medium) {
                WallReaderTranslationRow(model: model, isShown: isShown)
                HStack(spacing: WallReaderMetrics.clusterSpacing) {
                    WallReaderTranslateCircle(model: model, isShown: isShown)
                    WallReaderScrubCapsule(model: model, isReversed: isReversed, isShown: isShown)
                    WallReaderMoreMenu(model: model, offersDualPage: offersDualPage, isShown: isShown)
                        .glassSurface(in: .circle, isInteractive: true)
                }
            }
            .frame(maxWidth: WallReaderMetrics.clusterMaximumWidth)
            .padding(.horizontal, WallReaderMetrics.clusterInset)
        }
    }
}

nonisolated enum WallReaderMetrics {
    static let clusterHeight: CGFloat = 52
    static let rowHeight: CGFloat = 44
    static let clusterSpacing: CGFloat = 8
    static let clusterInset: CGFloat = 12
    static let clusterMaximumWidth: CGFloat = 560
    static let clusterReach: CGFloat = 8
    static let filmGap: CGFloat = 8
    static let filmLength = 11
    static let slide: CGFloat = 32
}

// MARK: - WallReaderFilmstrip (Single Lightweight Compositing Pass)

struct WallReaderFilmstrip: View {
    let model: ReaderModel
    let isReversed: Bool
    let isShown: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isUp = isShown && model.showsSliderPreview
        Color.clear
            .frame(height: Self.height)
            .overlay(alignment: .bottom) {
                if isUp {
                    WallReaderFilm(model: model, isReversed: isReversed)
                        .transition(reduceMotion ? .opacity : .offset(y: Self.rise).combined(with: .opacity))
                }
            }
            .animation(.snappy(duration: 0.25), value: isUp)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    static let shadowRoom: CGFloat = 8
    private static let height: CGFloat = 70 + shadowRoom * 2
    private static let rise: CGFloat = 24
}

/// Replaces offscreen GPU `.mask` compositing with per-distance thumbnail opacity attenuation.
private struct WallReaderFilm: View {
    let model: ReaderModel
    let isReversed: Bool

    private static let maximumWidth: CGFloat = 440
    private static let edgeFade: [Double] = [1.0, 0.85, 0.6, 0.35, 0.15, 0]

    var body: some View {
        ReaderThumbnailStrip(
            model: model, length: WallReaderMetrics.filmLength, isReversed: isReversed,
            width: 34, currentWidth: 50, outline: .white, outlineOffset: 1,
            opacityByDistance: Self.edgeFade, spacing: 5,
            alignment: .bottom, edgeBorder: .black.opacity(0.35)
        )
        .fixedSize()
        .frame(maxWidth: Self.maximumWidth)
        .padding(.vertical, WallReaderFilmstrip.shadowRoom)
    }
}

// MARK: - WallReaderMoreMenu

private struct WallReaderMoreMenu: View {
    private struct Snapshot {
        var isAutoPlayOn = false
        var hasFailedPages = false
    }

    let model: ReaderModel
    let offersDualPage: Bool
    let isShown: Bool

    @Environment(SettingsStore.self) private var settings
    @Environment(\.lookTint) private var tint
    @State private var frozen = ReaderFrozenBox(Snapshot())

    var body: some View {
        let shown: Snapshot
        if isShown {
            let fresh = Snapshot(isAutoPlayOn: model.autoPlay != .off, hasFailedPages: model.failedPageCount > 0)
            frozen.value = fresh
            shown = fresh
        } else {
            shown = frozen.value
        }
        return ReaderMoreButton(
            size: WallReaderMetrics.clusterHeight, weight: .semibold, maximumTextSize: .accessibilityMedium,
            order: .fixed
        ) { [model, settings, offersDualPage] in
            let groups = ReaderMenuGroups(model: model, settings: settings, offersDualPage: offersDualPage)
            return [
                groups.page(),
                groups.group([groups.reloadAll, groups.retryFailed]),
                groups.options(),
                Self.reading(groups),
            ]
        }
        .overlay(alignment: .topTrailing) {
            if shown.hasFailedPages || shown.isAutoPlayOn {
                Circle()
                    .fill(shown.hasFailedPages ? Color.orange : tint)
                    .frame(width: ReaderTranslationMark.size, height: ReaderTranslationMark.size)
                    .padding(11)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }

    private static func reading(_ groups: ReaderMenuGroups) -> UIMenu {
        let settingsAction = groups.action(
            L10n.Localizable.ReadingView.ToolbarItem.Button.readingSetting, symbol: "gearshape"
        ) { model, _ in
            model.showSettings()
        }
        let direction = groups.settings.readingDirection
        let directions = UIMenu(
            title: L10n.Localizable.ReadingSettingView.Title.direction,
            image: UIImage(systemName: direction.symbolName), options: .singleSelection,
            children: ReadingDirection.allCases.map { choice in
                groups.action(
                    choice.localizedName, symbol: choice.symbolName, isOn: choice == direction
                ) { _, store in
                    store.readingDirection = choice
                }
            }
        )
        let policy = groups.model.autoPlay
        let autoPlay = UIMenu(
            title: L10n.Localizable.Reader.autoplay, image: UIImage(systemName: "timer"), options: .singleSelection,
            children: ReaderAutoPlayPolicy.allCases.map { choice in
                groups.action(choice.localizedName, isOn: choice == policy) { model, _ in
                    model.setAutoPlay(choice)
                }
            }
        )
        return groups.group([settingsAction, directions, autoPlay])
    }
}
