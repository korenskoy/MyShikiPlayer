import XCTest

extension MyShikiPlayerUITests {
  @MainActor
  func testJumpToEpisodeInNumberGrid() throws {
    try verifyJumpToEpisode(previews: false)
  }

  @MainActor
  func testJumpToEpisodeInPreviewGrid() throws {
    try verifyJumpToEpisode(previews: true)
  }

  @MainActor
  private func verifyJumpToEpisode(previews: Bool) throws {
    let app = XCUIApplication()
    app.launchArguments = ["-library-details-rate-ui-test", "-shikicinema-ui-test", "-long-series", "-AppleLanguages", "(ru)"]
    if previews { app.launchArguments.append("-grouped-episode-previews") }
    app.launch()

    let field = app.textFields["episode.jump"]
    XCTAssertTrue(field.waitForExistence(timeout: 10))
    field.click()
    field.typeText("121")
    field.typeKey(.return, modifierFlags: [])
    XCTAssertTrue(app.staticTexts["episode.jump.error"].waitForExistence(timeout: 3))
    app.typeKey(.escape, modifierFlags: [])
    field.click()
    field.typeKey("a", modifierFlags: .command)
    field.typeText("100")
    field.typeKey(.return, modifierFlags: [])

    let target = app.buttons["translation.episode.100"]
    XCTAssertTrue(target.waitForExistence(timeout: 5))
    XCTAssertTrue(waitUntil(timeout: 3) { target.isHittable })
    XCTAssertFalse(app.buttons["translation.episode.2"].exists)
    target.rightClick()
    let mark = app.menuItems["Просмотрено по 100-ю включительно"]
    XCTAssertTrue(mark.waitForExistence(timeout: 3))
    mark.click()
    let message = app.staticTexts.matching(NSPredicate(format: "value CONTAINS %@", "Было: 1, станет: 100")).firstMatch
    XCTAssertTrue(message.waitForExistence(timeout: 4))
    app.buttons["Отменить"].click()
  }
}
