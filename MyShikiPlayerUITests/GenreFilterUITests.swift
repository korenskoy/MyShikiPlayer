//
//  GenreFilterUITests.swift
//  MyShikiPlayerUITests
//

import XCTest

extension MyShikiPlayerUITests {
    @MainActor
    func testGenreGroupsSelectionExclusionAndLastThemeOnLocalData() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-genre-filter-ui-test", "-AppleLanguages", "(ru)"]
        app.launch()

        let genreGroup = app.staticTexts["filter.genreGroup.genre"]
        let themeGroup = app.staticTexts["filter.genreGroup.theme"]
        let demographicGroup = app.staticTexts["filter.genreGroup.demographic"]
        XCTAssertTrue(genreGroup.waitForExistence(timeout: 10))
        XCTAssertTrue(themeGroup.exists)
        XCTAssertTrue(demographicGroup.exists)
        XCTAssertLessThan(genreGroup.frame.minY, themeGroup.frame.minY)
        XCTAssertLessThan(themeGroup.frame.minY, demographicGroup.frame.minY)

        let action = app.buttons["filter.genre.genre.v2.1"]
        XCTAssertTrue(action.exists)
        action.click()
        let selectedGroup = app.staticTexts["filter.genreGroup.selected"]
        XCTAssertTrue(selectedGroup.waitForExistence(timeout: 5))
        XCTAssertLessThan(selectedGroup.frame.minY, genreGroup.frame.minY)
        XCTAssertTrue(app.buttons["Снять фильтр Экшен"].waitForExistence(timeout: 5))

        let horror = app.buttons["filter.genre.theme.v2.14"]
        horror.rightClick()
        let exclude = app.menuItems["Исключить"]
        XCTAssertTrue(exclude.waitForExistence(timeout: 5))
        exclude.click()

        let exclusionChip = app.buttons["Снять фильтр Без темы «Ужасы»"]
        XCTAssertTrue(exclusionChip.waitForExistence(timeout: 5))
        let selectedHorror = app.buttons["filter.genre.selected.v2.14"]
        XCTAssertTrue(selectedHorror.waitForExistence(timeout: 5))
        selectedHorror.click()
        XCTAssertTrue(exclusionChip.waitForNonExistence(timeout: 5))
        XCTAssertTrue(selectedGroup.exists)

        app.buttons["Снять фильтр Экшен"].click()
        XCTAssertTrue(selectedGroup.waitForNonExistence(timeout: 5))

        let lastTheme = app.buttons["filter.genre.theme.v2.16"]
        XCTAssertTrue(lastTheme.waitForExistence(timeout: 5))
        XCTAssertTrue(lastTheme.isHittable)
        lastTheme.typeKey(.space, modifierFlags: [])
        XCTAssertTrue(app.buttons["Снять фильтр Школа"].waitForExistence(timeout: 5))
    }
}
