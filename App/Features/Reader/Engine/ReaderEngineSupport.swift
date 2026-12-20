import CoreGraphics
import EhFeatures
import EhModels
import UIKit
import VisionKit

// MARK: - ReaderSpreadView

/// Zoomable container for a single spread (one or two side-by-side `ReaderPageView`s) inside `ReaderPagedView`.
final class ReaderSpreadView: UIScrollView, UIScrollViewDelegate {
    private(set) var spreadIndex = -1
    private(set) var pageViews: [ReaderPageView] = []
    var onZoomChange: ((Bool) -> Void)?
    var onMove: (() -> Void)?

    private let container = UIView()
    private var reportedZoomed = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        delegate = self
        minimumZoomScale = 1
        bouncesZoom = true
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        scrollsToTop = false
        addSubview(container)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    var isZoomed: Bool { ReaderGeometry.isZoomed(zoomScale) }

    func setPageViews(_ views: [ReaderPageView], spreadIndex: Int) {
        self.spreadIndex = spreadIndex
        pageViews = views
        views.forEach(container.addSubview)
    }

    func removePageViews() -> [ReaderPageView] {
        let views = pageViews
        pageViews = []
        spreadIndex = -1
        onZoomChange = nil
        onMove = nil
        reportedZoomed = false
        views.forEach { $0.removeFromSuperview() }
        resetZoom()
        return views
    }

    func setViewportSize(_ size: CGSize) {
        resetZoom()
        container.frame = CGRect(origin: .zero, size: size)
        contentSize = size
    }

    func layoutPages(aspectRatios: [CGFloat?]) {
        let frames = ReaderGeometry.spreadPageFrames(
            aspectRatios: aspectRatios, in: container.bounds.size, displayScale: traitCollection.displayScale
        )
        for (view, frame) in zip(pageViews, frames) where view.frame != frame {
            view.frame = frame
        }
    }

    func resetZoom() {
        let wasZoomed = isZoomed || reportedZoomed
        guard zoomScale != 1 || contentOffset != .zero else {
            if wasZoomed { reportZoomChange(false) }
            return
        }
        setZoomScale(1, animated: false)
        contentOffset = .zero
        if wasZoomed { reportZoomChange(false) }
    }

    func toggleZoom(at point: CGPoint, configuration: ReaderConfiguration) {
        guard let scale = ReaderGeometry.doubleTapScale(current: zoomScale, configuration: configuration) else {
            return
        }
        let rect = ReaderGeometry.zoomRect(
            scale: scale,
            contentPoint: container.convert(point, from: self),
            viewportPoint: CGPoint(x: point.x - bounds.minX, y: point.y - bounds.minY),
            viewportSize: bounds.size
        )
        zoom(to: rect, animated: true)
        reportZoomChange(ReaderGeometry.isZoomed(scale))
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        container
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        let size = contentSize
        container.center = CGPoint(
            x: max(size.width, bounds.width) / 2,
            y: max(size.height, bounds.height) / 2
        )
        if reportedZoomed, !isZoomed { reportZoomChange(false) }
        onMove?()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        onMove?()
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        reportZoomChange(ReaderGeometry.isZoomed(scale))
    }

    private func reportZoomChange(_ zoomed: Bool) {
        guard zoomed != reportedZoomed else { return }
        reportedZoomed = zoomed
        onZoomChange?(zoomed)
    }
}

// MARK: - ReaderLiveText

/// Per-page VisionKit Live Text analysis; suspended (without discarding analysis) while a translation overlay shows.
final class ReaderLiveText {
    static var isSupported: Bool { ImageAnalyzer.isSupported }
    private static let analyzer = ImageAnalyzer()

    private let interaction = ImageAnalysisInteraction()
    private weak var imageView: UIImageView?
    private var task: Task<Void, Never>?

    var isSuspended = false {
        didSet {
            guard isSuspended != oldValue, interaction.analysis != nil else { return }
            if isSuspended {
                interaction.resetTextSelection()
            }
            applyInteraction()
        }
    }

    init(imageView: UIImageView) {
        self.imageView = imageView
        interaction.preferredInteractionTypes = []
        imageView.addInteraction(interaction)
        imageView.isUserInteractionEnabled = true
    }

    deinit {
        task?.cancel()
    }

    func analyze(_ image: UIImage) {
        clear()
        task = Task { [weak self] in
            let analysis = try? await Self.analyzer.analyze(
                image, configuration: ImageAnalyzer.Configuration([.text])
            )
            guard !Task.isCancelled, let self, let analysis else { return }
            interaction.analysis = analysis
            applyInteraction()
        }
    }

    private func applyInteraction() {
        interaction.preferredInteractionTypes = isSuspended ? [] : .textSelection
        interaction.selectableItemsHighlighted = !isSuspended
    }

    func clear() {
        task?.cancel()
        task = nil
        guard interaction.analysis != nil else { return }
        interaction.selectableItemsHighlighted = false
        interaction.preferredInteractionTypes = []
        interaction.analysis = nil
    }

    func detach() {
        clear()
        imageView?.removeInteraction(interaction)
        imageView?.isUserInteractionEnabled = false
    }

    func wantsTouch(at point: CGPoint) -> Bool {
        guard !isSuspended, interaction.analysis != nil else { return false }
        return interaction.hasInteractiveItem(at: point) || interaction.hasActiveTextSelection
    }
}

// MARK: - ReaderPageRegistry

/// Engine-side per-page aspect ratios, image failure cache, and deduplicated pixel-size reports.
struct ReaderPageRegistry {
    struct ImageFailure {
        var url: URL
        var reason: ReaderImageFailure?
    }

    private var aspectRatios: [CGFloat?] = []
    private var failedImages: [Int: ImageFailure] = [:]
    private var reportedPixelSizes: [Int: CGSize] = [:]
    private static let aspectRatioTolerance: CGFloat = 0.005

    mutating func reset(pageCount: Int, aspectRatio: (Int) -> CGFloat?) {
        aspectRatios = (0..<max(pageCount, 0)).map { Self.usable(aspectRatio($0 + 1)) }
        failedImages = [:]
        reportedPixelSizes = [:]
    }

    func aspectRatio(forPage page: Int) -> CGFloat? {
        aspectRatios.indices.contains(page - 1) ? aspectRatios[page - 1] : nil
    }

    mutating func setAspectRatio(_ ratio: CGFloat?, forPage page: Int) -> Bool {
        guard aspectRatios.indices.contains(page - 1), let ratio = Self.usable(ratio) else { return false }
        if let known = aspectRatios[page - 1], abs(known - ratio) <= known * Self.aspectRatioTolerance {
            return false
        }
        aspectRatios[page - 1] = ratio
        return true
    }

    func imageFailure(page: Int, url: URL) -> ImageFailure? {
        guard let failure = failedImages[page], failure.url == url else { return nil }
        return failure
    }

    mutating func setFailedImage(_ url: URL, reason: ReaderImageFailure?, forPage page: Int) {
        failedImages[page] = ImageFailure(url: url, reason: reason)
    }

    mutating func clearFailedImage(forPage page: Int) {
        failedImages[page] = nil
    }

    mutating func shouldReport(pixelSize: CGSize, forPage page: Int) -> Bool {
        guard reportedPixelSizes[page] != pixelSize else { return false }
        reportedPixelSizes[page] = pixelSize
        return true
    }

    private static func usable(_ ratio: CGFloat?) -> CGFloat? {
        guard let ratio, ratio.isFinite, ratio > 0 else { return nil }
        return ratio
    }
}
