import EhCore
import EhFeatures
import EhModels
import SwiftUI

// MARK: - LedgerReaderSheet

/// Non-modal system control sheet with rest and open detents.
/// Only observes `sheet.top` on regular width (coalesced) so compact-width sheet drags never
/// trigger 120Hz geometry updates on `LedgerSheetState.top`.
struct LedgerReaderSheet: View {
    let model: ReaderModel
    let sheet: LedgerSheetState

    @Environment(SettingsStore.self) private var settings
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.look) private var look
    @State private var stage: LedgerSheetStage
    @State private var hasOpenRows = false
    @State private var containerHeight: CGFloat = 0
    @State private var measuredContentHeight: CGFloat = 0

    init(model: ReaderModel, sheet: LedgerSheetState) {
        self.model = model
        self.sheet = sheet
        _stage = State(initialValue: sheet.isOpen ? .open : .rest)
    }

    var body: some View {
        let heights = LedgerSheetHeights(hasPages: model.pageCount > 1, open: sheet.openHeight)
        ScrollView {
            LedgerSheetRows(model: model, sheet: sheet, stage: stage, hasOpenRows: hasOpenRows)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    measuredContentHeight = height
                    applyOpenHeightIfSettled(heights)
                }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDisabled(stage == .rest)
        .modifier(LedgerSheetTopObserver(sheet: sheet, isEnabled: horizontalSizeClass == .regular))
        .task {
            try? await Task.sleep(for: LedgerReaderMetrics.openRowsDelay)
            if !Task.isCancelled {
                hasOpenRows = true
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
            containerHeight = height
            let nextStage = heights.stage(at: height)
            if nextStage != stage {
                withAnimation(LedgerReaderMetrics.rowsAnimation) { stage = nextStage }
            }
            applyOpenHeightIfSettled(heights)
        }
        .onChange(of: sheet.isOpen) { _, isOpen in
            if isOpen { applyOpenHeightIfSettled(heights) }
        }
        .lookEnvironment(look, accent: settings.accentColor)
        .presentationDetents([heights.restDetent, heights.openDetent], selection: detent(heights))
        .presentationBackgroundInteraction(.enabled)
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled()
        .presentationCompactAdaptation(.none)
        .readerDestinationSheets(model)
    }

    private func applyOpenHeightIfSettled(_ heights: LedgerSheetHeights) {
        // Never mutate presentationDetents while the user is mid-drag or animating between detents.
        guard sheet.isOpen, stage == .open, measuredContentHeight > 0,
              abs(containerHeight - heights.open) <= 2
        else { return }
        sheet.openRowsDidLayOut(height: measuredContentHeight)
    }

    private func detent(_ heights: LedgerSheetHeights) -> Binding<PresentationDetent> {
        Binding(
            get: { sheet.isOpen ? heights.openDetent : heights.restDetent },
            set: { sheet.isOpen = $0 == heights.openDetent }
        )
    }
}

/// Measures the floating sheet's top edge only on regular width (where it floats above the bottom)
/// and coalesces identical whole-point updates.
private struct LedgerSheetTopObserver: ViewModifier {
    let sheet: LedgerSheetState
    let isEnabled: Bool

    func body(content: Content) -> some View {
        if isEnabled {
            content.onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY.rounded() } action: { top in
                if sheet.top != top {
                    sheet.top = top
                }
            }
        } else {
            content
        }
    }
}

// MARK: - Sheet Rows & Header

private struct LedgerSheetRows: View {
    let model: ReaderModel
    let sheet: LedgerSheetState
    let stage: LedgerSheetStage
    let hasOpenRows: Bool

    @Environment(SettingsStore.self) private var settings

    var body: some View {
        let isReversed = settings.readingDirection == .rightToLeft
        VStack(spacing: 0) {
            if stage == .open {
                LedgerSheetHeader(
                    model: model, spreads: ReaderSpreads(isLandscape: sheet.isLandscape, settings: settings)
                )
                .transition(.opacity)
            }
            if model.pageCount > 1 {
                ReaderSliderRow(model: model, isReversed: isReversed)
                    .frame(minHeight: LedgerReaderMetrics.sliderHeight)
                    .padding(.horizontal, LedgerReaderMetrics.textInset)
                    .padding(.bottom, stage == .open ? 0 : LedgerReaderMetrics.restRowGap)
            }
            if stage != .open {
                LedgerRestRow(model: model, sheet: sheet)
                    .transition(.opacity)
            }
            if hasOpenRows || stage != .rest {
                LedgerOpenRows(model: model, sheet: sheet, isReversed: isReversed, isUncovered: stage != .rest)
            }
        }
        .padding(.top, LedgerReaderMetrics.topInset)
        .padding(.bottom, LedgerReaderMetrics.bottomInset)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

private struct LedgerSheetHeader: View {
    let model: ReaderModel
    let spreads: ReaderSpreads
    @Environment(\.look) private var look
    @State private var settingsTaps = 0

    var body: some View {
        HStack(alignment: .center, spacing: Tokens.Spacing.medium) {
            HStack(alignment: .firstTextBaseline, spacing: Tokens.Spacing.medium) {
                Text(spreads.text(for: ReaderPagePosition(model: model)))
                    .font(.title2.bold())
                    .fontDesign(look.titleDesign)
                    .monospacedDigit()
                    .foregroundStyle(look.label)
                    .minimumScaleFactor(0.7)
                    .layoutPriority(1)
                Spacer(minLength: 0)
                LedgerSheetTitle(model: model)
            }
            .lineLimit(1)
            .accessibilityElement(children: .combine)

            Button {
                settingsTaps += 1
                model.showSettings()
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.body.weight(.medium))
                    .foregroundStyle(look.label)
                    .frame(width: 36, height: 36)
                    .background(look.fill3, in: .circle)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.cardPress)
            .ledgerControlName(
                L10n.Localizable.ReadingView.ToolbarItem.Button.readingSetting, symbol: "slider.horizontal.3"
            )
            .sensoryFeedback(.impact(weight: .light), trigger: settingsTaps)
        }
        .padding(.leading, LedgerReaderMetrics.textInset)
        .padding(.trailing, LedgerReaderMetrics.sideInset - 4)
        .frame(minHeight: LedgerReaderMetrics.headerHeight)
    }
}

private struct LedgerSheetTitle: View {
    let model: ReaderModel
    @Environment(SettingsStore.self) private var settings
    @Environment(\.look) private var look

    var body: some View {
        Text(model.shortTitle(prefersJapanese: settings.displaysJapaneseTitle))
            .font(.footnote)
            .foregroundStyle(look.secondaryLabel)
            .truncationMode(.tail)
    }
}

// MARK: - Rest Row & Round Controls

struct LedgerRestRow: View {
    let model: ReaderModel
    let sheet: LedgerSheetState
    @State private var settingsTaps = 0

    var body: some View {
        HStack(spacing: Tokens.Spacing.small) {
            LedgerPageNumber(model: model)
            Spacer(minLength: Tokens.Spacing.small)
            LedgerTranslateSlot(model: model, sheet: sheet)
            LedgerRetryFailedButton(model: model)
            ReaderAutoPlayMenu(model: model) {
                sheet.setAutoPlay($0, of: model)
            } label: { policy in
                LedgerRoundLabel(symbol: "timer", isOn: policy != .off)
            }
            .ledgerControlName(L10n.Localizable.Reader.autoplay, symbol: "timer")
            Button {
                settingsTaps += 1
                model.showSettings()
            } label: {
                LedgerRoundLabel(symbol: "slider.horizontal.3")
            }
            .ledgerControlName(
                L10n.Localizable.ReadingView.ToolbarItem.Button.readingSetting, symbol: "slider.horizontal.3"
            )
            .sensoryFeedback(.impact(weight: .light), trigger: settingsTaps)
        }
        .buttonStyle(.cardPress)
        .padding(.horizontal, 14)
    }
}

private struct LedgerPageNumber: View {
    let model: ReaderModel
    @Environment(\.look) private var look

    var body: some View {
        let position = ReaderPagePosition(model: model)
        HStack(alignment: .firstTextBaseline, spacing: Tokens.Spacing.xSmall) {
            Text(position.current)
                .font(.title3.bold())
                .fontDesign(look.titleDesign)
                .foregroundStyle(look.label)
            if !position.isAtEnd {
                Text(verbatim: "/ \(position.total)")
                    .font(.footnote)
                    .foregroundStyle(look.secondaryLabel)
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .fixedSize()
        .padding(.leading, Tokens.Spacing.small)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(position.long)
    }
}

private struct LedgerRetryFailedButton: View {
    let model: ReaderModel
    @State private var taps = 0

    var body: some View {
        if model.failedPageCount > 0 {
            Button {
                taps += 1
                model.retryAllFailedImages()
            } label: {
                LedgerRoundLabel(symbol: "exclamationmark.arrow.triangle.2.circlepath")
            }
            .ledgerControlName(
                L10n.Localizable.ReadingView.ToolbarItem.Button.retryAllFailedImages,
                symbol: "exclamationmark.arrow.triangle.2.circlepath"
            )
            .sensoryFeedback(.impact(weight: .light), trigger: taps)
            .transition(.opacity)
        }
    }
}

struct LedgerRoundLabel: View {
    let symbol: String
    var isOn = false
    var hasMark = false
    var hasWarning = false
    var readsSelection = true

    @Environment(\.look) private var look
    @Environment(\.lookTint) private var tint
    @Environment(\.onTint) private var onTint
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: symbol)
            .font(.title3)
            .readerTranslationMark(hasMark && !hasWarning)
            .overlay(alignment: .topTrailing) {
                if hasWarning {
                    LedgerTranslationWarningMark(disc: isOn ? onTint : tint, glyph: isOn ? tint : onTint)
                        .offset(x: LedgerTranslationWarningMark.offset, y: -LedgerTranslationWarningMark.offset)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: hasWarning)
            .environment(\.lookTint, isOn ? onTint : tint)
            .foregroundStyle(isOn ? onTint : look.label)
            .frame(width: LedgerReaderMetrics.roundButton, height: LedgerReaderMetrics.roundButton)
            .background { Circle().fill(isOn ? tint : look.fill3) }
            .contentShape(.circle)
            .accessibilityAddTraits(isOn && readsSelection ? .isSelected : [])
    }
}

extension View {
    func ledgerControlName(_ title: String, symbol: String) -> some View {
        accessibilityLabel(title)
            .accessibilityShowsLargeContentViewer { Label(title, systemImage: symbol) }
    }
}
