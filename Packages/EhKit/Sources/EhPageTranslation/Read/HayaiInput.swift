import Foundation

/// The size Hayai OCR reads a crop at, as the publisher's `inference_onnx.py` chooses it: a
/// patch budget (128, 192, 256 or 384 patches of 16 × 16 pixels) from the crop's shape and how
/// far it would be enlarged, then the NaFlex size, the crop scaled with its shape kept to as
/// many whole patches as the budget allows. The model has one prefill function a budget.
///
/// Ported value for value from the research's reader, which read all 316 truth crops as the
/// publisher's ONNX files do.
struct HayaiInput: Sendable, Equatable {
    static let budgets = [128, 192, 256, 384]
    static let patch = 16
    static let minimumPatches = 64
    static let maximumScale = 4.0

    /// The patches the model is given for this crop; the rest of them are padding.
    var budget: Int
    /// The crop's size once scaled, a whole number of patches each way.
    var width: Int
    var height: Int

    var rows: Int { height / Self.patch }
    var columns: Int { width / Self.patch }

    init(budget: Int, width: Int, height: Int) {
        self.budget = budget
        self.width = width
        self.height = height
    }

    /// The input for a crop of `width` × `height` pixels.
    init(cropWidth width: Int, cropHeight height: Int) {
        let budget = Self.budget(width: width, height: height)
        let size = Self.size(width: width, height: height, budget: budget)
        self.init(budget: budget, width: size.width, height: size.height)
    }

    /// `_naflex_target_size`: the largest scale up to 4 at which the scaled crop's patches fit
    /// the budget, by bisection; a crop that still has fewer than 64 patches then grows until
    /// it has 64, or the budget when that is smaller.
    static func size(width: Int, height: Int, budget: Int) -> (width: Int, height: Int) {
        let side = Double(patch)
        func scaled(_ scale: Double) -> (height: Int, width: Int) {
            (
                max(patch, Int((Double(height) * scale / side).rounded(.up)) * patch),
                max(patch, Int((Double(width) * scale / side).rounded(.up)) * patch)
            )
        }
        func largestScale(from low: Double, to high: Double, patches limit: Int) -> Double {
            var (low, high) = (low, high)
            while high - low >= 1e-5 {
                let middle = 0.5 * (low + high)
                let size = scaled(middle)
                if (size.height / patch) * (size.width / patch) <= limit { low = middle } else { high = middle }
            }
            return low
        }
        let fitting = largestScale(from: 1e-5, to: maximumScale, patches: budget)
        var size = scaled(fitting)
        if (size.height / patch) * (size.width / patch) < minimumPatches {
            size = scaled(largestScale(from: fitting, to: 100, patches: min(minimumPatches, budget)))
        }
        return (size.width, size.height)
    }

    /// `_select_best_max_patches`: the smallest budget that keeps a crop's text large enough,
    /// by its shape (upright, square or wide) and how much each budget would enlarge it.
    static func budget(width: Int, height: Int) -> Int {
        var patches: [Int: Int] = [:], scales: [Int: Double] = [:]
        for budget in budgets {
            let size = size(width: width, height: height, budget: budget)
            patches[budget] = (size.height / patch) * (size.width / patch)
            scales[budget] = min(Double(size.height) / Double(max(1, height)), Double(size.width) / Double(max(1, width)))
        }
        let count = { (budget: Int) in patches[budget] ?? 0 }
        let scale = { (budget: Int) in scales[budget] ?? 0 }
        if count(128) == count(384) { return 128 }
        let h = Double(max(1, height)), w = Double(max(1, width))
        let aspect = max(h, w) / min(h, w), wideness = w / h
        let isSquare = (0.77...1.30).contains(wideness), isWide = wideness > 1.30
        if !isSquare {
            if !isWide && scale(128) >= 1.65 && aspect < 3.8 { return 128 }
            if isWide && scale(128) >= 2.35 && aspect < 3.2 { return 128 }
        }
        if count(384) > count(256) {
            let s256 = scale(256)
            if s256 < 1.28 || (isSquare && s256 < 2.20) || (isWide && s256 < 1.45)
                || (aspect >= 3.8 && s256 < 1.75) || (aspect >= 5.0 && s256 < 2.20) {
                return 384
            }
        }
        if count(192) == count(128) { return 128 }
        if count(256) == count(192) { return 192 }
        if !isSquare {
            if !isWide && scale(192) >= 1.55 && aspect < 3.6 { return 192 }
            if isWide && scale(192) >= 1.85 && aspect < 3.0 { return 192 }
        }
        return 256
    }
}
