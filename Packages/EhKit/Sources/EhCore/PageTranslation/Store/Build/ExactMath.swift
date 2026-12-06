/// Functions a library would give, as fixed sequences of IEEE operations.
///
/// A library's `exp` may differ in the last place from one system to the next (on the Mac
/// that made the first recipe, NumPy's and the C library's already did). These give the same
/// bits everywhere, because additions, multiplications and divisions do, and Swift never
/// fuses a multiplication with an addition by itself. `Scripts/translation_recipe.py` holds
/// the same sequences and proves that they give the package's numbers.
enum ExactMath {
    /// ln 2 in two parts: the high one has trailing zeros, so its product with a small whole
    /// number is exact.
    static let ln2High = Double(bitPattern: 0x3FE6_2E42_FEE0_0000)
    static let ln2Low = Double(bitPattern: 0x3DEA_39EF_3579_3C76)
    static let ln2Inverse = Double(bitPattern: 0x3FF7_1547_652B_82FE)
    static let ln10000 = Double(bitPattern: 0x4022_6BB1_BBB5_5516)
    static let terms = 14
    /// Beyond it the result is that of the limit: far outside what a 16-bit float holds.
    static let limit = 40.0

    /// e to the `argument`: `argument = count × ln 2 + rest`, the series of e to the rest by
    /// Horner's rule, times two to the count. Within about one unit in the last place of the
    /// true value (measured), which is far more than a result rounded to 16 or 32 bits needs.
    static func exp(_ argument: Double) -> Double {
        guard !argument.isNaN else { return argument }
        let clamped = min(max(argument, -limit), limit)
        let count = (clamped * ln2Inverse + 0.5).rounded(.down)
        let rest = (clamped - count * ln2High) - count * ln2Low
        var series = 1.0
        for term in stride(from: terms, through: 1, by: -1) {
            series = 1.0 + rest * series / Double(term)
        }
        return series * Double(sign: .plus, exponent: Int(count), significand: 1)
    }
}
