import XCTest

extension MyShikiPlayerUITests {
    @MainActor
    func testSettingsShowsAutoWatchModesWithLocalArgument() throws {
        let app = launchShikicinema("-settings.autoWatchSyncMode", "manual")
        let show = app.buttons["shikicinema.show"]
        XCTAssertTrue(show.waitForExistence(timeout: 10))
        show.click()
        let play = app.buttons["shikicinema.play.7"]
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        play.click()

        XCTAssertTrue(
            app.descendants(matching: .any)["settings.autoWatchMode"].waitForExistence(timeout: 5)
        )
        let explanation = app.staticTexts["settings.autoWatchMode.explanation"]
        XCTAssertTrue(explanation.waitForExistence(timeout: 5))
        XCTAssertTrue(explanation.label.contains("Отмечайте просмотр"))

        for title in ["Вручную", "Только для моих списков", "Добавлять при просмотре"] {
            let option = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label == %@", title))
                .firstMatch
            XCTAssertTrue(option.waitForExistence(timeout: 3), title)
        }
        let missedToggle = app.descendants(matching: .any)["settings.autoWatchMissedEpisodes"]
        XCTAssertTrue(missedToggle.waitForExistence(timeout: 5))
        let missedExplanation = app.staticTexts["settings.autoWatchMissedEpisodes.explanation"]
        XCTAssertTrue(missedExplanation.waitForExistence(timeout: 5))
        XCTAssertTrue(missedExplanation.label.contains("пропусками"))
    }
}
