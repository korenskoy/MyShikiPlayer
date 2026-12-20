//
//  SeasonFilterUITests.swift
//  MyShikiPlayerUITests
//

import XCTest

extension MyShikiPlayerUITests {
    @MainActor
    func testCustomSeasonRangeValidationAndRemovalOnLocalData() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-season-filter-ui-test", "-AppleLanguages", "(ru)"]
        app.launch()

        let from = app.textFields["filter.season.range.from"]
        let to = app.textFields["filter.season.range.to"]
        XCTAssertTrue(from.waitForExistence(timeout: 10))
        XCTAssertTrue(to.waitForExistence(timeout: 5))

        from.click()
        from.typeText("2009")
        to.click()
        to.typeText("2001")
        app.buttons["filter.season.range.add"].click()

        let rangeHint = app.staticTexts["filter.season.range.hint"]
        XCTAssertTrue(rangeHint.waitForExistence(timeout: 5))
        XCTAssertTrue(rangeHint.label.contains("не может быть больше"))
        XCTAssertFalse(app.buttons["Снять фильтр 2009-2001"].exists)

        replaceText(in: from, app: app, with: "2001")
        replaceText(in: to, app: app, with: "2009")
        app.buttons["filter.season.range.add"].click()

        let rangeChip = app.buttons["Снять фильтр 2001-2009"]
        XCTAssertTrue(rangeChip.waitForExistence(timeout: 5))
        XCTAssertTrue(rangeHint.waitForNonExistence(timeout: 5))

        let seasonYear = app.textFields["filter.season.year"]
        XCTAssertTrue(seasonYear.waitForExistence(timeout: 5))
        seasonYear.click()
        seasonYear.typeText("2009")
        app.buttons["filter.season.add"].click()

        let seasonChip = app.buttons["Снять фильтр Весна 2009"]
        XCTAssertTrue(seasonChip.waitForExistence(timeout: 5))

        seasonChip.click()
        XCTAssertTrue(seasonChip.waitForNonExistence(timeout: 5))
        XCTAssertTrue(rangeChip.exists)
    }

    @MainActor
    private func replaceText(in field: XCUIElement, app: XCUIApplication, with text: String) {
        field.click()
        app.typeKey("a", modifierFlags: [.command])
        field.typeText(text)
    }
}
