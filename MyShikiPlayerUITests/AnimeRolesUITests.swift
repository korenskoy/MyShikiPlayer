//
//  AnimeRolesUITests.swift
//  MyShikiPlayerUITests
//

import XCTest

extension MyShikiPlayerUITests {
    @MainActor
    func testAnimeRolesShowMainDirectorSearchAndVoiceActorsOnLocalData() throws {
        let app = launchShikicinema("-roles-ui-test")
        let header = app.staticTexts["details.roles.header"]
        XCTAssertTrue(header.waitForExistence(timeout: 10))
        for _ in 0..<8 where !header.isHittable {
            app.scrollViews.firstMatch.scroll(byDeltaX: 0, deltaY: -280)
        }
        header.scroll(byDeltaX: 0, deltaY: -150)
        XCTAssertTrue(app.buttons["details.roles.open.character.501"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["details.roles.open.person.503"].exists)

        let allRoles = app.buttons["details.roles.all"]
        XCTAssertTrue(allRoles.waitForExistence(timeout: 5))
        for _ in 0..<3 {
            if allRoles.isHittable { break }
            app.scrollViews.firstMatch.scroll(byDeltaX: 0, deltaY: -250)
        }
        allRoles.click()

        let expand = app.buttons["details.roles.expand.501"]
        XCTAssertTrue(expand.waitForExistence(timeout: 5))
        expand.click()
        let actor = app.buttons["details.roles.voice.open.601"]
        XCTAssertTrue(actor.waitForExistence(timeout: 5))
        actor.click()

        let close = app.buttons["entitySheet.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))

        let search = app.textFields["details.roles.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.click()
        search.typeText(usesCyrillic ? "наруто" : "naruto")
        XCTAssertTrue(app.buttons["details.roles.expand.501"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["details.roles.expand.502"].waitForNonExistence(timeout: 5))
        app.buttons["details.roles.close"].click()
        XCTAssertTrue(header.waitForExistence(timeout: 5))
    }

    @MainActor
    func testAnimeRolesErrorShowsRetryOnLocalData() throws {
        let app = launchShikicinema("-roles-error-ui-test")
        let header = app.staticTexts["details.roles.header"]
        XCTAssertTrue(header.waitForExistence(timeout: 10))
        for _ in 0..<8 where !header.isHittable {
            app.scrollViews.firstMatch.scroll(byDeltaX: 0, deltaY: -280)
        }
        header.scroll(byDeltaX: 0, deltaY: -150)
        XCTAssertTrue(app.buttons["details.roles.retry"].waitForExistence(timeout: 5))
    }
}
