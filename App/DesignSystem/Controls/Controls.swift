import EhModels
import SwiftUI
import UIKit

// MARK: - Tokens

nonisolated enum Tokens {
    enum Spacing {
        static let xxSmall: CGFloat = 2
        static let xSmall: CGFloat = 4
        static let small: CGFloat = 8
        static let medium: CGFloat = 12
        static let large: CGFloat = 16
        static let xLarge: CGFloat = 20
        static let xxLarge: CGFloat = 30
    }

    enum Radius {
        static let image: CGFloat = 8
        static let chip: CGFloat = 8
        static let field: CGFloat = 8
        static let card: CGFloat = 28
    }

    enum Aspect {
        static let cover: CGFloat = 8 / 11
        static let preview: CGFloat = 8 / 11
    }

    enum Duration {
        static let imageFade: TimeInterval = 0.25
    }
}

// MARK: - TagText

/// One namespace row of gallery tags rendered as a single `AttributedString` text layout.
/// Uses an `Equatable` child so `AttributedString` is only rebuilt when `tags` or `look` changes.
struct TagText: View, Equatable {
    struct Tag: Hashable, Sendable {
        let text: String
        let isWeak: Bool
        let url: URL?

        init(_ text: String, isWeak: Bool = false, url: URL? = nil) {
            self.text = text
            self.isWeak = isWeak
            self.url = url
        }
    }

    let namespace: String
    let color: Color
    let tags: [Tag]

    @Environment(\.look) private var look
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .caption2) private var smallCapsColumn: CGFloat = 80
    @ScaledMetric(relativeTo: .caption) private var column: CGFloat = 72

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.namespace == rhs.namespace && lhs.color == rhs.color && lhs.tags == rhs.tags
    }

    var body: some View {
        let line = TagLineText(tags: tags, look: look).equatable()
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: Tokens.Spacing.xSmall) {
                namespaceLabel(inColumn: false)
                line
            }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: Tokens.Spacing.medium) {
                namespaceLabel(inColumn: true)
                line
            }
        }
    }

    @ViewBuilder
    private func namespaceLabel(inColumn: Bool) -> some View {
        let text = Text(namespace).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.85)
        switch look {
        case .ledger:
            text
                .font(.caption2.bold())
                .tracking(0.8)
                .textCase(.uppercase)
                .frame(width: inColumn ? smallCapsColumn : nil, alignment: .leading)
        case .shelf, .wall:
            text
                .font(.caption.weight(.semibold))
                .frame(width: inColumn ? column : nil, alignment: inColumn ? .trailing : .leading)
        }
    }
}

private struct TagLineText: View, Equatable {
    let tags: [TagText.Tag]
    let look: Look

    var body: some View {
        Text(attributedLine)
            .font(.subheadline)
            .lineSpacing(3)
            .foregroundStyle(look.label)
            .tint(look.label)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var attributedLine: AttributedString {
        var line = AttributedString()
        var separator = AttributedString("\u{00A0}· ")
        separator.swiftUI.foregroundColor = look.tertiaryLabel
        for (index, tag) in tags.enumerated() {
            if index > 0 { line += separator }
            var run = AttributedString(tag.text)
            run.link = tag.url
            if tag.isWeak {
                run.swiftUI.foregroundColor = look.secondaryLabel
                run.swiftUI.underlineStyle = Text.LineStyle(pattern: .dash)
            }
            line += run
        }
        return line
    }
}

// MARK: - CategoryMark, EditLink & ActivityView

struct CategoryMark: View {
    enum Style: Equatable { case capsule, dot, square, bar, name }

    private let category: EhModels.Category
    private let style: Style

    init(_ category: EhModels.Category, style: Style) {
        self.category = category
        self.style = style
    }

    var body: some View {
        let color = category.markColor
        switch style {
        case .capsule:
            Text(category.localizedName)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .foregroundStyle(color)
                .padding(.horizontal, 8)
                .frame(minHeight: 20)
                .background(color.opacity(0.17), in: .capsule)
        case .dot:
            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                .fill(color)
                .frame(width: 7, height: 7)
                .accessibilityHidden(true)
        case .square:
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(color)
                .frame(width: 10, height: 10)
                .accessibilityHidden(true)
        case .bar:
            UnevenRoundedRectangle(bottomTrailingRadius: 2, topTrailingRadius: 2, style: .continuous)
                .fill(color)
                .frame(width: 3)
                .frame(maxHeight: .infinity)
                .accessibilityHidden(true)
        case .name:
            Text(category.localizedName).foregroundStyle(color)
        }
    }
}

struct EditLink: View {
    let action: () -> Void

    var body: some View {
        EditButton().environment(\.editMode, Binding(get: { .inactive }, set: { if $0.isEditing { action() } }))
    }
}

/// Subtle tactile press feedback for tappable cards and tiles; skips scale motion under Reduce Motion.
struct CardPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        configuration.label
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == CardPressButtonStyle {
    static var cardPress: CardPressButtonStyle { CardPressButtonStyle() }
}

struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
