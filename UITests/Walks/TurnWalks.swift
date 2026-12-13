import XCTest

/// A phone turned on its side with the reader open, and upright again: the reader is still
/// there with its controls as they were, and so is the screen under it.
///
/// A phone's screen turns only while the reader is open with "Allow landscape" on, and the
/// large phones (Pro Max, Plus) get regular width on their side. Under Ledger's first screen
/// the shell then had another layout, the Index as a column beside the list, and building it
/// threw the stack's screens away: a reader opened from one of them closed, and a screen under
/// any reader was built and loaded again.
///
/// | Walk | What |
/// |---|---|
/// | `turn-<start>-<bar>-page` | Toplists, a gallery, its page scrolled, Read; the turns; Close, and the page is there. (A gallery page lays itself out anew for the wider screen, in any shell, and does not keep its place.) |
/// | `turn-<start>-<bar>-row` | Toplists scrolled, Read from a row's long-press menu; the turns; Close, and the list is where it was. |
/// | `turn-<start>-<bar>-continue` | Continue on the first screen (the shell's own reader); the turns; Close, and the first screen is there. |
/// | `turn-<start>-<bar>-sheet` | The gallery in the sheet a link opens, Read; the turns. |
///
/// After each turn the reader's controls are still showing, and upright it is on the page it
/// was on.
///
/// Each runs under the Ledger preset with `<start>` as its first screen and `<bar>` as its bar.
/// The set `turns` holds the walks under Ledger's first screen, where the list is on the Home
/// stack whose layout changed, and one under Shelf's, where nothing did. On an iPad the device
/// turns too, and nothing there changes the width class: the walks pass through the same steps.
/// The one under Shelf's first screen does not pass on an iPad: its gallery is in the side
/// pane, which closes at the turn when the tab bar becomes the sidebar, and the reader with it.
/// That is the side pane's, with or without this layout.
enum TurnWalks {
    enum Opener: String, CaseIterable {
        case page, row, `continue`, sheet
    }

    static var ids: [String] {
        let ledger = Bar.allCases.flatMap { bar in
            [Opener.page, .row, .continue].map { "turn-ledger-\(bar.rawValue)-\($0.rawValue)" }
        }
        // Under the tabs bar a reader opened from a row's menu is built again when the screen
        // comes upright, under any first screen: not the shell's layout, and not in the set.
        return ledger.filter { $0 != "turn-ledger-tabs-row" } + ["turn-ledger-command-sheet", "turn-shelf-tabs-page"]
    }

    static let continueReading = Target.containing("Continue reading")
    /// The long-press menu's Read.
    static let menuRead = Target.button("Read")
    /// A row of Toplists below the first screenful, by its rank.
    static let rowBelow = Target(matches: [.labelContains(", No. 12 ·")], type: .button)
    /// The reader's page position, "Page 23 of 310".
    static let pagePosition = Target(matches: [.says("Page * of *")])

    static func walk(id: String, in environment: WalkEnvironment) -> Walk? {
        let words = id.split(separator: "-").map(String.init)
        guard words.count == 4, words[0] == "turn", let start = Style(rawValue: words[1]),
              let bar = Bar(rawValue: words[2]), let opener = Opener(rawValue: words[3])
        else { return nil }
        var choices = Choices(preset: .ledger)
        choices.start = start
        choices.bar = bar
        let screens = Screens(choices: choices, environment: environment)
        var launch = environment.baseArguments()
        var steps: [Step] = [.launch(extra: [])]
        // What is under the reader, scrolled: a screen that was built again is back at its top.
        var under: Target?
        switch opener {
        case .page:
            steps += [screens.waitForFirstScreen, .pause(seconds: 1)] + listOnHomeStack(screens) + screens.openGallery
            steps += [.scrollColumn(.down, screens: 0.3), .pause(seconds: 1), .screenshot("page-scrolled")]
        case .row:
            steps += [screens.waitForFirstScreen, .pause(seconds: 1)] + listOnHomeStack(screens)
            steps += [.scrollTo(rowBelow, screens: 5), .pause(seconds: 1), .screenshot("list-scrolled")]
            under = rowBelow
        case .continue:
            steps += [screens.waitForFirstScreen, .pause(seconds: 1), .wait(continueReading)]
        case .sheet:
            launch = launch.replacingPart(with: "gallery") + ["-HarnessPresentation", "sheet"]
            steps += [.wait(Screens.readPill), .pause(seconds: 1)]
        }
        if let under { steps.append(.remember(under, as: "under")) }
        switch opener {
        case .page, .sheet: steps += [.tap(Screens.readPill)]
        case .row: steps += [.longPress(rowBelow, seconds: 1.2), .pause(seconds: 1), .tap(menuRead)]
        case .continue: steps += [.tap(continueReading)]
        }
        steps += [.pause(seconds: 3), .wait(Screens.readerCloseInTree)]
        // The controls are a state of this reader alone: one opened again starts without them.
        steps += [.group("show the controls", Screens.showReaderControls + [
            .remember(pagePosition, as: "page"), .screenshot("reader"),
        ])]
        steps += turn(.landscapeLeft, named: "side")
        steps += turn(.portrait, named: "upright") + [.saysTheSame(pagePosition, remembered: "page")]
        steps += turn(.landscapeRight, named: "other-side")
        steps += turn(.portrait, named: "upright-again") + [.saysTheSame(pagePosition, remembered: "page")]
        steps += [.group("close", Screens.closeReader + [.pause(seconds: 1.5), .screenshot("closed")])]
        switch opener {
        case .page, .sheet: steps += [.wait(Screens.readPill)]
        case .row: steps += [.wait(rowBelow)]
        case .continue: steps += [.wait(continueReading)]
        }
        if let under { steps.append(.staysWhere(under, remembered: "under")) }
        return Walk(
            id: id,
            title: "Turning the device with the reader open (\(start.name)'s first screen, \(bar.rawValue), from \(opener.rawValue))",
            launch: launch + choices.arguments(for: environment.fixture) + ["-settings.enablesLandscape", "<true/>"],
            steps: steps
        )
    }

    /// Toplists. Under Ledger's first screen the Index's own row leads there under either bar,
    /// and the list is on the `home` stack, whose host is the one that changed its layout;
    /// elsewhere the bar leads there.
    private static func listOnHomeStack(_ screens: Screens) -> [Step] {
        guard screens.choices.start == .ledger else { return screens.openSecondList }
        // A button on a phone; a cell of the sidebar's list where the Index is a column.
        return [.tap(Target(matches: [.label("Toplists"), .labelPrefix("Toplists,")])), .wait(Screens.galleryInList)]
    }

    /// One turn: the same reader is still there afterwards, its controls showing.
    private static func turn(_ orientation: UIDeviceOrientation, named name: String) -> [Step] {
        [
            .group("turn to \(orientation.walkName)", [
                .turn(orientation), .pause(seconds: 2.5), .screenshot(name), .expect(Screens.readerClose),
            ]),
        ]
    }
}
