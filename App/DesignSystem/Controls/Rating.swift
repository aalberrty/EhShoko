import SwiftUI
import UIKit

// MARK: - StarStrip

/// Pre-rendered 5-star template strips for 0...10 half stars.
/// Keyed by value types so per-row lookups allocate zero `UITraitCollection` or `UIFont` objects.
enum StarStrip {
    private enum Key: Hashable {
        case pointSize(CGFloat)
        case textStyle(Font, DynamicTypeSize, Image.Scale, LegibilityWeight?)
    }

    private static let textStyles: [Font: UIFont.TextStyle] = [
        .largeTitle: .largeTitle, .title: .title1, .title2: .title2, .title3: .title3, .headline: .headline,
        .subheadline: .subheadline, .body: .body, .callout: .callout, .footnote: .footnote, .caption: .caption1,
        .caption2: .caption2
    ]

    private static var cache: [Key: [Image]] = [:]

    static func strips(pointSize: CGFloat) -> [Image] {
        cached(for: .pointSize(pointSize)) {
            UIImage.SymbolConfiguration(pointSize: pointSize, weight: .regular)
        }
    }

    /// Zero-allocation lookup for SwiftUI text styles using pure value-type environment keys.
    static func strips(
        font: Font, typeSize: DynamicTypeSize, imageScale: Image.Scale, legibilityWeight: LegibilityWeight?
    ) -> [Image]? {
        guard let style = textStyles[font] else { return nil }
        return cached(for: .textStyle(font, typeSize, imageScale, legibilityWeight)) {
            let traits = UITraitCollection { mutable in
                mutable.preferredContentSizeCategory = UIContentSizeCategory(typeSize)
                mutable.legibilityWeight = legibilityWeight == .bold ? .bold : .regular
            }
            let uiFont = UIFont.preferredFont(forTextStyle: style, compatibleWith: traits)
            let symbolScale: UIImage.SymbolScale = switch imageScale {
            case .small: .small
            case .large: .large
            default: .medium
            }
            return UIImage.SymbolConfiguration(font: uiFont, scale: symbolScale)
        }
    }

    static func strip(_ halfStars: Int, of strips: [Image]) -> Image {
        strips[min(max(halfStars, 0), strips.count - 1)]
    }

    private static func cached(for key: Key, makeConfig: () -> UIImage.SymbolConfiguration) -> [Image] {
        if let existing = cache[key] { return existing }
        let built = draw(makeConfig())
        cache[key] = built
        return built
    }

    private static func draw(_ configuration: UIImage.SymbolConfiguration) -> [Image] {
        let symbols = ["star", "star.leadinghalf.filled", "star.fill"].map {
            UIImage(systemName: $0, withConfiguration: configuration)
        }
        let width = symbols.compactMap { $0?.size.width }.max() ?? 1
        let height = symbols.compactMap { $0?.size.height }.max() ?? 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width * 5, height: height))
        return (0...10).map { half in
            let strip = renderer.image { _ in
                for index in 0..<5 {
                    let fill = min(max(half - index * 2, 0), 2)
                    guard let symbol = symbols[fill] else { continue }
                    let origin = CGPoint(
                        x: CGFloat(index) * width + (width - symbol.size.width) / 2,
                        y: (height - symbol.size.height) / 2
                    )
                    symbol.withTintColor(.black).draw(at: origin)
                }
            }
            return Image(uiImage: strip.imageFlippedForRightToLeftLayoutDirection().withRenderingMode(.alwaysTemplate))
        }
    }
}

// MARK: - RatingStars

struct RatingStars: View {
    enum Tint { case inherited, look }
    enum Form { case strip, symbols }

    private let rating: Double
    private let label: String
    private let tint: Tint
    private let form: Form

    @Environment(\.font) private var font
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.imageScale) private var imageScale
    @Environment(\.legibilityWeight) private var legibilityWeight

    init(
        rating: Double, tint: Tint = .inherited, form: Form = .strip,
        accessibilityLabel: String = L10n.Localizable.GalleryInfosView.Title.averageRating
    ) {
        self.rating = Self.halfRounded(rating)
        self.tint = tint
        self.form = form
        label = accessibilityLabel
    }

    var body: some View {
        stars
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityValue(Self.accessibilityValue(for: rating))
    }

    @ViewBuilder
    private var stars: some View {
        switch tint {
        case .inherited: drawn
        case .look: drawn.modifier(LookRatingTint())
        }
    }

    @ViewBuilder
    private var drawn: some View {
        if form == .strip,
           let strips = StarStrip.strips(
               font: font ?? .body, typeSize: typeSize, imageScale: imageScale, legibilityWeight: legibilityWeight
           ) {
            StarStrip.strip(Int((rating * 2).rounded()), of: strips)
        } else {
            HStack(spacing: 0) {
                ForEach(0..<5, id: \.self) { index in
                    Image(systemName: Self.symbolName(forStar: index, rating: rating))
                }
            }
        }
    }

    static func halfRounded(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(max((value * 2).rounded() / 2, 0), 5)
    }

    static func symbolName(forStar index: Int, rating: Double) -> String {
        let remaining = rating - Double(index)
        if remaining >= 1 { return "star.fill" }
        if remaining >= 0.5 { return "star.leadinghalf.filled" }
        return "star"
    }

    private static let ratingFormatStyle = FloatingPointFormatStyle<Double>.number
        .precision(.fractionLength(0...1))

    static func accessibilityValue(for rating: Double) -> String {
        L10n.Localizable.Common.Value.stars(rating.formatted(ratingFormatStyle))
    }
}

/// Isolated so `RatingStars(tint: .inherited)` never subscribes to `\.look`.
private struct LookRatingTint: ViewModifier {
    @Environment(\.look) private var look
    func body(content: Content) -> some View { content.foregroundStyle(look.rating) }
}

// MARK: - RatingControl

struct RatingControl: View {
    @Binding var rating: Int
    let onCommit: (Int) -> Void

    @Environment(\.layoutDirection) private var layoutDirection
    @State private var width: CGFloat = 0
    @State private var dragRating: Int?
    @State private var commitCount = 0
    @GestureState private var isDragging = false

    private var displayedRating: Int { dragRating ?? rating }

    var body: some View {
        RatingStars(
            rating: Double(displayedRating) / 2, form: .symbols,
            accessibilityLabel: L10n.Localizable.DetailView.ActionSection.Button.giveARating
        )
        .symbolEffect(.bounce, value: commitCount)
        .frame(minHeight: 44)
        .contentShape(.rect)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .gesture(
            DragGesture(minimumDistance: 0)
                .updating($isDragging) { _, state, _ in state = true }
                .onChanged { gesture in
                    dragRating = abs(gesture.translation.height) > 60 ? nil : value(at: gesture.location.x)
                }
                .onEnded { gesture in
                    let cancelled = abs(gesture.translation.height) > 60
                    dragRating = nil
                    guard !cancelled else { return }
                    commit(value(at: gesture.location.x))
                }
        )
        .onChange(of: isDragging) { if !isDragging { dragRating = nil } }
        .sensoryFeedback(.selection, trigger: displayedRating)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: commit(min(rating + 1, 10))
            case .decrement: commit(max(rating - 1, 1))
            @unknown default: break
            }
        }
    }

    private func value(at x: CGFloat) -> Int {
        guard width > 0 else { return rating }
        let effectiveX = layoutDirection == .rightToLeft ? width - x : x
        let halfStars = Int((effectiveX / (width / 5) * 2).rounded(.down)) + 1
        return min(max(halfStars, 1), 10)
    }

    private func commit(_ value: Int) {
        rating = value
        commitCount += 1
        onCommit(value)
    }
}
