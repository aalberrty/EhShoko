import XCTest

/// Shelf's Home in the list harness (`-HarnessSlot shelf-home`): every Popular cell on screen
/// ends inside the Popular shelf, and the shelf inside the header, above the Front Page's
/// heading, whichever list is under the header, at each text size and title script, with
/// Popular arriving after the first layout. Each case is one launch.
///
/// `SHELF_POPULAR_CASES` narrows the run to the cases whose names contain one of its
/// comma-separated words (`ja`, `xxxl`, `wall`, …).
final class ShelfPopularShelfTests: XCTestCase {
    private struct Case {
        var list = "shelf"
        var titles = "latin"
        var size = "default"
        var delay = 2.0
        /// The part harness's whole shell with Shelf's Home and its real models, the harness's
        /// site answering after `delay` seconds, instead of the list harness.
        var inShell = false

        var name: String {
            inShell ? "shell-\(list)-\(size)-latency\(delay)" : "\(list)-\(titles)-\(size)-delay\(delay)"
        }

        var arguments: [String] {
            var arguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-Tips", "hide"]
            if inShell {
                arguments += [
                    "-settings.experienceOfferShown", "<true/>",
                    "-Harness", "part", "-HarnessPart", "shell", "-HarnessPanel", "NO", "-HarnessPreset", "shelf",
                    "-HarnessList", list
                ]
                // Popular comes only through the client: the harness's site, answering after `delay`.
                arguments += ["-HarnessSignedIn", "YES", "-HarnessNetwork", "YES", "-HarnessLatency", String(delay)]
            } else {
                arguments += [
                    "-Harness", "list", "-HarnessSlot", "shelf-home", "-HarnessCount", "80",
                    "-HarnessHomeList", list, "-HarnessPopularTitles", titles,
                    "-HarnessPopularDelay", String(delay)
                ]
            }
            if let category = Self.categories[size] {
                arguments += ["-UIPreferredContentSizeCategoryName", category]
            }
            return arguments
        }

        private static let categories = [
            "xxxl": "UICTContentSizeCategoryXXXL",
            "ax1": "UICTContentSizeCategoryAccessibilityM"
        ]
    }

    private static let cases: [Case] = {
        var cases: [Case] = []
        for size in ["default", "xxxl", "ax1"] {
            for titles in ["latin", "japanese", "chinese", "mixed"] {
                cases.append(Case(titles: titles, size: size))
            }
        }
        for list in ["wall", "ledger"] {
            for size in ["default", "xxxl"] {
                cases.append(Case(list: list, titles: "mixed", size: size))
            }
        }
        cases.append(Case(titles: "mixed", delay: 0))
        for list in ["shelf", "wall", "ledger"] {
            cases.append(Case(list: list, delay: 0.3, inShell: true))
            cases.append(Case(list: list, delay: 2, inShell: true))
        }
        cases.append(Case(size: "xxxl", delay: 2, inShell: true))
        return cases
    }()

    @MainActor
    func testPopularCellsEndInsideTheShelf() throws {
        continueAfterFailure = true
        let filter = (ProcessInfo.processInfo.environment["SHELF_POPULAR_CASES"] ?? "")
            .split(separator: ",").map(String.init).filter { !$0.isEmpty }
        let selected = Self.cases.filter { item in filter.isEmpty || filter.contains { item.name.contains($0) } }
        XCTAssertFalse(selected.isEmpty, "No case matches \(filter)")
        for item in selected {
            check(item)
        }
    }

    @MainActor
    private func check(_ item: Case) {
        let app = XCUIApplication()
        app.launchArguments = item.arguments
        app.launch()
        let shelf = app.scrollViews["shelf.popular"]
        guard shelf.waitForExistence(timeout: 30 + item.delay) else {
            XCTFail("\(item.name): no Popular shelf")
            attach(app, item)
            return
        }
        // The covers and the list settle.
        sleep(2)
        let shelfFrame = shelf.frame
        let heading = app.descendants(matching: .any).matching(identifier: "shelf.home.frontPageHeading").firstMatch
        let cells = shelf.buttons.allElementsBoundByIndex.map(\.frame)
            .filter { $0.width > 0 && $0.minX < app.frame.maxX && $0.maxX > 0 }
        XCTAssertFalse(cells.isEmpty, "\(item.name): no Popular cells")
        var lines = ["\(item.name): shelf \(shelfFrame)"]
        for cell in cells {
            lines.append("  cell \(cell)")
            XCTAssertLessThanOrEqual(
                cell.maxY, shelfFrame.maxY + 0.5,
                "\(item.name): a cell ends \(cell.maxY - shelfFrame.maxY) pt below the shelf (\(cell) in \(shelfFrame))"
            )
        }
        if heading.exists {
            lines.append("  front page heading \(heading.frame)")
            XCTAssertLessThanOrEqual(
                shelfFrame.maxY, heading.frame.minY + 0.5,
                "\(item.name): the shelf ends \(shelfFrame.maxY - heading.frame.minY) pt into the Front Page heading"
            )
        } else {
            XCTFail("\(item.name): no Front Page heading")
        }
        let note = XCTAttachment(string: lines.joined(separator: "\n"))
        note.name = "frames-\(item.name)"
        note.lifetime = .keepAlways
        add(note)
        attach(app, item)
        app.terminate()
    }

    @MainActor
    private func attach(_ app: XCUIApplication, _ item: Case) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "screen-\(item.name)"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
