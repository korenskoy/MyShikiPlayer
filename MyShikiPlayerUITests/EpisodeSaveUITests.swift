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
        let hint = app.staticTexts["player.save.hint"]
        XCTAssertTrue(hint.waitForExistence(timeout: 5))
        let text = try XCTUnwrap(hint.value as? String)
        XCTAssertTrue(text.contains("субтитры"))
        XCTAssertTrue(text.contains("автосинхронизация"))
        XCTAssertTrue(text.contains("вручную"))
        let openIn = app.descendants(matching: .any)["player.save.openIn"]
        XCTAssertTrue(openIn.waitForExistence(timeout: 5))
        openIn.click()
        let playerItem = app.menuItems["Тестовый плеер"]
        XCTAssertTrue(playerItem.waitForExistence(timeout: 5))
        playerItem.click()
        XCTAssertFalse(app.staticTexts["player.save.openError"].exists)
        reveal.click()
        let close = app.buttons["player.save.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.click()
        XCTAssertTrue(reveal.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testPlayerSaveFinishedUsesCompactMenuWithoutClipping() throws {
        let app = launchEpisodeSave(["-episode-save-ui-test"])
        let save = app.buttons["player.save.episode"]
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        save.click()
        XCTAssertTrue(app.buttons["player.save.reveal"].waitForExistence(timeout: 5))
        app.buttons["player.compact.toggle"].click()
        let compactExit = app.buttons["player.compact.exit"]
        XCTAssertTrue(compactExit.waitForExistence(timeout: 5))
        let openIn = app.descendants(matching: .any)["player.save.openIn"]
        let more = app.descendants(matching: .any)["player.save.more"]
        XCTAssertTrue(openIn.waitForExistence(timeout: 5))
        XCTAssertTrue(more.waitForExistence(timeout: 5))
        XCTAssertTrue(openIn.isHittable)
        XCTAssertTrue(more.isHittable)
        more.click()
        XCTAssertTrue(app.menuItems["Показать в Finder"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.menuItems["Закрыть"].exists)
        app.typeKey(.escape, modifierFlags: [])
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
        let text = try XCTUnwrap(error.value as? String)
        XCTAssertTrue(text.contains("Не удалось скачать"))
        XCTAssertFalse(text.contains("http"))
        XCTAssertFalse(text.contains("/"))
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
