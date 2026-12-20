import EhFeatures
import EhModels
import SwiftUI
import UIKit

/// Search field backed by `UISearchTextField` so accepted tags render as tokens before text.
struct TagSearchField<Accessory: View>: UIViewRepresentable {
    let model: SearchSurfaceModel
    let prompt: String
    let tokenStyle: SearchTokenStyle
    var showsClearButton = true
    let accessory: Accessory?

    @Environment(\.searchFieldController) private var controller
    @Environment(\.lookTint) private var tint
    @Environment(\.look) private var look

    init(
        model: SearchSurfaceModel, prompt: String, tokenStyle: SearchTokenStyle, showsClearButton: Bool = true,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.model = model
        self.prompt = prompt
        self.tokenStyle = tokenStyle
        self.showsClearButton = showsClearButton
        self.accessory = accessory()
    }

    func makeCoordinator() -> TagSearchFieldCoordinator { TagSearchFieldCoordinator(model: model) }

    func makeUIView(context: Context) -> TagSearchTextField {
        let field = TagSearchTextField()
        let coordinator = context.coordinator
        field.delegate = coordinator
        field.addTarget(coordinator, action: #selector(TagSearchFieldCoordinator.editingChanged), for: .editingChanged)
        coordinator.field = field
        coordinator.controller = controller
        coordinator.apply(model)
        if let accessory {
            field.inputAccessoryView = TagSearchAccessoryView(
                host: UIHostingController(rootView: accessoryContent(accessory))
            )
            coordinator.recordAccessory(look: look, tint: tint, controller: controller)
        }
        controller.register(coordinator)
        return field
    }

    func updateUIView(_ field: TagSearchTextField, context: Context) {
        let coordinator = context.coordinator
        coordinator.model = model
        coordinator.controller = controller
        controller.register(coordinator)
        if coordinator.appliedRevision != model.revision { coordinator.apply(model) }
        if field.placeholder != prompt {
            field.placeholder = prompt
            field.accessibilityLabel = prompt
        }
        let clearButtonMode: UITextField.ViewMode = showsClearButton ? .whileEditing : .never
        if field.clearButtonMode != clearButtonMode { field.clearButtonMode = clearButtonMode }
        if coordinator.updateTokenAppearance(style: tokenStyle, tint: tint) {
            field.tokenBackgroundColor = tokenStyle.background(tint: UIColor(tint))
        }
        if coordinator.updateTextLook(look) { field.textColor = look.uiLabel }
        if let accessory, coordinator.updateAccessory(look: look, tint: tint, controller: controller),
           let view = field.inputAccessoryView as? TagSearchAccessoryView,
           let host = view.host as? UIHostingController<AccessoryContent> {
            host.rootView = accessoryContent(accessory)
        }
    }

    static func dismantleUIView(_ field: TagSearchTextField, coordinator: TagSearchFieldCoordinator) {
        coordinator.fieldWillGo()
        (field.inputAccessoryView as? TagSearchAccessoryView)?.releaseHost()
        field.inputAccessoryView = nil
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView field: TagSearchTextField, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 200, height: max(field.intrinsicContentSize.height, 36))
    }

    typealias AccessoryContent = TagSearchAccessoryRoot<Accessory>

    private func accessoryContent(_ accessory: Accessory) -> AccessoryContent {
        TagSearchAccessoryRoot(content: accessory, look: look, tint: tint, controller: controller)
    }
}

extension TagSearchField where Accessory == EmptyView {
    init(model: SearchSurfaceModel, prompt: String, tokenStyle: SearchTokenStyle, showsClearButton: Bool = true) {
        self.model = model
        self.prompt = prompt
        self.tokenStyle = tokenStyle
        self.showsClearButton = showsClearButton
        accessory = nil
    }
}

struct TagSearchAccessoryRoot<Content: View>: View {
    let content: Content
    let look: Look
    let tint: Color
    let controller: TagSearchFieldController

    var body: some View {
        content
            .environment(\.look, look)
            .environment(\.lookTint, tint)
            .environment(\.searchFieldController, controller)
            .tint(tint)
    }
}

nonisolated enum SearchTokenStyle: Equatable, Sendable {
    case tint
    case grey

    @MainActor
    func background(tint: UIColor) -> UIColor {
        switch self {
        case .grey:
            return .systemGray
        case .tint:
            return UIColor { traits in
                let resolved = tint.resolvedColor(with: traits)
                return resolved.contrastWithWhite >= 2 ? resolved : UIColor.systemGray.resolvedColor(with: traits)
            }
        }
    }
}

private extension UIColor {
    nonisolated var contrastWithWhite: CGFloat {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        guard getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return 21 }
        func linear(_ value: CGFloat) -> CGFloat {
            value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
        return 1.05 / (luminance + 0.05)
    }
}

// MARK: - Controller

@MainActor
final class TagSearchFieldController {
    private weak var coordinator: TagSearchFieldCoordinator?
    private weak var model: SearchSurfaceModel?
    private weak var stack: StackRouter?
    private var presentation = SearchSurfacePresentation.tab
    private var openURL: OpenURLAction?
    private var wantsFocus = false

    nonisolated init() {}

    func attach(
        model: SearchSurfaceModel, stack: StackRouter, presentation: SearchSurfacePresentation, openURL: OpenURLAction
    ) {
        self.model = model
        self.stack = stack
        self.presentation = presentation
        self.openURL = openURL
    }

    func register(_ coordinator: TagSearchFieldCoordinator) {
        guard self.coordinator !== coordinator else { return }
        self.coordinator = coordinator
        if wantsFocus {
            wantsFocus = false
            coordinator.focus()
        }
    }

    /// Clears `coordinator` and returns `true` only if `coordinator` is still the active field.
    func unregister(_ coordinator: TagSearchFieldCoordinator) -> Bool {
        guard self.coordinator === coordinator else { return false }
        self.coordinator = nil
        return true
    }

    func focus() {
        if let coordinator {
            coordinator.focus()
        } else {
            wantsFocus = true
        }
    }

    func blur() {
        wantsFocus = false
        coordinator?.blur()
    }

    func insert(_ text: String) { coordinator?.insertAtCaret(text) }
    func accept(_ suggestion: SearchTagSuggestion) { coordinator?.accept(suggestion.suggestion) }
    func clear() { use("") }

    func use(_ keyword: String) {
        guard let model else { return }
        model.replaceKeyword(keyword)
        coordinator?.apply(model)
    }

    func submit() {
        coordinator?.reportIfChanged()
        blur()
        guard let model, let stack else { return }
        model.submit(on: stack)
    }

    func search(_ keyword: String) {
        use(keyword)
        submit()
    }

    func close() {
        blur()
        presentation.close()
    }

    @discardableResult
    func openCopiedLink(onFailure: (() -> Void)? = nil) -> Bool {
        guard let link = model?.openLink(), let openURL else {
            if let onFailure {
                onFailure()
            } else {
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
            }
            return false
        }
        blur()
        openURL(link)
        return true
    }
}

extension EnvironmentValues {
    @Entry var searchFieldController = TagSearchFieldController()
}
