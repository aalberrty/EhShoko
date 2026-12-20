import EhModels
import UIKit

// MARK: - ReaderPageStatusView (UIStackView + Swift FormatStyle)

/// Placeholder shown while a reader page resolves, downloads, or failed to load.
/// Uses `UIStackView` and Foundation `FormatStyle` (`.percent`, `.byteCount`) instead of manual
/// frame arithmetic and `NSObject` formatters, keeping content near the top of tall strip pages.
final class ReaderPageStatusView: UIView {
    enum Mode: Equatable {
        case resolving
        case loading
        case failed
    }

    var onRetry: (() -> Void)?
    var onRetryAllFailed: (() -> Void)?

    private let stack = UIStackView()
    private let kickerLabel = ReaderPageKickerLabel()
    private let indicatorBox = UIView()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let ring = ReaderProgressRing()
    private let percentLabel = UILabel()
    private let bytesLabel = UILabel()
    private var failureCard: ReaderPageFailureCard?
    private var mode: Mode?
    private var page = 0
    private var percent = -1
    private var hasReceivedBytes = false
    private var bytesLayoutWidth: CGFloat = 0
    private var bytesFitsSingleLine = false
    private var failureReason: String?
    private var failedPageCount = 0

    /// Caps vertical centering so indicators stay visible near the top of tall webtoon strips.
    private static let maximumCenterY: CGFloat = 400
    private static let ringSize: CGFloat = 44
    private static let margin: CGFloat = 20
    private static let byteStyle = ByteCountFormatStyle(style: .file, spellsOutZero: false)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .readerBackground
        // Cap Dynamic Type so the failure card's retry button still fits inside a vertical strip page.
        maximumContentSizeCategory = .accessibilityMedium

        spinner.hidesWhenStopped = true
        ring.isHidden = true
        for label in [percentLabel, bytesLabel] {
            label.textAlignment = .center
            label.isHidden = true
        }
        bytesLabel.numberOfLines = 0
        bytesLabel.setContentCompressionResistancePriority(.required, for: .vertical)

        configureIndicatorStack()
        applyStyle()
        registerForTraitChanges(
            [
                ReaderPageStyleTrait.self, UITraitUserInterfaceStyle.self,
                UITraitAccessibilityContrast.self, UITraitPreferredContentSizeCategory.self,
            ],
            action: #selector(traitsDidChange)
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    private func configureIndicatorStack() {
        indicatorBox.translatesAutoresizingMaskIntoConstraints = false
        spinner.translatesAutoresizingMaskIntoConstraints = false
        ring.translatesAutoresizingMaskIntoConstraints = false
        indicatorBox.addSubview(spinner)
        indicatorBox.addSubview(ring)
        NSLayoutConstraint.activate([
            indicatorBox.widthAnchor.constraint(equalToConstant: Self.ringSize),
            indicatorBox.heightAnchor.constraint(equalToConstant: Self.ringSize),
            spinner.centerXAnchor.constraint(equalTo: indicatorBox.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: indicatorBox.centerYAnchor),
            ring.leadingAnchor.constraint(equalTo: indicatorBox.leadingAnchor),
            ring.trailingAnchor.constraint(equalTo: indicatorBox.trailingAnchor),
            ring.topAnchor.constraint(equalTo: indicatorBox.topAnchor),
            ring.bottomAnchor.constraint(equalTo: indicatorBox.bottomAnchor),
        ])

        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 8
        [kickerLabel, indicatorBox, percentLabel, bytesLabel].forEach(stack.addArrangedSubview)
        stack.setCustomSpacing(14, after: kickerLabel)
        stack.setCustomSpacing(2, after: percentLabel)
        addSubview(stack)
    }

    override var isHidden: Bool {
        didSet {
            if !isHidden, oldValue { setNeedsLayout() }
        }
    }

    func setPageNumber(_ page: Int) {
        self.page = page
        kickerLabel.show(page: page, traits: traitCollection)
        setNeedsLayout()
    }

    func setMode(_ newMode: Mode) {
        guard newMode != mode else { return }
        mode = newMode
        stack.isHidden = newMode == .failed
        ring.isHidden = true
        percentLabel.isHidden = true
        bytesLabel.isHidden = true
        if newMode == .loading {
            resetProgress()
        } else {
            hasReceivedBytes = false
        }
        if newMode == .resolving || newMode == .loading {
            spinner.startAnimating()
        } else {
            spinner.stopAnimating()
        }
        failureCard?.isHidden = newMode != .failed
        updateFailureCard()
        setNeedsLayout()
    }

    func setProgress(_ progress: ImageLoadProgress) {
        guard mode == .loading, progress.receivedBytes > 0 else { return }
        var needsRelayout = false
        if !hasReceivedBytes {
            hasReceivedBytes = true
            spinner.stopAnimating()
            ring.isHidden = false
            percentLabel.isHidden = false
            needsRelayout = true
        }
        ring.setProgress(CGFloat(progress.fraction), animated: true)
        let newPercent = Int(progress.fraction * 100)
        if newPercent != percent {
            setProgressText(percent: newPercent)
        }
        let bytes = L10n.Localizable.Reader.Page.loading(
            progress.receivedBytes.formatted(Self.byteStyle),
            progress.expectedBytes.formatted(Self.byteStyle)
        )
        if bytes != bytesLabel.text || bytesLabel.isHidden {
            let wasHidden = bytesLabel.isHidden
            bytesLabel.text = bytes
            if wasHidden {
                bytesLabel.isHidden = false
                needsRelayout = true
            } else if bytesNeedsRelayout(for: bytes) {
                needsRelayout = true
            }
        }
        if needsRelayout { setNeedsLayout() }
    }

    private func bytesNeedsRelayout(for bytes: String) -> Bool {
        let available = max(bounds.width - 2 * Self.margin, 0)
        guard available > 0 else { return false }
        // Fast path: when already laid out as 1 line at this width and the string cannot wrap, skip measurement.
        if bytesFitsSingleLine, abs(available - bytesLayoutWidth) < 0.5,
           CGFloat(bytes.count) * bytesLabel.font.pointSize < available {
            return false
        }
        bytesLabel.preferredMaxLayoutWidth = available
        let neededHeight = bytesLabel.intrinsicContentSize.height
        bytesLayoutWidth = available
        bytesFitsSingleLine = neededHeight <= bytesLabel.font.lineHeight * 1.5
        return abs(neededHeight - bytesLabel.bounds.height) > 0.5
    }

    func setFailureReason(_ text: String?) {
        guard text != failureReason else { return }
        failureReason = text
        updateFailureCard()
    }

    func setFailedPageCount(_ count: Int) {
        guard count != failedPageCount else { return }
        failedPageCount = count
        updateFailureCard()
    }

    func pause() {
        mode = nil
        hasReceivedBytes = false
        spinner.stopAnimating()
    }

    private func resetProgress() {
        hasReceivedBytes = false
        bytesLayoutWidth = 0
        bytesFitsSingleLine = false
        ring.setProgress(0, animated: false)
        percent = -1
        percentLabel.text = nil
        bytesLabel.text = nil
    }

    private func setProgressText(percent newPercent: Int) {
        percent = newPercent
        percentLabel.text = (Double(newPercent) / 100).formatted(.percent.precision(.fractionLength(0)))
    }

    /// Lazily instantiates the failure card on first failure so healthy pages never allocate its buttons.
    private func updateFailureCard() {
        guard mode == .failed else { return }
        let card = failureCard ?? ReaderPageFailureCard(
            onRetry: { [weak self] in self?.onRetry?() },
            onRetryAllFailed: { [weak self] in self?.onRetryAllFailed?() }
        )
        if failureCard == nil {
            failureCard = card
            card.applyStyle(traits: traitCollection)
            addSubview(card)
        }
        card.show(page: page, reason: failureReason, failedPageCount: failedPageCount, traits: traitCollection)
        setNeedsLayout()
    }

    @objc private func traitsDidChange() {
        bytesLayoutWidth = 0
        bytesFitsSingleLine = false
        applyStyle()
        setNeedsLayout()
    }

    private func applyStyle() {
        let traits = traitCollection
        let style = traits.readerPageStyle
        let look = style.look
        let secondary = look.uiSecondaryLabel.resolvedColor(with: traits)

        kickerLabel.show(page: page, traits: traits)
        spinner.color = secondary
        percentLabel.font = .monospacedDigitSystemFont(
            ofSize: UIFont.preferredFont(forTextStyle: .headline, compatibleWith: traits).pointSize, weight: .semibold
        )
        percentLabel.textColor = look.uiLabel.resolvedColor(with: traits)
        bytesLabel.font = .preferredFont(forTextStyle: .footnote, compatibleWith: traits)
        bytesLabel.textColor = secondary
        ring.trackColor = UIColor(look.fill).resolvedColor(with: traits)
        ring.progressColor = look.pageTint(for: style.accent).uiTint.resolvedColor(with: traits)
        failureCard?.applyStyle(traits: traits)
        updateFailureCard()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Skip AutoLayout measurement when hidden or paused (avoids 72 passes per Ledger sheet animation).
        guard !isHidden, mode != nil else { return }
        let centerY = min(bounds.midY, Self.maximumCenterY)
        if mode == .failed {
            failureCard?.place(in: bounds, centerY: centerY)
            return
        }
        let available = max(bounds.width - 2 * Self.margin, 0)
        guard available > 0 else { return }
        bytesLabel.preferredMaxLayoutWidth = available
        let fitted = stack.systemLayoutSizeFitting(
            CGSize(width: available, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
        )
        let height = ceil(fitted.height)
        stack.frame = CGRect(
            x: Self.margin, y: max(centerY - height / 2, 0), width: available, height: height
        )
        if !bytesLabel.isHidden, bytesLabel.bounds.height > 0 {
            bytesLayoutWidth = available
            bytesFitsSingleLine = bytesLabel.bounds.height <= bytesLabel.font.lineHeight * 1.5
        }
    }
}

// MARK: - ReaderPageFailureCard & Kicker Label

final class ReaderPageFailureCard: UIView {
    private let stack = UIStackView()
    private let kickerLabel = ReaderPageKickerLabel()
    private let symbolView = UIImageView()
    private let messageLabel = UILabel()
    private let reasonLabel = UILabel()
    private let retryButton = UIButton(configuration: .tinted())
    private let retryAllButton = UIButton(configuration: .plain())

    private static let maximumWidth: CGFloat = 300
    private static let padding: CGFloat = 20
    private static let verticalInset: CGFloat = 12

    init(onRetry: @escaping () -> Void, onRetryAllFailed: @escaping () -> Void) {
        super.init(frame: .zero)
        layer.cornerRadius = 16
        layer.cornerCurve = .continuous

        symbolView.image = UIImage(systemName: "exclamationmark.triangle")
        symbolView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .title2)
        symbolView.contentMode = .center
        symbolView.isAccessibilityElement = false
        symbolView.accessibilityElementsHidden = true

        messageLabel.text = L10n.Localizable.Reader.Page.failed
        messageLabel.textAlignment = .center
        messageLabel.numberOfLines = 0
        reasonLabel.textAlignment = .center
        reasonLabel.numberOfLines = 3
        reasonLabel.lineBreakMode = .byTruncatingTail
        reasonLabel.setContentCompressionResistancePriority(.defaultLow, for: .vertical)

        configureButtons(onRetry: onRetry, onRetryAllFailed: onRetryAllFailed)
        configureStack()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    private func configureButtons(onRetry: @escaping () -> Void, onRetryAllFailed: @escaping () -> Void) {
        var retry = UIButton.Configuration.tinted()
        retry.title = L10n.Localizable.ErrorView.Button.retry
        retry.image = UIImage(systemName: "arrow.clockwise")
        retry.imagePadding = 6
        retry.cornerStyle = .capsule
        retryButton.configuration = retry
        retryButton.setContentCompressionResistancePriority(.required, for: .vertical)
        retryButton.addAction(UIAction { _ in
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onRetry()
        }, for: .primaryActionTriggered)

        var retryAll = UIButton.Configuration.plain()
        retryAll.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8)
        retryAll.titleLineBreakMode = .byWordWrapping
        retryAllButton.configuration = retryAll
        retryAllButton.setContentCompressionResistancePriority(.required, for: .vertical)
        retryAllButton.addAction(UIAction { _ in
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onRetryAllFailed()
        }, for: .primaryActionTriggered)
    }

    private func configureStack() {
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 6
        stack.isLayoutMarginsRelativeArrangement = true
        stack.directionalLayoutMargins = NSDirectionalEdgeInsets(
            top: Self.padding, leading: Self.padding, bottom: Self.padding, trailing: Self.padding
        )
        [kickerLabel, symbolView, messageLabel, reasonLabel, retryButton, retryAllButton]
            .forEach(stack.addArrangedSubview)
        stack.setCustomSpacing(12, after: kickerLabel)
        stack.setCustomSpacing(8, after: symbolView)
        stack.setCustomSpacing(16, after: reasonLabel)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    func show(page: Int, reason: String?, failedPageCount: Int, traits: UITraitCollection) {
        kickerLabel.show(page: page, traits: traits)
        reasonLabel.text = reason
        reasonLabel.isHidden = reason == nil
        stack.setCustomSpacing(reason == nil ? 16 : 6, after: messageLabel)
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
        let retryAllFont = UIFont.preferredFont(forTextStyle: .subheadline, compatibleWith: traits)
        retryAllButton.configuration?.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer {
            var outgoing = $0
            outgoing.font = retryAllFont
            return outgoing
        }
    }

    func place(in bounds: CGRect, centerY: CGFloat) {
        let width = min(bounds.width - 2 * Self.padding, Self.maximumWidth)
        guard width > 2 * Self.padding else { return }
        let size = systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
        )
        let inset = min(Self.verticalInset, bounds.height / 8)
        let maxHeight = max(bounds.height - 2 * inset, 0)
        let height = maxHeight > 0 ? min(ceil(size.height), maxHeight) : ceil(size.height)
        let maxY = max(bounds.height - height - inset, inset)
        let originY = min(max(centerY - height / 2, inset), maxY)
        frame = CGRect(x: bounds.midX - width / 2, y: originY, width: width, height: height)
    }
}

final class ReaderPageKickerLabel: UILabel {
    func show(page: Int, traits: UITraitCollection) {
        let label = L10n.Localizable.Reader.Page.label(page)
        let descriptor = UIFontDescriptor.preferredFontDescriptor(withTextStyle: .caption2, compatibleWith: traits)
        attributedText = NSAttributedString(
            string: label.localizedUppercase,
            attributes: [
                .font: UIFont(descriptor: descriptor.withSymbolicTraits(.traitBold) ?? descriptor, size: 0),
                .kern: 0.9,
                .foregroundColor: traits.readerPageStyle.look.uiSecondaryLabel.resolvedColor(with: traits),
            ]
        )
        textAlignment = .center
        adjustsFontForContentSizeCategory = true
        accessibilityLabel = label
    }
}
