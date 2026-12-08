import XCTest

extension WalkRunner {
    /// How far a target may move while nothing touches it: XCTest's frames are whole points,
    /// and a list that moves by itself moves by tens of them.
    private static let stillness: CGFloat = 2

    /// `Step.staysPut`: an optional slow drag from the middle of the window, then the target's
    /// frame read again and again for `seconds`. Every look is kept, so a failure says how far
    /// and between which places the target went.
    func staysPut(_ target: Target, afterDragging distance: Double, seconds: Double) throws {
        let element = try find(target)
        if distance > 0 {
            let middle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let start = middle.withOffset(CGVector(dx: 0, dy: distance / 2))
            let end = middle.withOffset(CGVector(dx: 0, dy: -distance / 2))
            // Slowly, and held before letting go, so that the finger has no speed left.
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: 300, thenHoldForDuration: 0.4)
        }
        // Whatever the finger set going (a bounce at an end) settles first.
        Thread.sleep(forTimeInterval: 0.6)
        let rest = element.frame
        var lowest = rest.minY, highest = rest.minY, looks = 0
        let deadline = Date(timeIntervalSinceNow: seconds)
        while Date() < deadline {
            let frame = element.frame
            looks += 1
            lowest = min(lowest, frame.minY)
            highest = max(highest, frame.minY)
            Thread.sleep(forTimeInterval: 0.1)
        }
        let moved = max(rest.minY - lowest, highest - rest.minY)
        if moved > Self.stillness {
            throw WalkFailure(step: currentStep, reason: "\(target) moved by itself: it came to rest at y \(Int(rest.minY))"
                + " and went between \(Int(lowest)) and \(Int(highest)) in \(looks) looks over \(Int(seconds)) s")
        }
    }
}
