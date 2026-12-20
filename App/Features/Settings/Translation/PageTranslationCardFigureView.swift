import EhFeatures
import SwiftUI

/// One figure of a card: what was measured and the number, and under them a bar that stands for
/// the number among the job's other choices. The best of the choices is in the tint and carries
/// a trophy; a figure that is not compared (the model decides) has no bar. A figure run on a
/// Mac says so in a mark before the number.
///
/// At accessibility sizes the number goes under the label, so nothing is cut.
struct PageTranslationCardFigureView: View, Equatable {
    let figure: PageTranslationCardFigure

    @Environment(\.look) private var look
    @Environment(\.dynamicTypeSize) private var typeSize

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.figure == rhs.figure
    }

    var body: some View {
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Tokens.Spacing.xxSmall))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Tokens.Spacing.medium))
        VStack(alignment: .leading, spacing: Tokens.Spacing.xSmall) {
            layout {
                Text(figure.kind.label)
                    .foregroundStyle(look.secondaryLabel)
                    // A list row may otherwise give a line of a card one line's height and cut it.
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: stacked ? nil : .infinity, alignment: .leading)
                number
            }
            .font(.subheadline)
            if let standing = figure.standing {
                ComparisonBar(fraction: standing.fraction, isBest: standing.isBest)
            }
        }
    }

    private var number: some View {
        let isBest = figure.standing?.isBest == true
        return HStack(alignment: .firstTextBaseline, spacing: Tokens.Spacing.xSmall) {
            if figure.isFromMac {
                PageTranslationCardMark(text: PageTranslationCardFigure.macMark)
            }
            if isBest {
                Image(systemName: "trophy.fill")
                    .font(.caption)
                    .foregroundStyle(.tint)
            }
            Text(figure.value.text)
                .fontWeight(isBest ? .semibold : .regular)
                .monospacedDigit()
                // "Not measured" is quieter than a figure, but still readable: the tertiary
                // colour fails the contrast audit on the card.
                .foregroundStyle(figure.value == .notMeasured ? look.secondaryLabel : look.label)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A word in a small box: where a figure was run ("Mac"), or the chip a model runs on ("GPU").
/// Both are written the same way in every language of the app.
struct PageTranslationCardMark: View {
    let text: String

    @Environment(\.look) private var look

    var body: some View {
        Text(verbatim: text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(look.secondaryLabel)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(look.fill2, in: .rect(cornerRadius: 5, style: .continuous))
            .fixedSize()
    }
}

/// The track is the whole width; the bar is `fraction` of it, and never shorter than it is high,
/// so the smallest figure still shows.
private struct ComparisonBar: View {
    let fraction: Double
    let isBest: Bool

    @Environment(\.look) private var look
    @ScaledMetric(relativeTo: .subheadline) private var height: CGFloat = 6

    var body: some View {
        Capsule()
            .fill(look.fill3)
            .overlay {
                BarShape(fraction: fraction)
                    .fill(isBest ? AnyShapeStyle(.tint) : AnyShapeStyle(look.tertiaryLabel))
            }
            .frame(height: height)
            .flipsForRightToLeftLayoutDirection(true)
    }
}

private struct BarShape: Shape {
    let fraction: Double

    func path(in rect: CGRect) -> Path {
        let width = min(rect.width, max(rect.height, rect.width * fraction))
        let bar = CGRect(x: rect.minX, y: rect.minY, width: width, height: rect.height)
        return Path(roundedRect: bar, cornerRadius: rect.height / 2, style: .continuous)
    }
}
