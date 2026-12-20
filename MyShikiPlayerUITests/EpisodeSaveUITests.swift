//
//  EpisodeSaveUITests.swift
//  MyShikiPlayerUITests
//

import XCTest

extension MyShikiPlayerUITests {
    @MainActor
    func testPlayerSaveEpisodeShowsFinishedAndFinderActionOnLocalData() throws {
        let app = launchEpisodeSave(["-episode-save-ui-test"])
        let save = app.buttons["player.save.episode"]
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        XCTAssertEqual(save.label, "Сохранить серию…")
        save.click()

        let reveal = app.buttons["player.save.reveal"]
        XCTAssertTrue(reveal.waitForExistence(timeout: 5))
        XCTAssertTrue(reveal.label.contains("Finder"))
        reveal.click()
        let close = app.buttons["player.save.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.click()
        XCTAssertTrue(reveal.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testPlayerSaveEpisodeCancelStopsLocalDownload() throws {
        let app = launchEpisodeSave(["-episode-save-ui-test", "-episode-save-cancel-ui-test"])
        let save = app.buttons["player.save.episode"]
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        save.click()

        let cancel = app.buttons["player.save.cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        cancel.click()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons["player.save.reveal"].exists)
        XCTAssertTrue(save.waitForExistence(timeout: 5))
    }

    @MainActor
    func testPlayerSaveEpisodeShowsSafeFailureWithoutURL() throws {
        let app = launchEpisodeSave(["-episode-save-ui-test", "-episode-save-error-ui-test"])
        let save = app.buttons["player.save.episode"]
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        save.click()

        let error = app.staticTexts["player.save.error"]
        XCTAssertTrue(error.waitForExistence(timeout: 5))
        XCTAssertTrue(error.label.contains("Не удалось скачать"))
        XCTAssertFalse(error.label.contains("http"))
        XCTAssertFalse(error.label.contains("/"))
        let close = app.buttons["player.save.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.click()
        XCTAssertTrue(error.waitForNonExistence(timeout: 5))
    }

    private func launchEpisodeSave(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-player-compact-ui-test", "-shikicinema-ui-test", "-AppleLanguages", "(ru)",
        ] + extra
        app.launch()
        return app
    }
}
