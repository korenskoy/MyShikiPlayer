//
//  LibraryUITests.swift
//  MyShikiPlayerUITests
//

import XCTest

extension MyShikiPlayerUITests {

    @MainActor
    func testLibraryCardContextMenuRetriesIncrementOnLocalData() throws {
        let app = XCUIApplication()
        app.launchArguments += [
            "-library-ui-test", "-library-mutation-fail-once", "-library.variant", "grid"
        ]
        app.launch()

        let card = app.buttons["library.card.100"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        XCTAssertEqual(card.value as? String, "1 / 3")

        card.rightClick()
        XCTAssertTrue(app.menuItems["Изменить статус"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.menuItems["Оценить"].exists)
        let increment = app.menuItems["+1 серия"]
        XCTAssertTrue(increment.exists)
        increment.click()

        let error = app.staticTexts["Не удалось сохранить изменения для «Тестовый сериал»."]
        XCTAssertTrue(error.waitForExistence(timeout: 5))
        XCTAssertEqual(card.value as? String, "1 / 3")

        let retry = app.descendants(matching: .any)["library.mutationRetry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        retry.click()

        XCTAssertTrue(error.waitForNonExistence(timeout: 5))
        XCTAssertEqual(card.value as? String, "2 / 3")
    }

    @MainActor
    func testLibraryDenseCardRatesAndClearsScore() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-library-ui-test", "-library.variant", "dense"]
        app.launch()
        let card = app.buttons["library.card.100"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))

        func openScores() {
            card.rightClick()
            app.menuItems["Оценить"].hover()
            XCTAssertTrue(app.menuItems["Снять оценку"].waitForExistence(timeout: 3))
        }

        openScores()
        XCTAssertFalse(app.menuItems["7"].isEnabled)
        app.menuItems["9"].click()
        openScores()
        XCTAssertFalse(app.menuItems["9"].isEnabled)
        app.menuItems["Снять оценку"].click()
        openScores()
        XCTAssertFalse(app.menuItems["Снять оценку"].isEnabled)
        app.typeKey(.escape, modifierFlags: [])
    }

    @MainActor
    func testLibraryRowChangesStatusAndStopsAtFinalEpisode() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-library-ui-test", "-library.variant", "rows"]
        app.launch()
        let card = app.buttons["library.card.100"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.rightClick()
        app.menuItems["Изменить статус"].hover()
        app.menuItems["Пересматриваю"].click()
        card.rightClick()
        app.menuItems["Изменить статус"].hover()
        XCTAssertTrue(app.menuItems["Пересматриваю"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.menuItems["Пересматриваю"].isEnabled)
        app.typeKey(.escape, modifierFlags: [])
        app.typeKey(.escape, modifierFlags: [])

        for _ in 1...2 {
            card.rightClick()
            app.menuItems["+1 серия"].click()
        }

        card.rightClick()
        XCTAssertFalse(app.menuItems["+1 серия"].isEnabled)
        app.menuItems["Изменить статус"].hover()
        XCTAssertTrue(app.menuItems["Просмотрено"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.menuItems["Просмотрено"].isEnabled)
        app.typeKey(.escape, modifierFlags: [])
    }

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
