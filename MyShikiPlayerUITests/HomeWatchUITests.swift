import XCTest

extension MyShikiPlayerUITests {
    @MainActor
    func testHomeContinuePosterOpensDetailsWithoutAutoWatch() throws {
        let app = launchHomeFixture()

        let details = app.buttons["home.continue.details.100"]
        XCTAssertTrue(details.waitForExistence(timeout: 10))
        details.click()

        XCTAssertTrue(app.buttons["translation.watch"].waitForExistence(timeout: 10))
        XCTAssertEqual(consumedCount(in: app), "0")
    }

    @MainActor
    func testHomeContinueWatchConsumesCommandOnlyOnWatchAction() throws {
        let app = launchHomeFixture()

        let watch = app.buttons["home.continue.watch.100"]
        XCTAssertTrue(watch.waitForExistence(timeout: 10))
        watch.click()

        XCTAssertTrue(app.buttons["translation.watch"].waitForExistence(timeout: 10))
        XCTAssertEqual(consumedCount(in: app), "1")

        app.buttons["home.fixture.closeDetails"].click()
        let details = app.buttons["home.continue.details.100"]
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        details.click()
        XCTAssertTrue(app.buttons["translation.watch"].waitForExistence(timeout: 10))
        XCTAssertEqual(consumedCount(in: app), "1")
    }

    @MainActor
    func testHomeHeroWatchConsumesCommand() throws {
        let app = launchHomeFixture()

        let watch = app.buttons["home.hero.watch"]
        XCTAssertTrue(watch.waitForExistence(timeout: 10))
        watch.click()

        XCTAssertTrue(app.buttons["translation.watch"].waitForExistence(timeout: 10))
        XCTAssertEqual(consumedCount(in: app), "1")
    }

    @MainActor
    private func launchHomeFixture() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-home-ui-test", "-shikicinema-ui-test", "-AppleLanguages", "(ru)"
        ]
        app.launch()
        return app
    }

    @MainActor
    private func consumedCount(in app: XCUIApplication) -> String? {
        let marker = app.staticTexts["home.fixture.autoWatchConsumed"]
        XCTAssertTrue(marker.waitForExistence(timeout: 5))
        return (marker.value as? String) ?? marker.label
    }
}
