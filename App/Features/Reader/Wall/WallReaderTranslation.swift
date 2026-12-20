import EhFeatures
import SwiftUI

// MARK: - Wall Translation Circle

/// Leading Translate glass circle with download progress ring and cached-pages indicator.
/// Observation is frozen when controls are hidden so hidden page turns trigger zero updates.
struct WallReaderTranslateCircle: View {
    private struct Snapshot {
        var availability = ReaderTranslationAvailability.unavailable
        var isOn = false
        var cachedCount = 0
    }

    let model: ReaderModel
    let isShown: Bool

    @State private var frozen = ReaderFrozenBox(Snapshot())

    var body: some View {
        let shown: Snapshot
        if isShown {
            let fresh = Snapshot(
                availability: model.translationAvailability,
                isOn: model.translation.isOn,
                cachedCount: model.translation.pagesTranslatedBefore
            )
            frozen.value = fresh
            shown = fresh
        } else {
            shown = frozen.value
        }
        return ReaderTranslationSlot(availability: shown.availability, dimsItself: true) {
            WallReaderTranslateButton(
                model: model, availability: shown.availability,
                isOn: shown.isOn, pagesTranslatedBefore: shown.cachedCount
            )
        }
    }
}

private struct WallReaderTranslateButton: View {
    let model: ReaderModel
    let availability: ReaderTranslationAvailability
    let isOn: Bool
    let pagesTranslatedBefore: Int

    @Environment(\.look) private var look
    @Environment(\.lookTint) private var tint
    @Environment(\.onTint) private var onTint
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: model.toggleTranslation) {
            Image(systemName: "translate")
                .font(.body.weight(.semibold))
                .foregroundStyle(isOn ? onTint : look.label)
                .opacity(ReaderTranslationDimming.opacity(for: availability))
                .readerTranslationMark(!isOn && pagesTranslatedBefore > 0)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .frame(width: WallReaderMetrics.clusterHeight, height: WallReaderMetrics.clusterHeight)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .overlay { downloadRing }
        .readerTranslateAccessibility(ReaderTranslateAccessibility(
            isOn: isOn, pagesTranslatedBefore: pagesTranslatedBefore, availability: availability
        ))
        .accessibilityShowsLargeContentViewer {
            Label(L10n.Localizable.Reader.translate, systemImage: "translate")
        }
        .glassSurface(in: .circle, isInteractive: true, tint: isOn ? tint : nil)
        .animation(.smooth(duration: 0.25), value: isOn)
        .sensoryFeedback(.selection, trigger: isOn)
    }

    @ViewBuilder private var downloadRing: some View {
        if case .installing(let progress) = availability {
            WallReaderDownloadRing(fraction: progress?.fraction, reduceMotion: reduceMotion)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .transition(.opacity)
        }
    }
}

private struct WallReaderDownloadRing: View {
    let fraction: Double?
    let reduceMotion: Bool

    @Environment(\.look) private var look
    @Environment(\.lookTint) private var tint
    @State private var spinning = false
    @State private var pulsing = false

    var body: some View {
        ZStack {
            Circle().inset(by: 1.5).stroke(look.fill, lineWidth: 3)
            if let fraction {
                Circle()
                    .inset(by: 1.5)
                    .trim(from: 0, to: fraction)
                    .stroke(tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(reduceMotion ? nil : .linear(duration: 0.25), value: fraction)
            } else {
                Circle()
                    .inset(by: 1.5)
                    .trim(from: 0, to: 0.28)
                    .stroke(tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(spinning ? 360 : 0))
                    .opacity(reduceMotion && pulsing ? 0.35 : 1)
                    .onAppear {
                        if reduceMotion {
                            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                                pulsing = true
                            }
                        } else {
                            withAnimation(.linear(duration: 1).repeatForever(autoreverses: false)) {
                                spinning = true
                            }
                        }
                    }
            }
        }
    }
}

// MARK: - Wall Translation Mode Pill & Status Toast

struct WallReaderTranslationRow: View {
    private struct Snapshot {
        var isOn = false
        var availability = ReaderTranslationAvailability.unavailable
    }

    let model: ReaderModel
    let isShown: Bool

    @State private var frozen = ReaderFrozenBox(Snapshot())

    var body: some View {
        let shown: Snapshot
        if isShown {
            let isOn = model.translation.isOn
            let fresh = Snapshot(
                isOn: isOn,
                availability: isOn ? model.translationAvailability : .unavailable
            )
            frozen.value = fresh
            shown = fresh
        } else {
            shown = frozen.value
        }
        return Group {
            if shown.isOn {
                ReaderTranslationSlot(availability: shown.availability) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: WallReaderMetrics.clusterSpacing) {
                            WallReaderTranslationPill(model: model, isShown: isShown)
                            Spacer(minLength: 0)
                            WallReaderTranslationToast(model: model, isShown: isShown)
                        }
                        VStack(alignment: .trailing, spacing: Tokens.Spacing.medium) {
                            WallReaderTranslationToast(model: model, isShown: isShown)
                            WallReaderTranslationPill(model: model, isShown: isShown)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.25), value: shown.isOn)
    }
}

private struct WallReaderTranslationPill: View {
    let model: ReaderModel
    let isShown: Bool

    @Namespace private var selection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var frozen = ReaderFrozenBox(ReaderTranslationDisplayMode.translated)

    private static let modes: [ReaderTranslationDisplayMode] = [.original, .compare, .translated]

    var body: some View {
        let chosen: ReaderTranslationDisplayMode
        if isShown {
            let fresh = model.translation.displayMode
            frozen.value = fresh
            chosen = fresh
        } else {
            chosen = frozen.value
        }
        return HStack(spacing: 0) {
            ForEach(Self.modes, id: \.self) { mode in
                WallReaderPillSegment(mode: mode, isChosen: mode == chosen, selection: selection) {
                    model.translation.setDisplayMode(mode)
                }
            }
        }
        .padding(4)
        .frame(height: WallReaderMetrics.rowHeight)
        .fixedSize(horizontal: true, vertical: false)
        .glassSurface(in: .capsule, isInteractive: true)
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: chosen)
        .sensoryFeedback(.selection, trigger: chosen)
        .accessibilityElement(children: .contain)
    }
}

private struct WallReaderPillSegment: View {
    let mode: ReaderTranslationDisplayMode
    let isChosen: Bool
    let selection: Namespace.ID
    let action: () -> Void

    @Environment(\.look) private var look
    @Environment(\.lookTint) private var tint
    @Environment(\.onTint) private var onTint

    var body: some View {
        Button(action: action) {
            label
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .foregroundStyle(isChosen ? onTint : look.label)
                .padding(.horizontal, Tokens.Spacing.medium)
                .frame(minWidth: 52, maxHeight: .infinity)
                .background {
                    if isChosen {
                        Capsule().fill(tint).matchedGeometryEffect(id: "chosen", in: selection)
                    }
                }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityLabel(mode.localizedName)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    @ViewBuilder private var label: some View {
        switch mode {
        case .original: Text(L10n.Localizable.Reader.Translate.Wipe.original)
        case .compare: Image(systemName: "square.lefthalf.filled")
        case .translated: Text(L10n.Localizable.Reader.Translate.Wipe.translated)
        }
    }
}

private struct WallReaderTranslationToast: View {
    private struct Snapshot: Equatable {
        var status: ReaderTranslationStatus?
        var isLongWait = false
    }

    let model: ReaderModel
    let isShown: Bool

    @Environment(\.look) private var look
    @Environment(\.lookTint) private var tint
    @Environment(\.onTint) private var onTint
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var frozen = ReaderFrozenBox(Snapshot())
    @State private var retries = 0

    var body: some View {
        let shown: Snapshot
        if isShown {
            let fresh = Snapshot(status: model.translation.status, isLongWait: model.translation.isGettingReadyLong)
            frozen.value = fresh
            shown = fresh
        } else {
            shown = frozen.value
        }
        let note = shown.isLongWait ? ReaderTranslationStatus.longWaitText : nil
        return Group {
            if let status = shown.status, let text = status.text {
                HStack(spacing: Tokens.Spacing.small) {
                    if status.isWorking {
                        ProgressView().controlSize(.small).tint(look.label)
                    } else if status.offersRetry {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                            .foregroundStyle(look.secondaryLabel)
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(text).font(.subheadline.weight(.medium)).foregroundStyle(look.label)
                        if let note {
                            Text(note).font(.footnote).foregroundStyle(look.secondaryLabel)
                        }
                    }
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .fixedSize(horizontal: false, vertical: true)
                    if status.offersRetry {
                        retryButton
                    }
                }
                .padding(.leading, Tokens.Spacing.medium)
                .padding(.trailing, status.offersRetry ? Tokens.Spacing.xSmall + 2 : Tokens.Spacing.large)
                .padding(.vertical, note == nil ? 0 : Tokens.Spacing.small)
                .frame(minHeight: WallReaderMetrics.rowHeight)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .glassSurface(in: .capsule)
                .accessibilityElement(children: status.offersRetry ? .contain : .combine)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.9, anchor: .trailing)))
            }
        }
        .animation(.smooth(duration: 0.25), value: shown.status)
        .animation(.smooth(duration: 0.25), value: shown.isLongWait)
    }

    private var retryButton: some View {
        Button {
            retries += 1
            model.retryTranslation()
        } label: {
            Text(ReaderTranslationStatus.retryTitle)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .foregroundStyle(onTint)
                .padding(.horizontal, Tokens.Spacing.medium)
                .frame(height: WallReaderMetrics.rowHeight - 2 * (Tokens.Spacing.xSmall + 2))
                .background(tint, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.cardPress)
        .sensoryFeedback(.impact(weight: .light), trigger: retries)
    }
}
