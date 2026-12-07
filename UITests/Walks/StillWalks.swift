/// A list holds still where the finger left it (the `still` set): `still-<start>-<list>-<bar>`,
/// that first screen with that list design under that bar.
///
/// The lists load through the harness's client (`-HarnessNetwork YES`, with its latency), so the
/// placeholders shimmer while the first page loads, as on the site. The first gallery's row is
/// watched with no touch at rest, after a slow drag, and on an iPad turned on its side. An
/// endless animation started in a placeholder's `onAppear` once took the scroll view's top
/// inset with it, and the list then slid up and down by about a title's height for good: on an
/// iPad, where Shelf's list is a grid, under Shelf's Home and wherever Shelf's grid is the list.
///
/// The set `still` holds all eighteen; they need the harness (any fixture but `live`). On a phone
/// they run upright only, and Ledger's Index leads to the list first.
enum StillWalks {
    static var ids: [String] {
        Style.allCases.flatMap { start in
            Style.allCases.flatMap { list in Bar.allCases.map { "still-\(start.rawValue)-\(list.rawValue)-\($0.rawValue)" } }
        }
    }

    static func walk(id: String, in environment: WalkEnvironment) -> Walk? {
        let words = id.split(separator: "-").map(String.init)
        guard words.count == 4, words[0] == "still", environment.fixture != .live,
              let start = Style(rawValue: words[1]), let list = Style(rawValue: words[2]),
              let bar = Bar(rawValue: words[3]) else { return nil }
        var choices = Choices(preset: .shelf)
        choices.bar = bar
        choices.start = start
        choices.list = list
        let screens = Screens(choices: choices, environment: environment)
        let launch = environment.baseArguments() + choices.arguments(for: environment.fixture) + ["-HarnessNetwork", "YES"]
        let title = "\(start.name)'s first screen with \(list.name)'s list under the \(bar.rawValue) bar holds still"
        return Walk(id: id, title: title, launch: launch, steps: steps(screens, row: Screens.galleryRow(in: list)))
    }

    private static func steps(_ screens: Screens, row: Target) -> [Step] {
        // Ledger's Index: on a phone the whole first screen, which leads to the list; on an iPad
        // on iOS 18 laid over the list in portrait.
        let reachList: [Step] = screens.choices.start == .ledger
            ? [.onPhone([.tap(Target(matches: [.labelPrefix("Frontpage")], type: .button))])]
            : []
        return [.launch(extra: []), screens.waitForFirstScreen] + reachList + [
            .tapIfPresent(Screens.overlayDismissal, within: 1),
            .wait(row), .pause(seconds: 2), .screenshot("loaded"),
            .group("upright", .staysPut(row, afterDragging: 0, seconds: 4), .staysPut(row, afterDragging: 200, seconds: 4)),
            .screenshot("upright"),
            .onPad([
                .group("on its side", .rotate(.landscapeLeft), .pause(seconds: 1), .staysPut(row, afterDragging: 0, seconds: 4)),
                .screenshot("on-its-side"),
                .rotate(.portrait),
            ]),
        ]
    }
}
