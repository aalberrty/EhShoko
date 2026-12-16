import UIKit

/// The card of a page that failed: "PAGE 23", a warning, "This page didn't load", the reason,
/// a Retry pill and "Reload all 2 failed pages". Like the rest of `ReaderPageStatusView` it is
/// content in the look's colours and title face.
final class ReaderPageFailureCard: UIView {
    private let kickerLabel = ReaderPageKickerLabel()
    private let symbolView = UIImageView()
    private let messageLabel = UILabel()
    private let reasonLabel = UILabel()
    private let retryButton = UIButton(configuration: .tinted())
    private let retryAllButton = UIButton(configuration: .plain())

    private static let maximumWidth: CGFloat = 300
    private static let padding: CGFloat = 20

    init(onRetry: @escaping () -> Void, onRetryAllFailed: @escaping () -> Void) {
        super.init(frame: .zero)
        layer.cornerRadius = 16
        layer.cornerCurve = .continuous

        symbolView.image = UIImage(systemName: "exclamationmark.triangle")
        symbolView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .title2)
        symbolView.contentMode = .center
        // The title says the page failed; VoiceOver need not read "Warning" first.
        symbolView.isAccessibilityElement = false
        symbolView.accessibilityElementsHidden = true

        messageLabel.text = L10n.Localizable.Reader.Page.failed
        for label in [messageLabel, reasonLabel] {
            label.textAlignment = .center
            label.numberOfLines = 0
        }

        var retry = UIButton.Configuration.tinted()
        retry.title = L10n.Localizable.ErrorView.Button.retry
        retry.image = UIImage(systemName: "arrow.clockwise")
        retry.imagePadding = 6
        retry.cornerStyle = .capsule
        retryButton.configuration = retry
        retryButton.addAction(UIAction { _ in onRetry() }, for: .primaryActionTriggered)

        var retryAll = UIButton.Configuration.plain()
        retryAll.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8)
        retryAll.titleLineBreakMode = .byWordWrapping
        retryAllButton.configuration = retryAll
        retryAllButton.addAction(UIAction { _ in onRetryAllFailed() }, for: .primaryActionTriggered)

        [kickerLabel, symbolView, messageLabel, reasonLabel, retryButton, retryAllButton].forEach(addSubview)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// `reason` is the line under "This page didn't load", `nil` when it is not known. From two
    /// failed pages on the card offers to reload them all; for one, its own Retry does that.
    func show(page: Int, reason: String?, failedPageCount: Int, traits: UITraitCollection) {
        kickerLabel.show(page: page, traits: traits)
        reasonLabel.text = reason
        reasonLabel.isHidden = reason == nil
        retryAllButton.isHidden = failedPageCount < 2
        let title = L10n.Localizable.Reader.Page.reloadFailed(failedPageCount)
        if !retryAllButton.isHidden, retryAllButton.configuration?.title != title {
            retryAllButton.configuration?.title = title
        }
    }

    func applyStyle(traits: UITraitCollection) {
        let style = traits.readerPageStyle
        let look = style.look
        let tint = look.pageTint(for: style.accent).uiTint
        let secondary = look.uiSecondaryLabel.resolvedColor(with: traits)

        backgroundColor = UIColor(look.raised).resolvedColor(with: traits)
        symbolView.tintColor = secondary
        let headline = UIFontDescriptor.preferredFontDescriptor(withTextStyle: .headline, compatibleWith: traits)
        let design: UIFontDescriptor.SystemDesign = look.titleDesign == .serif ? .serif : .default
        messageLabel.font = UIFont(descriptor: headline.withDesign(design) ?? headline, size: 0)
        messageLabel.textColor = look.uiLabel.resolvedColor(with: traits)
        reasonLabel.font = .preferredFont(forTextStyle: .footnote, compatibleWith: traits)
        reasonLabel.textColor = secondary

        retryButton.configuration?.baseForegroundColor = tint
        retryButton.configuration?.baseBackgroundColor = tint
        retryAllButton.configuration?.baseForegroundColor = tint
        // From the page's traits, so it keeps to the card's largest text size.
        let retryAllFont = UIFont.preferredFont(forTextStyle: .subheadline, compatibleWith: traits)
        retryAllButton.configuration?.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = retryAllFont
            return outgoing
        }
    }

    /// Lays the card out as wide as fits in `bounds`, its middle at `centerY` or lower down
    /// when it would stand out of the page at the top.
    func layOut(in bounds: CGRect, centerY: CGFloat) {
        let padding = Self.padding
        let width = min(bounds.width - 2 * padding, Self.maximumWidth)
        guard width > 2 * padding else { return }
        let inner = width - 2 * padding
        let fitting = CGSize(width: inner, height: .greatestFiniteMagnitude)

        var y = padding
        func place(_ view: UIView, width: CGFloat? = nil, height: CGFloat, spacing: CGFloat) {
            let viewWidth = width ?? inner
            view.frame = CGRect(x: padding + (inner - viewWidth) / 2, y: y, width: viewWidth, height: height)
            y += height + spacing
        }
        place(kickerLabel, height: kickerLabel.sizeThatFits(fitting).height, spacing: 12)
        place(symbolView, height: symbolView.intrinsicContentSize.height, spacing: 8)
        let hasReason = !reasonLabel.isHidden
        place(messageLabel, height: messageLabel.sizeThatFits(fitting).height, spacing: hasReason ? 6 : 16)
        if hasReason {
            place(reasonLabel, height: reasonLabel.sizeThatFits(fitting).height, spacing: 16)
        }
        let retrySize = retryButton.sizeThatFits(fitting)
        let showsRetryAll = !retryAllButton.isHidden
        place(retryButton, width: retrySize.width, height: retrySize.height, spacing: showsRetryAll ? 6 : 0)
        if showsRetryAll {
            let size = retryAllButton.sizeThatFits(fitting)
            place(retryAllButton, width: min(size.width, inner), height: min(size.height, 200), spacing: 0)
        }
        let height = y + padding
        frame = CGRect(x: bounds.midX - width / 2, y: max(centerY - height / 2, 0), width: width, height: height)
    }
}

/// "PAGE 23": the label in small capitals, tracked, in the secondary colour. Uppercase is
/// applied to the shown text only, so VoiceOver reads the original string.
final class ReaderPageKickerLabel: UILabel {
    func show(page: Int, traits: UITraitCollection) {
        let label = L10n.Localizable.Reader.Page.label(page)
        let descriptor = UIFontDescriptor.preferredFontDescriptor(withTextStyle: .caption2, compatibleWith: traits)
        attributedText = NSAttributedString(
            string: label.localizedUppercase,
            attributes: [
                .font: UIFont(descriptor: descriptor.withSymbolicTraits(.traitBold) ?? descriptor, size: 0),
                .kern: 0.9,
                .foregroundColor: traits.readerPageStyle.look.uiSecondaryLabel.resolvedColor(with: traits)
            ]
        )
        textAlignment = .center
        adjustsFontForContentSizeCategory = true
        accessibilityLabel = label
    }
}
