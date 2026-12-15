@testable import EhFeatures
import Foundation
import Testing

/// Where the Compare line stands for a finger, and how far it may go.
@Suite struct ReaderCompareTrackTests {
    /// A 44 pt handle with 8 pt around it.
    private static let reach: CGFloat = 30

    private func makeTrack(engine: ClosedRange<CGFloat>?, safeArea: ClosedRange<CGFloat>?) -> ReaderCompareTrack {
        var track = ReaderCompareTrack(reach: Self.reach)
        track.engine = engine
        track.safeArea = safeArea
        return track
    }

    /// A phone upright: the safe area reaches both sides.
    private var upright: ReaderCompareTrack { makeTrack(engine: 0...440, safeArea: 0...440) }
    /// The same phone on its side: 62 pt at each end are outside the safe area.
    private var onItsSide: ReaderCompareTrack { makeTrack(engine: 0...956, safeArea: 62...894) }

    @Test func theLineIsWhereTheFingerIs() throws {
        for track in [upright, onItsSide, makeTrack(engine: 120...900, safeArea: 0...1024)] {
            let limits = try #require(track.limits)
            let first = track.position(of: limits.lowerBound)
            let last = track.position(of: limits.upperBound)
            // Every point from one limit to the other, a point at a time.
            for x in stride(from: first, through: last, by: 1) {
                let fraction = try #require(track.fraction(atX: x))
                #expect(abs(track.position(of: fraction) - x) < 0.001)
            }
        }
    }

    @Test func theSafeAreaIsInsideTheFrameOnAPhoneOnItsSide() {
        #expect(upright.leadingInset == 0)
        #expect(upright.trailingInset == 0)
        #expect(onItsSide.leadingInset == 62)
        #expect(onItsSide.trailingInset == 62)
        // A frame narrower than the safe area has none, and so has one not laid out.
        let narrow = makeTrack(engine: 120...900, safeArea: 0...1024)
        #expect(narrow.leadingInset == 0)
        #expect(narrow.trailingInset == 0)
        #expect(makeTrack(engine: nil, safeArea: 62...894).leadingInset == 0)
        #expect(makeTrack(engine: 0...956, safeArea: nil).trailingInset == 0)
    }

    @Test func aFingerMovesTheLineAsFarAsItMoved() throws {
        let track = onItsSide
        let from = try #require(track.fraction(atX: 300))
        let to = try #require(track.fraction(atX: 541.5))
        #expect(abs((to - from) * track.width - 241.5) < 0.001)
    }

    @Test func uprightTheLineStopsWhereTheHandleIsWholeWithItsMargin() throws {
        let limits = try #require(upright.limits)
        #expect(abs(upright.position(of: limits.lowerBound) - 30) < 0.001)
        #expect(abs(upright.position(of: limits.upperBound) - 410) < 0.001)
    }

    @Test func onItsSideTheLineStopsInsideTheSafeArea() throws {
        let track = onItsSide
        let limits = try #require(track.limits)
        #expect(abs(track.position(of: limits.lowerBound) - 92) < 0.001)
        #expect(abs(track.position(of: limits.upperBound) - 864) < 0.001)
    }

    @Test func aFingerPastALimitLeavesTheLineAtTheLimit() throws {
        let track = onItsSide
        let limits = try #require(track.limits)
        #expect(track.fraction(atX: -40) == limits.lowerBound)
        #expect(track.fraction(atX: 91) == limits.lowerBound)
        #expect(track.fraction(atX: 865) == limits.upperBound)
        #expect(track.fraction(atX: 2000) == limits.upperBound)
        // Back inside, the line is under the finger again at once.
        let back = try #require(track.fraction(atX: 500))
        #expect(abs(track.position(of: back) - 500) < 0.001)
    }

    @Test func theLimitsAreInsideTheEngineWhereItIsNarrowerThanTheSafeArea() throws {
        let track = makeTrack(engine: 120...900, safeArea: 0...1024)
        let limits = try #require(track.limits)
        #expect(abs(track.position(of: limits.lowerBound) - 150) < 0.001)
        #expect(abs(track.position(of: limits.upperBound) - 870) < 0.001)
        #expect(track.width == 780)
    }

    @Test func aFractionOutsideTheLimitsIsBroughtInside() throws {
        let track = upright
        let limits = try #require(track.limits)
        #expect(track.clamped(0) == limits.lowerBound)
        #expect(track.clamped(1) == limits.upperBound)
        #expect(track.clamped(0.5) == 0.5)
    }

    @Test func untilItIsLaidOutTheLineDoesNotMove() {
        let track = makeTrack(engine: nil, safeArea: nil)
        #expect(track.limits == nil)
        #expect(track.fraction(atX: 100) == nil)
        #expect(track.clamped(0.5) == nil)
        #expect(track.width == 0)
        #expect(makeTrack(engine: 0...0, safeArea: 0...0).limits == nil)
    }

    @Test func withoutTheSafeAreaTheEngineSidesAreTheLimits() throws {
        let track = makeTrack(engine: 0...440, safeArea: nil)
        let limits = try #require(track.limits)
        #expect(abs(track.position(of: limits.lowerBound) - 30) < 0.001)
    }

    @Test func whereTheHandleHasNoRoomTheLineDoesNotMove() {
        let track = makeTrack(engine: 0...50, safeArea: 0...50)
        #expect(track.limits == nil)
        #expect(track.fraction(atX: 25) == nil)
    }
}
