import Dependencies
import EhCore
import EhDatabase
import EhModels
import Observation

/// The Filters sheet editing one of the three filters in `FilterStore`.
@Observable
public final class FiltersModel {
    public enum Bound: Hashable, Sendable {
        case lower
        case upper
    }

    public var range: FilterRange
    public var focusedBound: Bound?
    public var isResetConfirmationPresented = false

    @ObservationIgnored @Dependency(\.filterStore) private var filterStore

    public init(range: FilterRange) {
        self.range = range
    }

    public var filter: Filter {
        get { filterStore[range] }
        set { filterStore[range] = newValue }
    }

    public static let categories = Category.allFiltersCases

    public func isExcluded(_ category: Category) -> Bool {
        guard let keyPath = Self.keyPath(for: category) else { return false }
        return filter[keyPath: keyPath]
    }

    public func toggleExclusion(of category: Category) {
        guard let keyPath = Self.keyPath(for: category) else { return }
        filter[keyPath: keyPath].toggle()
    }

    public func presentResetConfirmation() {
        isResetConfirmationPresented = true
    }

    public func reset() {
        isResetConfirmationPresented = false
        filterStore.reset(range)
    }

    public var isPageRangeToggleDisabled: Bool { focusedBound != nil }

    public func submitBound() {
        switch focusedBound {
        case .lower: focusedBound = .upper
        case .upper, nil: focusedBound = nil
        }
    }

    nonisolated static func keyPath(for category: Category) -> WritableKeyPath<Filter, Bool>? {
        switch category {
        case .doujinshi: \.doujinshi
        case .manga: \.manga
        case .artistCG: \.artistCG
        case .gameCG: \.gameCG
        case .western: \.western
        case .nonH: \.nonH
        case .imageSet: \.imageSet
        case .cosplay: \.cosplay
        case .asianPorn: \.asianPorn
        case .misc: \.misc
        case .private: nil
        }
    }
}

extension GalleryTag.Content {
    /// A tag chip's text: translated display value (stripping emoji if images are off), or raw tag text.
    public nonisolated func chipText(translation: TagTranslationDisplay?, showsImages: Bool) -> String {
        guard let translation, !translation.displayValue.isEmpty else { return text }
        return showsImages ? translation.displayValue : translation.displayValue.removingEmojiPresentation
    }
}

extension String {
    /// Drops characters that render as emoji by default.
    public nonisolated var removingEmojiPresentation: String {
        var scalars = String.UnicodeScalarView()
        scalars.append(contentsOf: unicodeScalars.filter { !$0.properties.isEmojiPresentation })
        return String(scalars)
    }
}
