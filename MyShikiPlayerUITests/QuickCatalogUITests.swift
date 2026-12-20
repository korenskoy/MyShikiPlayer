import XCTest

extension MyShikiPlayerUITests {
    @MainActor
    func testDetailsGenreOpensTemporaryCatalogAndBackRestoresCard() throws {
        let app = launchQuickCatalogFixture()

        let genre = app.buttons["details.genre.10"]
        XCTAssertTrue(genre.waitForExistence(timeout: 10))
        genre.click()

        let title = app.staticTexts["quickCatalog.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.label, "Жанр: Экшен")
        XCTAssertTrue(app.buttons["quickCatalog.card.301"].waitForExistence(timeout: 5))

        app.buttons["quickCatalog.back"].click()
        XCTAssertTrue(app.buttons["translation.watch"].waitForExistence(timeout: 10))
        XCTAssertFalse(title.exists)
    }

    @MainActor
    func testDetailsStudioOpensTemporaryCatalogAndEscRestoresCard() throws {
        let app = launchQuickCatalogFixture()

        let studio = app.buttons["details.studio.20"]
        XCTAssertTrue(studio.waitForExistence(timeout: 10))
        studio.click()

        let title = app.staticTexts["quickCatalog.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.label, "Студия: Studio MAPPA")
        XCTAssertTrue(app.buttons["quickCatalog.card.302"].waitForExistence(timeout: 5))

        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(app.buttons["translation.watch"].waitForExistence(timeout: 10))
        XCTAssertFalse(title.exists)
    }

    @MainActor
    private func launchQuickCatalogFixture() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-shikicinema-ui-test", "-quick-catalog-ui-test", "-with-kodik", "-AppleLanguages", "(ru)"
        ]
        app.launch()
        return app
    }
}
