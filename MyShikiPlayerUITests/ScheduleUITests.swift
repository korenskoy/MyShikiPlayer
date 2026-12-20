//
//  ScheduleUITests.swift
//  MyShikiPlayerUITests
//

import XCTest

extension MyShikiPlayerUITests {

    @MainActor
    func testScheduleSearchAndListFilters() throws {
      let app = XCUIApplication()
      app.launch()

      let ongoingsTab = app.buttons["Онгоинги"]
      try XCTSkipUnless(ongoingsTab.waitForExistence(timeout: 10), "Тесту нужна активная сессия Shikimori.")
      ongoingsTab.click()

      let calendarTab = app.buttons["Календарь"]
      XCTAssertTrue(calendarTab.waitForExistence(timeout: 5))
      calendarTab.click()

      let search = app.textFields["schedule.search"]
      XCTAssertTrue(search.wait(for: \.isHittable, toEqual: true, timeout: 5))
      let emptyValue = search.value as? String
      search.click()
      search.typeText("x")
      XCTAssertTrue((search.value as? String)?.hasSuffix("x") == true)

      let clear = app.buttons["schedule.clearSearch"]
      XCTAssertTrue(clear.waitForExistence(timeout: 5))
      clear.click()
      XCTAssertEqual(search.value as? String, emptyValue)

      let all = app.buttons["schedule.filter.all"]
      let watching = app.buttons["schedule.filter.watching"]
      let inLists = app.buttons["schedule.filter.inLists"]
      XCTAssertTrue(all.waitForExistence(timeout: 5))
      XCTAssertTrue(watching.exists)
      XCTAssertTrue(inLists.exists)
      XCTAssertTrue(all.isSelected)

      watching.click()
      XCTAssertTrue(watching.isSelected)
      XCTAssertFalse(all.isSelected)
      inLists.click()
      XCTAssertTrue(inLists.isSelected)
      all.click()
      XCTAssertTrue(all.isSelected)
      app.typeKey(.escape, modifierFlags: [])
    }
}
