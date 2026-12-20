import EhFeatures
import ImageIO
import UIKit

/// Native `UIImageView` subclass for animated GIFs driven by a per-GIF `actor` (`GIFDecoder`) + `CADisplayLink`.
/// Keeps at most two frames in memory (current + prefetched next) decoded off the main actor,
/// parses GIF metadata off the main actor, honors `kCGImagePropertyGIFLoopCount`, and throttles
/// `CADisplayLink` frame rate to match the GIF's cadence.
final class AnimatedGIFImageView: UIImageView {
    private var decoder: GIFDecoder?
    private var frameCount = 0
    private var frameIndex = 0
    private var loopCount = 0
    private var completedLoops = 0
    private var delays: [TimeInterval] = []
    private var accumulator: TimeInterval = 0
    private var displayLink: CADisplayLink?
    private var nextFrame: (index: Int, image: UIImage)?
    private var prepareTask: Task<Void, Never>?
    private var prefetchTask: Task<Void, Never>?
    private var frameScale: CGFloat = 1
    private var generation = 0
    private var consecutiveFailures = 0

    private(set) var isAnimatedGIF = false

    private var isOnFinalFrame: Bool {
        loopCount > 0 && frameIndex == frameCount - 1 && completedLoops + 1 >= loopCount
    }

    override var image: UIImage? {
        get { super.image }
        set {
            if let gifData = newValue?.animatedGIFData {
                configureGIF(data: gifData, initialImage: newValue, scale: newValue?.scale ?? 1)
            } else {
                stopGIF()
                super.image = newValue
            }
        }
    }

    override var isHidden: Bool {
        didSet {
            if isHidden {
                stopAnimating()
            } else if window != nil, isAnimatedGIF {
                startAnimating()
            }
        }
    }

    override var isAnimating: Bool {
        displayLink != nil || super.isAnimating
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil, !isHidden, isAnimatedGIF {
            startAnimating()
        } else {
            stopAnimating()
        }
    }

    override func startAnimating() {
        guard decoder != nil, frameCount > 1 else {
            if !isAnimatedGIF { super.startAnimating() }
            return
        }
        guard loopCount == 0 || completedLoops < loopCount, displayLink == nil else { return }
        let link = CADisplayLink(target: DisplayLinkProxy(owner: self), selector: #selector(DisplayLinkProxy.tick(_:)))
        let minDelay = delays.min() ?? 0.1
        let hz = Float(min(max((1.0 / max(minDelay, 1.0 / 60.0)).rounded(.up), 10), 60))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: hz, preferred: hz)
        link.add(to: .main, forMode: .common)
        displayLink = link
        if !isOnFinalFrame { scheduleNextFrame() }
    }

    override func stopAnimating() {
        displayLink?.invalidate()
        displayLink = nil
        prefetchTask?.cancel()
        prefetchTask = nil
        super.stopAnimating()
    }

    func clear() {
        stopGIF()
        super.image = nil
    }

    private func stopGIF() {
        stopAnimating()
        prepareTask?.cancel()
        prepareTask = nil
        generation += 1
        decoder = nil
        frameCount = 0
        frameIndex = 0
        loopCount = 0
        completedLoops = 0
        delays = []
        accumulator = 0
        consecutiveFailures = 0
        nextFrame = nil
        isAnimatedGIF = false
    }

    private func configureGIF(data: Data, initialImage: UIImage?, scale: CGFloat) {
        stopGIF()
        frameScale = max(scale, 1)
        isAnimatedGIF = true
        // Show frame 0 immediately while metadata and delays parse off the main actor.
        super.image = initialImage
        let initialMaxSide = initialImage?.cgImage.map { CGFloat(max($0.width, $0.height)) }
        let gifDecoder = GIFDecoder(data: data, initialMaxPixelSize: initialMaxSide)
        decoder = gifDecoder
        let token = generation
        let targetScale = frameScale
        let needsFirstFrame = initialImage == nil
        prepareTask = Task { [weak self] in
            let metadata = await gifDecoder.prepare(scale: targetScale, needsFirstFrame: needsFirstFrame)
            guard !Task.isCancelled, let self, self.generation == token else { return }
            self.prepareTask = nil
            guard let metadata, metadata.frameCount > 1 else {
                self.isAnimatedGIF = false
                self.decoder = nil
                if let first = metadata?.firstFrame { self.setSuperImage(first) }
                return
            }
            self.frameCount = metadata.frameCount
            self.delays = metadata.delays
            self.loopCount = metadata.loopCount
            if let first = metadata.firstFrame { self.setSuperImage(first) }
            if self.window != nil, !self.isHidden { self.startAnimating() }
        }
    }

    private func setSuperImage(_ image: UIImage?) { super.image = image }

    fileprivate func tick(_ link: CADisplayLink) {
        guard frameCount > 1, !delays.isEmpty else { return }
        let step = min(max(link.targetTimestamp - link.timestamp, 0), 0.25)
        accumulator += step
        let duration = delays[frameIndex]
        guard accumulator >= duration else { return }

        if isOnFinalFrame {
            completedLoops += 1
            stopAnimating()
            return
        }

        let targetIndex = (frameIndex + 1) % frameCount
        guard let ready = nextFrame, ready.index == targetIndex else {
            accumulator = duration
            if prefetchTask == nil { scheduleNextFrame() }
            return
        }
        accumulator = min(accumulator - duration, duration)
        if targetIndex == 0 { completedLoops += 1 }
        frameIndex = targetIndex
        super.image = ready.image
        nextFrame = nil
        if !isOnFinalFrame { scheduleNextFrame() }
    }

    private func scheduleNextFrame() {
        guard let gifDecoder = decoder, frameCount > 1, prefetchTask == nil, !isOnFinalFrame else { return }
        let targetIndex = (frameIndex + 1) % frameCount
        if nextFrame?.index == targetIndex { return }
        let token = generation
        let scale = frameScale
        prefetchTask = Task { [weak self] in
            let decoded = await gifDecoder.decodeFrame(at: targetIndex, scale: scale)
            guard !Task.isCancelled, let self, self.generation == token else { return }
            self.prefetchTask = nil
            if let decoded {
                self.consecutiveFailures = 0
                self.nextFrame = (targetIndex, decoded)
            } else {
                self.consecutiveFailures += 1
                if self.consecutiveFailures >= self.frameCount {
                    self.stopAnimating()
                } else {
                    self.frameIndex = targetIndex
                }
            }
        }
    }
}

private nonisolated struct GIFMetadata: Sendable {
    let frameCount: Int
    let delays: [TimeInterval]
    let loopCount: Int
    let firstFrame: UIImage?
}

/// Serializes all `CGImageSource` metadata reads and frame decodes for one GIF off the main actor.
private actor GIFDecoder {
    private var pendingData: Data?
    private var source: CGImageSource?
    private let initialMaxPixelSize: CGFloat?
    private var maxPixelSize: CGFloat?

    init(data: Data, initialMaxPixelSize: CGFloat?) {
        pendingData = data
        self.initialMaxPixelSize = initialMaxPixelSize
    }

    func prepare(scale: CGFloat, needsFirstFrame: Bool) -> GIFMetadata? {
        if source == nil, let data = pendingData {
            source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
            pendingData = nil
        }
        guard let source else { return nil }
        if let size = ImageDecoding.orientedPixelSize(of: source), size.width > 0, size.height > 0 {
            let exceedsBudget = size.width * size.height > CGFloat(ImageDecodeTarget.defaultPixelBudget)
                || max(size.width, size.height) > CGFloat(ImageDecodeTarget.maximumPixelDimension)
            if exceedsBudget {
                let width = Int(size.width)
                let height = Int(size.height)
                let target = ImageDecodeTarget(pixelWidth: width, pixelHeight: height)
                let budgetSide = CGFloat(target.longestSide(sourceWidth: width, sourceHeight: height))
                maxPixelSize = initialMaxPixelSize.map { min($0, budgetSide) } ?? budgetSide
            }
        }
        let count = CGImageSourceGetCount(source)
        guard count > 0 else { return nil }
        let first = needsFirstFrame ? decodeFrame(at: 0, scale: scale) : nil
        guard count > 1 else {
            return GIFMetadata(frameCount: count, delays: [], loopCount: 0, firstFrame: first)
        }
        let delays = (0..<count).map { Self.frameDelay(in: source, at: $0) }
        let loopCount = Self.gifLoopCount(in: source)
        return GIFMetadata(frameCount: count, delays: delays, loopCount: loopCount, firstFrame: first)
    }

    func decodeFrame(at index: Int, scale: CGFloat) -> UIImage? {
        guard let source else { return nil }
        let cgImage: CGImage?
        if let maxPixelSize {
            let opts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: max(1, maxPixelSize.rounded(.up))
            ]
            cgImage = CGImageSourceCreateThumbnailAtIndex(source, index, opts as CFDictionary)
        } else {
            cgImage = CGImageSourceCreateImageAtIndex(
                source, index, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
            )
        }
        guard let cgImage else { return nil }
        return UIImage(cgImage: cgImage, scale: scale, orientation: .up)
    }

    private static func frameDelay(in source: CGImageSource, at index: Int) -> TimeInterval {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
              let gif = props[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        else { return 0.1 }
        let raw = (gif[kCGImagePropertyGIFUnclampedDelayTime] as? Double)
            ?? (gif[kCGImagePropertyGIFDelayTime] as? Double)
            ?? 0.1
        return raw < 0.011 ? 0.1 : raw
    }

    private static func gifLoopCount(in source: CGImageSource) -> Int {
        guard let props = CGImageSourceCopyProperties(source, nil) as? [CFString: Any],
              let gif = props[kCGImagePropertyGIFDictionary] as? [CFString: Any],
              let count = gif[kCGImagePropertyGIFLoopCount] as? Int
        else { return 0 }
        return max(count, 0)
    }
}

private final class DisplayLinkProxy: NSObject {
    weak var owner: AnimatedGIFImageView?
    init(owner: AnimatedGIFImageView) { self.owner = owner }

    @objc func tick(_ link: CADisplayLink) {
        if let owner { owner.tick(link) } else { link.invalidate() }
    }
}
