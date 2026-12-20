import EhCore
import EhFeatures
import SwiftUI

// MARK: - LedgerReaderControls

/// Ledger's reader controls: top-leading Close and a non-modal two-detent system sheet.
struct LedgerReaderControls: View {
    let model: ReaderModel
    let viewport: ReaderViewport

    @State private var sheet: LedgerSheetState

    init(model: ReaderModel, viewport: ReaderViewport) {
        self.model = model
        self.viewport = viewport
        _sheet = State(initialValue: LedgerSheetState(hasPages: model.pageCount > 1))
    }

    var body: some View {
        @Bindable var model = model
        let isShown = model.showsPanel
        ReaderControlsLayer(isShown: isShown) {
            ReaderCloseControl()
        }
        .padding(.leading, ReaderMetrics.edgeInset)
        .padding(.top, ReaderMetrics.topInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(.smooth(duration: 0.3), value: isShown)
        .background { LedgerPageInsetDriver(model: model, viewport: viewport, sheet: sheet) }
        .background { LedgerTranslationPresence(model: model, sheet: sheet) }
        .background { LedgerScreenDestinations(model: model) }
        .sheet(isPresented: $model.showsPanel) {
            LedgerReaderSheet(model: model, sheet: sheet)
        }
    }
}

// MARK: - LedgerSheetState

@Observable
final class LedgerSheetState {
    var isOpen = false
    private(set) var openHeight: CGFloat
    private(set) var isLandscape = false
    private(set) var autoPlayInterval: ReaderAutoPlayPolicy = .fiveSeconds
    var top: CGFloat?
    private(set) var showsTranslation = true

    private let hasPages: Bool
    @ObservationIgnored private var screenHeight: CGFloat = 0
    @ObservationIgnored private var defaultOpenHeight: CGFloat
    @ObservationIgnored private var maximumOpenHeight: CGFloat
    private let minimumOpenHeight: CGFloat

    init(hasPages: Bool) {
        self.hasPages = hasPages
        let heights = LedgerSheetHeights(hasPages: hasPages, showsTranslation: true)
        openHeight = heights.open
        defaultOpenHeight = heights.open
        maximumOpenHeight = LedgerSheetHeights.maximumOpen(hasPages: hasPages, showsTranslation: true)
        minimumOpenHeight = heights.rest + LedgerReaderMetrics.minimumPull
    }

    func screenDidChange(isLandscape: Bool, height: CGFloat) {
        guard isLandscape != self.isLandscape || height != screenHeight else { return }
        self.isLandscape = isLandscape
        screenHeight = height
        resetOpenHeight()
    }

    func translationDidChange(isShown: Bool) {
        guard isShown != showsTranslation else { return }
        showsTranslation = isShown
        resetOpenHeight()
    }

    private func resetOpenHeight() {
        maximumOpenHeight = LedgerSheetHeights.maximumOpen(
            hasPages: hasPages, showsTranslation: showsTranslation,
            screenHeight: screenHeight, isLandscape: isLandscape
        )
        let rows = LedgerSheetHeights(hasPages: hasPages, showsTranslation: showsTranslation).open
        defaultOpenHeight = max(min(rows, maximumOpenHeight), minimumOpenHeight)
        openHeight = defaultOpenHeight
    }

    func openRowsDidLayOut(height: CGFloat) {
        guard isOpen else { return }
        let fitted = min(max(height.rounded(.up), minimumOpenHeight), maximumOpenHeight)
        if abs(fitted - openHeight) >= 1 { openHeight = fitted }
    }

    func setAutoPlay(_ policy: ReaderAutoPlayPolicy, of model: ReaderModel) {
        if policy != .off { autoPlayInterval = policy }
        model.setAutoPlay(policy)
    }

    func setAutoPlayInterval(_ interval: ReaderAutoPlayPolicy, of model: ReaderModel) {
        guard interval != .off else { return }
        autoPlayInterval = interval
        if model.autoPlay != .off { model.setAutoPlay(interval) }
    }
}

// MARK: - Page Inset, Screen Shape & Auxiliary Drivers

nonisolated struct LedgerPageInset: Equatable {
    var isShown: Bool
    var isOpen: Bool
    var isPaged: Bool
    var isPortrait: Bool
    var isCompactWidth: Bool
    var openHeight: CGFloat
    var safeAreaBottom: CGFloat
    var floatingCover: CGFloat = 0

    var value: CGFloat {
        isShown && isOpen && isPaged && isPortrait && isCompactWidth ? covered : 0
    }

    var coveredBottom: CGFloat {
        guard isShown else { return 0 }
        guard isCompactWidth else { return floatingCover }
        return isOpen && !isPaged && isPortrait ? covered : 0
    }

    private var covered: CGFloat { (openHeight + safeAreaBottom).rounded() }
}

private struct LedgerPageInsetDriver: View {
    let model: ReaderModel
    let viewport: ReaderViewport
    let sheet: LedgerSheetState

    @Environment(SettingsStore.self) private var settings
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var screen = LedgerScreenShape()

    var body: some View {
        let isCompactWidth = horizontalSizeClass == .compact
        let page = LedgerPageInset(
            isShown: model.showsPanel, isOpen: sheet.isOpen, isPaged: settings.readingDirection != .vertical,
            isPortrait: !screen.isLandscape, isCompactWidth: isCompactWidth,
            openHeight: sheet.openHeight, safeAreaBottom: screen.safeAreaBottom,
            floatingCover: isCompactWidth ? 0 : screen.cover(below: sheet.top)
        )
        let inset = page.value
        let covered = page.coveredBottom
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onGeometryChange(for: LedgerScreenShape.self) { LedgerScreenShape($0) } action: { shape in
                screen = shape
                sheet.screenDidChange(isLandscape: shape.isLandscape, height: shape.height)
            }
            .onChange(of: inset, initial: true) { _, inset in set(inset) }
            .onChange(of: covered, initial: true) { _, covered in viewport.coveredBottom = covered }
            .onDisappear {
                set(0)
                viewport.coveredBottom = 0
            }
    }

    private func set(_ inset: CGFloat) {
        guard viewport.bottomInset != inset else { return }
        withAnimation(LedgerReaderMetrics.pageAnimation) { viewport.bottomInset = inset }
    }
}

nonisolated struct LedgerScreenShape: Equatable {
    var isLandscape = false
    var safeAreaBottom: CGFloat = 0
    var bottom: CGFloat = 0
    var height: CGFloat = 0

    init() {}

    init(_ geometry: GeometryProxy) {
        isLandscape = geometry.size.width > geometry.size.height
        safeAreaBottom = geometry.safeAreaInsets.bottom
        let frame = geometry.frame(in: .global)
        bottom = (frame.maxY + geometry.safeAreaInsets.bottom).rounded()
        height = (bottom - (frame.minY - geometry.safeAreaInsets.top)).rounded()
    }

    func cover(below top: CGFloat?) -> CGFloat {
        guard let top, bottom > 0 else { return 0 }
        return max(bottom - top, 0)
    }
}

private struct LedgerScreenDestinations: View {
    let model: ReaderModel

    var body: some View {
        if !model.showsPanel {
            Color.clear
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .readerDestinationSheets(model)
        }
    }
}

struct LedgerTranslationPresence: View {
    let model: ReaderModel
    let sheet: LedgerSheetState

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onChange(of: model.translationAvailability != .unavailable, initial: true) { _, isShown in
                sheet.translationDidChange(isShown: isShown)
            }
    }
}

// MARK: - LedgerReaderMetrics, Stage & Sheet Heights

nonisolated enum LedgerReaderMetrics {
    static let restHeight: CGFloat = 150
    static let maximumOpenHeight: CGFloat = 456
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

    static let pageAnimation: Animation = .snappy(duration: 0.35)
    static let rowsAnimation: Animation = .snappy(duration: 0.3)
    static let openRowsDelay: Duration = .milliseconds(700)
}

nonisolated enum LedgerSheetStage: Hashable, Sendable {
    case rest, rising, open
}

nonisolated struct LedgerSheetHeights: Equatable, Sendable {
    let rest: CGFloat
    let open: CGFloat

    init(hasPages: Bool, showsTranslation: Bool = false, open: CGFloat? = nil) {
        typealias Metrics = LedgerReaderMetrics
        let slider = hasPages ? Metrics.sliderHeight : 0
        rest = hasPages ? Metrics.restHeight : Metrics.restHeight - Metrics.sliderHeight - Metrics.restRowGap
        let rows = Metrics.topInset + Metrics.headerHeight + slider + (hasPages ? Metrics.stripHeight : 0)
            + (showsTranslation ? Metrics.translationGroupHeight : 0)
            + Metrics.groupGap + Metrics.directionRowHeight + 2 * Metrics.rowHeight
            + Metrics.groupGap + Metrics.pillHeight + Metrics.bottomInset
        self.open = open ?? rows
    }

    static func maximumOpen(hasPages: Bool, showsTranslation: Bool) -> CGFloat {
        max(LedgerReaderMetrics.maximumOpenHeight, Self(hasPages: hasPages, showsTranslation: showsTranslation).open)
    }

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
