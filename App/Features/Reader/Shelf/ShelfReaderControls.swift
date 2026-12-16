import EhCore
import EhFeatures
import SwiftUI

/// Shelf's reader controls (`shelf.md` section 5): a top group (Close, the title with the page,
/// Share and More) and a bottom panel (the strip of thumbnails, the slider, and Auto-play, the
/// reading direction and Settings), each in a glass container of its own.
///
/// Both stay in the hierarchy while hidden (`ReaderControlsLayer`), and slide a little as they
/// fade: the top group up, the panel down. They float over the engine without changing its
/// layout, so this design never sets the viewport, and showing or hiding them re-renders
/// nothing of the engine. The strip's thumbnails load while the panel shows.
struct ShelfReaderControls: View {
    let model: ReaderModel
    let viewport: ReaderViewport

    @Environment(SettingsStore.self) private var settings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shape = ReaderScreenShape()

    var body: some View {
        let isShown = model.showsPanel
        // Reduce Motion: they fade in place.
        let slide = reduceMotion ? 0 : ShelfReaderMetrics.slide
        VStack(spacing: 0) {
            ReaderControlsLayer(isShown: isShown, spacing: ShelfReaderMetrics.topSpacing) {
                ShelfReaderTopBar(model: model, spreads: spreads)
            }
            .padding(.horizontal, ReaderMetrics.edgeInset)
            .padding(.top, ReaderMetrics.topInset)
            .offset(y: isShown ? 0 : -slide)

            Spacer(minLength: 0)

            ReaderControlsLayer(isShown: isShown) {
                ShelfReaderBottom(model: model, isReversed: settings.readingDirection == .rightToLeft)
            }
            .frame(maxWidth: ShelfReaderMetrics.panelMaximumWidth)
            .padding(.horizontal, ShelfReaderMetrics.panelInset)
            .padding(.bottom, shape.bottom(inset: ShelfReaderMetrics.panelInset))
            .offset(y: isShown ? 0 : slide)
        }
        // The groups keep their size, as the other designs' controls do: their text stops
        // growing at the largest standard size, and the large content viewer names a button.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        // The panel sits as far from the bottom edge as from the sides where the screen has
        // room below the home indicator, so it measures from the edge itself.
        .ignoresSafeArea(.container, edges: .bottom)
        .onGeometryChange(for: ReaderScreenShape.self) { ReaderScreenShape($0) } action: { shape = $0 }
        .animation(.smooth(duration: 0.3), value: isShown)
        .background { ReaderStripThumbnailLoader(model: model, isShown: isShown) }
        .readerDestinationSheets(model)
    }

    /// Two pages side by side, as the engine decides it (`ReaderConfiguration.usesDualPage`):
    /// in a paged direction, with the setting on, on a screen wider than tall.
    private var spreads: ReaderSpreads {
        ReaderSpreads(isLandscape: shape.isLandscape, settings: settings)
    }
}

/// Sizes of Shelf's controls, at the default text size.
nonisolated enum ShelfReaderMetrics {
    /// Between Close, the title capsule and the Share and More group.
    static let topSpacing: CGFloat = 8
    /// The panel's distance from the sides, and from the bottom where there is room.
    static let panelInset: CGFloat = 12
    /// In landscape and on wide screens the panel is centred at this width.
    static let panelMaximumWidth: CGFloat = 560
    static let panelCornerRadius: CGFloat = 34
    /// How far the groups slide while they fade in and out.
    static let slide: CGFloat = 40
}
