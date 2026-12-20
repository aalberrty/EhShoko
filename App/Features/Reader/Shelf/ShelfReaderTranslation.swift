import EhFeatures
import SwiftUI

private typealias Strings = L10n.Localizable.Reader.Translate

// MARK: - Shelf Translate Button & Hold-for-Original Gesture

struct ShelfTranslateSlot: View {
    let model: ReaderModel
    let isShown: Bool

    @State private var frozen = ReaderFrozenBox(ReaderTranslationAvailability.unavailable)

    var body: some View {
        let availability: ReaderTranslationAvailability
        if isShown {
            let fresh = model.translationAvailability
            frozen.value = fresh
            availability = fresh
        } else {
            availability = frozen.value
        }
        return ReaderTranslationSlot(availability: availability) {
            ShelfTranslateButton(model: model, availability: availability, isShown: isShown)
        }
    }
}

private struct ShelfTranslateButton: View {
    private struct Snapshot {
        var isOn = false
        var cachedCount = 0
    }

    let model: ReaderModel
    let availability: ReaderTranslationAvailability
    let isShown: Bool

    @State private var press = ShelfTranslatePress()
    @State private var frozen = ReaderFrozenBox(Snapshot())

    var body: some View {
        let shown: Snapshot
        if isShown {
            let fresh = Snapshot(
                isOn: model.translation.isOn,
                cachedCount: model.translation.pagesTranslatedBefore
            )
            frozen.value = fresh
            shown = fresh
        } else {
            shown = frozen.value
        }
        return Button {
            press.lifted(on: model)
        } label: {
            ShelfPanelButtonLabel(
                title: L10n.Localizable.Reader.translate, symbol: "translate",
                isOn: shown.isOn, isMarked: shown.cachedCount > 0
            )
        }
        .buttonStyle(ShelfTranslateButtonStyle(model: model, press: press))
        .accessibilityRemoveTraits(.isSelected)
        .readerTranslateAccessibility(ReaderTranslateAccessibility(
            isOn: shown.isOn, pagesTranslatedBefore: shown.cachedCount, availability: availability
        ))
        .accessibilityActions {
            if shown.isOn {
                Button(Strings.original) {
                    model.translation.holdOriginal(!model.translation.isHoldingOriginal)
                }
            }
        }
        .sensoryFeedback(.selection, trigger: shown.isOn)
    }
}

private struct ShelfTranslateButtonStyle: ButtonStyle {
    let model: ReaderModel
    let press: ShelfTranslatePress

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
            .onChange(of: configuration.isPressed) { _, isPressed in
                if isPressed {
                    press.began(on: model)
                } else {
                    press.ended(on: model)
                }
            }
    }
}

/// Distinguishes a short tap (toggles translation) from a press-and-hold (peeks at original).
final class ShelfTranslatePress {
    static let holdDuration: Duration = .milliseconds(350)

    private var start: ContinuousClock.Instant?
    private var holdsOriginal = false
    private var number = 0
    private var liftedNumber = 0

    func began(on model: ReaderModel) {
        number += 1
        start = .now
        holdsOriginal = model.translation.isOn
        if holdsOriginal {
            model.translation.holdOriginal(true)
        }
    }

    func lifted(on model: ReaderModel) {
        guard liftedNumber != number else {
            model.toggleTranslation()
            return
        }
        liftedNumber = number
        if isHold {
            model.translation.holdOriginal(false)
        } else {
            model.toggleTranslation()
        }
    }

    func ended(on model: ReaderModel) {
        guard holdsOriginal else { return }
        if isHold {
            model.translation.holdOriginal(false)
            return
        }
        let pressNumber = number
        Task { @MainActor [weak self] in
            guard let self, self.number == pressNumber, liftedNumber != pressNumber else { return }
            model.translation.holdOriginal(false)
        }
    }

    private var isHold: Bool {
        guard holdsOriginal, let start else { return false }
        return ContinuousClock.now - start >= Self.holdDuration
    }
}

// MARK: - Shelf Translation Status Capsule

struct ShelfTranslationCapsuleSlot: View {
    let model: ReaderModel
    let isShown: Bool

    @State private var frozen = ReaderFrozenBox<ShelfTranslationCapsuleContent?>(nil)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let content: ShelfTranslationCapsuleContent?
        if isShown {
            let fresh = model.translationAvailability == .unavailable
                ? nil : ShelfTranslationCapsuleContent(model: model)
            frozen.value = fresh
            content = fresh
        } else {
            content = frozen.value
        }
        return ZStack {
            if let content {
                ShelfTranslationCapsuleRow(content: content) { model.retryTranslation() }
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.9, anchor: .bottom)))
            }
        }
        .animation(.smooth(duration: 0.25), value: content?.kind)
        .animation(.smooth(duration: 0.25), value: content?.note != nil)
    }
}

private struct ShelfTranslationCapsuleContent: Equatable {
    enum Kind: Equatable { case working, done, original, failed }

    let kind: Kind
    let text: String
    var detail: String?
    var note: String?

    init?(model: ReaderModel) {
        let translation = model.translation
        guard let status = translation.status else {
            guard translation.isWaitingForModels,
                  let text = model.translationAvailability.installingText
            else { return nil }
            self.init(kind: .working, text: text)
            return
        }
        if translation.isHoldingOriginal, !status.offersRetry {
            self.init(kind: .original, text: Strings.original)
            return
        }
        switch status {
        case .gettingReady, .translating:
            guard let text = status.text(showsDone: true) else { return nil }
            self.init(kind: .working, text: text)
            if translation.isGettingReadyLong {
                note = ReaderTranslationStatus.longWaitText
            }
        case .translated, .nothingToDraw:
            self.init(kind: .done, text: Strings.target, detail: Strings.Status.hold)
        case .failed:
            guard let text = status.text(showsDone: true) else { return nil }
            self.init(kind: .failed, text: text, detail: ReaderTranslationStatus.retryTitle)
        }
    }

    private init(kind: Kind, text: String, detail: String? = nil) {
        self.kind = kind
        self.text = text
        self.detail = detail
    }
}

private struct ShelfTranslationCapsuleRow: View {
    let content: ShelfTranslationCapsuleContent
    let retry: () -> Void

    @Environment(\.look) private var look
    @Environment(\.lookTint) private var tint
    @Environment(\.onTint) private var onTint

    private static let height: CGFloat = 38
    private static let retryInset: CGFloat = 8

    var body: some View {
        HStack(spacing: 8) {
            badge
            VStack(alignment: .leading, spacing: 1) {
                Text(content.text).foregroundStyle(look.label)
                if let note = content.note {
                    Text(note).font(.caption).foregroundStyle(look.secondaryLabel)
                }
            }
            if let detail = content.detail {
                Rectangle().fill(look.separator).frame(width: 1, height: 16).accessibilityHidden(true)
                if content.kind == .failed {
                    Button(action: retry) {
                        Text(detail)
                            .fontWeight(.semibold)
                            .foregroundStyle(tint)
                            .padding(.horizontal, Self.retryInset)
                            .frame(minHeight: Self.height)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                } else {
                    Text(detail).foregroundStyle(look.secondaryLabel)
                }
            }
        }
        .font(.footnote.weight(.medium))
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(.leading, 8)
        .padding(.trailing, content.kind == .failed ? 14 - Self.retryInset : 14)
        .padding(.vertical, content.note == nil ? 0 : 6)
        .frame(minHeight: Self.height)
        .glassSurface(in: Capsule(), isInteractive: content.kind == .failed)
        .accessibilityElement(children: content.kind == .failed ? .contain : .combine)
    }

    @ViewBuilder private var badge: some View {
        switch content.kind {
        case .working:
            ProgressView().controlSize(.small).tint(tint).frame(width: 22, height: 22)
        case .done, .original, .failed:
            Image(systemName: badgeSymbol)
                .font(.caption.weight(.bold))
                .foregroundStyle(onTint)
                .frame(width: 22, height: 22)
                .background(tint, in: .circle)
                .accessibilityHidden(true)
        }
    }

    private var badgeSymbol: String {
        switch content.kind {
        case .done: "checkmark"
        case .original: "eye"
        case .failed, .working: "exclamationmark"
        }
    }
}
