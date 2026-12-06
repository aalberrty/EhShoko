import XCTest

/// Compare's handle under a finger (`translation-wipe-wall`, `translation-wipe-ledger`): the
/// real handle is taken by a synthesized finger and dragged, and where it stands afterwards
/// is compared with where the finger stopped. Shelf has no Compare.
///
/// One launch for each reading direction (left to right, right to left, the vertical strip);
/// in each, upright and on the side:
///
/// - the finger stops at several places across the screen: the handle's centre is under it,
///   within `WipeDrags.tolerance` points;
/// - the finger goes to either edge of the screen, and from one edge to the other in one drag:
///   the handle stops whole, 8 pt inside the safe area (clear of the sensor housing), and
///   that limit is reached;
/// - on the way there, at every layout of the handle while the finger moved, the handle stood
///   where the finger asked for it and never went back while the finger went on: the app's
///   probe says so after each drag (`ReaderWipeProbe`, `-ReaderWipeProbe YES`). A handle that
///   stands in two places on alternate frames looks like two handles and rests like one;
/// - a finger that comes down beside the handle's middle, anywhere in the 44 pt square around it, takes
///   it, and the handle keeps its distance from the finger;
/// - at each limit the label the line has reached is gone and the other one is there;
/// - there is one handle, before and after every drag, and no drag turns the page or shows or
///   hides the controls; a tap on the handle does neither;
/// - zoomed in, with the controls hidden, and in Ledger with the sheet pulled up.
///
/// The harness's sweep (`-ReaderHarnessModes compare`) moves the engine's line by script and
/// never touches the handle, which is how a handle that did not follow a finger passed it.
extension TranslationWalks {
    static let wipeIDs = [Style.wall, .ledger].map { "translation-wipe-\($0.rawValue)" }
    /// Compare's handle: one adjustable element.
    static let wipeHandle = Target.label("Compare original and translation")

    private struct Direction {
        var name: String
        /// `ReadingDirection`'s raw value.
        var setting: Int
        var isPaged: Bool
    }

    private static let directions = [
        Direction(name: "left to right", setting: 2, isPaged: true),
        Direction(name: "right to left", setting: 1, isPaged: true),
        Direction(name: "vertical", setting: 0, isPaged: false),
    ]

    static func wipe(id: String, style: Style, environment: WalkEnvironment) -> Walk {
        var steps: [Step] = []
        for direction in directions {
            var group: [Step] = open(
                style, script: "translates",
                extra: ["-settings.readingDirection", "<integer>\(direction.setting)</integer>", "-ReaderWipeProbe", "YES"]
            )
            group += press()
            group += [.tap(compare), .pause(seconds: 2), .wait(wipeHandle)]
            group.append(.group("upright", across(turned: false) + beside + undisturbed(direction, style)))
            group.append(.group("zoomed", zoomed))
            group.append(.group("controls hidden", hidden(style)))
            if style == .ledger {
                group.append(.group("sheet pulled up", pulledUp))
            }
            group += [.turn(.landscapeLeft), .pause(seconds: 2), .wait(wipeHandle)]
            group.append(.group("on the side", across(turned: true) + beside))
            group += [.turn(.portrait), .pause(seconds: 1.5)]
            steps.append(.group(direction.name, group))
        }
        return Walk(
            id: id, title: "Compare's handle under a finger in the \(style.name) reader",
            launch: launch(environment, style, large: false) + ["-settings.enablesLandscape", "<true/>"],
            steps: steps
        )
    }

    private static func drag(to x: Double, velocity: Double = 600) -> Step {
        .check("drag the handle to \(Int((x * 100).rounded())) % of the width") { runner in
            try WipeDrags(runner).drag(toFraction: x, velocity: velocity)
        }
    }

    /// The finger stops at four places, then goes to each edge, from one edge to the other in
    /// one fast drag, and back to the middle.
    private static func across(turned: Bool) -> [Step] {
        let shot = turned ? "side" : "upright"
        return [
            drag(to: 0.3), drag(to: 0.72), drag(to: 0.55, velocity: 150), drag(to: 0.18, velocity: 1800),
            drag(to: 0), labels(original: false, translated: true), .screenshot("\(shot)-leading-end"),
            drag(to: 1, velocity: 1200), labels(original: true, translated: false), .screenshot("\(shot)-trailing-end"),
            drag(to: 0, velocity: 1200), drag(to: 0.5), labels(original: true, translated: true),
        ]
    }

    /// The two labels that name the sides: the one the line has reached is gone, so that it
    /// never names the wrong side, upright and on the side.
    private static func labels(original: Bool, translated: Bool) -> Step {
        .check("the label the line reached is gone, the other is there") { runner in
            try WipeDrags(runner).label("reader.wipe.original", isThere: original)
            try WipeDrags(runner).label("reader.wipe.translated", isThere: translated)
        }
    }

    /// A finger beside the handle's middle: inside the circle, and in the corners of its 44 pt
    /// square, which are outside the circle.
    private static let beside: [Step] = [
        (dx: 14.0, dy: 0.0, by: 70.0), (dx: -20.0, dy: 20.0, by: -90.0), (dx: 20.0, dy: -20.0, by: 20.0),
    ].map { grip in
        Step.check("take the handle \(Int(grip.dx)), \(Int(grip.dy)) pt from its middle and drag by \(Int(grip.by))") { runner in
            try WipeDrags(runner).drag(by: grip.by, grip: CGVector(dx: grip.dx, dy: grip.dy))
        }
    }

    /// The drags above turned no page and left the controls showing; a tap on the handle does
    /// neither; away from the handle a tap and a swipe do what they did before.
    private static func undisturbed(_ direction: Direction, _ style: Style) -> [Step] {
        var steps: [Step] = [
            .expect(page(103)), controls(style, show: true),
            .check("tap the handle") { runner in try WipeDrags(runner).tap() },
            .pause(seconds: 1), controls(style, show: true), .expect(page(103)),
        ]
        if direction.isPaged {
            // A swipe on the page above the handle turns it, as without Compare.
            let forward: Step.Direction = direction.setting == 2 ? .left : .right
            let back: Step.Direction = direction.setting == 2 ? .right : .left
            steps += [
                swipePage(forward), .pause(seconds: 1.5), .expect(page(104)), .wait(wipeHandle),
                swipePage(back), .pause(seconds: 1.5), .expect(page(103)),
            ]
        }
        return steps
    }

    /// The page's position as Wall's capsule and Ledger's resting row say it.
    private static func page(_ number: Int) -> Target {
        Target(matches: [.labelPrefix("Page \(number) of ")])
    }

    /// A finger across the upper part of the page, clear of the handle in the middle.
    private static func swipePage(_ direction: Step.Direction) -> Step {
        .check("swipe the page \(direction.rawValue)") { runner in
            let from = direction == .left ? 0.8 : 0.2
            let start = runner.app.coordinate(withNormalizedOffset: CGVector(dx: from, dy: 0.28))
            let end = runner.app.coordinate(withNormalizedOffset: CGVector(dx: 1 - from, dy: 0.28))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: 1500, thenHoldForDuration: 0.05)
        }
    }

    private static let zoomed: [Step] = [
        doubleTapPage, .pause(seconds: 1.5), .screenshot("zoomed"),
        drag(to: 0.25), drag(to: 0.8), drag(to: 0.5),
        doubleTapPage, .pause(seconds: 1.5),
    ]

    private static let doubleTapPage = Step.check("double-tap the page") { runner in
        runner.app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.28)).doubleTap()
    }

    /// The wipe stays while the controls hide; a drag of its handle does not bring them back.
    private static func hidden(_ style: Style) -> [Step] {
        [
            .tapPoint(x: 0.5, y: 0.28), controls(style, show: false),
            drag(to: 0.3), drag(to: 0.7), drag(to: 0), drag(to: 1), drag(to: 0.5),
            .pause(seconds: 1), controls(style, show: false),
            .tapPoint(x: 0.5, y: 0.28), controls(style, show: true),
        ]
    }

    private static func controls(_ style: Style, show: Bool) -> Step {
        .check(show ? "the controls show" : "the controls are hidden") { runner in
            try WipeDrags(runner).controls(show: show, in: style)
        }
    }

    /// Ledger's sheet at its open height: the handle stands in the part of the page above it.
    private static let pulledUp: [Step] = [
        .tap(grabber), .pause(seconds: 2), .wait(wipeHandle), .screenshot("sheet-pulled-up"),
        drag(to: 0.3), drag(to: 0.72), drag(to: 0), drag(to: 1), drag(to: 0.5),
        .tap(grabber), .pause(seconds: 1.5),
    ]
}

/// Drags of Compare's handle by a finger, each compared with where the handle went.
@MainActor
struct WipeDrags {
    /// How far the handle's centre may be from where it belongs, in points.
    static let tolerance: CGFloat = 2
    /// The handle is a circle of this size, and stops `margin` inside the safe area's sides.
    static let size: CGFloat = 44
    static let margin: CGFloat = 8
    static let probeIdentifier = "reader.wipe.probe"

    let runner: WalkRunner

    init(_ runner: WalkRunner) {
        self.runner = runner
    }

    private var app: XCUIApplication { runner.app }

    /// The handles on screen: there must be one.
    private func one() throws -> XCUIElement {
        let found = TranslationWalks.wipeHandle.query(in: app).allElementsBoundByIndex.filter { !$0.frame.isEmpty }
        guard found.count == 1, let handle = found.first else {
            throw runner.failure("\(found.count) handles on screen: " + found.map { Self.text($0.frame) }.joined(separator: "; "))
        }
        return handle
    }

    /// Where the handle's centre may stand. The reader's Close is `Screens.readerCloseInTree`,
    /// 16 pt inside the safe area's leading side, whether the controls show or not; the safe
    /// area is as wide on the other side.
    private func limits() throws -> ClosedRange<CGFloat> {
        let close = Screens.readerCloseInTree.element(in: app)
        guard close.exists, !close.frame.isEmpty else {
            throw runner.failure("the reader's Close is not in the tree, so the safe area is unknown")
        }
        let inset = max(close.frame.minX - 16, 0) + Self.margin + Self.size / 2
        return inset...(app.frame.width - inset)
    }

    /// A finger down on the handle's centre that moves to `fraction` of the window's width,
    /// stops and lifts.
    func drag(toFraction fraction: Double, velocity: Double = 600) throws {
        let frame = try one().frame
        let x = min(max(app.frame.width * fraction, 1), app.frame.width - 1)
        try drag(from: CGPoint(x: frame.midX, y: frame.midY), toX: x, handle: frame, velocity: velocity)
    }

    /// A finger down `grip` from the handle's centre that moves by `distance` points, stops
    /// and lifts: the handle keeps its distance from the finger.
    func drag(by distance: Double, grip: CGVector) throws {
        let frame = try one().frame
        let start = CGPoint(x: frame.midX + grip.dx, y: frame.midY + grip.dy)
        try drag(from: start, toX: start.x + distance, handle: frame, velocity: 600)
    }

    func tap() throws {
        let frame = try one().frame
        point(CGPoint(x: frame.midX, y: frame.midY)).tap()
    }

    /// Waits until one of the wipe's two labels is in the tree, or out of it.
    func label(_ identifier: String, isThere: Bool) throws {
        let label = app.descendants(matching: .any).matching(identifier: identifier).firstMatch
        let deadline = Date(timeIntervalSinceNow: 3)
        while label.exists != isThere {
            guard Date() < deadline else {
                throw runner.failure("#\(identifier) is \(isThere ? "not there" : "still there")")
            }
            Thread.sleep(forTimeInterval: 0.25)
        }
    }

    /// Waits until the reader's controls show, or are hidden. A hidden control stays in the
    /// tree, and XCTest calls it hittable wherever nothing else lies under it: in the bands
    /// above and below a page that does not fill the screen, which is where Close and Wall's
    /// pill are. So this asks what cannot be mistaken: Ledger's sheet is presented only while
    /// its controls show, and Wall's Close slides up out of the safe area as it hides (the
    /// probe's element is at the safe area's top).
    func controls(show: Bool, in style: Style) throws {
        let deadline = Date(timeIntervalSinceNow: 5)
        while true {
            if try controlsShow(in: style) == show { return }
            guard Date() < deadline else {
                throw runner.failure(show ? "the controls did not show" : "the controls were still showing")
            }
            Thread.sleep(forTimeInterval: 0.25)
        }
    }

    private func controlsShow(in style: Style) throws -> Bool {
        if style == .ledger {
            return TranslationWalks.grabber.element(in: app).exists
        }
        let close = Screens.readerCloseInTree.element(in: app)
        let top = app.descendants(matching: .any).matching(identifier: Self.probeIdentifier).firstMatch
        guard close.exists, top.exists else {
            throw runner.failure("the reader's Close or the wipe's probe is not in the tree")
        }
        return close.frame.minY >= top.frame.minY
    }

    /// What the app's probe said after the last drag: "drag 3: 41 moves, worst 0.0 pt, 0 reversals".
    private struct Probe {
        var drags = 0
        var moves = 0
        var worst = 0.0
        var reversals = 0
        var text = ""

        init(_ text: String) {
            self.text = text
            let numbers = text.split(whereSeparator: { !($0.isNumber || $0 == ".") }).compactMap { Double($0) }
            guard numbers.count == 4 else {
                drags = Int(numbers.first ?? 0)
                return
            }
            drags = Int(numbers[0])
            moves = Int(numbers[1])
            worst = numbers[2]
            reversals = Int(numbers[3])
        }
    }

    private func probe() throws -> Probe {
        let element = app.descendants(matching: .any).matching(identifier: Self.probeIdentifier).firstMatch
        guard element.exists, let value = element.value as? String else {
            throw runner.failure("the wipe's probe is not in the tree (launch with -ReaderWipeProbe YES)")
        }
        return Probe(value)
    }

    private func drag(from start: CGPoint, toX x: CGFloat, handle before: CGRect, velocity: Double) throws {
        let limits = try limits()
        let dragsBefore = try probe().drags
        point(start).press(
            forDuration: 0.15, thenDragTo: point(CGPoint(x: x, y: start.y)),
            withVelocity: XCUIGestureVelocity(rawValue: velocity), thenHoldForDuration: 0.4
        )
        let after = try one().frame
        let wanted = min(max(x - (start.x - before.midX), limits.lowerBound), limits.upperBound)
        let off = after.midX - wanted
        let line = String(
            format: "finger %.1f → %.1f, handle %.1f → %.1f, belongs at %.1f (limits %.1f…%.1f): %.1f pt off",
            start.x, x, before.midX, after.midX, wanted, limits.lowerBound, limits.upperBound, off
        )
        let probe = try probe()
        runner.note(line + "; on the way: " + probe.text)
        guard abs(off) <= Self.tolerance else { throw runner.failure(line) }
        guard probe.drags == dragsBefore + 1, probe.moves >= 2 else {
            throw runner.failure("the handle did not take the finger's drag (probe before: drag \(dragsBefore); after: \(probe.text))")
        }
        guard probe.worst <= Double(Self.tolerance), probe.reversals == 0 else {
            throw runner.failure("on the way the handle left the finger: \(probe.text) (allowed \(Self.tolerance) pt, no reversal)")
        }
        guard after.midX - Self.size / 2 >= 0, after.midX + Self.size / 2 <= app.frame.width else {
            throw runner.failure("the handle is not whole on the screen: \(Self.text(after))")
        }
    }

    private func point(_ point: CGPoint) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point.x, dy: point.y))
    }

    private static func text(_ frame: CGRect) -> String {
        String(format: "%.1f, %.1f, %.1f × %.1f", frame.minX, frame.minY, frame.width, frame.height)
    }
}
