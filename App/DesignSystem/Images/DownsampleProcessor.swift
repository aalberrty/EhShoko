import Kingfisher
import UIKit
#if DEBUG || HARNESS
import Synchronization
#endif

/// Decodes an image straight to the size it is needed at; nothing is ever upscaled.
///
/// Unlike Kingfisher's `DownsamplingImageProcessor`, a decoded input is redrawn rather than
/// re-encoded to data, and the target can be a width alone.
nonisolated struct DownsampleProcessor: ImageProcessor {
    enum Mode: String, Sendable {
        /// The result covers `pixelSize`; the view crops the overflow.
        case fill
        /// The result fits inside `pixelSize`.
        case fit
    }

    /// Gallery covers, at the size the site sends them. The identifier has no display size in
    /// it, so a cover shown 54 pt wide in one design and 136 pt wide in another is one cache
    /// entry and is decoded once.
    static let cover = DownsampleProcessor(
        identifier: "app.ehshoko.cover(250)", pixelSize: CGSize(width: 250, height: 0), cropsStrips: true
    )
    /// Page previews that are images of their own, shared by every screen like the covers. The
    /// site sends them 100 or 200 px wide.
    static let preview = DownsampleProcessor(
        identifier: "app.ehshoko.preview(400)", pixelSize: CGSize(width: 400, height: 0)
    )

    let identifier: String
    /// A height of 0 limits the width only.
    private let pixelSize: CGSize
    private let mode: Mode
    /// Whether an image narrower than 1:4 (a webtoon's strip) keeps only its top, cut to 2:3.
    private let cropsStrips: Bool

    private init(identifier: String, pixelSize: CGSize, mode: Mode = .fill, cropsStrips: Bool = false) {
        self.identifier = identifier
        self.pixelSize = pixelSize
        self.mode = mode
        self.cropsStrips = cropsStrips
    }

    /// For a view of `size` points on a screen of `scale`.
    init(size: CGSize, scale: CGFloat, mode: Mode = .fill) {
        let width = (size.width * scale).rounded(.up)
        let height = (size.height * scale).rounded(.up)
        self.init(
            identifier: "app.ehshoko.downsample(\(Int(width))x\(Int(height)),\(mode.rawValue))",
            pixelSize: CGSize(width: width, height: height), mode: mode
        )
    }

    func process(item: ImageProcessItem, options: KingfisherParsedOptionsInfo) -> KFCrossPlatformImage? {
        let result: CGImage? = switch item {
        case .data(let data):
            decode(data: data)
        case .image(let image):
            ImageDecoding.uprightCGImage(of: image).flatMap(redraw(image:))
        }
        #if DEBUG || HARNESS
        if result != nil, identifier == Self.cover.identifier {
            CoverDecodeCounter.increment()
        }
        #endif
        return result.map { UIImage(cgImage: $0, scale: options.scaleFactor, orientation: .up) }
    }

    /// The factor that brings `region` down to the target; never above 1.
    private func scale(for region: CGSize) -> CGFloat {
        guard region.width > 0, region.height > 0, pixelSize.width > 0 else { return 1 }
        let horizontal = pixelSize.width / region.width
        guard pixelSize.height > 0 else { return min(1, horizontal) }
        let vertical = pixelSize.height / region.height
        return min(1, mode == .fill ? max(horizontal, vertical) : min(horizontal, vertical))
    }

    /// The part of an image of `size` to keep, or `nil` for all of it.
    private func region(in size: CGSize) -> CGRect? {
        guard cropsStrips, size.height > 0, size.width / size.height < 1 / 4 else { return nil }
        return CGRect(x: 0, y: 0, width: size.width, height: min(size.height, size.width * 3 / 2))
    }

    private func decode(data: Data) -> CGImage? {
        guard let source = ImageDecoding.source(from: data),
              let size = ImageDecoding.orientedPixelSize(of: source)
        else { return nil }
        let region = region(in: size)
        let factor = scale(for: region?.size ?? size)
        // Decode the whole image at the target scale, then crop: never the full-size bitmap.
        guard let decoded = ImageDecoding.thumbnail(
            from: source, maxPixelSize: max(size.width, size.height) * factor
        ) else { return nil }
        guard let region else { return decoded }
        let actual = CGFloat(decoded.width) / size.width
        return ImageDecoding.render(decoded, crop: region.applying(CGAffineTransform(scaleX: actual, y: actual)))
    }

    private func redraw(image: CGImage) -> CGImage? {
        let size = CGSize(width: image.width, height: image.height)
        let region = region(in: size) ?? CGRect(origin: .zero, size: size)
        let factor = scale(for: region.size)
        guard factor < 1 || region.size != size else { return image }
        return ImageDecoding.render(
            image, crop: region, size: CGSize(width: region.width * factor, height: region.height * factor)
        )
    }
}

#if DEBUG || HARNESS
/// How many covers were decoded since the app started, for the harnesses' check that a cover is
/// decoded once. Counted on Kingfisher's processing queue.
nonisolated enum CoverDecodeCounter {
    private static let count = Atomic<Int>(0)

    static var value: Int { count.load(ordering: .relaxed) }

    static func increment() {
        count.add(1, ordering: .relaxed)
    }
}
#endif
