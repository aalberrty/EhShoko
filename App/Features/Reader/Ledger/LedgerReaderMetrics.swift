import SwiftUI

nonisolated enum LedgerReaderMetrics {
    /// The resting height, above the safe area. With the safe area under it the sheet covers the
    /// bottom 184 to 185 pt of an iPhone's screen.
    static let restHeight: CGFloat = 150
    /// The open height that was drawn. The open sheet is as tall as its rows and never taller than
    /// this, or than its rows at the default text size where the translation group shows
    /// (`LedgerSheetHeights.maximumOpen`).
    static let maximumOpenHeight: CGFloat = 456
    /// The most of the screen's height the open sheet takes in portrait, so that a short phone
    /// keeps a page above it; beyond it the rows scroll, as they do in landscape.
    static let maximumOpenShare: CGFloat = 0.6
    static let minimumPull: CGFloat = 60
    static let restTolerance: CGFloat = 10

    static let topInset: CGFloat = 22
    static let bottomInset: CGFloat = 16
    static let headerHeight: CGFloat = 44
    static let sliderHeight: CGFloat = 36
    static let restRowGap: CGFloat = 12
    static let roundButton: CGFloat = 46
    static let stripHeight: CGFloat = 62
    static let rowHeight: CGFloat = 46
    static let directionRowHeight: CGFloat = 50
    static let groupCornerRadius: CGFloat = 20
    static let groupGap: CGFloat = 10
    static let pillHeight: CGFloat = 40
    static let pillSpacing: CGFloat = 8
    static let sideInset: CGFloat = 16
    static let textInset: CGFloat = 20
    static let translationLineHeight: CGFloat = 26
    static let translationLineInset: CGFloat = 16
    static let translationGroupHeight: CGFloat = translationLineHeight + rowHeight + directionRowHeight

    /// The one animation the page's inset changes in: the engine follows it frame by frame (21 to
    /// 24 layout passes over about 0.4 s).
    static let pageAnimation: Animation = .snappy(duration: 0.35)
    static let rowsAnimation: Animation = .snappy(duration: 0.3)
    /// How long after the sheet is shown its open rows are built: after it has come to rest.
    static let openRowsDelay: Duration = .milliseconds(700)
}

/// Which rows the sheet shows, from the height it stands at. It follows the sheet under a
/// finger, so pulling it up uncovers the open rows instead of an empty sheet.
nonisolated enum LedgerSheetStage: Hashable, Sendable {
    case rest
    case rising
    case open
}

/// The sheet's two heights for one gallery, above the safe area.
nonisolated struct LedgerSheetHeights: Equatable, Sendable {
    let rest: CGFloat
    let open: CGFloat

    /// - Parameters:
    ///   - showsTranslation: whether the open rows hold the translation group.
    ///   - open: the open height once the open rows have been laid out; `nil` gives what they
    ///     need at the default text size in portrait.
    init(hasPages: Bool, showsTranslation: Bool = false, open: CGFloat? = nil) {
        typealias Metrics = LedgerReaderMetrics
        // A gallery of one page has no slider and no strip.
        let slider = hasPages ? Metrics.sliderHeight : 0
        rest = hasPages
            ? Metrics.restHeight
            : Metrics.restHeight - Metrics.sliderHeight - Metrics.restRowGap
        let rows = Metrics.topInset + Metrics.headerHeight + slider + (hasPages ? Metrics.stripHeight : 0)
            + (showsTranslation ? Metrics.translationGroupHeight : 0)
            + Metrics.groupGap + Metrics.directionRowHeight + 2 * Metrics.rowHeight
            + Metrics.groupGap + Metrics.pillHeight + Metrics.bottomInset
        self.open = open ?? rows
    }

    /// The tallest the open sheet grows when its rows are taller (a larger text size, the
    /// two-page rows in landscape); beyond it they scroll. It is the height that was drawn,
    /// or, where the translation group shows, what the rows need with it at the default text
    /// size, so that they never scroll there in portrait.
    static func maximumOpen(hasPages: Bool, showsTranslation: Bool) -> CGFloat {
        max(LedgerReaderMetrics.maximumOpenHeight, Self(hasPages: hasPages, showsTranslation: showsTranslation).open)
    }

    /// `maximumOpen`, and in portrait never more than `LedgerReaderMetrics.maximumOpenShare` of
    /// the screen's height (an iPhone SE keeps a page above the sheet). Landscape keeps the
    /// cap as it is: the system holds the sheet below the screen's top there anyway.
    /// `screenHeight` is 0 until the screen has been measured.
    static func maximumOpen(
        hasPages: Bool, showsTranslation: Bool, screenHeight: CGFloat, isLandscape: Bool
    ) -> CGFloat {
        let cap = maximumOpen(hasPages: hasPages, showsTranslation: showsTranslation)
        guard !isLandscape, screenHeight > 0 else { return cap }
        return min(cap, (screenHeight * LedgerReaderMetrics.maximumOpenShare).rounded(.down))
    }

    var restDetent: PresentationDetent { .height(rest) }
    var openDetent: PresentationDetent { .height(open) }

    func stage(at height: CGFloat) -> LedgerSheetStage {
        if height <= rest + LedgerReaderMetrics.restTolerance {
            .rest
        } else if height < (rest + open) / 2 {
            .rising
        } else {
            .open
        }
    }
}
