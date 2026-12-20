import CoreGraphics
import EhFeatures
import EhModels

/// Places the command bar navigates between, menu ordering, search-field scope, and swipe rules.
nonisolated struct CommandBarPlaces: Equatable, Sendable {
    let start: DesignStyle
    let hasLeadingColumn: Bool

    var entries: [Place] {
        let lists: [Place] = [.list(.popular), .list(.watched), .list(.toplists), .list(.history), .list(.favorites)]
        switch start {
        case .wall, .shelf: return [.start] + lists
        case .ledger: return (hasLeadingColumn ? [] : [.start]) + [.list(.frontpage)] + lists
        }
    }

    func shown(_ place: Place) -> Place {
        hasLeadingColumn && place == .start ? .list(.frontpage) : place
    }

    func showsMenu(isAtRoot: Bool) -> Bool {
        !(start == .ledger && !hasLeadingColumn && isAtRoot)
    }

    func index(of place: Place) -> Int? {
        if let index = entries.firstIndex(of: place) { return index }
        return place == .list(.frontpage) ? entries.firstIndex(of: .start) : nil
    }

    func isCurrent(_ entry: Place, at place: Place) -> Bool {
        index(of: place) == entries.firstIndex(of: entry)
    }

    func neighbour(of place: Place, by offset: Int) -> Place? {
        guard let index = index(of: place), entries.indices.contains(index + offset) else { return nil }
        return entries[index + offset]
    }

    func direction(from old: Place, to new: Place) -> Int {
        guard let origin = index(of: old), let destination = index(of: new) else { return 0 }
        return (destination - origin).signum()
    }

    func destination(for entry: Place, from place: Place) -> Place {
        hasLeadingColumn && entry == .list(.frontpage) && place == .start ? .start : entry
    }

    func field(
        top: Route?, place: Place, isSignedIn: Bool = true, hasTrailingControl: Bool = true
    ) -> CommandBarField {
        let resolved = rawField(top: top, place: place, hasTrailingControl: hasTrailingControl)
        guard !isSignedIn, resolved.scope != .everywhere else { return resolved }
        return CommandBarField(scope: .everywhere, prompt: .everywhere, keyword: resolved.keyword)
    }

    private func rawField(top: Route?, place: Place, hasTrailingControl: Bool) -> CommandBarField {
        switch top {
        case .typedSearch(let keyword), .search(let keyword):
            return CommandBarField(scope: .everywhere, prompt: .everywhere, keyword: keyword)
        case .listSearch(let scope, let keyword):
            return CommandBarField(scope: scope, prompt: CommandBarPrompt(scope), keyword: keyword)
        case .galleryList(.watched):
            return CommandBarField(scope: .watched, prompt: .watched)
        case .galleryList(.favorites), .favoritesFolder:
            return CommandBarField(scope: .favorites, prompt: .favorites)
        case .galleryList, .detail, .detailChild, .settings:
            return CommandBarField(scope: .everywhere, prompt: .everywhere)
        case nil:
            switch place {
            case .list(.watched): return CommandBarField(scope: .watched, prompt: .watched)
            case .list(.favorites): return CommandBarField(scope: .favorites, prompt: .favorites)
            case .start where start == .ledger && !hasLeadingColumn && !hasTrailingControl:
                return CommandBarField(scope: .everywhere, prompt: .link)
            case .start, .list: return CommandBarField(scope: .everywhere, prompt: .everywhere)
            }
        }
    }

    @MainActor
    func title(of place: Place) -> String {
        switch place {
        case .list(let kind): kind.title
        case .start:
            switch start {
            case .shelf: L10n.Localizable.Shell.Place.home
            case .wall: GalleryListKind.frontpage.title
            case .ledger: L10n.Localizable.Shell.Place.index
            }
        }
    }

    @MainActor
    func systemImage(of place: Place) -> String {
        switch place {
        case .list(let kind): kind.systemImage
        case .start: start == .ledger ? "list.bullet" : "house"
        }
    }
}

nonisolated struct CommandBarField: Equatable, Sendable {
    var scope: SearchScope
    var prompt: CommandBarPrompt
    var keyword: String?
}

nonisolated enum CommandBarPrompt: Equatable, Sendable {
    case everywhere, favorites, watched, link

    init(_ scope: SearchScope) {
        switch scope {
        case .everywhere: self = .everywhere
        case .favorites: self = .favorites
        case .watched: self = .watched
        }
    }

    @MainActor
    var text: String {
        switch self {
        case .everywhere: L10n.Localizable.Shell.Search.prompt
        case .favorites: L10n.Localizable.Shell.Search.Prompt.favorites
        case .watched: L10n.Localizable.Shell.Search.Prompt.watched
        case .link: L10n.Localizable.Shell.Search.Prompt.link
        }
    }

    @MainActor
    var shortText: String? {
        self == .everywhere ? nil : L10n.Localizable.Shell.Search.prompt
    }
}

nonisolated enum CommandBarSwipe {
    static let minimumDistance: CGFloat = 14
    static let stepDistance: CGFloat = 60

    static func pull(_ translation: CGSize) -> CGFloat {
        abs(translation.width) > abs(translation.height) ? translation.width : 0
    }

    static func step(predictedEnd: CGSize, isRightToLeft: Bool) -> Int? {
        let travel = pull(predictedEnd)
        guard abs(travel) > stepDistance else { return nil }
        return (travel < 0) != isRightToLeft ? 1 : -1
    }

    static func heading(pull: CGFloat, isRightToLeft: Bool) -> Int {
        pull == 0 ? 0 : ((pull < 0) != isRightToLeft ? 1 : -1)
    }

    static func labelOffset(pull: CGFloat, hasNeighbour: Bool) -> CGFloat {
        let limit: CGFloat = hasNeighbour ? 28 : 6
        let follow = pull * (hasNeighbour ? 0.4 : 0.1)
        return min(max(follow, -limit), limit)
    }
}
