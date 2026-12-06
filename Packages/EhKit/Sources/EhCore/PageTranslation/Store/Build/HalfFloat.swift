/// Rounding to IEEE 16-bit floats, done on the bits.
///
/// A built model must be the catalog's bytes, so this rounding has to be exactly the
/// converter's: to nearest, ties to even, once. Swift's `Float16` cannot be used: it does not
/// exist on an Intel Mac, where this package is also built and tested. A 64-bit number is
/// rounded straight to 16 bits, never through 32, which could round twice.
///
/// A NaN keeps the top ten bits of its payload, and gets the lowest bit when those are all
/// zero, as NumPy does: the result is then NumPy's for every pattern there is.
enum HalfFloat {
    static func bits(_ value: Float) -> UInt16 {
        bits(float32: value.bitPattern)
    }

    /// The 16-bit pattern nearest to the 32-bit float with this pattern.
    @inline(__always)
    static func bits(float32 pattern: UInt32) -> UInt16 {
        let sign = UInt16(truncatingIfNeeded: pattern >> 16) & 0x8000
        let exponent = Int((pattern >> 23) & 0xFF)
        let fraction = UInt64(pattern & 0x7F_FFFF)
        if exponent == 0xFF { return sign | special(fraction: fraction, fractionBits: 23) }
        // Zero, and numbers below 2^-126, which are far below half of the smallest 16-bit one.
        if exponent == 0 { return sign }
        return sign | rounded(exponent: exponent - 127, significand: fraction | 1 << 23, fractionBits: 23)
    }

    static func bits(_ value: Double) -> UInt16 {
        let pattern = value.bitPattern
        let sign = UInt16(truncatingIfNeeded: pattern >> 48) & 0x8000
        let exponent = Int((pattern >> 52) & 0x7FF)
        let fraction = pattern & 0xF_FFFF_FFFF_FFFF
        if exponent == 0x7FF { return sign | special(fraction: fraction, fractionBits: 52) }
        if exponent == 0 { return sign }
        return sign | rounded(exponent: exponent - 1023, significand: fraction | 1 << 52, fractionBits: 52)
    }

    /// Infinity or a NaN, without its sign.
    @inline(__always)
    private static func special(fraction: UInt64, fractionBits: Int) -> UInt16 {
        guard fraction != 0 else { return 0x7C00 }
        let payload = UInt16(truncatingIfNeeded: fraction >> UInt64(fractionBits - 10))
        return 0x7C00 | (payload == 0 ? 1 : payload)
    }

    /// A normal number `significand × 2^(exponent − fractionBits)`, whose significand has its
    /// leading one at bit `fractionBits`, without its sign.
    @inline(__always)
    private static func rounded(exponent: Int, significand: UInt64, fractionBits: Int) -> UInt16 {
        if exponent > 15 { return 0x7C00 }
        // A 16-bit float keeps eleven bits of a number from 2^-14 up. Below that its step
        // stays 2^-24, so one bit fewer is kept for each power of two.
        let shift = fractionBits - 10 + max(0, -14 - exponent)
        guard shift < 64 else { return 0 }
        let kept = significand >> UInt64(shift)
        let rest = significand & ((UInt64(1) << UInt64(shift)) - 1)
        let tie = UInt64(1) << UInt64(shift - 1)
        let quotient = kept + ((rest > tie || (rest == tie && kept & 1 == 1)) ? 1 : 0)
        // From 2^-14 up the quotient holds the leading one at bit 10, which is one step of the
        // exponent field: adding it there is right, also when rounding carried into the next
        // power of two, or past the largest number into infinity.
        let field = exponent >= -14 ? UInt64(exponent + 14) << 10 : 0
        return UInt16(truncatingIfNeeded: field + quotient)
    }
}
