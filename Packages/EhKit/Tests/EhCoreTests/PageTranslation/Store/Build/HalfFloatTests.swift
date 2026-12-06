import Foundation
import Testing
@testable import EhCore

/// Rounding to 16 bits must be the converter's for every number there is: a built model is
/// accepted only when its bytes are the catalog's.
@Suite struct HalfFloatTests {
    private func half(_ pattern: UInt32) -> UInt16 {
        HalfFloat.bits(float32: pattern)
    }

    @Test func numbersA16BitFloatHoldsAreKept() {
        #expect(HalfFloat.bits(Float(0)) == 0x0000)
        #expect(HalfFloat.bits(-Float(0)) == 0x8000)
        #expect(HalfFloat.bits(Float(1)) == 0x3C00)
        #expect(HalfFloat.bits(Float(-2)) == 0xC000)
        #expect(HalfFloat.bits(Float(0.5)) == 0x3800)
        #expect(HalfFloat.bits(Float(65504)) == 0x7BFF)
        #expect(HalfFloat.bits(1.0 + 1.0 / 1024) == 0x3C01)
    }

    /// Halfway between two 16-bit numbers the even one is taken, up or down.
    @Test func aTieGoesToTheEvenNeighbour() {
        // 1 + 1/2048 is halfway between 1 and the next number, 1 + 1/1024.
        #expect(half(0x3F80_1000) == 0x3C00)
        // 1 + 3/2048 is halfway between 0x3C01 and 0x3C02.
        #expect(half(0x3F80_3000) == 0x3C02)
        #expect(HalfFloat.bits(1.0 + 1.0 / 2048) == 0x3C00)
        #expect(HalfFloat.bits(1.0 + 3.0 / 2048) == 0x3C02)
        #expect(HalfFloat.bits(-(1.0 + 3.0 / 2048)) == 0xBC02)
    }

    /// The smallest step past a tie decides it.
    @Test func justOffATieTheNearerNeighbourIsTaken() {
        #expect(half(0x3F80_1001) == 0x3C01)
        #expect(half(0x3F80_2FFF) == 0x3C01)
        #expect(HalfFloat.bits(Double(bitPattern: 0x3FF0_0200_0000_0001)) == 0x3C01)
        #expect(HalfFloat.bits(Double(bitPattern: 0x3FF0_01FF_FFFF_FFFF)) == 0x3C00)
    }

    /// A 64-bit number is rounded once. Through 32 bits this one would first become the tie
    /// 1 + 1/2048 and then go down to 1; it is above the tie and goes up.
    @Test func a64BitNumberIsNotRoundedTwice() {
        let justAboveTheTie = Double(bitPattern: 0x3FF0_0200_0000_0001)

        #expect(Float(justAboveTheTie).bitPattern == 0x3F80_1000)
        #expect(HalfFloat.bits(Float(justAboveTheTie)) == 0x3C00)
        #expect(HalfFloat.bits(justAboveTheTie) == 0x3C01)
    }

    /// Below 2^-14 a 16-bit float's step stays 2^-24.
    @Test func smallNumbersBecomeSubnormalOnes() {
        // 2^-14 is the smallest normal number, and the largest subnormal one is just below.
        #expect(half(0x3880_0000) == 0x0400)
        #expect(half(0x387F_C000) == 0x03FF)
        // Halfway between the largest subnormal number and 2^-14: up, to the even one.
        #expect(half(0x387F_E000) == 0x0400)
        // 2^-24 is the smallest number there is, 2^-25 is halfway to zero and goes to zero.
        #expect(half(0x3380_0000) == 0x0001)
        #expect(half(0x3300_0000) == 0x0000)
        #expect(half(0x3300_0001) == 0x0001)
        // One and a half steps: halfway between one step and two.
        #expect(half(0x33C0_0000) == 0x0002)
        #expect(half(0xB380_0000) == 0x8001)
        #expect(HalfFloat.bits(Double(bitPattern: 0x3E70_0000_0000_0000)) == 0x0001)
        #expect(HalfFloat.bits(Double(bitPattern: 0x3E60_0000_0000_0000)) == 0x0000)
        #expect(HalfFloat.bits(Double(bitPattern: 0x3E60_0000_0000_0001)) == 0x0001)
    }

    @Test func numbersTooSmallBecomeZeroWithTheirSign() {
        #expect(HalfFloat.bits(Float.leastNonzeroMagnitude) == 0x0000)
        #expect(HalfFloat.bits(-Float.leastNormalMagnitude) == 0x8000)
        #expect(HalfFloat.bits(Double.leastNonzeroMagnitude) == 0x0000)
        #expect(HalfFloat.bits(-Double.leastNormalMagnitude) == 0x8000)
        #expect(HalfFloat.bits(1e-30) == 0x0000)
        #expect(HalfFloat.bits(Float(-1e-30)) == 0x8000)
    }

    /// 65504 is the largest 16-bit number; from 65520, halfway to the next power of two, a
    /// number rounds to infinity.
    @Test func numbersTooLargeBecomeInfinity() {
        #expect(HalfFloat.bits(Float(65519)) == 0x7BFF)
        #expect(HalfFloat.bits(Float(65520)) == 0x7C00)
        #expect(HalfFloat.bits(Float(65536)) == 0x7C00)
        #expect(HalfFloat.bits(-Float.greatestFiniteMagnitude) == 0xFC00)
        #expect(HalfFloat.bits(Double(65519.99)) == 0x7BFF)
        #expect(HalfFloat.bits(Double(65520)) == 0x7C00)
        #expect(HalfFloat.bits(Double.greatestFiniteMagnitude) == 0x7C00)
        #expect(HalfFloat.bits(Float.infinity) == 0x7C00)
        #expect(HalfFloat.bits(-Double.infinity) == 0xFC00)
    }

    /// A NaN stays one: the top ten bits of its payload are kept, and the lowest bit is set
    /// when they are all zero, as NumPy does.
    @Test func aNaNStaysANaN() {
        #expect(HalfFloat.bits(Float.nan) == 0x7E00)
        #expect(HalfFloat.bits(Double.nan) == 0x7E00)
        #expect(half(0x7F80_0001) == 0x7C01)
        #expect(half(0xFFC1_2345) == 0xFE09)
        #expect(HalfFloat.bits(Double(bitPattern: 0x7FF0_0000_0000_0001)) == 0x7C01)
    }

    @Test func everyEdgeIsRoundedAsNumPyRoundsIt() {
        let floats = ModelRecipeVectors.floatEdges.map { HalfFloat.bits(float32: $0) }
        let doubles = ModelRecipeVectors.doubleEdges.map { HalfFloat.bits(Double(bitPattern: $0)) }

        #expect(floats == ModelRecipeVectors.floatHalves)
        #expect(doubles == ModelRecipeVectors.doubleHalves)
    }

    /// A sweep over the 32-bit patterns, a prime step apart so every exponent and every
    /// kind of ending is met.
    private var sweep: some Sequence<UInt32> {
        stride(from: UInt32(0), through: UInt32.max - 40_009, by: 40_009)
    }

    /// Every 32-bit float is a 64-bit float, so both ways in must agree. NaNs are left out:
    /// widening one is the processor's, and may change its payload.
    @Test func a32BitNumberRoundsAsThe64BitNumberItIs() {
        var different = 0
        for pattern in sweep {
            let value = Float(bitPattern: pattern)
            if !value.isNaN, HalfFloat.bits(float32: pattern) != HalfFloat.bits(Double(value)) { different += 1 }
        }

        #expect(different == 0)
    }

    /// Every 16-bit number comes back as itself, and the numbers a hair to either side of
    /// it round to it.
    @Test func every16BitNumberIsItsOwnRounding() {
        var different = 0
        for pattern in UInt16.min...UInt16.max where pattern & 0x7C00 != 0x7C00 {
            // The number's value from its bits: (1 or 0).fraction × 2^(exponent − 15 − 10).
            let exponent = Int(pattern >> 10) & 0x1F
            let fraction = Double(pattern & 0x3FF)
            let magnitude = exponent == 0
                ? fraction * 0x1p-24 : (1024 + fraction) * Double(sign: .plus, exponent: exponent - 25, significand: 1)
            let value = pattern & 0x8000 == 0 ? magnitude : -magnitude
            if HalfFloat.bits(value) != pattern || HalfFloat.bits(Float(value)) != pattern { different += 1 }
            guard magnitude > 0 else { continue }
            if HalfFloat.bits(value.nextUp) != pattern || HalfFloat.bits(value.nextDown) != pattern { different += 1 }
        }

        #expect(different == 0)
    }

    #if arch(arm64)
    /// Where the processor has 16-bit floats, its own rounding is the same. An Intel Mac has
    /// none, which is why the rounding is written out.
    @Test func theProcessorRoundsTheSame() {
        var different = 0
        for pattern in sweep {
            let value = Float(bitPattern: pattern)
            guard !value.isNaN else { continue }
            if HalfFloat.bits(value) != Float16(value).bitPattern { different += 1 }
            let wide = Double(value) * 1.000_000_1
            if HalfFloat.bits(wide) != Float16(wide).bitPattern { different += 1 }
        }

        #expect(different == 0)
    }
    #endif
}

/// The fixed-order `exp` must give the same bits as the script's, on every machine.
@Suite struct ExactMathTests {
    @Test func expGivesTheBitsOfTheReference() {
        let results = ModelRecipeVectors.expArguments.map { ExactMath.exp(Double(bitPattern: $0)).bitPattern }

        #expect(results == ModelRecipeVectors.expResults)
    }

    /// To the last place or the one beside it: the system's logarithm may be off by one.
    @Test func theConstantsAreTheNumbersTheyStandFor() {
        let ln2 = Foundation.log(2.0)
        let ln10000 = Foundation.log(10000.0)

        #expect(abs(ExactMath.ln2High + ExactMath.ln2Low - ln2) <= ln2.ulp)
        #expect(abs(ExactMath.ln2Inverse - 1 / ln2) <= (1 / ln2).ulp)
        #expect(abs(ExactMath.ln10000 - ln10000) <= ln10000.ulp)
    }

    /// Within three units in the last place of the system's own `exp`, which is itself
    /// within one of the true value: far more than a result rounded to 16 bits needs.
    @Test func expIsNearTheSystemsOwn() {
        for step in -400...400 {
            let argument = Double(step) / 10
            let exact = ExactMath.exp(argument)
            let system = Foundation.exp(argument)

            #expect(abs(exact - system) <= 3 * system.ulp, "\(argument)")
        }
    }

    @Test func beyondItsLimitExpStaysAtTheLimit() {
        #expect(ExactMath.exp(1000) == ExactMath.exp(40))
        #expect(ExactMath.exp(-.infinity) == ExactMath.exp(-40))
        #expect(ExactMath.exp(.nan).isNaN)
        #expect(HalfFloat.bits(ExactMath.exp(40)) == 0x7C00)
        #expect(HalfFloat.bits(ExactMath.exp(-40)) == 0x0000)
    }
}
