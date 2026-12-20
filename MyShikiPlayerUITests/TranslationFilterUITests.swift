import XCTest

extension MyShikiPlayerUITests {
  @MainActor
  func testTranslationFiltersCanBeClearedWithoutChangingPlaybackChoice() throws {
    let app = launchShikicinema("-with-kodik", "-anime365-saved", "-anime365-active")
    let picker = app.buttons["translation.picker"]
    XCTAssertTrue(picker.waitForExistence(timeout: 10))
    picker.click()
    let services = app.descendants(matching: .any)["translation.service"]
    XCTAssertTrue(services.waitForExistence(timeout: 5))
    services.radioButtons["Anime365"].click()
    let search = app.textFields["translation.search"]
    XCTAssertTrue(search.waitForExistence(timeout: 5))
    search.click()
    search.typeText("studio")
    XCTAssertTrue(app.buttons["translation.option.anime365.7"].waitForNonExistence(timeout: 3))
    XCTAssertTrue(app.buttons["translation.option.anime365.10"].exists)
    search.typeText("zzz")
    let reset = app.buttons["translation.reset"]
    XCTAssertTrue(reset.waitForExistence(timeout: 3))
    reset.click()
    XCTAssertTrue(app.buttons["translation.option.anime365.7"].waitForExistence(timeout: 3))
    app.popUpButtons["translation.kind"].click()
    app.menuItems["Субтитры"].click()
    XCTAssertFalse(app.buttons["translation.option.anime365.8"].exists)
    XCTAssertTrue((picker.value as? String)?.contains("Kodik") == true)
  }
}
