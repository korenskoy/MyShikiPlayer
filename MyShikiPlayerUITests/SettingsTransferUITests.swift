//
//  SettingsTransferUITests.swift
//  MyShikiPlayerUITests
//

import XCTest

extension MyShikiPlayerUITests {
    @MainActor
    func testSettingsTransferPreviewListsRussianChangesAndCancelOnIsolatedData() throws {
        let app = XCUIApplication()
        app.launchArguments += [
            "-settings-transfer-ui-test", "-settings-transfer-ui-test-reset",
            "-AppleLanguages", "(ru)"
        ]
        app.launch()

        let importButton = app.buttons["settings.transfer.import"]
        XCTAssertTrue(importButton.waitForExistence(timeout: 10))
        XCTAssertTrue(importButton.isHittable)
        importButton.click()

        let previewTitle = app.staticTexts["settings.transfer.preview.title"]
        XCTAssertTrue(previewTitle.waitForExistence(timeout: 5))
        XCTAssertEqual(previewTitle.label, "Импорт настроек")

        let languageTitle = app.staticTexts["settings.transfer.change.titleLanguage.title"]
        XCTAssertTrue(languageTitle.waitForExistence(timeout: 5))
        XCTAssertEqual(languageTitle.label, "Язык названий")
        let languageCurrent = app.staticTexts["settings.transfer.change.titleLanguage.current"]
        let languageImported = app.staticTexts["settings.transfer.change.titleLanguage.imported"]
        XCTAssertTrue(languageCurrent.waitForExistence(timeout: 5))
        XCTAssertEqual(languageCurrent.label, "Сейчас: Русские названия")
        XCTAssertEqual(languageImported.label, "Станет: Ромадзи")

        let themeImported = app.staticTexts["settings.transfer.change.appTheme.imported"]
        XCTAssertTrue(themeImported.waitForExistence(timeout: 5))
        XCTAssertTrue(themeImported.label.contains("Авто"))

        let cancel = app.buttons["settings.transfer.cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        cancel.click()
        XCTAssertTrue(previewTitle.waitForNonExistence(timeout: 5))
        XCTAssertTrue(importButton.exists)
    }
}
