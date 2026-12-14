import EhFeatures
import EhModels
import SwiftUI

/// What Wall's list puts around its covers (`wall.md` section 3, `Design/designs/README.md`
/// section 5.3): the place's name as a small title in the top bar, unless a first screen draws
/// it; the More menu with every list control and the three densities, always, as the top bar's
/// trailing item; and the find field when "Find in this list" is on.
///
/// The bar and its items are the system's (`README.md` section 13). Toplists' period and page
/// menus and the filter pill are not here: they scroll with the covers (`WallListTop`). The
/// list draws no bottom bar.
struct WallListChrome: ViewModifier {
    let input: ListDesignInput
    let density: WallDensity
    /// A favourites folder on a screen of its own: its title is a menu of the folders.
    let ownFolder: Int?
    let setDensity: (WallDensity) -> Void

    func body(content: Content) -> some View {
        content
            .listFindBar(isPresented: isFinding, text: findText)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    ListMoreMenu(controls: input.controls.menu, perform: input.perform) {
                        WallDensityMenu(density: density, choose: setDensity)
                    }
                }
            }
            .modifier(WallListTitle(context: input.context, ownFolder: ownFolder))
    }

    private var isFinding: Binding<Bool> {
        Binding(
            get: { input.controls.isFinding },
            set: { isFinding in
                // The list toggles it, and clears the text when it closes.
                if isFinding != input.controls.isFinding { input.perform(.find) }
            }
        )
    }

    private var findText: Binding<String> {
        Binding(get: { input.feed.findText }, set: { input.feed.findText = $0 })
    }
}

/// The list's own title, unless the screen around it draws one (a first screen, the Library
/// tab). Small, in the bar's own row, so the covers start right under the bar. A large title
/// was tried: when the command bar's place menu swaps the list in place, the bar shows it
/// collapsed until the list is scrolled, so the same list had two looks.
///
/// Where an iPad's tab bar floats in the bar's row (`titleSharesRowWithTabBar`), the bar draws
/// no inline title, but it moves a principal item to a row of its own under the tab bar,
/// centred, on iOS 26 and 18 alike (as Ledger's title). There the same small title is that
/// item; a folder's menu stays the system's title menu, whose button the bar draws beside it.
/// Only the bar's item follows the tab bar's row, which changes with the size classes (an iPad
/// window resized in Split View or Stage Manager): the list around it keeps its identity, its
/// place and its state.
private struct WallListTitle: ViewModifier {
    let context: ListContext
    let ownFolder: Int?

    @Environment(\.titleSharesRowWithTabBar) private var sharesRow

    func body(content: Content) -> some View {
        if !context.showsTitle {
            content
        } else {
            content
                // Under the tab bar the item draws it; the title stays for Back, the app
                // switcher and the bar's identifier.
                .navigationTitle(context.title)
                .toolbarTitleDisplayMode(.inline)
                .listFolderTitleMenu(ownFolder)
                .toolbar {
                    if sharesRow {
                        ToolbarItem(placement: .principal) {
                            WallBarTitle(title: context.title)
                        }
                    }
                }
        }
    }
}

/// The small title as an item of the bar, as the bar's inline title.
private struct WallBarTitle: View {
    let title: String

    @Environment(\.look) private var look

    var body: some View {
        Text(title)
            .font(.headline)
            .foregroundStyle(look.label)
            .lineLimit(1)
            .accessibilityAddTraits(.isHeader)
    }
}
