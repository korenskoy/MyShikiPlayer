//
//  MyShikiPlayerUITests.swift
//  MyShikiPlayerUITests
//
//  Created by Антон Коренской on 07.04.2026.
//

import XCTest

final class MyShikiPlayerUITests: XCTestCase {

    override func setUpWithError() throws {
        SystemAppearancePreservation.registerIfNeeded()
        // Put setup code here. This method is called before the invocation of each test method in the class.

        // In UI tests it is usually best to stop immediately when a failure occurs.
        continueAfterFailure = false

        // Set initial UI state in setUp when needed (orientation, locale, etc.).
    }

    override func tearDownWithError() throws {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
    }

    @MainActor
    func testExample() throws {
        // UI tests must launch the application that they test.
        let app = XCUIApplication()
        app.launch()

        // Use XCTAssert and related functions to verify your tests produce the correct results.
        // XCUIAutomation Documentation
        // https://developer.apple.com/documentation/xcuiautomation
    }

    @MainActor
    func testKodikDomainPresetsAndCustomFieldAreVisible() throws {
      let app = XCUIApplication()
      app.launch()

      let profile = app.buttons["Профиль"]
      try XCTSkipUnless(profile.waitForExistence(timeout: 10), "Тесту нужна активная сессия Shikimori.")
      profile.click()
      app.buttons["Настройки"].click()

      let domains = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Домены")).firstMatch
      XCTAssertTrue(domains.waitForExistence(timeout: 5))
      let customField = app.textFields["Kodik API"]
      let wasCollapsed = !customField.exists
      if wasCollapsed { domains.click() }
      defer { if wasCollapsed { domains.click() } }

      XCTAssertTrue(customField.waitForExistence(timeout: 5))
      XCTAssertTrue(app.buttons["kodik-api.com"].exists)
      XCTAssertTrue(app.buttons["v1.kod-api.com"].exists)
    }

    @MainActor
    func testLaunchPerformance() throws {
        // This measures how long it takes to launch your application.
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            XCUIApplication().launch()
        }
    }
}
