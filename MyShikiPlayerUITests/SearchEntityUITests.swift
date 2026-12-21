//
//  SearchEntityUITests.swift
//  MyShikiPlayerUITests
//

import Carbon.HIToolbox
import XCTest

extension MyShikiPlayerUITests {
  // XCTest can send Command shortcuts when the active keyboard cannot type Latin characters.
  private var usesCyrillic: Bool {
    localizedKey(kVK_ANSI_X, fallback: "x") == "ч"
  }

  @MainActor
  private func launchSearch(_ arguments: String...) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments += ["-search-ui-test", "-AppleLanguages", "(ru)"] + arguments
    app.launch()

    return app
  }

  @MainActor
  func testSearchModeSwitchEntitiesKeyboardAndSheetReturnOnLocalData() throws {
    let app = launchSearch("-entity-ui-test")

    let charactersMode = app.buttons["search.mode.characters"]
    XCTAssertTrue(charactersMode.waitForExistence(timeout: 10))
    let field = app.textFields["searchQuery"]
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    field.click()
    XCTAssertEqual(field.value as? String, "")
    let animeQuery = usesCyrillic ? "ковбой" : "cowboy"
    field.typeText(animeQuery)
    XCTAssertEqual(field.value as? String, animeQuery)
    XCTAssertTrue(app.buttons["search.filters"].waitForExistence(timeout: 5))
    charactersMode.click()
    XCTAssertFalse(app.buttons["search.filters"].exists)
    XCTAssertEqual(field.value as? String, "")

    app.buttons["search.mode.anime"].click()
    XCTAssertEqual(field.value as? String, animeQuery)
    XCTAssertTrue(app.buttons["search.filters"].exists)
    charactersMode.click()
    field.click()
    field.typeText(usesCyrillic ? "наруто" : "naruto")
    let character = app.buttons["search.entity.row.501"]
    XCTAssertTrue(character.waitForExistence(timeout: 5))
    app.typeKey(.return, modifierFlags: [])

    let title = app.staticTexts["entitySheet.title"].firstMatch
    XCTAssertTrue(title.waitForExistence(timeout: 5))
    XCTAssertEqual(title.value as? String, "Наруто Узумаки")
    let close = app.buttons["entitySheet.close"]
    XCTAssertTrue(close.waitForExistence(timeout: 5))
    close.click()
    XCTAssertTrue(character.waitForExistence(timeout: 5))
    XCTAssertTrue(field.waitForExistence(timeout: 5))

    let clear = app.buttons["Очистить запрос"]
    if clear.exists { clear.click() }
    let peopleMode = app.buttons["search.mode.people"]
    XCTAssertTrue(peopleMode.waitForExistence(timeout: 5))
    peopleMode.click()
    field.click()
    field.typeText(usesCyrillic ? "дзюнко" : "junko")
    let person = app.buttons["search.entity.row.601"]
    XCTAssertTrue(person.waitForExistence(timeout: 5))
    app.typeKey(.downArrow, modifierFlags: [])
    app.typeKey(.return, modifierFlags: [])

    XCTAssertTrue(title.waitForExistence(timeout: 5))
    XCTAssertEqual(title.value as? String, "Дзюнко Такэути")
    let work = app.buttons.matching(identifier: "entitySheet.anime.203").firstMatch
    XCTAssertTrue(work.waitForExistence(timeout: 5))
    work.click()
    XCTAssertTrue(app.staticTexts["search.fixtureOpenedAnime.203"].waitForExistence(timeout: 5))
  }

  @MainActor
  func testSearchMangaAndRanobeOnLocalData() throws {
    let app = launchSearch()

    let mangaMode = app.buttons["search.mode.manga"]
    let ranobeMode = app.buttons["search.mode.ranobe"]
    XCTAssertTrue(mangaMode.waitForExistence(timeout: 10))
    XCTAssertTrue(ranobeMode.waitForExistence(timeout: 5))
    let field = app.textFields["searchQuery"]
    XCTAssertTrue(field.waitForExistence(timeout: 5))

    mangaMode.click()
    XCTAssertFalse(app.buttons["search.filters"].exists)
    field.click()
    field.typeText(usesCyrillic ? "берсерк" : "berserk")
    let manga = app.buttons["search.entity.row.2"]
    XCTAssertTrue(manga.waitForExistence(timeout: 5))
    XCTAssertTrue(manga.label.contains("Берсерк"))
    XCTAssertTrue(manga.label.contains("Манга"))
    XCTAssertTrue(manga.label.contains("Глав: 364"))
    XCTAssertTrue(manga.label.contains("Томов: 41"))
    XCTAssertTrue(manga.label.contains("Shikimori"))

    let clear = app.buttons["Очистить запрос"]
    if clear.exists { clear.click() }
    ranobeMode.click()
    field.click()
    field.typeText(usesCyrillic ? "мастера" : "sword")
    let ranobe = app.buttons["search.entity.row.21479"]
    XCTAssertTrue(ranobe.waitForExistence(timeout: 5))
    XCTAssertTrue(ranobe.label.contains("Мастера меча онлайн"))
    XCTAssertTrue(ranobe.label.contains("Ранобэ"))
    XCTAssertTrue(ranobe.label.contains("Глав: 50"))
    XCTAssertFalse(ranobe.label.contains("Томов"))
    XCTAssertTrue(ranobe.label.contains("Shikimori"))
  }
}
