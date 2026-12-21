import XCTest

extension MyShikiPlayerUITests {
    @MainActor
    func testDetailsEditRateFormOpensFromLocalFixture() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-library-details-rate-ui-test", "-shikicinema-ui-test", "-AppleLanguages", "(ru)"]
        app.launch()

        let edit = app.buttons["details.editRate"]
        XCTAssertTrue(edit.waitForExistence(timeout: 10))
        edit.click()

        XCTAssertTrue(app.staticTexts["rateEditor.title"].waitForExistence(timeout: 5))
        let hint = app.staticTexts["rateEditor.noteHint"]
        XCTAssertTrue(hint.waitForExistence(timeout: 5))
        XCTAssertEqual(hint.value as? String, "Заметка сохранится в вашем списке на Shikimori.")
        let rewatches = app.textFields["rateEditor.rewatches"]
        XCTAssertTrue(rewatches.waitForExistence(timeout: 5))
        XCTAssertTrue(waitUntil(timeout: 3) { (rewatches.value as? String) == "2" })
        app.buttons["rateEditor.cancel"].click()
        XCTAssertTrue(app.staticTexts["rateEditor.title"].waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testDetailsEpisodeMarkUpToConfirmsAndPreservesOtherFields() throws {
        let app = XCUIApplication()
        app.launchArguments += [
            "-library-details-rate-ui-test", "-shikicinema-ui-test", "-with-kodik", "-AppleLanguages", "(ru)"
        ]
        app.launch()

        let episode2 = app.buttons["translation.episode.2"]
        XCTAssertTrue(episode2.waitForExistence(timeout: 10))
        episode2.rightClick()
        let mark = app.menuItems["Просмотрено по 2-ю включительно"]
        XCTAssertTrue(mark.waitForExistence(timeout: 5))
        mark.click()

        let progress = app.staticTexts.matching(
            NSPredicate(format: "value CONTAINS %@", "Было: 1, станет: 2")
        ).firstMatch
        XCTAssertTrue(progress.waitForExistence(timeout: 5))
        app.buttons["Отменить"].click()
        XCTAssertTrue(app.buttons["Отменить"].waitForNonExistence(timeout: 5))

        episode2.rightClick()
        XCTAssertTrue(mark.waitForExistence(timeout: 5))
        mark.click()
        let confirm = app.buttons["Отметить"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.click()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))

        let edit = app.buttons["details.editRate"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        edit.click()
        let episodes = app.textFields["rateEditor.episodes"]
        XCTAssertTrue(episodes.waitForExistence(timeout: 5))
        XCTAssertTrue(waitUntil(timeout: 3) { (episodes.value as? String) == "2" })
        let rewatches = app.textFields["rateEditor.rewatches"]
        XCTAssertEqual(rewatches.value as? String, "2")
        let note = app.textViews["rateEditor.note"]
        XCTAssertEqual(note.value as? String, "Старая заметка")
        app.buttons["rateEditor.cancel"].click()
    }

    @MainActor
    func testDetailsEpisodeMarkErrorKeepsProgress() throws {
        let app = XCUIApplication()
        app.launchArguments += [
            "-library-details-rate-ui-test", "-shikicinema-ui-test", "-grouped-episode-previews",
            "-library-mutation-fail-once", "-AppleLanguages", "(ru)"
        ]
        app.launch()

        let episode2 = app.buttons["translation.episode.2"]
        XCTAssertTrue(episode2.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["translation.episode.1"].isEnabled)
        XCTAssertTrue(episode2.isEnabled)
        episode2.rightClick()
        let mark = app.menuItems["Просмотрено по 2-ю включительно"]
        XCTAssertTrue(mark.waitForExistence(timeout: 5))
        mark.click()
        let confirm = app.buttons["Отметить"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.click()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))

        let error = app.staticTexts["Не удалось отметить просмотр"]
        XCTAssertTrue(error.waitForExistence(timeout: 5))
        app.buttons["Закрыть"].click()
        XCTAssertTrue(error.waitForNonExistence(timeout: 5))

        let edit = app.buttons["details.editRate"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        edit.click()
        let episodes = app.textFields["rateEditor.episodes"]
        XCTAssertTrue(episodes.waitForExistence(timeout: 5))
        XCTAssertTrue(waitUntil(timeout: 3) { (episodes.value as? String) == "1" })
        app.buttons["rateEditor.cancel"].click()
    }
}
