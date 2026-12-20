import EhCore
import EhFeatures
import EhModels
import SwiftUI

// MARK: - Open Rows & Reading Group

/// Controls uncovered when pulling Ledger's sheet up: thumbnail strip, translation group,
/// reading options group, and current-page action pills.
struct LedgerOpenRows: View {
    let model: ReaderModel
    let sheet: LedgerSheetState
    let isReversed: Bool
    let isUncovered: Bool

    @Environment(\.lookTint) private var tint

    var body: some View {
        VStack(spacing: 0) {
            if model.pageCount > 1 {
                strip
                    .frame(maxWidth: .infinity)
                    .frame(height: LedgerReaderMetrics.stripHeight)
                    .clipped()
            }
            LedgerTranslationSection(model: model)
            LedgerReadingGroup(model: model, sheet: sheet)
                .padding(.top, LedgerReaderMetrics.groupGap)
            LedgerPagePills(model: model)
                .padding(.top, LedgerReaderMetrics.groupGap)
        }
        .padding(.horizontal, LedgerReaderMetrics.sideInset)
        .opacity(isUncovered ? 1 : 0)
        .allowsHitTesting(isUncovered)
        .accessibilityHidden(!isUncovered)
    }

    @ViewBuilder
    private var strip: some View {
        if isUncovered {
            ReaderThumbnailStrip(
                model: model, length: 9, isReversed: isReversed,
                width: 34, currentWidth: 40, outline: tint, outlineOffset: 1.5, othersOpacity: 0.7, spacing: 6
            )
            .fixedSize()
            .background { ReaderStripThumbnailLoader(model: model, isShown: true) }
        } else {
            Color.clear
        }
    }
}

private struct LedgerReadingGroup: View {
    let model: ReaderModel
    let sheet: LedgerSheetState

    @Environment(SettingsStore.self) private var settings
    @Environment(\.look) private var look

    private static let shape = RoundedRectangle(cornerRadius: LedgerReaderMetrics.groupCornerRadius, style: .continuous)
    private static let directions: [ReadingDirection] = [.leftToRight, .rightToLeft, .vertical]
    private typealias Strings = L10n.Localizable.ReadingView.ToolbarItem.Title

    var body: some View {
        @Bindable var settings = settings
        @Bindable var model = model
        VStack(spacing: 0) {
            Picker(L10n.Localizable.ReadingSettingView.Title.direction, selection: $settings.readingDirection) {
                ForEach(Self.directions) { direction in
                    Text(direction.localizedName).tag(direction)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 14)
            .frame(minHeight: LedgerReaderMetrics.directionRowHeight)

            LedgerAutoPlayRow(model: model, sheet: sheet)
            LedgerSwitchRow(
                title: L10n.Localizable.Reader.liveText, symbol: "text.viewfinder", isOn: $model.isLiveTextEnabled
            )
            .disabled(!ReaderLiveText.isSupported)

            if sheet.isLandscape, settings.readingDirection != .vertical {
                LedgerSwitchRow(
                    title: Strings.dualPageMode, symbol: "rectangle.split.2x1", isOn: $settings.enablesDualPageMode
                )
                LedgerSwitchRow(title: Strings.exceptTheCover, symbol: "book.closed", isOn: $settings.exceptCover)
                    .disabled(!settings.enablesDualPageMode)
            }
        }
        .background(look.raised, in: Self.shape)
        .overlay { Self.shape.strokeBorder(look.separator, lineWidth: 0.5) }
    }
}

struct LedgerGroupRow<Trailing: View>: View {
    let title: String
    let symbol: String
    var hasHairline = true
    @ViewBuilder let trailing: Trailing

    @Environment(\.look) private var look
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.body)
                .frame(minWidth: 24)
                .accessibilityHidden(true)
            Text(title)
                .font(.callout)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            Spacer(minLength: Tokens.Spacing.small)
            trailing
        }
        .foregroundStyle(isEnabled ? look.label : look.tertiaryLabel)
        .padding(.horizontal, 14)
        .frame(minHeight: LedgerReaderMetrics.rowHeight)
        .overlay(alignment: .top) {
            if hasHairline { LedgerGroupHairline() }
        }
    }
}

struct LedgerGroupHairline: View {
    @Environment(\.look) private var look

    var body: some View {
        look.separator
            .frame(height: 0.5)
            .padding(.leading, 14)
    }
}

private struct LedgerSwitchRow: View {
    let title: String
    let symbol: String
    @Binding var isOn: Bool

    var body: some View {
        LedgerGroupRow(title: title, symbol: symbol) {
            Toggle(title, isOn: $isOn).labelsHidden()
        }
        .accessibilityElement(children: .combine)
    }
}

private struct LedgerAutoPlayRow: View {
    let model: ReaderModel
    let sheet: LedgerSheetState

    @Environment(\.look) private var look
    private static let intervals = ReaderAutoPlayPolicy.allCases.filter { $0 != .off }

    var body: some View {
        let policy = model.autoPlay
        let shown = policy == .off ? sheet.autoPlayInterval : policy
        LedgerGroupRow(title: L10n.Localizable.Reader.autoplay, symbol: "timer") {
            Menu {
                Picker(L10n.Localizable.Reader.autoplay, selection: Binding(
                    get: { model.autoPlay == .off ? sheet.autoPlayInterval : model.autoPlay },
                    set: { sheet.setAutoPlayInterval($0, of: model) }
                )) {
                    ForEach(Self.intervals) { choice in
                        Text(choice.intervalName).tag(choice)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                Text(shown.intervalName)
                    .font(.subheadline)
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(look.secondaryLabel)
                    .frame(minHeight: LedgerReaderMetrics.rowHeight)
                    .contentShape(.rect)
            }
            Toggle(L10n.Localizable.Reader.autoplay, isOn: Binding(
                get: { model.autoPlay != .off },
                set: { sheet.setAutoPlay($0 ? sheet.autoPlayInterval : .off, of: model) }
            ))
            .labelsHidden()
        }
    }
}

// MARK: - Page Action Pills

private struct LedgerPagePills: View {
    let model: ReaderModel

    var body: some View {
        let hasImage = model.currentPageHasImage
        ViewThatFits(in: .horizontal) {
            pills(showsTitles: true, hasImage: hasImage)
            pills(showsTitles: false, hasImage: hasImage)
        }
        .buttonStyle(.plain)
    }

    private func pills(showsTitles: Bool, hasImage: Bool) -> some View {
        LedgerEqualColumns(spacing: LedgerReaderMetrics.pillSpacing) {
            ForEach([ReaderImageAction.save, .copy, .share], id: \.self) { action in
                Button {
                    model.perform(action, page: model.currentPage)
                } label: {
                    let title = action == .save ? L10n.Localizable.Reader.Action.save : action.localizedName
                    LedgerPillLabel(title: title, symbol: action.symbolName, showsTitle: showsTitles)
                }
                .ledgerControlName(action.localizedName, symbol: action.symbolName)
                .disabled(!hasImage)
            }
            LedgerReloadPill(model: model, showsTitle: showsTitles)
        }
    }
}

private struct LedgerReloadPill: View {
    let model: ReaderModel
    let showsTitle: Bool
    private typealias Strings = L10n.Localizable.ReadingView.ToolbarItem.Button

    var body: some View {
        let reload = ReaderImageAction.reload
        Menu {
            Button(Strings.retryAllFailedImages, systemImage: "exclamationmark.arrow.triangle.2.circlepath") {
                model.retryAllFailedImages()
            }
            Button(Strings.reloadAllImages, systemImage: reload.symbolName) {
                model.reloadAllImages()
            }
        } label: {
            LedgerPillLabel(title: reload.localizedName, symbol: reload.symbolName, showsTitle: showsTitle)
        } primaryAction: {
            model.perform(reload, page: model.currentPage)
        }
        .ledgerControlName(reload.localizedName, symbol: reload.symbolName)
    }
}

private struct LedgerPillLabel: View {
    let title: String
    let symbol: String
    let showsTitle: Bool
    @Environment(\.look) private var look
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.subheadline.weight(.medium))
            if showsTitle {
                Text(title)
                    .font(.footnote.weight(.medium))
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .foregroundStyle(isEnabled ? look.label : look.tertiaryLabel)
        .padding(.horizontal, Tokens.Spacing.medium)
        .frame(maxWidth: .infinity, minHeight: LedgerReaderMetrics.pillHeight)
        .background(look.fill3, in: .capsule)
        .contentShape(.capsule)
    }
}

private struct LedgerEqualColumns: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let ideal = subviews.map { $0.sizeThatFits(.unspecified) }
        let widest = ideal.map(\.width).max() ?? 0
        let needed = widest * CGFloat(subviews.count) + spacing * CGFloat(subviews.count - 1)
        return CGSize(width: proposal.width ?? needed, height: ideal.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let width = max((bounds.width - spacing * CGFloat(subviews.count - 1)) / CGFloat(subviews.count), 0)
        var x = bounds.minX
        for subview in subviews {
            subview.place(
                at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading,
                proposal: ProposedViewSize(width: width, height: bounds.height)
            )
            x += width + spacing
        }
    }
}
