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
    func testDetailsShowsFranchiseRelationAndMangaLink() throws {
        let app = launchSimilarFixture(extra: "-related-ui-test")

        XCTAssertTrue(app.descendants(matching: .any)["similar.card.201"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Продолжение"].waitForExistence(timeout: 5))
        let manga = app.descendants(matching: .any)["details.franchise.manga.70"]
        XCTAssertTrue(manga.waitForExistence(timeout: 5))
        XCTAssertTrue(manga.label.contains("Манга офлайн"))
        XCTAssertTrue(manga.label.contains("Первоисточник"))
    }

    @MainActor
    private func launchSimilarFixture(extra: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-shikicinema-ui-test", extra, "-AppleLanguages", "(ru)"]
        app.launch()
        return app
    }
}
