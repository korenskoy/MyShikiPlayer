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

  @MainActor
  func testHostingFilterHidesAllShowsReasonAndRestoresWhileAnime365Stays() throws {
    let app = launchShikicinema("-hosts-filter-ui-test")
    let show = app.buttons["shikicinema.show"]
    XCTAssertTrue(show.waitForExistence(timeout: 10))
    show.click()
    if app.buttons["shikicinema.hosts.showAll"].waitForExistence(timeout: 2) {
      app.buttons["shikicinema.hosts.showAll"].click()
    }
    XCTAssertTrue(app.buttons["shikicinema.open.101"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["shikicinema.open.102"].exists)
    XCTAssertTrue(app.buttons["shikicinema.play.7"].exists)

    let hosts = app.buttons["shikicinema.hosts"]
    XCTAssertTrue(hosts.waitForExistence(timeout: 5))
    hosts.click()
    let alpha = app.descendants(matching: .any)["shikicinema.host.alpha.example"]
    let beta = app.descendants(matching: .any)["shikicinema.host.beta.example"]
    XCTAssertTrue(alpha.waitForExistence(timeout: 5))
    XCTAssertTrue(beta.waitForExistence(timeout: 5))
    if alpha.label.contains("скрыт") { alpha.click() }
    if beta.label.contains("скрыт") { beta.click() }
    alpha.click()
    beta.click()
    app.buttons["shikicinema.hosts.done"].click()

    let hidden = app.staticTexts["shikicinema.hiddenFilter"]
    XCTAssertTrue(hidden.waitForExistence(timeout: 5))
    XCTAssertTrue(hidden.label.contains("скрыты"))
    XCTAssertFalse(app.buttons["shikicinema.open.101"].exists)
    XCTAssertFalse(app.buttons["shikicinema.open.102"].exists)
    XCTAssertTrue(app.buttons["shikicinema.play.7"].exists)

    let showAll = app.buttons["shikicinema.hosts.showAll"]
    XCTAssertTrue(showAll.waitForExistence(timeout: 5))
    showAll.click()
    XCTAssertTrue(app.buttons["shikicinema.open.101"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["shikicinema.open.102"].exists)
    XCTAssertFalse(hidden.exists)
  }
}
