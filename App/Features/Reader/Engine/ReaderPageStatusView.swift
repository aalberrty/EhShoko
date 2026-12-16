import EhModels
import UIKit

/// What a page shows while it has no image, the same in every reader design: "PAGE 23" in
/// small capitals over a spinner while its URL is resolved; a progress ring, the percentage and
/// "Loading · 1.4 MB of 2.3 MB" while it downloads; a short card when it failed
/// (`ReaderPageFailureCard`). It keeps the page's full height, and in a very long page its
/// content stays near the top.
///
/// It is content, never glass, in the look's colours and title face (`ReaderPageStyle`, which
/// the reader hands down from SwiftUI's environment as a trait).
final class ReaderPageStatusView: UIView {
    enum Mode: Equatable {
        /// The image URL is being resolved.
        case resolving
        /// The image is downloading or decoding.
        case loading
        /// Resolving or loading failed.
        case failed
    }

    var onRetry: (() -> Void)?
    /// "Reload all N failed pages".
    var onRetryAllFailed: (() -> Void)?

    private let kickerLabel = ReaderPageKickerLabel()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let ring = ReaderProgressRing()
    private let percentLabel = UILabel()
    private let bytesLabel = UILabel()
    private var failureCard: ReaderPageFailureCard?
    private var mode: Mode?
    private var page = 0
    private var percent = -1
    private var failureReason: String?
    private var failedPageCount = 0

    /// In a very long page the middle can be screens away, so the content stays near the top.
    private static let maximumCenterY: CGFloat = 400
    private static let ringSize: CGFloat = 44
    private static let margin: CGFloat = 20
    private static let percentFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .percent
        formatter.maximumFractionDigits = 0
        return formatter
    }()
    private static let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowsNonnumericFormatting = false
        return formatter
    }()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .readerBackground
        // The card has to fit in the page it stands for, which in the vertical strip is as tall
        // as a page's image: beyond this size its text would push Retry out of the page.
        maximumContentSizeCategory = .accessibilityMedium

        spinner.hidesWhenStopped = true
        ring.isHidden = true
        for label in [percentLabel, bytesLabel] {
            label.textAlignment = .center
            label.isHidden = true
        }
        bytesLabel.numberOfLines = 0
        [kickerLabel, spinner, ring, percentLabel, bytesLabel].forEach(addSubview)

        applyStyle()
        registerForTraitChanges(
            [
                ReaderPageStyleTrait.self, UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self,
                UITraitPreferredContentSizeCategory.self
            ],
            action: #selector(traitsDidChange)
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: State

    func setPageNumber(_ page: Int) {
        self.page = page
        kickerLabel.show(page: page, traits: traitCollection)
        setNeedsLayout()
    }

    func setMode(_ newMode: Mode) {
        guard newMode != mode else { return }
        mode = newMode
        kickerLabel.isHidden = newMode == .failed
        ring.isHidden = newMode != .loading
        percentLabel.isHidden = newMode != .loading
        bytesLabel.isHidden = true
        if newMode == .loading {
            resetProgress()
        }
        if newMode == .resolving {
            spinner.startAnimating()
        } else {
            spinner.stopAnimating()
        }
        failureCard?.isHidden = newMode != .failed
        updateFailureCard()
        setNeedsLayout()
    }

    /// How far the download has come. The bytes line appears with the first report: a
    /// download reports only once the server has said how large the image is.
    func setProgress(_ progress: ImageLoadProgress) {
        ring.setProgress(CGFloat(progress.fraction), animated: true)
        let newPercent = Int(progress.fraction * 100)
        if newPercent != percent {
            setProgressText(percent: newPercent)
        }
        let bytes = L10n.Localizable.Reader.Page.loading(
            Self.byteFormatter.string(fromByteCount: progress.receivedBytes),
            Self.byteFormatter.string(fromByteCount: progress.expectedBytes)
        )
        guard bytes != bytesLabel.text || bytesLabel.isHidden else { return }
        bytesLabel.text = bytes
        if bytesLabel.isHidden {
            bytesLabel.isHidden = mode != .loading
            setNeedsLayout()
        }
    }

    /// Why the page failed; `nil` when it is not known.
    func setFailureReason(_ text: String?) {
        guard text != failureReason else { return }
        failureReason = text
        updateFailureCard()
    }

    /// How many pages of the gallery have failed.
    func setFailedPageCount(_ count: Int) {
        guard count != failedPageCount else { return }
        failedPageCount = count
        updateFailureCard()
    }

    /// Stops the spinner while the view is hidden or waiting in the reuse pool.
    func pause() {
        mode = nil
        spinner.stopAnimating()
    }

    private func resetProgress() {
        ring.setProgress(0, animated: false)
        setProgressText(percent: 0)
        bytesLabel.text = nil
    }

    private func setProgressText(percent newPercent: Int) {
        percent = newPercent
        percentLabel.text = Self.percentFormatter.string(from: NSNumber(value: Double(newPercent) / 100))
    }

    /// The card is made for the page's first failure: few pages fail, and its two buttons cost
    /// more to make than the rest of the page view.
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

    // MARK: Style

    @objc private func traitsDidChange() {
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

    // MARK: Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        let centerY = min(bounds.midY, Self.maximumCenterY)
        if mode == .failed {
            failureCard?.layOut(in: bounds, centerY: centerY)
        } else {
            layoutIndicator(centerY: centerY)
        }
    }

    /// The kicker over the spinner, or over the ring, its percentage and the bytes line.
    private func layoutIndicator(centerY: CGFloat) {
        let width = bounds.width
        let fitting = CGSize(width: max(width - 2 * Self.margin, 0), height: .greatestFiniteMagnitude)
        let kickerHeight = kickerLabel.sizeThatFits(bounds.size).height
        let isLoading = mode == .loading
        let percentHeight = isLoading ? percentLabel.sizeThatFits(fitting).height + 8 : 0
        let bytesHeight = isLoading && !bytesLabel.isHidden ? bytesLabel.sizeThatFits(fitting).height + 2 : 0
        let groupHeight = kickerHeight + 14 + Self.ringSize + percentHeight + bytesHeight
        var y = max(centerY - groupHeight / 2, 0)

        kickerLabel.frame = CGRect(x: 0, y: y, width: width, height: kickerHeight)
        y += kickerHeight + 14
        let indicator = CGRect(x: bounds.midX - Self.ringSize / 2, y: y, width: Self.ringSize, height: Self.ringSize)
        spinner.center = CGPoint(x: indicator.midX, y: indicator.midY)
        ring.frame = indicator
        y += Self.ringSize + 8
        percentLabel.frame = CGRect(x: 0, y: y, width: width, height: max(percentHeight - 8, 0))
        y += max(percentHeight - 8, 0) + 2
        bytesLabel.frame = CGRect(x: Self.margin, y: y, width: fitting.width, height: max(bytesHeight - 2, 0))
    }
}
