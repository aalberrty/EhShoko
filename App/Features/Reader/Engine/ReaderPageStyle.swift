import EhModels
import SwiftUI
import UIKit

// MARK: - ReaderPageStyle (SwiftUI -> UIKit Trait Bridge)

/// Look and accent passed from SwiftUI to the UIKit reader engine via a custom `UITraitDefinition`
/// so page status views and failure cards follow appearance, look, and tint without rebuilding.
nonisolated struct ReaderPageStyle: Equatable, Sendable {
    var look: Look = .shelf
    var accent: RGBColor?
}

nonisolated struct ReaderPageStyleTrait: UITraitDefinition {
    static let defaultValue = ReaderPageStyle()
    static let affectsColorAppearance = true
}

extension UITraitCollection {
    nonisolated var readerPageStyle: ReaderPageStyle { self[ReaderPageStyleTrait.self] }
}

extension UIMutableTraits {
    nonisolated var readerPageStyle: ReaderPageStyle {
        get { self[ReaderPageStyleTrait.self] }
        set { self[ReaderPageStyleTrait.self] = newValue }
    }
}

nonisolated private struct ReaderPageStyleKey: EnvironmentKey, UITraitBridgedEnvironmentKey {
    static let defaultValue = ReaderPageStyle()

    static func read(from traitCollection: UITraitCollection) -> ReaderPageStyle {
        traitCollection.readerPageStyle
    }

    static func write(to mutableTraits: inout UIMutableTraits, value: ReaderPageStyle) {
        mutableTraits.readerPageStyle = value
    }
}

extension EnvironmentValues {
    nonisolated var readerPageStyle: ReaderPageStyle {
        get { self[ReaderPageStyleKey.self] }
        set { self[ReaderPageStyleKey.self] = newValue }
    }
}

extension Look {
    func pageTint(for accent: RGBColor?) -> LookTint {
        if let accent {
            return tint(for: accent)
        }
        return LookTint(tint: defaultAccent, onTint: onAccent, uiTint: uiDefaultAccent)
    }
}

// MARK: - ReaderImageFailure (Native ImagePipelineError, Zero Kingfisher)

/// Maps native `ImagePipelineError` and `URLError` failures to user-facing reader failure text.
nonisolated enum ReaderImageFailure: Equatable, Sendable {
    case timedOut
    case unreachable
    case status(Int)
    case unreadable

    init?(_ error: any Error) {
        switch error {
        case ImagePipelineError.httpStatus(let code):
            self = .status(code)
        case ImagePipelineError.undecodable:
            self = .unreadable
        case let error as URLError:
            self = error.code == .timedOut ? .timedOut : .unreachable
        default:
            return nil
        }
    }
}

@MainActor
extension ReaderImageFailure {
    var text: String {
        switch self {
        case .timedOut: L10n.Localizable.Reader.Page.Reason.timedOut
        case .unreachable: L10n.Localizable.ErrorView.Title.network
        case .status(let status): L10n.Localizable.Reader.Page.Reason.status(status)
        case .unreadable: L10n.Localizable.Reader.Page.Reason.unreadable
        }
    }
}

@MainActor
extension AppError {
    var readerPageReason: String? {
        typealias Strings = L10n.Localizable.ErrorView
        return switch self {
        case .networkingFailed: Strings.Title.network
        case .serverError(let status): Strings.Title.serverError("\(status)")
        case .parseFailed: Strings.Headline.parseFailed
        case .notFound: Strings.Title.notFound
        case .loginRequired: Strings.Headline.loginRequired
        case .exhentaiAccessDenied: Strings.Headline.exhentaiAccessDenied
        case .challenged: Strings.Headline.challenge
        case .notOnEhentai: Strings.Headline.notOnEhentai
        case .loginNotAccepted, .ipBanned, .copyrightClaim, .expunged: alertText
        case .unknown: Strings.Title.unknown
        case .databaseCorrupted, .noUpdates, .webImageFailed: nil
        }
    }
}

// MARK: - ReaderProgressRing

/// Determinate Core Animation progress ring driven by throttled `ImageLoadProgressGate` steps.
final class ReaderProgressRing: UIView {
    private(set) var progress: CGFloat = 0

    var trackColor: UIColor = .clear {
        didSet { trackLayer.strokeColor = trackColor.cgColor }
    }

    var progressColor: UIColor = .clear {
        didSet { progressLayer.strokeColor = progressColor.cgColor }
    }

    private let trackLayer = CAShapeLayer()
    private let progressLayer = CAShapeLayer()
    private static let lineWidth: CGFloat = 3
    private static let fillKey = "fill"

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        for shape in [trackLayer, progressLayer] {
            shape.fillColor = nil
            shape.lineWidth = Self.lineWidth
            shape.lineCap = .round
            layer.addSublayer(shape)
        }
        progressLayer.strokeEnd = 0
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func setProgress(_ newValue: CGFloat, animated: Bool) {
        guard newValue != progress else { return }
        let shown = progressLayer.presentation()?.strokeEnd ?? progress
        progress = newValue
        progressLayer.removeAnimation(forKey: Self.fillKey)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        progressLayer.strokeEnd = newValue
        CATransaction.commit()
        guard animated, newValue > shown, !UIAccessibility.isReduceMotionEnabled else { return }
        let fill = CABasicAnimation(keyPath: "strokeEnd")
        fill.fromValue = shown
        fill.toValue = newValue
        fill.duration = ImageLoadProgressGate.interval / .seconds(1)
        fill.timingFunction = CAMediaTimingFunction(name: .linear)
        progressLayer.add(fill, forKey: Self.fillKey)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let inset = Self.lineWidth / 2
        let rect = bounds.insetBy(dx: inset, dy: inset)
        let path = UIBezierPath(
            arcCenter: CGPoint(x: rect.midX, y: rect.midY), radius: min(rect.width, rect.height) / 2,
            startAngle: -.pi / 2, endAngle: 1.5 * .pi, clockwise: true
        ).cgPath
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for shape in [trackLayer, progressLayer] {
            shape.frame = bounds
            shape.path = path
        }
        CATransaction.commit()
    }
}
