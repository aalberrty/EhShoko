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

    /// `Step.staysWhere`: the target's frame against the one `Step.remember` kept.
    func staysWhere(_ target: Target, remembered name: String) throws {
        let before = try remembered(as: name).frame
        let now = try find(target).frame
        let moved = max(abs(now.minX - before.minX), abs(now.minY - before.minY))
        if moved > Self.stillness {
            throw WalkFailure(step: currentStep, reason: "\(target) was at \(Int(before.minX)), \(Int(before.minY))"
                + " and is at \(Int(now.minX)), \(Int(now.minY))")
        }
    }

    /// `Step.saysTheSame`: the target's label and value against those `Step.remember` kept.
    func saysTheSame(_ target: Target, remembered name: String) throws {
        let before = try remembered(as: name).text
        let now = Remembered(try find(target)).text
        if now != before {
            throw WalkFailure(step: currentStep, reason: "\(target) said “\(before)” and says “\(now)”")
        }
    }

    private func remembered(as name: String) throws -> Remembered {
        guard let before = remembered[name] else {
            throw WalkFailure(step: currentStep, reason: "nothing was remembered as \(name)")
        }
        return before
    }
}

/// What `Step.remember` keeps of an element.
struct Remembered {
    let frame: CGRect
    /// The label and the value, as VoiceOver would read them.
    let text: String

    @MainActor
    init(_ element: XCUIElement) {
        frame = element.frame
        text = [element.label, element.value as? String ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
