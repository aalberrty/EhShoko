import CoreGraphics
import EhModels

/// Dominant and distinct accent colours of a gallery cover (`CoverPaletteExtractor.colorCount` entries).
public struct CoverPalette: Hashable, Sendable {
    public let colors: [RGBColor]
}

/// Extracts a cover palette from a thumbnail off the main actor.
public enum CoverPaletteExtractor {
    public static let colorCount = 5
    public static let samplePixelSize = CGSize(width: 24, height: 33)

    public static func palette(of image: CGImage) -> CoverPalette? {
        rgbaPixels(of: image).flatMap(palette(fromRGBA:))
    }

    public static func palette(fromRGBA pixels: [UInt8]) -> CoverPalette? {
        let ranked = rankedColors(fromRGBA: pixels)
        guard let dominant = ranked.first else { return nil }
        var picked = [dominant]
        for thresholdSq in [0.09, 0.0225] where picked.count < colorCount {
            for color in ranked where picked.count < colorCount {
                if picked.allSatisfy({ let delta = $0 - color; return (delta * delta).sum() > thresholdSq }) {
                    picked.append(color)
                }
            }
        }
        var sources = picked.count > 1 ? Array(picked.dropFirst()) : picked
        var next = 0
        while picked.count < colorCount {
            let shade = sources[next] * 0.72
            picked.append(shade)
            sources[next] = shade
            next = (next + 1) % sources.count
        }
        return CoverPalette(colors: picked.map { RGBColor(red: $0.x, green: $0.y, blue: $0.z) })
    }

    private static func rankedColors(fromRGBA pixels: [UInt8]) -> [SIMD3<Double>] {
        guard pixels.count >= 4 else { return [] }
        // 8 KB bucket->slot map + dense per-occupied-bucket counts & RGB sums (~12-16 KB vs 160 KB).
        var slots = [UInt16](repeating: 0, count: 4096)
        var touched = [UInt16]()
        var counts = [UInt32]()
        var rgbSums = [UInt32]()
        var offset = 0
        while offset < pixels.count - 3 {
            if pixels[offset + 3] > 127 {
                let red = Int(pixels[offset]), green = Int(pixels[offset + 1]), blue = Int(pixels[offset + 2])
                let bucket = (red >> 4) << 8 | (green >> 4) << 4 | (blue >> 4)
                let slot: Int
                if slots[bucket] == 0 {
                    slot = touched.count
                    slots[bucket] = UInt16(slot + 1)
                    touched.append(UInt16(bucket))
                    counts.append(0)
                    rgbSums.append(contentsOf: [0, 0, 0])
                } else {
                    slot = Int(slots[bucket] - 1)
                }
                counts[slot] &+= 1
                let base = slot * 3
                rgbSums[base] &+= UInt32(red)
                rgbSums[base + 1] &+= UInt32(green)
                rgbSums[base + 2] &+= UInt32(blue)
            }
            offset += 4
        }
        return (0..<touched.count)
            .sorted { counts[$0] != counts[$1] ? counts[$0] > counts[$1] : touched[$0] < touched[$1] }
            .map { slot in
                let inv = 1.0 / (Double(counts[slot]) * 255.0)
                let base = slot * 3
                return SIMD3(
                    Double(rgbSums[base]) * inv, Double(rgbSums[base + 1]) * inv, Double(rgbSums[base + 2]) * inv
                )
            }
    }

    static func rgbaPixels(of image: CGImage) -> [UInt8]? {
        let width = min(image.width, Int(samplePixelSize.width) * 2)
        let height = min(image.height, Int(samplePixelSize.height) * 2)
        guard width > 0, height > 0, let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .low
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? pixels : nil
    }
}
