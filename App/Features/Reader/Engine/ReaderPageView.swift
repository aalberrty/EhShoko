import EhCore
import EhFeatures
import EhModels
import UIKit

/// What a page view is asked to display.
enum ReaderPageContent: Equatable {
    case pending
    case resolutionFailed(AppError?)
    case image(URL)
    case imageFailed(ReaderImageFailure?)

    var isFailure: Bool {
        switch self {
        case .resolutionFailed, .imageFailed: true
        case .pending, .image: false
        }
    }

    var isResolutionFailure: Bool {
        if case .resolutionFailed = self { true } else { false }
    }
}

protocol ReaderPageViewDelegate: AnyObject {
    func pageView(_ pageView: ReaderPageView, didLoadImageWithPixelSize pixelSize: CGSize)
    func pageView(_ pageView: ReaderPageView, didFailToLoadImageFor reason: ReaderImageFailure?)
    func pageViewDidRequestRetry(_ pageView: ReaderPageView)
    func pageViewDidRequestRetryAllFailed(_ pageView: ReaderPageView)
    func contextMenu(for pageView: ReaderPageView) -> UIMenu?
    func pageView(_ pageView: ReaderPageView, didFailToShowTranslation overlay: PageTranslationOverlay)
}

/// Reusable reader page cell backed by native `AnimatedGIFImageView` and `ImagePipeline` (zero Kingfisher).
final class ReaderPageView: UIView {
    private struct Load: Equatable {
        var id: Int
        var url: URL
        var request: ReaderDecodeRequest
    }

    weak var delegate: ReaderPageViewDelegate?
    private(set) var page = 0

    let imageView = AnimatedGIFImageView()
    private let statusView = ReaderPageStatusView()
    private var content: ReaderPageContent = .pending
    private var request: ReaderDecodeRequest?
    private var shown: Load?
    private var loading: Load?
    private var loadTask: Task<Void, Never>?
    private var lastLoadID = 0
    private var liveText: ReaderLiveText?
    private var isLiveTextEnabled = false
    private var isLiveTextSuspended = false
    private var isOnScreen = false
    var translation = ReaderPageTranslation()
    var translationLoad: Task<Void, Never>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true

        statusView.frame = bounds
        statusView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        statusView.onRetry = { [weak self] in
            guard let self else { return }
            delegate?.pageViewDidRequestRetry(self)
        }
        statusView.onRetryAllFailed = { [weak self] in
            guard let self else { return }
            delegate?.pageViewDidRequestRetryAllFailed(self)
        }
        addSubview(statusView)

        imageView.frame = bounds
        imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        imageView.contentMode = .scaleAspectFit
        imageView.isHidden = true
        addSubview(imageView)

        addInteraction(UIContextMenuInteraction(delegate: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    deinit {
        loadTask?.cancel()
        translationLoad?.cancel()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updateGIFPlayback()
        if window != nil {
            UIView.performWithoutAnimation { placeTranslationWipe() }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateGIFPlayback()
        UIView.performWithoutAnimation { placeTranslation() }
    }

    // MARK: Configuration

    func configure(page: Int, content: ReaderPageContent, request: ReaderDecodeRequest, isLiveTextEnabled: Bool) {
        if page != self.page {
            prepareForReuse()
            self.page = page
            statusView.setPageNumber(page)
        }
        self.request = request
        self.content = content
        setLiveTextEnabled(isLiveTextEnabled)

        switch content {
        case .pending:
            showStatus(.resolving)
        case .resolutionFailed(let reason):
            statusView.setFailureReason(reason?.readerPageReason)
            showStatus(.failed)
        case .imageFailed(let reason):
            statusView.setFailureReason(reason?.text)
            showStatus(.failed)
        case .image(let url):
            show(url, request: request)
        }
    }

    func setFailedPageCount(_ count: Int) { statusView.setFailedPageCount(count) }

    func setContent(_ newContent: ReaderPageContent) {
        guard page > 0, let request else { return }
        configure(page: page, content: newContent, request: request, isLiveTextEnabled: isLiveTextEnabled)
    }

    /// Updates the desired decode target without cancelling an in-flight download for the same URL:
    /// if the new target is already cached in memory it displays at once; otherwise the active download
    /// finishes uninterrupted and upgrades from disk if useful. In-flight upgrades over an already-shown
    /// image (such as a 3x zoom decode) are cancelled when superseded by a different target (e.g. zoom-out).
    func setDecodeRequest(_ newRequest: ReaderDecodeRequest) {
        guard newRequest != request else { return }
        request = newRequest
        guard case .image(let url) = content else { return }
        if let shown, shown.url == url {
            if let loading, loading.request.target != newRequest.target {
                cancelLoad()
            }
            upgradeIfUseful(from: shown, to: newRequest)
        } else if loading?.url == url,
                  let cached = ImagePipeline.cachedImage(for: url, target: newRequest.target) {
            let load = makeLoad(url, newRequest)
            cancelLoad()
            display(cached, for: load, animated: false)
            Task { [weak self] in self?.reportLoaded(load) }
        }
    }

    /// Pauses offscreen animated GIFs (stopping `CADisplayLink` and frame decode) and resumes on screen.
    func setIsOnScreen(_ onScreen: Bool) {
        isOnScreen = onScreen
        updateGIFPlayback()
    }

    func setLiveTextEnabled(_ isEnabled: Bool) {
        let isEnabled = isEnabled && ReaderLiveText.isSupported
        guard isEnabled != isLiveTextEnabled else { return }
        isLiveTextEnabled = isEnabled
        if isEnabled {
            analyzeShownImage()
        } else {
            liveText?.detach()
            liveText = nil
        }
    }

    func setLiveTextSuspended(_ isSuspended: Bool) {
        isLiveTextSuspended = isSuspended
        liveText?.isSuspended = isSuspended
    }

    var showsImage: Bool { shown != nil }

    func prepareForReuse() {
        cancelLoad()
        clearImage()
        dropTranslation()
        statusView.pause()
        isOnScreen = false
        page = 0
        content = .pending
        request = nil
    }

    func liveTextWantsTouch(at point: CGPoint) -> Bool {
        liveText?.wantsTouch(at: convert(point, to: imageView)) ?? false
    }

    // MARK: Loading

    private func show(_ url: URL, request: ReaderDecodeRequest) {
        if let shown, shown.url == url {
            showImage()
            upgradeIfUseful(from: shown, to: request)
            return
        }
        if let loading, loading.url == url {
            if let cached = ImagePipeline.cachedImage(for: url, target: request.target) {
                let load = makeLoad(url, request)
                cancelLoad()
                display(cached, for: load, animated: false)
                Task { [weak self] in self?.reportLoaded(load) }
            }
            return
        }
        clearImage()
        let load = makeLoad(url, request)
        if let image = ImagePipeline.cachedImage(for: url, target: request.target) {
            cancelLoad()
            display(image, for: load, animated: false)
            Task { [weak self] in self?.reportLoaded(load) }
        } else {
            showStatus(.loading)
            startLoad(load)
        }
    }

    private func upgradeIfUseful(from shown: Load, to request: ReaderDecodeRequest) {
        guard shown.request.target != request.target, loading?.request.target != request.target,
              let image = imageView.image, !imageView.isAnimatedGIF
        else { return }
        let size = image.pixelSize
        let width = Int(size.width)
        let height = Int(size.height)
        guard shown.request.target.limited(decodedWidth: width, height: height),
              request.target.allowsLargerDecode(thanWidth: width, height: height)
        else { return }
        if let cached = ImagePipeline.cachedImage(for: shown.url, target: request.target) {
            let load = makeLoad(shown.url, request)
            cancelLoad()
            display(cached, for: load, animated: false)
            reportLoaded(load)
            return
        }
        startLoad(makeLoad(shown.url, request))
    }

    private func makeLoad(_ url: URL, _ request: ReaderDecodeRequest) -> Load {
        lastLoadID += 1
        return Load(id: lastLoadID, url: url, request: request)
    }

    private func startLoad(_ load: Load) {
        loadTask?.cancel()
        loading = load
        let scale = traitCollection.displayScale
        loadTask = Task { [weak self] in
            do {
                let image = try await ImagePipeline.image(
                    for: load.url, target: load.request.target, displayScale: scale,
                    keepsInMemory: load.request.keepsInMemory,
                    progress: { [weak self] progress in self?.updateProgress(progress, for: load) }
                )
                guard !Task.isCancelled else { return }
                self?.finish(load, with: image)
            } catch {
                guard !Task.isCancelled else { return }
                self?.fail(load, reason: ReaderImageFailure(error))
            }
        }
    }

    private func cancelLoad() {
        loadTask?.cancel()
        loadTask = nil
        loading = nil
    }

    private func updateProgress(_ progress: ImageLoadProgress, for load: Load) {
        // `ImageDownloadSession` already applies the 250 ms `ImageLoadProgressGate`; avoid double-gating.
        guard loading == load, shown == nil else { return }
        statusView.setProgress(progress)
    }

    private func finish(_ load: Load, with image: UIImage) {
        guard loading == load else { return }
        loading = nil
        loadTask = nil
        display(image, for: load, animated: shown == nil)
        reportLoaded(load)
        if let latest = request, latest != load.request {
            upgradeIfUseful(from: load, to: latest)
        }
    }

    private func fail(_ load: Load, reason: ReaderImageFailure?) {
        guard loading == load else { return }
        loading = nil
        loadTask = nil
        guard shown == nil else { return }
        content = .imageFailed(reason)
        statusView.setFailureReason(reason?.text)
        showStatus(.failed)
        delegate?.pageView(self, didFailToLoadImageFor: reason)
    }

    private func reportLoaded(_ load: Load) {
        guard shown == load, let image = imageView.image else { return }
        delegate?.pageView(self, didLoadImageWithPixelSize: image.pixelSize)
    }

    // MARK: Display

    private func display(_ image: UIImage, for load: Load, animated: Bool) {
        let isUpgrade = shown?.url == load.url
        shown = load
        imageView.image = image
        showImage()
        if animated {
            statusView.isHidden = false
            imageView.alpha = 0
            UIView.animate(withDuration: 0.2, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.imageView.alpha = 1
            } completion: { [weak self] _ in
                guard let self, shown != nil else { return }
                statusView.isHidden = true
            }
        }
        if !isUpgrade { analyzeShownImage() }
        translationImageDidChange(animated: animated)
    }

    private func showImage() {
        imageView.isHidden = false
        statusView.isHidden = true
        statusView.pause()
        updateGIFPlayback()
    }

    private func updateGIFPlayback() {
        guard imageView.isAnimatedGIF else { return }
        if isOnScreen, window != nil, !imageView.isHidden {
            if !imageView.isAnimating { imageView.startAnimating() }
        } else if imageView.isAnimating {
            imageView.stopAnimating()
        }
    }

    private func showStatus(_ mode: ReaderPageStatusView.Mode) {
        if mode != .loading { cancelLoad() }
        clearImage()
        statusView.isHidden = false
        statusView.setMode(mode)
    }

    private func clearImage() {
        guard shown != nil || !imageView.isHidden else { return }
        shown = nil
        imageView.layer.removeAllAnimations()
        imageView.alpha = 1
        imageView.clear()
        imageView.isHidden = true
        liveText?.clear()
        translationImageDidChange(animated: false)
    }

    private func analyzeShownImage() {
        guard isLiveTextEnabled, shown != nil, let image = imageView.image, !imageView.isAnimatedGIF else { return }
        if liveText == nil {
            liveText = ReaderLiveText(imageView: imageView)
            liveText?.isSuspended = isLiveTextSuspended
        }
        liveText?.analyze(image)
    }
}

// MARK: - UIContextMenuInteractionDelegate

extension ReaderPageView: UIContextMenuInteractionDelegate {
    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard page > 0, showsImage, !liveTextWantsTouch(at: location),
              let menu = delegate?.contextMenu(for: self)
        else {
            return nil
        }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in menu }
    }
}
