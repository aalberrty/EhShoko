import EhFeatures
import SwiftUI

private typealias Strings = L10n.Localizable.Reader.Translate

// MARK: - Resting Row Translate & Compare Buttons

struct LedgerTranslateSlot: View {
    let model: ReaderModel
    let sheet: LedgerSheetState

    var body: some View {
        ReaderTranslationSlot(availability: model.translationAvailability) {
            LedgerTranslateButtons(model: model, sheet: sheet)
        }
        .layoutPriority(1)
    }
}

private struct LedgerTranslateButtons: View {
    let model: ReaderModel
    let sheet: LedgerSheetState

    var body: some View {
        if model.translation.isOn {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Tokens.Spacing.small) {
                    LedgerTranslateButton(model: model, sheet: sheet)
                    LedgerCompareButton(model: model)
                }
                LedgerTranslateButton(model: model, sheet: sheet)
            }
        } else {
            LedgerTranslateButton(model: model, sheet: sheet)
        }
    }
}

private struct LedgerCompareButton: View {
    let model: ReaderModel
    private static let symbol = "square.lefthalf.filled"

    var body: some View {
        let isComparing = model.translation.displayMode == .compare
        Button {
            model.translation.setDisplayMode(isComparing ? .translated : .compare)
        } label: {
            LedgerRoundLabel(symbol: Self.symbol, isOn: isComparing)
        }
        .ledgerControlName(Strings.compare, symbol: Self.symbol)
        .sensoryFeedback(.selection, trigger: isComparing)
    }
}

private struct LedgerTranslateButton: View {
    let model: ReaderModel
    let sheet: LedgerSheetState
    @State private var sheetOpens = 0

    var body: some View {
        let isOn = model.translation.isOn
        let count = model.translation.pagesTranslatedBefore
        let failedPage = model.translation.failedPageOnScreen
        let availability = model.translationAvailability
        let accessibility = ReaderTranslateAccessibility(
            isOn: isOn, pagesTranslatedBefore: count, availability: availability
        )
        Button {
            if failedPage != nil {
                sheetOpens += 1
                sheet.isOpen = true
            } else {
                model.toggleTranslation()
            }
        } label: {
            LedgerRoundLabel(
                symbol: "translate", isOn: isOn, hasMark: count > 0,
                hasWarning: failedPage != nil, readsSelection: false
            )
            .overlay {
                if let fraction = availability.downloadFraction {
                    LedgerDownloadRing(fraction: fraction)
                }
            }
        }
        .accessibilityLabel(accessibility.label)
        .accessibilityValue(
            failedPage.map { [accessibility.value, Strings.Status.failed($0)].joined(separator: ", ") }
                ?? accessibility.value
        )
        .accessibilityShowsLargeContentViewer {
            Label(L10n.Localizable.Reader.translate, systemImage: "translate")
        }
        .sensoryFeedback(.selection, trigger: isOn)
        .sensoryFeedback(.impact(weight: .light), trigger: sheetOpens)
    }
}

struct LedgerTranslationWarningMark: View {
    let disc: Color
    let glyph: Color

    static let size: CGFloat = 13
    static let offset: CGFloat = 4.5

    var body: some View {
        Image(systemName: "exclamationmark")
            .font(.system(size: 8, weight: .heavy))
            .foregroundStyle(glyph)
            .frame(width: Self.size, height: Self.size)
            .background(disc, in: .circle)
            .accessibilityHidden(true)
    }
}

private struct LedgerDownloadRing: View {
    let fraction: Double
    @Environment(\.lookTint) private var tint

    var body: some View {
        Circle()
            .trim(from: 0, to: min(max(fraction, 0), 1))
            .stroke(tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            .rotationEffect(.degrees(-90))
            .padding(1.25)
            .accessibilityHidden(true)
    }
}

// MARK: - Open Sheet Translation Group (Observation-Gated when Covered)

struct LedgerTranslationSection: View {
    let model: ReaderModel
    let sheet: LedgerSheetState
    let isUncovered: Bool

    @State private var frozen = ReaderFrozenBox<ReaderTranslationAvailability?>(nil)

    var body: some View {
        let availability: ReaderTranslationAvailability
        if isUncovered {
            let fresh = model.translationAvailability
            frozen.value = fresh
            availability = fresh
        } else {
            availability = frozen.value ?? (sheet.showsTranslation ? .ready : .unavailable)
        }
        return ReaderTranslationSlot(availability: availability) {
            LedgerTranslationGroup(model: model, isUncovered: isUncovered)
        }
    }
}

private struct LedgerTranslationGroup: View {
    let model: ReaderModel
    let isUncovered: Bool
    @Environment(\.look) private var look
    private static let shape = RoundedRectangle(cornerRadius: LedgerReaderMetrics.groupCornerRadius, style: .continuous)

    var body: some View {
        VStack(spacing: 0) {
            LedgerTranslationLine(model: model, isUncovered: isUncovered)
            VStack(spacing: 0) {
                LedgerTranslateSwitchRow(model: model, isUncovered: isUncovered)
                LedgerTranslationDisplayRow(model: model, isUncovered: isUncovered)
            }
            .background(look.raised, in: Self.shape)
            .overlay { Self.shape.strokeBorder(look.separator, lineWidth: 0.5) }
        }
    }
}

private struct LedgerTranslationLine: View {
    private struct Snapshot {
        var status: ReaderTranslationStatus?
        var installingText: String?
        var isLongWait = false
    }

    let model: ReaderModel
    let isUncovered: Bool

    @Environment(\.look) private var look
    @Environment(\.lookTint) private var tint
    @State private var frozen = ReaderFrozenBox(Snapshot())
    @State private var retries = 0

    var body: some View {
        let shown: Snapshot
        if isUncovered {
            let fresh = Snapshot(
                status: model.translation.status,
                installingText: model.translationAvailability.installingText,
                isLongWait: model.translation.isGettingReadyLong
            )
            frozen.value = fresh
            shown = fresh
        } else {
            shown = frozen.value
        }
        let status = shown.status
        let text = status?.text ?? shown.installingText
        let note = shown.isLongWait ? ReaderTranslationStatus.longWaitText : nil
        return VStack(alignment: .leading, spacing: 0) {
            line(status: status, text: text, note: note)
                .padding(.top, 3)
                .frame(minHeight: status?.offersRetry == true ? 44 : LedgerReaderMetrics.translationLineHeight)
            if let note {
                Text(note)
                    .font(.caption)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, Tokens.Spacing.xSmall)
                    .accessibilityHidden(true)
                    .transition(.opacity)
            }
        }
        .foregroundStyle(look.secondaryLabel)
        .padding(.leading, LedgerReaderMetrics.translationLineInset)
        .padding(.trailing, Tokens.Spacing.small)
        .animation(.smooth(duration: 0.25), value: note != nil)
    }

    private func line(status: ReaderTranslationStatus?, text: String?, note: String?) -> some View {
        HStack(spacing: 6) {
            if let text {
                if status?.isWorking == true {
                    ProgressView().controlSize(.mini).accessibilityHidden(true)
                } else if status?.offersRetry == true {
                    Image(systemName: "exclamationmark.triangle.fill").font(.caption).accessibilityHidden(true)
                }
                Text(text)
                    .font(.footnote)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .accessibilityLabel(note.map { "\(text), \($0)" } ?? text)
                Spacer(minLength: Tokens.Spacing.small)
                if status?.offersRetry == true {
                    Button {
                        retries += 1
                        model.retryTranslation()
                    } label: {
                        Text(ReaderTranslationStatus.retryTitle)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(tint)
                            .padding(.horizontal, Tokens.Spacing.small)
                            .frame(minHeight: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.cardPress)
                    .fixedSize()
                    .sensoryFeedback(.impact(weight: .light), trigger: retries)
                }
            } else {
                Text(Strings.group.uppercased())
                    .font(.caption2.weight(.bold))
                    .tracking(0.9)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .accessibilityLabel(Strings.group)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
            }
        }
    }
}

private struct LedgerTranslateSwitchRow: View {
    let model: ReaderModel
    let isUncovered: Bool

    @State private var frozenIsOn = ReaderFrozenBox(false)

    var body: some View {
        let isOn: Bool
        if isUncovered {
            let fresh = model.translation.isOn
            frozenIsOn.value = fresh
            isOn = fresh
        } else {
            isOn = frozenIsOn.value
        }
        let title = Strings.`switch`(Strings.target)
        return LedgerGroupRow(title: title, symbol: "translate", hasHairline: false) {
            Toggle(title, isOn: Binding(
                get: { isOn },
                set: { if $0 != model.translation.isOn { model.toggleTranslation() } }
            ))
            .labelsHidden()
        }
        .accessibilityElement(children: .combine)
    }
}

private struct LedgerTranslationDisplayRow: View {
    private struct Snapshot {
        var displayMode = ReaderTranslationDisplayMode.translated
        var isOn = false
    }

    let model: ReaderModel
    let isUncovered: Bool

    @State private var frozen = ReaderFrozenBox(Snapshot())
    private static let modes: [ReaderTranslationDisplayMode] = [.original, .translated, .compare]

    var body: some View {
        let shown: Snapshot
        if isUncovered {
            let fresh = Snapshot(displayMode: model.translation.displayMode, isOn: model.translation.isOn)
            frozen.value = fresh
            shown = fresh
        } else {
            shown = frozen.value
        }
        return Picker(L10n.Localizable.Reader.translate, selection: Binding(
            get: { shown.displayMode },
            set: { model.translation.setDisplayMode($0) }
        )) {
            ForEach(Self.modes, id: \.self) { mode in Text(mode.localizedName).tag(mode) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .disabled(!shown.isOn)
        .padding(.horizontal, 14)
        .frame(minHeight: LedgerReaderMetrics.directionRowHeight)
        .overlay(alignment: .top) { LedgerGroupHairline() }
    }
}
