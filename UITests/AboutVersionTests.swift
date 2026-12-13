import XCTest

/// Settings › About shows its version line ("Version 1.0 (175)") under the title, in the part
/// harness's shell with generated fixtures. Settings' stack has an inline title, which About
/// inherits; the line must show there as well.
final class AboutVersionTests: XCTestCase {
    @MainActor
    func testAboutShowsTheVersion() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-Tips", "hide",
            "-settings.experienceOfferShown", "<true/>",
            "-Harness", "part", "-HarnessPart", "shell", "-HarnessPanel", "NO", "-HarnessPreset", "shelf"
        ]
        app.launch()

        let account = app.buttons["Account and settings"].firstMatch
        XCTAssertTrue(account.waitForExistence(timeout: 20), "No Settings button")
        account.tap()

        // About is the last row, below the first screen.
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10), "Settings did not open")
        app.swipeUp()
        app.swipeUp()
        let about = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'About'")).firstMatch
        XCTAssertTrue(about.waitForExistence(timeout: 10), "No About row")
        about.tap()

        let thanks = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH[c] 'Thanks to'")).firstMatch
        XCTAssertTrue(thanks.waitForExistence(timeout: 10), "About did not open")
        let version = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Version '")).firstMatch
        // Settings' own About row carries the same text, so only a line on screen counts.
        XCTAssertTrue(version.waitForExistence(timeout: 5), "About shows no version line")
        XCTAssertTrue(version.isHittable, "The version line is not on screen")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
