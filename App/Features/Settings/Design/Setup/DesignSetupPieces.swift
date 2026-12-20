import SwiftUI


struct DesignSetupHeading: View {
    let title: String
    let caption: String
    var soFar: String?

    @Environment(\.look) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.xSmall) {
            Text(title)
                .font(.title.bold())
                .lookTitleDesign()
                .foregroundStyle(look.label)
                .accessibilityAddTraits(.isHeader)
            Text(caption)
                .font(.subheadline)
                .foregroundStyle(look.secondaryLabel)
            if let soFar {
                Text(soFar)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tint)
                    .padding(.top, Tokens.Spacing.xSmall)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Tokens.Spacing.small)
        .padding(.top, Tokens.Spacing.large)
        .padding(.bottom, Tokens.Spacing.medium)
    }
}

struct DesignSetupProgress: View {
    let reached: Int
    let total: Int

    @Environment(\.look) private var look
    @Environment(\.lookTint) private var tint
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: Tokens.Spacing.xSmall) {
            ForEach(0..<total, id: \.self) { index in
                Capsule()
                    .fill(index < reached ? tint : look.fill)
                    .frame(height: 4)
            }
        }
        .padding(.horizontal, Tokens.Spacing.xLarge)
        .padding(.vertical, Tokens.Spacing.small)
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: reached)
        .accessibilityHidden(true)
    }
}
