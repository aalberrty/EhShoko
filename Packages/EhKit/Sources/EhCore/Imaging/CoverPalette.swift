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

    private struct Bucket {
        var key: UInt16
        var count: UInt32 = 0
        var redSum: UInt32 = 0
        var greenSum: UInt32 = 0
        var blueSum: UInt32 = 0
    }

    private static func rankedColors(fromRGBA pixels: [UInt8]) -> [SIMD3<Double>] {
        guard pixels.count >= 4 else { return [] }
        var buckets = [Bucket]()
        buckets.reserveCapacity(min(pixels.count >> 2, 256))
        // Stack-allocated 8 KB bucket->slot map + dense value-type buckets (zero per-bucket heap allocations).
        withUnsafeTemporaryAllocation(of: UInt16.self, capacity: 4096) { slots in
            slots.initialize(repeating: 0)
            pixels.withUnsafeBufferPointer { buf in
                let limit = buf.count - 3
                var offset = 0
                while offset < limit {
                    let alpha = Int(buf[offset + 3])
                    if alpha > 127 {
                        var red = Int(buf[offset])
                        var green = Int(buf[offset + 1])
                        var blue = Int(buf[offset + 2])
                        if alpha < 255 {
                            // `rgbaPixels` draws premultiplied alpha; un-premultiply so translucency doesn't darken.
                            let half = alpha >> 1
                            red = min((red * 255 + half) / alpha, 255)
                            green = min((green * 255 + half) / alpha, 255)
                            blue = min((blue * 255 + half) / alpha, 255)
                        }
                        let key = (red >> 4) << 8 | (green >> 4) << 4 | (blue >> 4)
                        let slot: Int
                        if slots[key] == 0 {
                            slot = buckets.count
                            slots[key] = UInt16(slot + 1)
                            buckets.append(Bucket(key: UInt16(key)))
                        } else {
                            slot = Int(slots[key] - 1)
                        }
                        buckets[slot].count &+= 1
                        buckets[slot].redSum &+= UInt32(red)
                        buckets[slot].greenSum &+= UInt32(green)
                        buckets[slot].blueSum &+= UInt32(blue)
                    }
                    offset += 4
                }
            }
        }
        buckets.sort { $0.count != $1.count ? $0.count > $1.count : $0.key < $1.key }
        return buckets.map { bucket in
            let inv = 1.0 / (Double(bucket.count) * 255.0)
            return SIMD3(Double(bucket.redSum) * inv, Double(bucket.greenSum) * inv, Double(bucket.blueSum) * inv)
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
