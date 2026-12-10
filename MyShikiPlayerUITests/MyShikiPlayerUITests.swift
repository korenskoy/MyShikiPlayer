//
//  MyShikiPlayerUITests.swift
//  MyShikiPlayerUITests
//
//  Created by Антон Коренской on 07.04.2026.
//

import Carbon.HIToolbox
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
    func testSearchTabOpensSectionAndShortcutRefocusesField() throws {
      let app = XCUIApplication()
      app.launch()

      let searchTab = app.buttons["Поиск"]
      try XCTSkipUnless(searchTab.waitForExistence(timeout: 10), "Тесту нужна активная сессия Shikimori.")
      searchTab.click()

      let field = app.textFields["searchQuery"]
      XCTAssertTrue(field.waitForExistence(timeout: 5))
      XCTAssertTrue(app.staticTexts["Поиск"].exists)

      field.typeText("x")
      XCTAssertTrue((field.value as? String)?.hasSuffix("x") == true)

      app.typeKey(.escape, modifierFlags: [])
      app.typeKey(.escape, modifierFlags: [])
      let emptyValue = field.value as? String
      app.typeKey(localizedKey(kVK_ANSI_X, fallback: "x"), modifierFlags: [])
      XCTAssertEqual(field.value as? String, emptyValue)

      app.activate()
      app.windows["main"].typeKey(localizedKey(kVK_ANSI_K, fallback: "k"), modifierFlags: .command)
      field.typeText("x")
      XCTAssertEqual(field.value as? String, "x")
      app.typeKey(.escape, modifierFlags: [])
    }

    // XCUITest needs a character that the active keyboard layout can type.
    private func localizedKey(_ keyCode: Int, fallback: String) -> String {
      guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
            let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return fallback }

      let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue()
      guard let bytes = CFDataGetBytePtr(data) else { return fallback }

      let layout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
      var deadKey: UInt32 = 0
      var length = 0
      var character: UniChar = 0
      let result = withExtendedLifetime(data) {
        UCKeyTranslate(
          layout, UInt16(keyCode), UInt16(kUCKeyActionDown), 0, UInt32(LMGetKbdType()),
          OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKey, 1, &length, &character
        )
      }

      guard result == noErr, length == 1, character > 127 else { return fallback }
      return String(decoding: [character], as: UTF16.self)
    }

    @MainActor
    func testLaunchPerformance() throws {
        // This measures how long it takes to launch your application.
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            XCUIApplication().launch()
        }
    }
}
