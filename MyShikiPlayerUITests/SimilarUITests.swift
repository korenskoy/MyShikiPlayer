import XCTest

extension MyShikiPlayerUITests {
    @MainActor
    func testDetailsShowsSimilarHeadingFromRecommendations() throws {
        let app = launchSimilarFixture(extra: "-similar-ui-test")

        let header = app.staticTexts["details.relatedHeader"]
        XCTAssertTrue(header.waitForExistence(timeout: 10))
        XCTAssertEqual(header.label, "Похожее")
        XCTAssertTrue(app.descendants(matching: .any)["details.related.card.201"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testDetailsShowsGenreFallbackHeading() throws {
        let app = launchSimilarFixture(extra: "-similar-fallback-ui-test")

        let header = app.staticTexts["details.relatedHeader"]
        XCTAssertTrue(header.waitForExistence(timeout: 10))
        XCTAssertEqual(header.label, "В том же жанре")
        XCTAssertTrue(app.descendants(matching: .any)["details.related.card.201"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func launchSimilarFixture(extra: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-shikicinema-ui-test", extra, "-AppleLanguages", "(ru)"]
        app.launch()
        return app
    }
}
