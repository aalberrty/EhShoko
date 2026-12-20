import EhCore
import EhFeatures
import EhModels
import SwiftUI
import UIKit

private typealias Offer = L10n.Localizable.Offer
private typealias Setup = L10n.Localizable.Settings.Design.Setup

struct ExperienceOfferSheet: View {
    let model: ExperienceOfferModel
    @State private var actionTicks = 0
    @State private var appliedTicks = 0
    @Environment(\.look) private var look
    @Environment(\.lookTint) private var tint

    var body: some View {
        let selection = Binding<DesignStyle?>(
            get: { model.selection }, set: { if let style = $0 { model.selection = style } }
        )
        NavigationStack {
            ScrollView {
                VStack(spacing: Tokens.Spacing.large) {
                    VStack(spacing: Tokens.Spacing.small) {
                        Text(Offer.title)
                            .font(.title.bold())
                            .lookTitleDesign()
                            .foregroundStyle(look.label)
                            .accessibilityAddTraits(.isHeader)
                        Text(Offer.body)
                            .font(.subheadline)
                            .foregroundStyle(look.secondaryLabel)
                    }
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, Tokens.Spacing.small)
                    .padding(.top, Tokens.Spacing.small)
                    PresetStage(selection: selection, staysOnInitialSelection: false, syncsSelection: true)
                        .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, Tokens.Spacing.large)
                .padding(.bottom, Tokens.Spacing.xLarge)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(look.surface)
            .navigationBarTitleDisplayMode(.inline)
            .sensoryFeedback(.impact(weight: .light), trigger: actionTicks)
            .sensoryFeedback(.success, trigger: appliedTicks)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button(Offer.notNow) { model.notNow() } }
                ToolbarItem(placement: .bottomBar) {
                    Button(L10n.Localizable.Settings.Design.setup) {
                        actionTicks += 1
                        model.setUp()
                    }
                }
                BottomToolbarSpacer()
                ToolbarItem(placement: .bottomBar) {
                    Button {
                        appliedTicks += 1
                        model.use()
                    } label: {
                        Text(Offer.use(model.selection.localizedName))
                            .fontWeight(.semibold)
                            .padding(.horizontal, Tokens.Spacing.small)
                    }
                    .glassProminentButtonStyle()
                    .tint(tint)
                }
            }
        }
        .presentationDetents([.large])
        .onAppear { model.appeared() }
    }
}

struct DesignSetupScreen: View {
    enum Direction { case forward, backward }

    enum Move: Equatable {
        case next, back, open(DesignPart)

        var direction: Direction {
            switch self {
            case .next: .forward
            case .back, .open: .backward
            }
        }
    }

    static let bottomPadding = Tokens.Spacing.xLarge

    @State private var model: DesignSetupModel
    @State private var direction = Direction.forward
    @State private var pendingMove: Move?
    @State private var pendingTick = 0
    @State private var asksToDiscard = false
    @State private var choices = 0
    @State private var applied = 0
    @State private var visibleHeight: CGFloat = 0

    @Environment(\.dismiss) private var dismiss
    @Environment(\.look) private var look
    @Environment(\.lookTint) private var tint
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(startingPoint: DesignStyle? = nil) {
        _model = State(initialValue: DesignSetupModel(startingPoint: startingPoint))
    }

    var body: some View {
        ZStack {
            ScrollView {
                Group {
                    switch model.step {
                    case .start:
                        DesignSetupStartStep(model: model, isCovered: asksToDiscard)
                    case .part(let part):
                        DesignSetupPartStep(model: model, part: part, visibleHeight: visibleHeight) { choices += 1 }
                    case .summary:
                        DesignSetupSummary(model: model) { move(.open($0)) }
                    }
                }
                .padding(.horizontal, Tokens.Spacing.large)
                .padding(.bottom, Self.bottomPadding)
            }
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.containerSize.height - geometry.contentInsets.top - geometry.contentInsets.bottom
            } action: { _, height in
                visibleHeight = height
            }
            .id(model.step)
            .transition(reduceMotion ? .opacity : .push(from: direction == .forward ? .trailing : .leading))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(look.surface)
        .topBar {
            DesignSetupProgress(
                reached: model.stepNumber ?? DesignSetupModel.stepCount, total: DesignSetupModel.stepCount
            )
        }
        .screenSubtitle(
            model.stepNumber.map { Setup.step($0, DesignSetupModel.stepCount) } ?? Setup.summary, title: Setup.title
        )
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .toolbar { DesignSetupControls(model: model, tint: tint, close: close, move: move, finish: finish) }
        .interactiveDismissDisabled(model.hasChanges)
        .alert(Setup.Discard.title, isPresented: $asksToDiscard) {
            Button(Setup.Discard.confirm, role: .destructive) { dismiss() }
            Button(Setup.Discard.keep, role: .cancel) {}
        }
        .sensoryFeedback(.selection, trigger: choices)
        .sensoryFeedback(.success, trigger: applied)
        .onChange(of: pendingTick) {
            if let pending = pendingMove {
                pendingMove = nil
                perform(pending)
            }
        }
        .onChange(of: applied) { dismiss() }
    }

    /// When reversing travel direction (or while a reversal is queued), update `direction` first so
    /// SwiftUI attaches the new `.push` edge before `onChange(of: pendingTick)` mutates `model.step`.
    /// Using a monotonic tick prevents rapid opposing taps from dropping when `direction` flips back.
    private func move(_ move: Move) {
        guard pendingMove == nil, move.direction == direction else {
            direction = move.direction
            pendingMove = move
            pendingTick += 1
            return
        }
        perform(move)
    }

    private func perform(_ move: Move) {
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.35)) {
            switch move {
            case .next: model.next()
            case .back: model.back()
            case .open(let part): model.jump(to: part)
            }
        }
    }

    private func close() {
        if model.hasChanges { asksToDiscard = true } else { dismiss() }
    }

    private func finish() {
        if model.apply() { applied += 1 } else { dismiss() }
    }
}

private struct DesignSetupControls: ToolbarContent {
    let model: DesignSetupModel
    let tint: Color
    let close: () -> Void
    let move: (DesignSetupScreen.Move) -> Void
    let finish: () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) { SheetCloseButton(action: close) }
        switch model.step {
        case .start:
            ToolbarItem(placement: .bottomBar) {
                primary(model.returnsToSummary ? Setup.backToSummary : Setup.next, wide: true) { move(.next) }
            }
        case .part:
            ToolbarItem(placement: .bottomBar) { back }
            BottomToolbarSpacer()
            ToolbarItem(placement: .bottomBar) {
                primary(model.returnsToSummary ? Setup.backToSummary : Setup.next) { move(.next) }
            }
        case .summary:
            ToolbarItem(placement: .bottomBar) { back }
            BottomToolbarSpacer()
            ToolbarItem(placement: .bottomBar) {
                let done = L10n.Localizable.EhSettingView.ToolbarItem.Button.done
                primary(model.hasChanges ? Setup.apply : done) { finish() }
            }
        }
    }

    private var back: some View {
        Button { move(.back) } label: { Image(systemName: "chevron.backward") }
            .accessibilityLabel(L10n.Localizable.Common.back)
    }

    private func primary(_ title: String, wide: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .fontWeight(.semibold)
                .padding(.horizontal, Tokens.Spacing.small)
                .frame(maxWidth: wide ? .infinity : nil)
        }
        .glassProminentButtonStyle()
        .tint(tint)
    }
}

struct DesignSetupStartStep: View {
    let model: DesignSetupModel
    let isCovered: Bool
    @State private var keepTaps = 0

    var body: some View {
        let selection = Binding(get: { model.startingPoint }, set: { model.selectStartingPoint($0) })
        VStack(spacing: 0) {
            DesignSetupHeading(title: Setup.Start.title, caption: Setup.Start.body)
            PresetStage(selection: selection, staysOnInitialSelection: true, isCovered: isCovered)
                .frame(maxWidth: .infinity)
            DesignCard(
                title: Setup.Start.keep, description: model.current.localizedSummary,
                isSelected: model.startingPoint == nil, isCompact: true
            ) {
                keepTaps += 1
                model.selectStartingPoint(nil)
            } picture: {
                DesignPreview(.firstScreen(model.current))
                    .frame(width: 32, height: 32 * DesignOptionCard.previewAspect)
            }
            .padding(.top, Tokens.Spacing.large)
            .sensoryFeedback(.impact(weight: .light), trigger: keepTaps)
            if model.replacesLaterChoices {
                Text(Setup.Start.replace)
                    .settingsFootnote()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Tokens.Spacing.large)
                    .padding(.top, Tokens.Spacing.small)
            }
        }
    }
}

struct DesignSetupPartStep: View {
    let model: DesignSetupModel
    let part: DesignPart
    let visibleHeight: CGFloat
    let chose: () -> Void

    @State private var headingHeight: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var typeSize

    static let spacing = Tokens.Spacing.medium
    static let previewWidth: CGFloat = 84
    static let leastPreviewWidth: CGFloat = 52

    var body: some View {
        let draft = model.draft
        let current = model.current
        VStack(spacing: Self.spacing) {
            DesignSetupHeading(
                title: part.localizedName, caption: part.localizedCaption, soFar: Setup.soFar(draft.localizedSoFar)
            )
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headingHeight = $0 }
            ForEach(part.options, id: \.self) { option in
                DesignOptionCard(
                    part: part, option: option, isSelected: draft[part] == option,
                    look: draft.look, isCurrent: current[part] == option, previewWidth: previewWidth
                ) {
                    model.select(option, for: part)
                    chose()
                }
            }
        }
    }

    /// On iPad (outside accessibility text sizes), shrink card previews just enough so all options
    /// fit comfortably inside the modal sheet without scrolling.
    private var previewWidth: CGFloat {
        guard UIDevice.current.userInterfaceIdiom == .pad, !typeSize.isAccessibilitySize,
              visibleHeight > 0, headingHeight > 0 else { return Self.previewWidth }
        let count = CGFloat(part.options.count)
        let cards = visibleHeight - headingHeight - Self.spacing * count - DesignSetupScreen.bottomPadding
        let preview = (cards / count - DesignOptionCard.verticalPadding) / DesignOptionCard.previewAspect
        return min(max(preview.rounded(.down), Self.leastPreviewWidth), Self.previewWidth)
    }
}

struct DesignSetupSummary: View {
    let model: DesignSetupModel
    let open: (DesignPart) -> Void
    @Environment(\.look) private var look

    var body: some View {
        let draft = model.draft
        VStack(spacing: 0) {
            DesignSetupHeading(title: draft.localizedStateName, caption: draft.localizedSetupSentence)
            DesignPictures(choices: draft, width: 86, height: 137.6, captionWeight: .medium).equatable()
            VStack(spacing: 0) {
                ForEach(Array(DesignSetupModel.parts.enumerated()), id: \.element) { index, part in
                    if index > 0 {
                        Rectangle()
                            .fill(look.separator)
                            .frame(height: 1 / 3)
                            .padding(.leading, Tokens.Spacing.large)
                    }
                    let differs = model.differsFromCurrent(part)
                    Button { open(part) } label: {
                        HStack(spacing: Tokens.Spacing.small) {
                            Text(part.localizedName).foregroundStyle(look.label)
                            Spacer(minLength: Tokens.Spacing.small)
                            Text(draft[part].localizedName)
                                .fontWeight(differs ? .semibold : .regular)
                                .foregroundStyle(differs ? AnyShapeStyle(.tint) : AnyShapeStyle(look.secondaryLabel))
                                .multilineTextAlignment(.trailing)
                            Image(systemName: "chevron.forward")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(look.tertiaryLabel)
                                .accessibilityHidden(true)
                        }
                        .font(.subheadline)
                        .padding(.horizontal, Tokens.Spacing.large)
                        .frame(minHeight: 40)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                }
            }
            .background(look.raised, in: .rect(cornerRadius: 20, style: .continuous))
            .padding(.top, Tokens.Spacing.large)
            Text(model.hasChanges ? Setup.nothingYet : Setup.noChanges)
                .settingsFootnote()
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Tokens.Spacing.large)
                .padding(.top, Tokens.Spacing.small)
        }
    }
}
