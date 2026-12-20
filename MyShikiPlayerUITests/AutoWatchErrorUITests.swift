import XCTest

extension MyShikiPlayerUITests {
    @MainActor
    func testDetailsShowsAutoWatchErrorAndRetries() throws {
        let app = XCUIApplication()
        app.launchArguments += [
            "-library-details-rate-ui-test", "-shikicinema-ui-test",
            "-auto-watch-error-ui-test", "-settings.autoWatchSyncMode", "addWhileWatching",
            "-AppleLanguages", "(ru)"
        ]
        app.launch()

        let message = app.staticTexts["details.autoWatch.message"]
        XCTAssertTrue(message.waitForExistence(timeout: 10))
        XCTAssertTrue(message.label.contains("серию 2"))
        let retry = app.buttons["details.autoWatch.retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        retry.click()

        XCTAssertTrue(message.waitForNonExistence(timeout: 5))
        XCTAssertTrue(retry.waitForNonExistence(timeout: 5))
    }
}
