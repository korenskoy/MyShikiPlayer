//
//  UpdateReleaseNotesUITests.swift
//  MyShikiPlayerUITests
//

import XCTest

extension MyShikiPlayerUITests {
    @MainActor
    func testUpdateBannerAndSettingsShowPlainReleaseNotesOnLocalData() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-update-ui-test", "-AppleLanguages", "(ru)"]
        app.launch()

        let banner = app.descendants(matching: .any)["update.banner"].firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 10))
        banner.click()
        let whatsNew = app.menuItems["Что нового"]
        XCTAssertTrue(whatsNew.waitForExistence(timeout: 5))
        whatsNew.click()

        let notes = app.descendants(matching: .any)["update.releaseNotes.text"].firstMatch
        XCTAssertTrue(notes.waitForExistence(timeout: 5))
        XCTAssertTrue(notes.label.contains("Главное в обновлении & исправления:"))
        XCTAssertTrue(notes.label.contains("Первый пункт списка"))
        XCTAssertTrue(notes.label.contains("Текст ссылки без перехода"))
        XCTAssertFalse(notes.label.contains("example.invalid"))
        app.buttons["update.releaseNotes.close"].click()
        XCTAssertTrue(notes.waitForNonExistence(timeout: 5))

        let settingsButton = app.buttons["update.settings.whatsNew"]
        let scroll = app.scrollViews.firstMatch
        for _ in 0..<8 where !settingsButton.isHittable {
            scroll.swipeUp()
        }
        XCTAssertTrue(settingsButton.waitForExistence(timeout: 5))
        XCTAssertTrue(settingsButton.isHittable)
        settingsButton.click()
        XCTAssertTrue(notes.waitForExistence(timeout: 5))
        XCTAssertTrue(notes.label.contains("Второй пункт списка"))
    }
}
