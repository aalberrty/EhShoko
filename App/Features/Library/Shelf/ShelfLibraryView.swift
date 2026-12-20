import EhCore
import EhFeatures
import EhModels
import SwiftUI

/// Shelf's library: the chosen folder's galleries drawn in place under scrolling folder chips.
struct ShelfLibraryView: View {
    let model: FavoritesModel
    @Environment(AccountSession.self) private var accountSession
    @Environment(\.chrome) private var chrome
    @Environment(\.look) private var look

    var body: some View {
        let title = chrome.bar == .tabs
            ? L10n.Localizable.Shell.Tab.library : L10n.Localizable.Shell.Place.favorites
        if accountSession.isLoggedIn {
            let context = ListContext(
                kind: .folder(model.category), title: title, heading: chrome.bar == .tabs ? .screen : .list
            )
            GalleryListScreen(context: context, favorites: model) {
                ShelfLibraryHeader(model: model)
            }
        } else {
            ListSignInState(kind: .favorites)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { look.background.ignoresSafeArea() }
                .modifier(ShelfSignedOutTitle(title: title, isShown: chrome.bar != .tabs))
        }
    }
}

private struct ShelfSignedOutTitle: ViewModifier {
    let title: String
    let isShown: Bool

    func body(content: Content) -> some View {
        if isShown {
            content.leadingLargeTitle(title)
        } else {
            content
        }
    }
}

private struct ShelfLibraryHeader: View {
    let model: FavoritesModel
    @Environment(UserStore.self) private var userStore

    var body: some View {
        ShelfLibraryFolderChips(folders: userStore.shortLibraryFolders, selection: model.category) {
            model.select(category: $0)
        }
    }
}

private struct ShelfLibraryFolderChips: View {
    let folders: [LibraryFolder]
    let selection: Int
    let select: (Int) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(folders) { folder in
                        ShelfLibraryChipButton(folder: folder, isSelected: folder.index == selection) {
                            select(folder.index)
                        }
                        .equatable()
                    }
                }
                .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden)
            .onAppear {
                if selection != folders.first?.index { proxy.scrollTo(selection, anchor: .center) }
            }
            .onChange(of: selection) { _, selection in
                withAnimation { proxy.scrollTo(selection, anchor: .center) }
            }
        }
        .padding(.top, 1)
        .animation(.snappy(duration: 0.2), value: selection)
        .sensoryFeedback(.selection, trigger: selection)
    }
}

private struct ShelfLibraryChipButton: View, Equatable {
    let folder: LibraryFolder
    let isSelected: Bool
    let action: () -> Void

    @Environment(\.look) private var look
    @Environment(\.onTint) private var onTint

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.folder == rhs.folder && lhs.isSelected == rhs.isSelected
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if folder.index >= 0 {
                    Circle()
                        .fill(FolderColor.color(forFolder: folder.index))
                        .frame(width: 9, height: 9)
                }
                Text(folder.name)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(isSelected ? onTint : look.label)
                if let count = folder.count {
                    Text(count.formatted())
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(isSelected ? onTint.opacity(0.8) : look.secondaryLabel)
                }
            }
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(minHeight: 34)
            .background(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(look.surface), in: .capsule)
            .animation(.snappy(duration: 0.2), value: isSelected)
            .padding(.vertical, 5)
            .contentShape(.rect)
        }
        .buttonStyle(.cardPress)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
