import Foundation

/// The shell's bar while the text size changes (the `tabbar` set): `tabbar-<bar>-<where>-<how>`.
///
/// - `<bar>`: `tabs` or `command`, under the Shelf preset.
/// - `<where>`: `list` (Top at rest, Continue in the tabs bar's accessory), `gallery` (a gallery
///   page pushed over it, which hides the bar and its accessory) or `reader` (the reader's
///   cover over that page, its controls shown).
/// - `<how>`: `audit` (the accessibility audit five times; run with `--full-audit` for its
///   text-size probe on an iPad on iOS 26 under `tabs`) or `hold` (seven minutes at rest, or
///   `TABBAR_HOLD` seconds, while `Scripts/step_text_size.sh` changes the text size outside).
///
/// On an iPad from iOS 26, a quick run through the text sizes with the tabs bar and its
/// accessory on screen leaves UIKit's floating tab bar laying itself out without end; a bare
/// `TabView` with an accessory does the same.
enum TabBarWalks {
    private static let places = ["list", "gallery", "reader"]
    private static let ways = ["audit", "hold"]

    static let ids: [String] = Bar.allCases.flatMap { bar in
        places.flatMap { place in ways.map { "tabbar-\(bar.rawValue)-\(place)-\($0)" } }
    }

    static func walk(id: String, in environment: WalkEnvironment) -> Walk? {
        let words = id.split(separator: "-").map(String.init)
        guard words.count == 4, words[0] == "tabbar", let bar = Bar(rawValue: words[1]),
              places.contains(words[2]), ways.contains(words[3]) else { return nil }
        let (place, way) = (words[2], words[3])
        var choices = Choices(preset: .shelf)
        choices.bar = bar
        let screens = Screens(choices: choices, environment: environment)
        var steps: [Step] = [
            .launch(extra: []), screens.waitForFirstScreen, .pause(seconds: 2),
            .group("second list", screens.openSecondList + [.pause(seconds: 1)]),
        ]
        if place != "list" {
            steps.append(.group("gallery", screens.openGallery + [.pause(seconds: 1)]))
        }
        if place == "reader" {
            steps.append(.group("reader", .tap(Screens.readPill), .pause(seconds: 3), .tapPoint(x: 0.5, y: 0.45), .wait(Screens.close)))
        }
        steps.append(.screenshot("before"))
        if way == "audit" {
            for round in 1...5 {
                steps += [.audit("round-\(round)"), .pause(seconds: 1)]
            }
        } else {
            steps.append(.pause(seconds: holdSeconds))
        }
        steps.append(.screenshot("after"))
        return Walk(
            id: id, title: "The \(bar.rawValue) bar, \(place), \(way)",
            launch: environment.baseArguments() + choices.arguments(for: environment.fixture),
            steps: steps
        )
    }

    /// `TABBAR_HOLD` (given to `xcodebuild` as `TEST_RUNNER_TABBAR_HOLD`), or seven minutes.
    private static var holdSeconds: Double {
        ProcessInfo.processInfo.environment["TABBAR_HOLD"].flatMap(Double.init) ?? 420
    }
}
