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
    func testDetailsShowsWatchBeforeRelatedOnLocalData() throws {
        let app = XCUIApplication()
        app.launchArguments += [
            "-shikicinema-ui-test", "-with-kodik", "-similar-ui-test",
            "-details-primary-fast-ui-test", "-AppleLanguages", "(ru)"
        ]
        app.launch()

        let watch = app.buttons["translation.watch"]
        XCTAssertTrue(watch.waitForExistence(timeout: 8))
        let relatedCard = app.descendants(matching: .any)["details.related.card.201"]
        XCTAssertFalse(relatedCard.exists)
        XCTAssertTrue(relatedCard.waitForExistence(timeout: 8))
        XCTAssertTrue(watch.exists)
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
    func testRelatedStatusMenuChangesStatusInBothGridsOnLocalData() throws {
        let app = XCUIApplication()
        app.launchArguments += [
            "-library-details-rate-ui-test", "-shikicinema-ui-test",
            "-similar-ui-test", "-related-ui-test", "-AppleLanguages", "(ru)"
        ]
        app.launch()

        let similarCard = app.descendants(matching: .any)["details.related.card.201"]
        let franchiseCard = app.descendants(matching: .any)["similar.card.201"]
        XCTAssertTrue(similarCard.waitForExistence(timeout: 10))
        XCTAssertTrue(franchiseCard.waitForExistence(timeout: 5))

        similarCard.rightClick()
        XCTAssertTrue(app.menuItems["Изменить статус"].waitForExistence(timeout: 5))
        app.menuItems["Изменить статус"].hover()
        let watching = app.menuItems["Смотрю"]
        XCTAssertTrue(watching.waitForExistence(timeout: 3))
        watching.click()

        let watchingBadge = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "Смотрю")).firstMatch
        XCTAssertTrue(watchingBadge.waitForExistence(timeout: 5))

        franchiseCard.rightClick()
        XCTAssertTrue(app.menuItems["Изменить статус"].waitForExistence(timeout: 5))
        app.menuItems["Изменить статус"].hover()
        XCTAssertTrue(watching.waitForExistence(timeout: 3))
        XCTAssertFalse(watching.isEnabled)
        let completed = app.menuItems["Просмотрено"]
        XCTAssertTrue(completed.waitForExistence(timeout: 3))
        completed.click()

        let completedBadge = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "Просмотрено")).firstMatch
        XCTAssertTrue(completedBadge.waitForExistence(timeout: 5))
    }

    @MainActor
    func testRelatedStatusErrorKeepsCardOnLocalData() throws {
        let app = XCUIApplication()
        app.launchArguments += [
            "-library-details-rate-ui-test", "-shikicinema-ui-test",
            "-library-mutation-fail-once", "-similar-ui-test", "-AppleLanguages", "(ru)"
        ]
        app.launch()

        let card = app.descendants(matching: .any)["details.related.card.201"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.rightClick()
        XCTAssertTrue(app.menuItems["Изменить статус"].waitForExistence(timeout: 5))
        app.menuItems["Изменить статус"].hover()
        let watching = app.menuItems["Смотрю"]
        XCTAssertTrue(watching.waitForExistence(timeout: 3))
        watching.click()

        let alert = app.alerts["Не удалось изменить статус"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Закрыть"].click()
        XCTAssertTrue(card.waitForExistence(timeout: 5))
    }

    @MainActor
    private func launchSimilarFixture(extra: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-shikicinema-ui-test", extra, "-AppleLanguages", "(ru)"]
        app.launch()
        return app
    }
}
