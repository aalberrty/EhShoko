import CoreGraphics
import EhFeatures
import ImageIO
import UIKit
import UniformTypeIdentifiers
#if DEBUG || HARNESS
import Synchronization
#endif

// MARK: - GIF Association & UIImage Helpers

private nonisolated final class AssociationToken: Sendable {}

private nonisolated enum GIFAssociation {
    static let token = AssociationToken()
    static var key: UnsafeRawPointer { UnsafeRawPointer(Unmanaged.passUnretained(token).toOpaque()) }
}

nonisolated extension UIImage {
    var pixelSize: CGSize { CGSize(width: size.width * scale, height: size.height * scale) }

    /// Original GIF bytes attached to frame 0 of an animated GIF for `AnimatedGIFImageView`.
    var animatedGIFData: Data? {
        get { objc_getAssociatedObject(self, GIFAssociation.key) as? Data }
        set { objc_setAssociatedObject(self, GIFAssociation.key, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }

    var isAnimatedGIF: Bool { animatedGIFData != nil }

    var estimatedMemoryCost: Int {
        let pixels = cgImage.map { $0.bytesPerRow * $0.height }
            ?? Int(size.width * scale * size.height * scale * 4)
        return max(pixels + (animatedGIFData?.count ?? 0), 1)
    }
}

// MARK: - ImageDecoding

/// Pure CoreGraphics / ImageIO decoding primitives. Always call off the main actor.
nonisolated enum ImageDecoding {
    static func source(from data: Data) -> CGImageSource? {
        CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
    }

    static func source(fromFileAt url: URL) -> CGImageSource? {
        CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
    }

    static func headerInfo(of source: CGImageSource) -> (orientedSize: CGSize, orientation: UInt32)? {
        let opts = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, opts) as? [CFString: Any],
              let width = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let height = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
              width > 0, height > 0
        else { return nil }
        let orientation = (props[kCGImagePropertyOrientation] as? NSNumber)?.uint32Value ?? 1
        let oriented = (5...8).contains(orientation)
            ? CGSize(width: height, height: width)
            : CGSize(width: width, height: height)
        return (oriented, orientation)
    }

    static func orientedPixelSize(of source: CGImageSource) -> CGSize? {
        headerInfo(of: source)?.orientedSize
    }

    static func thumbnail(from source: CGImageSource, maxPixelSize: CGFloat) -> CGImage? {
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, maxPixelSize.rounded(.up))
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, opts as CFDictionary)
    }

    static func fullImage(from source: CGImageSource) -> CGImage? {
        CGImageSourceCreateImageAtIndex(
            source, 0, [kCGImageSourceShouldCache: false, kCGImageSourceShouldCacheImmediately: false] as CFDictionary
        )
    }

    static func isOpaque(_ image: CGImage) -> Bool {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: true
        default: false
        }
    }

    /// Renders `crop` of `image` into a standalone bitmap. Opaque sources use `.noneSkipFirst`
    /// (BGRX) so CoreAnimation skips alpha blending.
    static func render(_ image: CGImage, crop: CGRect? = nil, size: CGSize? = nil) -> CGImage? {
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let region = (crop ?? bounds).integral.intersection(bounds)
        guard !region.isNull, region.width >= 1, region.height >= 1,
              let cropped = region == bounds ? image : image.cropping(to: region)
        else { return nil }

        let target = size ?? region.size
        let width = max(1, Int(target.width.rounded()))
        let height = max(1, Int(target.height.rounded()))
        let alpha: CGImageAlphaInfo = isOpaque(cropped) ? .noneSkipFirst : .premultipliedFirst
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: space, bitmapInfo: alpha.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
              )
        else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()
    }

    /// Crops the top 2:3 of a tall webtoon strip without decoding a multi-megabyte full strip.
    static func decodeStripTop(
        from source: CGImageSource, orientedSize: CGSize, orientation: UInt32, factor: CGFloat
    ) -> CGImage? {
        guard let raw = fullImage(from: source) else { return nil }
        let rawW = CGFloat(raw.width)
        let rawH = CGFloat(raw.height)
        let rawCrop: CGRect
        switch orientation {
        case 3, 4:
            let span = min(rawH, (rawW * 1.5).rounded(.up))
            rawCrop = CGRect(x: 0, y: max(0, rawH - span), width: rawW, height: span)
        case 5, 6:
            rawCrop = CGRect(x: 0, y: 0, width: min(rawW, (rawH * 1.5).rounded(.up)), height: rawH)
        case 7, 8:
            let span = min(rawW, (rawH * 1.5).rounded(.up))
            rawCrop = CGRect(x: max(0, rawW - span), y: 0, width: span, height: rawH)
        default:
            rawCrop = CGRect(x: 0, y: 0, width: rawW, height: min(rawH, (rawW * 1.5).rounded(.up)))
        }
        guard let cropped = raw.cropping(to: rawCrop.integral) else { return nil }
        let target = CGSize(
            width: max(1, (orientedSize.width * factor).rounded()),
            height: max(1, (min(orientedSize.height, orientedSize.width * 1.5) * factor).rounded())
        )
        if orientation == 1 { return render(cropped, size: target) }
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        fmt.opaque = isOpaque(cropped)
        let upright = UIImage(cgImage: cropped, scale: 1, orientation: exifOrientation(orientation))
        return UIGraphicsImageRenderer(size: target, format: fmt)
            .image { _ in upright.draw(in: CGRect(origin: .zero, size: target)) }
            .cgImage
    }

    private static func exifOrientation(_ value: UInt32) -> UIImage.Orientation {
        switch value {
        case 2: .upMirrored
        case 3: .down
        case 4: .downMirrored
        case 5: .leftMirrored
        case 6: .right
        case 7: .rightMirrored
        case 8: .left
        default: .up
        }
    }
}

// MARK: - DownsampleProcessor & ImageDecoder

nonisolated struct DownsampleProcessor: Hashable, Sendable {
    enum Mode: String, Hashable, Sendable { case fill, fit }

    static let cover = DownsampleProcessor(
        identifier: "app.ehshoko.cover(250)", pixelSize: CGSize(width: 250, height: 0), cropsStrips: true
    )
    static let preview = DownsampleProcessor(
        identifier: "app.ehshoko.preview(400)", pixelSize: CGSize(width: 400, height: 0)
    )

    let identifier: String
    private let pixelSize: CGSize
    private let mode: Mode
    private let cropsStrips: Bool

    private init(identifier: String, pixelSize: CGSize, mode: Mode = .fill, cropsStrips: Bool = false) {
        self.identifier = identifier
        self.pixelSize = pixelSize
        self.mode = mode
        self.cropsStrips = cropsStrips
    }

    init(size: CGSize, scale: CGFloat, mode: Mode = .fill) {
        let width = (size.width * scale).rounded(.up)
        let height = (size.height * scale).rounded(.up)
        self.init(
            identifier: "app.ehshoko.downsample(\(Int(width))x\(Int(height)),\(mode.rawValue))",
            pixelSize: CGSize(width: width, height: height), mode: mode
        )
    }

    func decode(_ data: Data, displayScale: CGFloat = 1) -> UIImage? {
        guard let source = ImageDecoding.source(from: data),
              let info = ImageDecoding.headerInfo(of: source)
        else { return nil }
        let size = info.orientedSize
        let cgImage: CGImage?
        if cropsStrips, size.height > 0, size.width / size.height < 0.25 {
            let top = CGSize(width: size.width, height: min(size.height, size.width * 1.5))
            cgImage = ImageDecoding.decodeStripTop(
                from: source, orientedSize: size, orientation: info.orientation, factor: scale(for: top)
            )
        } else {
            let maxSide = max(size.width, size.height) * scale(for: size)
            cgImage = ImageDecoding.thumbnail(from: source, maxPixelSize: maxSide)
        }
        guard let cgImage else { return nil }
        #if DEBUG || HARNESS
        if identifier == Self.cover.identifier { CoverDecodeCounter.increment() }
        #endif
        return UIImage(cgImage: cgImage, scale: displayScale, orientation: .up)
    }

    private func scale(for region: CGSize) -> CGFloat {
        guard region.width > 0, region.height > 0, pixelSize.width > 0 else { return 1 }
        let horizontal = pixelSize.width / region.width
        guard pixelSize.height > 0 else { return min(1, horizontal) }
        let vertical = pixelSize.height / region.height
        return min(1, mode == .fill ? max(horizontal, vertical) : min(horizontal, vertical))
    }
}

nonisolated enum ImageDecoder {
    static func decode(_ data: Data, target: ImageDecodeTarget, displayScale: CGFloat) -> UIImage? {
        guard let source = ImageDecoding.source(from: data) else { return nil }
        let count = CGImageSourceGetCount(source)
        guard count > 0 else { return nil }

        if count > 1, CGImageSourceGetType(source) == UTType.gif.identifier as CFString {
            guard let first = CGImageSourceCreateImageAtIndex(
                source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
            ) else { return nil }
            let image = UIImage(cgImage: first, scale: displayScale, orientation: .up)
            image.animatedGIFData = data
            return image
        }

        let size = ImageDecoding.orientedPixelSize(of: source) ?? .zero
        let maxSide = target.longestSide(sourceWidth: Int(size.width), sourceHeight: Int(size.height))
        guard let cgImage = ImageDecoding.thumbnail(from: source, maxPixelSize: CGFloat(maxSide)) else { return nil }
        return UIImage(cgImage: cgImage, scale: displayScale, orientation: .up)
    }

    static func pixelSize(of data: Data) -> CGSize? {
        ImageDecoding.source(from: data).flatMap(ImageDecoding.orientedPixelSize(of:))
    }

    static func pixelSize(ofFileAt url: URL) -> CGSize? {
        ImageDecoding.source(fromFileAt: url).flatMap(ImageDecoding.orientedPixelSize(of:))
    }
}

#if DEBUG || HARNESS
nonisolated enum CoverDecodeCounter {
    private static let count = Atomic<Int>(0)
    static var value: Int { count.load(ordering: .relaxed) }
    static func increment() { count.add(1, ordering: .relaxed) }
}
#endif

// MARK: - Progress

nonisolated struct ImageLoadProgress: Equatable, Sendable {
    var receivedBytes: Int64
    var expectedBytes: Int64

    var fraction: Double {
        guard expectedBytes > 0 else { return 0 }
        return min(max(Double(receivedBytes) / Double(expectedBytes), 0), 1)
    }

    var isComplete: Bool { receivedBytes >= expectedBytes }
}

nonisolated struct ImageLoadProgressGate: Sendable {
    static let interval: Duration = .milliseconds(250)

    private var lastAdmitted: ContinuousClock.Instant?
    private var lastBytes: Int64 = -1

    mutating func admits(_ progress: ImageLoadProgress, now: ContinuousClock.Instant = .now) -> Bool {
        guard progress.receivedBytes != lastBytes else { return false }
        if let lastAdmitted, !progress.isComplete, now - lastAdmitted < Self.interval { return false }
        lastAdmitted = now
        lastBytes = progress.receivedBytes
        return true
    }
}
