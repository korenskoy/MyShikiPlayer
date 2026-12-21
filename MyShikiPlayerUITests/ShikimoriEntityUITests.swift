//
//  ShikimoriEntityUITests.swift
//  MyShikiPlayerUITests
//

import XCTest

extension MyShikiPlayerUITests {
    @MainActor
    func testCharacterToActorAndAnimeWorkOnLocalData() throws {
        let app = launchShikicinema("-roles-ui-test")
        let header = app.staticTexts["details.roles.header"]
        XCTAssertTrue(header.waitForExistence(timeout: 10))
        for _ in 0..<8 where !header.isHittable {
            app.scrollViews.firstMatch.scroll(byDeltaX: 0, deltaY: -280)
        }
        header.scroll(byDeltaX: 0, deltaY: -150)

        let character = app.buttons["details.roles.open.character.501"]
        XCTAssertTrue(character.waitForExistence(timeout: 5))
        for _ in 0..<4 {
            if character.isHittable { break }
            app.scrollViews.firstMatch.scroll(byDeltaX: 0, deltaY: -200)
        }
        character.click()

        let title = app.staticTexts["entitySheet.title"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.value as? String, "Наруто Узумаки")
        let close = app.buttons["entitySheet.close"]
        XCTAssertTrue(close.isHittable)
        XCTAssertTrue(app.buttons["entitySheet.web"].exists)

        let actor = app.buttons["entitySheet.open.person.601"]
        XCTAssertTrue(actor.waitForExistence(timeout: 5))
        actor.click()
        let personWork = app.buttons.matching(identifier: "entitySheet.anime.203").firstMatch
        XCTAssertTrue(personWork.waitForExistence(timeout: 5))
        XCTAssertEqual(title.value as? String, "Дзюнко Такэути")
        XCTAssertTrue(close.isHittable)
        XCTAssertTrue(app.buttons["entitySheet.web"].exists)
        personWork.click()
        XCTAssertTrue(app.staticTexts["details.fixtureOpenedAnime.203"].waitForExistence(timeout: 5))
    }
}
