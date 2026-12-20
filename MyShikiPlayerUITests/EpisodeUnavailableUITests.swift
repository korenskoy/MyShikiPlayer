import XCTest

extension MyShikiPlayerUITests {
    @MainActor
    func testUpcomingEpisodeShowsReleaseDateAndReason() throws {
        let app = XCUIApplication()
        app.launchArguments += [
            "-shikicinema-ui-test", "-upcoming-episode-ui-test", "-AppleLanguages", "(ru)"
        ]
        app.launch()

        let upcoming = app.staticTexts["episode.status.3"]
        XCTAssertTrue(upcoming.waitForExistence(timeout: 10))
        XCTAssertEqual(upcoming.label, "скоро")
        XCTAssertTrue(app.staticTexts["episode.release.3"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["episode.status.1"].label, "нет перевода")
    }

    @MainActor
    func testServiceFailureOpensRetryInTranslations() throws {
        let app = XCUIApplication()
        app.launchArguments += [
            "-shikicinema-ui-test", "-kodik-failed", "-AppleLanguages", "(ru)"
        ]
        app.launch()

        let failed = app.staticTexts["episode.status.1"]
        XCTAssertTrue(failed.waitForExistence(timeout: 10))
        XCTAssertEqual(failed.label, "сбой сервиса")
        app.buttons["translation.episode.1"].click()
        XCTAssertTrue(app.buttons["translation.kodikRetry"].waitForExistence(timeout: 5))
    }
}
