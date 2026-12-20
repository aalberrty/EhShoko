import EhFeatures
import EhModels
import SwiftUI

/// One model of a job: its name, where it stands on this device, and the job's three figures,
/// each drawn against the other choices (`PageTranslationCardFigureView`).
///
/// Content, not a control layer: the look's raised colour, no glass, no shadow. It takes a value
/// and reads no store. To VoiceOver the card is one button that says its figures and their ranks.
struct PageTranslationChoiceCardView: View, Equatable {
    let card: PageTranslationChoiceCard
    let choose: () -> Void

    @Environment(\.look) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let cornerRadius: CGFloat = 20

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.card == rhs.card
    }

    var body: some View {
        Group {
            if card.canBeChosen {
                Button(action: choose) { cardBody }
                    .buttonStyle(.cardPress)
            } else {
                cardBody
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: card.isSelected)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: spokenName))
        .accessibilityValue(Text(verbatim: card.spokenValue))
        .accessibilityAddTraits(traits)
        .accessibilityAction {
            if card.canBeChosen { choose() }
        }
    }

    private var cardBody: some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.medium) {
            head
            if !card.figures.isEmpty {
                VStack(alignment: .leading, spacing: Tokens.Spacing.medium) {
                    ForEach(card.figures) { figure in
                        PageTranslationCardFigureView(figure: figure).equatable()
                    }
                }
            }
        }
        .padding(Tokens.Spacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(look.raised, in: .rect(cornerRadius: Self.cornerRadius, style: .continuous))
        .overlay { ring }
        .contentShape(.rect(cornerRadius: Self.cornerRadius, style: .continuous))
    }

    private var head: some View {
        HStack(alignment: .top, spacing: Tokens.Spacing.medium) {
            ChoiceMark(isSelected: card.isSelected)
                .opacity(card.canBeChosen ? 1 : 0.4)
            VStack(alignment: .leading, spacing: Tokens.Spacing.xxSmall) {
                name
                if !card.statusText.isEmpty {
                    Text(card.statusText)
                        .font(.subheadline)
                        .foregroundStyle(look.secondaryLabel)
                }
                if let progress = card.progress {
                    ProgressView(value: progress.fraction)
                        .padding(.vertical, Tokens.Spacing.xxSmall)
                } else if card.availability == .preparing {
                    ProgressView()
                        .controlSize(.small)
                        .padding(.vertical, Tokens.Spacing.xxSmall)
                }
                if card.showsWhyNotPublic {
                    Text(L10n.Localizable.Settings.Translation.NotPublic.why)
                        .font(.footnote)
                        .foregroundStyle(look.secondaryLabel)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The mark of the graphics chip stands after the name, or under it where the two do not
    /// fit on a line.
    @ViewBuilder
    private var name: some View {
        let title = Text(verbatim: card.choice.displayName)
            .font(.headline)
            .foregroundStyle(card.canBeChosen ? look.label : look.secondaryLabel)
        if card.runsOnGraphicsChip {
            let mark = PageTranslationCardMark(text: PageTranslationChoiceCard.graphicsChipMark)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: Tokens.Spacing.small) {
                    title
                    mark
                }
                VStack(alignment: .leading, spacing: Tokens.Spacing.xxSmall) {
                    title
                    mark
                }
            }
        } else {
            title
        }
    }

    private var spokenName: String {
        guard card.runsOnGraphicsChip else { return card.choice.displayName }
        return "\(card.choice.displayName), \(PageTranslationChoiceCard.graphicsChipMark)"
    }

    private var traits: AccessibilityTraits {
        var traits: AccessibilityTraits = card.canBeChosen ? .isButton : []
        if card.isSelected { traits.formUnion(.isSelected) }
        return traits
    }

    @ViewBuilder
    private var ring: some View {
        let shape = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
        if card.isSelected {
            shape.strokeBorder(.tint, lineWidth: 2)
        } else if card.isPending {
            shape.strokeBorder(.tint, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
        }
    }
}

/// Unlike the Experience cards' `RadioMark`, which keeps its check at zero opacity, the check
/// exists only on the selected card.
private struct ChoiceMark: View {
    let isSelected: Bool

    @Environment(\.look) private var look
    @Environment(\.onTint) private var onTint

    var body: some View {
        ZStack {
            if isSelected {
                Image(systemName: "checkmark.circle.fill")
                    .resizable()
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(onTint, .tint)
                    .transition(.opacity)
            } else {
                Circle()
                    .strokeBorder(look.tertiaryLabel, lineWidth: 1.5)
                    .transition(.opacity)
            }
        }
        .frame(width: 24, height: 24)
    }
}
