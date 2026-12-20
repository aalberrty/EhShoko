import EhCore
import EhModels
import SwiftUI

/// What is at the root before, or above, the first list. The first screen part's switch point:
/// it takes no parameters and reads `designStart`.
///
/// A first screen relies on its surroundings only in these ways: under `tabs` it is
/// the Home tab's root and `chrome.continueIsInChrome` tells it not to draw Continue; under
/// `command` the bar sits below it and the place menu moves between places with
/// `AppRouter.go(to:start:)`.
struct StartScreen: View {
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        switch settings.designStart {
        case .shelf: ShelfHomeView()
        case .wall: WallStartView()
        case .ledger: LedgerIndexView()
        }
    }
}

/// What the shell's structure needs to know of the first screen. The bars and the stack's
/// host ask here, so `designStart` is read in this file and nowhere else.
enum StartStructure {
    /// The first screen's design, for `AppRouter.go(to:start:)` and the place menu's entries.
    static func style(_ settings: SettingsStore) -> DesignStyle {
        settings.designStart
    }

    /// The lists the first screen loads as it appears: the launch asks for them ahead.
    static func firstLists(_ settings: SettingsStore) -> [GalleryListKind] {
        switch settings.designStart {
        case .shelf: [.frontpage, .popular]
        case .wall: [.frontpage]
        case .ledger: settings.lastPlace.map { [$0] } ?? []
        }
    }

    /// Whether the first screen stands beside the stack as a leading column on regular width:
    /// Ledger's Index. It decides the tab view's style too,
    /// from the setting alone and never from the width.
    static func hasLeadingColumn(_ settings: SettingsStore) -> Bool {
        settings.designStart == .ledger
    }

    /// Whether a container has the room for the leading column beside the list: regular width
    /// and regular height. A large phone on its side has the width class without the height;
    /// its screen turns only under the reader, so the columns would never be seen there, and
    /// laying them out would be work for nothing at every turn.
    static func leadingColumnFits(width: UserInterfaceSizeClass?, height: UserInterfaceSizeClass?) -> Bool {
        width == .regular && height == .regular
    }

    /// The Index column's width.
    static let leadingColumnWidth: CGFloat = 280
}
