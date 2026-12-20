import EhFeatures
import EhModels
import SwiftUI
import UIKit

// MARK: - Coordinator

@MainActor
final class TagSearchFieldCoordinator: NSObject, UISearchTextFieldDelegate {
    weak var field: TagSearchTextField?
    weak var model: SearchSurfaceModel?
    weak var controller: TagSearchFieldController?
    private var lastReported: TagSearchFieldEdit?
    private(set) var appliedRevision: Int?
    private let warningFeedback = UINotificationFeedbackGenerator()

    /// Cached value inputs so `updateUIView` never compares freshly constructed dynamic `UIColor`
    /// instances (whose `!=` is always true and would trigger UIKit token relayout on every update).
    private var lastTokenStyle: SearchTokenStyle?
    private var lastTokenTint: Color?
    private var lastTextLook: Look?
    private var lastAccessory: (look: Look, tint: Color, controller: ObjectIdentifier)?

    init(model: SearchSurfaceModel) {
        self.model = model
    }

    func updateTokenAppearance(style: SearchTokenStyle, tint: Color) -> Bool {
        guard lastTokenStyle != style || lastTokenTint != tint else { return false }
        lastTokenStyle = style
        lastTokenTint = tint
        return true
    }

    func updateTextLook(_ look: Look) -> Bool {
        guard lastTextLook != look else { return false }
        lastTextLook = look
        return true
    }

    func recordAccessory(look: Look, tint: Color, controller: TagSearchFieldController) {
        lastAccessory = (look, tint, ObjectIdentifier(controller))
    }

    func updateAccessory(look: Look, tint: Color, controller: TagSearchFieldController) -> Bool {
        let next = (look, tint, ObjectIdentifier(controller))
        guard lastAccessory?.look != next.0
            || lastAccessory?.tint != next.1
            || lastAccessory?.controller != next.2
        else { return false }
        lastAccessory = next
        return true
    }

    func focus() {
        field?.wantsFocus = true
        field?.takeFocusIfWanted()
    }

    func blur() {
        field?.wantsFocus = false
        field?.resignFirstResponder()
    }

    func fieldWillGo() {
        // Only cancel suggestion lookups if this dismantling field is still active; a newly
        // mounted field registers before the old one dismantles.
        if controller?.unregister(self) ?? true {
            model?.cancel()
        }
        field = nil
    }

    func textField(
        _ textField: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String
    ) -> Bool {
        if string.contains("：") {
            textField.insertText(string.replacingOccurrences(of: "：", with: ":"))
            return false
        }
        if string == " ", range.location > 0, let text = textField.text as NSString?,
           range.location <= text.length,
           text.substring(with: NSRange(location: range.location - 1, length: 1)) == " " {
            return false
        }
        return true
    }

    @objc func editingChanged() {
        tokenizeCompletedTerm()
        reportIfChanged()
    }

    func textFieldShouldClear(_ textField: UITextField) -> Bool {
        Task { @MainActor [weak self] in self?.reportIfChanged() }
        return true
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        controller?.submit()
        return false
    }

    func searchTextField(
        _ searchTextField: UISearchTextField, itemProviderForCopying token: UISearchToken
    ) -> NSItemProvider {
        NSItemProvider(object: (token.searchToken?.term ?? "") as NSString)
    }

    func insertAtCaret(_ key: String) {
        guard let field else { return }
        if !field.isFirstResponder { focus() }
        let space = SearchTokens.needsSpace(beforeKey: key, after: characterBeforeCaret(in: field))
        field.insertText(space ? " " + key : key)
        reportIfChanged()
    }

    func accept(_ suggestion: TagSuggestion) {
        guard let field else { return }
        let caret = field.selectedTextRange?.start ?? field.textualRange.end
        let before = text(from: field.textualRange.start, to: caret, in: field)
        let keyword = suggestion.tag.searchKeyword
        let replacement = SearchTokens.replacement(
            for: suggestion.originalKeyword, keyword: keyword, beforeCaret: before
        )
        let start = replacement.flatMap { field.position(from: caret, offset: -$0.length) } ?? caret
        guard let token = SearchToken(term: replacement?.term ?? keyword),
              let range = field.textRange(from: start, to: caret) else { return }
        replace(range, with: token, in: field)
        reportIfChanged()
    }

    func apply(_ model: SearchSurfaceModel) {
        guard let field else { return }
        appliedRevision = model.revision
        field.tokens = model.tokens.map { $0.makeFieldToken() }
        field.text = model.text
        lastReported = currentEdit()
    }

    func reportIfChanged() {
        let edit = currentEdit()
        guard edit != lastReported else { return }
        lastReported = edit
        model?.fieldDidEdit(edit)
    }

    private func currentEdit() -> TagSearchFieldEdit {
        guard let field else { return .empty }
        let caret = field.selectedTextRange?.start ?? field.textualRange.end
        return TagSearchFieldEdit(
            tokens: field.tokens.compactMap(\.searchToken),
            text: field.text ?? "",
            beforeCaret: text(from: field.textualRange.start, to: caret, in: field)
        )
    }

    private func tokenizeCompletedTerm() {
        guard let field, let caret = field.selectedTextRange?.start,
              field.compare(caret, to: field.textualRange.start) == .orderedDescending
        else { return }
        let before = text(from: field.textualRange.start, to: caret, in: field)
        guard let term = SearchTokens.completedTerm(beforeCaret: before), let token = SearchToken(term: term),
              let start = field.position(from: caret, offset: -((term as NSString).length + 1)),
              let range = field.textRange(from: start, to: caret) else { return }
        replace(range, with: token, in: field)
    }

    private func replace(_ range: UITextRange, with token: SearchToken, in field: UISearchTextField) {
        let offset = field.offset(from: field.textualRange.start, to: range.start)
        if field.tokens.contains(where: { $0.searchToken == token }) {
            field.replace(range, withText: "")
            warningFeedback.notificationOccurred(.warning)
        } else {
            field.replaceTextualPortion(of: range, with: token.makeFieldToken(), at: field.tokens.count)
        }
        if let caret = field.position(from: field.textualRange.start, offset: max(0, offset)) {
            field.selectedTextRange = field.textRange(from: caret, to: caret)
        }
    }

    private func text(from start: UITextPosition, to end: UITextPosition, in field: UITextField) -> String {
        guard field.compare(start, to: end) != .orderedDescending, let range = field.textRange(from: start, to: end)
        else { return "" }
        return field.text(in: range) ?? ""
    }

    private func characterBeforeCaret(in field: UISearchTextField) -> Character? {
        guard let caret = field.selectedTextRange?.start,
              field.compare(caret, to: field.textualRange.start) == .orderedDescending,
              let start = field.position(from: caret, offset: -1)
        else { return nil }
        return text(from: start, to: caret, in: field).last
    }
}

// MARK: - UIKit Views & Token Presentation

final class TagSearchTextField: UISearchTextField {
    var wantsFocus = false {
        didSet {
            if !wantsFocus { hasRetriedFocus = false }
        }
    }
    private var hasRetriedFocus = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        autocorrectionType = .no
        autocapitalizationType = .none
        spellCheckingType = .no
        smartQuotesType = .no
        smartDashesType = .no
        smartInsertDeleteType = .no
        returnKeyType = .search
        enablesReturnKeyAutomatically = false
        font = .preferredFont(forTextStyle: .body)
        adjustsFontForContentSizeCategory = true
        maximumContentSizeCategory = .accessibilityMedium
        borderStyle = .none
        backgroundColor = .clear
        leftView = nil
        leftViewMode = .never
        clearButtonMode = .whileEditing
        allowsDeletingTokens = true
        allowsCopyingTokens = true
        setContentHuggingPriority(.required, for: .vertical)
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        hasRetriedFocus = false
        takeFocusIfWanted(allowRetry: true)
    }

    func takeFocusIfWanted(allowRetry: Bool = false) {
        guard wantsFocus, window != nil else { return }
        if isFirstResponder || becomeFirstResponder() {
            wantsFocus = false
            return
        }
        guard allowRetry, !hasRetriedFocus else { return }
        hasRetriedFocus = true
        // During sheet/overlay transitions UIKit can refuse first responder on the first turn.
        DispatchQueue.main.async { [weak self] in
            self?.takeFocusIfWanted(allowRetry: false)
        }
    }

    override var accessibilityValue: String? {
        get {
            let spoken = tokens.compactMap { $0.searchToken?.spokenText }
            let text = (super.accessibilityValue ?? "")
                .replacingOccurrences(of: "\u{FFFC}", with: "")
                .trimmingCharacters(in: .whitespaces)
            return (spoken + (text.isEmpty ? [] : [text])).joined(separator: ", ")
        }
        set { super.accessibilityValue = newValue }
    }
}

/// Plain `UIView` rather than `UIInputView`, which UIKit caches and leaks across text fields;
/// releases its `UIHostingController` explicitly in `dismantleUIView`.
final class TagSearchAccessoryView: UIView {
    private(set) var host: UIViewController?
    private var heightConstraint: NSLayoutConstraint?

    static func height(compatibleWith traits: UITraitCollection? = nil) -> CGFloat {
        min(UIFontMetrics(forTextStyle: .body).scaledValue(for: 48, compatibleWith: traits), 60)
    }

    init(host: UIViewController) {
        self.host = host
        let height = Self.height()
        super.init(frame: CGRect(x: 0, y: 0, width: 320, height: height))
        backgroundColor = KeyboardBand.color
        host.view.backgroundColor = .clear
        host.view.maximumContentSizeCategory = .accessibilityMedium
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(host.view)
        let constraint = heightAnchor.constraint(equalToConstant: height)
        heightConstraint = constraint
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: trailingAnchor),
            host.view.topAnchor.constraint(equalTo: topAnchor),
            host.view.bottomAnchor.constraint(equalTo: bottomAnchor),
            constraint,
        ])
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (self: Self, _) in
            self.updateHeight()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    func releaseHost() {
        host?.view.removeFromSuperview()
        host = nil
    }

    private func updateHeight() {
        let next = Self.height(compatibleWith: traitCollection)
        guard heightConstraint?.constant != next else { return }
        heightConstraint?.constant = next
        frame.size.height = next
        invalidateIntrinsicContentSize()
    }
}

extension SearchToken {
    var tagNamespace: TagNamespace? {
        guard let written = namespace.map(Self.withoutAlternativeMark) else { return nil }
        return TagNamespace.allCases.first { namespace in
            namespace.rawValue.caseInsensitiveCompare(written) == .orderedSame
                || namespace.abbreviation?.caseInsensitiveCompare(written) == .orderedSame
        }
    }

    var isAlternative: Bool { term.hasPrefix("~") }

    var displayText: String {
        let tag = namespace == nil ? Self.withoutAlternativeMark(tag) : tag
        let prefix = isAlternative ? "~" : ""
        guard let namespace else { return prefix + tag }
        let name = tagNamespace?.rawValue ?? Self.withoutAlternativeMark(namespace)
        return prefix + name + ":" + tag
    }

    var spokenText: String {
        let tag = namespace == nil ? Self.withoutAlternativeMark(tag) : tag
        let name = tagNamespace?.localizedName ?? namespace.map(Self.withoutAlternativeMark)
        let words = [name, tag].compactMap(\.self).joined(separator: " ")
        return isExcluded ? L10n.Localizable.Search.Token.excluded(words) : words
    }

    func makeFieldToken() -> UISearchToken {
        let token = UISearchToken(icon: isExcluded ? UIImage(systemName: "minus.circle") : nil, text: displayText)
        token.representedObject = self
        return token
    }

    private static func withoutAlternativeMark(_ text: String) -> String {
        text.hasPrefix("~") ? String(text.dropFirst()) : text
    }
}

extension UISearchToken {
    var searchToken: SearchToken? { representedObject as? SearchToken }
}
