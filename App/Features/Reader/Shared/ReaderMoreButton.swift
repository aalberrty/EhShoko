import EhCore
import EhFeatures
import SwiftUI
import UIKit

/// A reader design's More button.
///
/// A UIKit button whose menu is made each time it opens, as the engine makes a page's
/// long-press menu. What a page offers depends on whether its image has arrived, which the
/// model keeps out of observation; SwiftUI's `Menu` keeps the content of its first opening
/// until something it observes changes, so it would go on offering Reload alone for a page
/// that has since loaded.
struct ReaderMoreButton: UIViewRepresentable {
    let size: CGFloat
    let weight: UIImage.SymbolWeight
    /// The button keeps its size, so the symbol stops growing where the text beside it does.
    let maximumTextSize: UIContentSizeCategory
    var order: UIContextMenuConfiguration.ElementOrder = .automatic
    let makeMenu: () -> [UIMenuElement]

    @Environment(\.look) private var look

    final class Coordinator {
        var makeMenu: () -> [UIMenuElement] = { [] }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> UIButton {
        var configuration = UIButton.Configuration.plain()
        configuration.image = UIImage(systemName: "ellipsis")
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .body)
            .applying(UIImage.SymbolConfiguration(weight: weight))
        let button = UIButton(configuration: configuration)
        button.maximumContentSizeCategory = maximumTextSize
        button.showsMenuAsPrimaryAction = true
        button.preferredMenuElementOrder = order
        let coordinator = context.coordinator
        button.menu = UIMenu(children: [
            UIDeferredMenuElement.uncached { completion in
                MainActor.assumeIsolated { completion(coordinator.makeMenu()) }
            }
        ])
        button.accessibilityLabel = L10n.Localizable.List.Action.more
        return button
    }

    func updateUIView(_ button: UIButton, context: Context) {
        context.coordinator.makeMenu = makeMenu
        button.tintColor = look.uiLabel
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIButton, context: Context) -> CGSize? {
        CGSize(width: size, height: size)
    }
}

/// The groups More's menus are put together from, made from the state of the moment.
struct ReaderMenuGroups {
    let model: ReaderModel
    let settings: SettingsStore
    /// In landscape, in a paged direction.
    let offersDualPage: Bool

    private typealias Strings = L10n.Localizable.ReadingView.ToolbarItem

    /// The actions of the page on screen; on the closing page, the last page's.
    func page(without excluded: ReaderImageAction? = nil) -> UIMenu {
        let page = model.currentPage
        let actions = model.imageActions(for: page).filter { $0 != excluded }
        return UIMenu(
            title: L10n.Localizable.Reader.Page.label(page), options: .displayInline,
            children: model.menuElements(for: actions, page: page)
        )
    }

    /// Live Text and, where two pages can show, the two-page settings.
    func options() -> UIMenu {
        var children = [
            action(
                L10n.Localizable.Reader.liveText, symbol: "text.viewfinder",
                // The system analyzer is missing on some devices and in the simulator.
                isEnabled: ReaderLiveText.isSupported, isOn: model.isLiveTextEnabled
            ) { model, _ in model.isLiveTextEnabled.toggle() }
        ]
        if offersDualPage {
            children.append(action(
                Strings.Title.dualPageMode, symbol: "rectangle.split.2x1", isOn: settings.enablesDualPageMode
            ) { _, settings in settings.enablesDualPageMode.toggle() })
            children.append(action(
                Strings.Title.exceptTheCover, symbol: "book.closed",
                isEnabled: settings.enablesDualPageMode, isOn: settings.exceptCover
            ) { _, settings in settings.exceptCover.toggle() })
        }
        return group(children)
    }

    var retryFailed: UIAction {
        action(Strings.Button.retryAllFailedImages, symbol: "exclamationmark.arrow.triangle.2.circlepath") { model, _ in
            model.retryAllFailedImages()
        }
    }

    var reloadAll: UIAction {
        action(Strings.Button.reloadAllImages, symbol: "arrow.counterclockwise") { model, _ in model.reloadAllImages() }
    }

    func group(_ children: [UIMenuElement]) -> UIMenu {
        UIMenu(options: .displayInline, children: children)
    }

    func action(
        _ title: String, symbol: String? = nil, isEnabled: Bool = true, isOn: Bool = false,
        perform: @escaping (ReaderModel, SettingsStore) -> Void
    ) -> UIAction {
        UIAction(
            title: title, image: symbol.flatMap { UIImage(systemName: $0) },
            attributes: isEnabled ? [] : .disabled, state: isOn ? .on : .off
        ) { [weak model, settings] _ in
            if let model { perform(model, settings) }
        }
    }
}

extension ReaderModel {
    /// `actions` on `page`, as a menu shows them.
    func menuElements(for actions: [ReaderImageAction], page: Int) -> [UIMenuElement] {
        actions.map { action in
            UIAction(title: action.localizedName, image: UIImage(systemName: action.symbolName)) { [weak self] _ in
                self?.perform(action, page: page)
            }
        }
    }
}
