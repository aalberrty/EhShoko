import ImageIO
import UIKit

/// Native `UIImageView` subclass for animated GIFs driven by `CGImageSource` + `CADisplayLink`.
/// Keeps at most two frames in memory (current + prefetched next) decoded off the main actor,
/// and falls back seamlessly to regular `UIImageView` rendering for static images.
final class AnimatedGIFImageView: UIImageView {
    private var source: CGImageSource?
    private var frameCount = 0
    private var frameIndex = 0
    private var delays: [TimeInterval] = []
    private var accumulator: TimeInterval = 0
    private var displayLink: CADisplayLink?
    private var nextFrame: (index: Int, image: UIImage)?
    private var prefetchTask: Task<Void, Never>?
    private var frameScale: CGFloat = 1
    private var generation = 0
    private var consecutiveFailures = 0

    private(set) var isAnimatedGIF = false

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

    /// Directly configures playback from raw GIF data.
    func setGIFData(_ data: Data, scale: CGFloat = 1) {
        configureGIF(data: data, initialImage: nil, scale: scale)
    }

    override func startAnimating() {
        guard source != nil, frameCount > 1 else {
            super.startAnimating()
            return
        }
        guard displayLink == nil else { return }
        let link = CADisplayLink(target: DisplayLinkProxy(owner: self), selector: #selector(DisplayLinkProxy.tick(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
        scheduleNextFrame()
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
        generation += 1
        source = nil
        frameCount = 0
        frameIndex = 0
        delays = []
        accumulator = 0
        consecutiveFailures = 0
        nextFrame = nil
        isAnimatedGIF = false
    }

    private func configureGIF(data: Data, initialImage: UIImage?, scale: CGFloat) {
        stopGIF()
        guard let src = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
        else {
            super.image = initialImage
            return
        }
        let count = CGImageSourceGetCount(src)
        guard count > 1 else {
            super.image = initialImage ?? Self.decodeFrame(from: src, at: 0, scale: scale)
            return
        }
        source = src
        frameCount = count
        frameScale = max(scale, 1)
        delays = (0..<count).map { Self.frameDelay(in: src, at: $0) }
        isAnimatedGIF = true
        super.image = initialImage ?? Self.decodeFrame(from: src, at: 0, scale: frameScale)
        if window != nil, !isHidden {
            startAnimating()
        }
    }

    fileprivate func tick(_ link: CADisplayLink) {
        guard frameCount > 1, !delays.isEmpty else { return }
        let step = min(max(link.targetTimestamp - link.timestamp, 0), 0.25)
        accumulator += step
        let duration = delays[frameIndex]
        guard accumulator >= duration else { return }

        let targetIndex = (frameIndex + 1) % frameCount
        guard let ready = nextFrame, ready.index == targetIndex else {
            accumulator = duration
            if prefetchTask == nil { scheduleNextFrame() }
            return
        }
        accumulator = min(accumulator - duration, duration)
        frameIndex = targetIndex
        super.image = ready.image
        nextFrame = nil
        scheduleNextFrame()
    }

    private func scheduleNextFrame() {
        guard let src = source, frameCount > 1, prefetchTask == nil else { return }
        let targetIndex = (frameIndex + 1) % frameCount
        if nextFrame?.index == targetIndex { return }
        let token = generation
        let scale = frameScale
        let box = SendableImageSource(raw: src)
        prefetchTask = Task { [weak self] in
            let decoded = await Self.decodeFrameAsync(box, at: targetIndex, scale: scale)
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

    @concurrent
    nonisolated private static func decodeFrameAsync(
        _ box: SendableImageSource, at index: Int, scale: CGFloat
    ) async -> UIImage? {
        decodeFrame(from: box.raw, at: index, scale: scale)
    }

    nonisolated private static func decodeFrame(from source: CGImageSource, at index: Int, scale: CGFloat) -> UIImage? {
        guard let cgImage = CGImageSourceCreateImageAtIndex(
            source, index, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        ) else { return nil }
        return UIImage(cgImage: cgImage, scale: scale, orientation: .up)
    }

    nonisolated private static func frameDelay(in source: CGImageSource, at index: Int) -> TimeInterval {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
              let gif = props[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        else { return 0.1 }
        let raw = (gif[kCGImagePropertyGIFUnclampedDelayTime] as? Double)
            ?? (gif[kCGImagePropertyGIFDelayTime] as? Double)
            ?? 0.1
        return raw < 0.011 ? 0.1 : raw
    }
}

private nonisolated final class SendableImageSource: @unchecked Sendable {
    let raw: CGImageSource
    init(raw: CGImageSource) { self.raw = raw }
}

private final class DisplayLinkProxy: NSObject {
    weak var owner: AnimatedGIFImageView?
    init(owner: AnimatedGIFImageView) { self.owner = owner }

    @objc func tick(_ link: CADisplayLink) {
        if let owner {
            owner.tick(link)
        } else {
            link.invalidate()
        }
    }
}
