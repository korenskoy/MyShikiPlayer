//
//  LibraryUITests.swift
//  MyShikiPlayerUITests
//

import XCTest

extension MyShikiPlayerUITests {

    @MainActor
    func testLibraryShowsOnlyWorkingFilterSections() throws {
        let app = XCUIApplication()
        app.launch()

        let myListsTab = app.buttons["Мои списки"]
        try XCTSkipUnless(myListsTab.waitForExistence(timeout: 10), "Тесту нужна активная сессия Shikimori.")
        myListsTab.click()

        XCTAssertTrue(app.staticTexts["Моя библиотека"].waitForExistence(timeout: 5))

        let workingSections = ["Год", "Статус", "Тип", "В моём списке"]
        for title in workingSections {
            XCTAssertTrue(
                app.buttons[title].waitForExistence(timeout: 5) || app.staticTexts[title].exists,
                "В библиотеке нет секции «\(title)»"
            )
        }

        let removedEntries = ["Жанры", "Раньше", "Нет в моём списке"]
        for title in removedEntries {
            XCTAssertFalse(app.buttons[title].exists, "В библиотеке остался пункт «\(title)»")
            XCTAssertFalse(app.staticTexts[title].exists, "В библиотеке остался пункт «\(title)»")
        }
    }
}
