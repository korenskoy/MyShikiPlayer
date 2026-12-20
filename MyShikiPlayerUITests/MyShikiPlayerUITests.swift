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
      XCTAssertTrue(app.buttons["anime365.settings"].exists)
    }

    @MainActor
    private func launchShikicinema(_ arguments: String...) -> XCUIApplication {
      let app = XCUIApplication()
      app.launchArguments += ["-shikicinema-ui-test", "-AppleLanguages", "(ru)"] + arguments
      app.launch()

      return app
    }

    @MainActor
    func testAnime365FailureKeepsBrowserAvailable() throws {
      let app = launchShikicinema()
      let show = app.buttons["shikicinema.show"]
      XCTAssertTrue(show.waitForExistence(timeout: 10))
      show.click()
      let play = app.buttons["shikicinema.play.7"]
      XCTAssertTrue(play.waitForExistence(timeout: 5))
      play.click()

      let field = app.secureTextFields["anime365.token"]
      XCTAssertTrue(field.waitForExistence(timeout: 5))
      XCTAssertTrue(app.staticTexts["Настройки"].exists)
      XCTAssertTrue(app.staticTexts["Видео Anime365"].isHittable)
      XCTAssertTrue(field.isHittable)
      XCTAssertTrue(app.descendants(matching: .any)["anime365.subscribe"].exists)
      XCTAssertTrue(app.descendants(matching: .any)["anime365.authorize"].exists)
      app.buttons["anime365.check"].click()
      XCTAssertTrue(app.staticTexts["anime365.result"].waitForExistence(timeout: 5))
      app.buttons["settings.close"].click()
      XCTAssertTrue(field.waitForNonExistence(timeout: 5))
      XCTAssertTrue(app.buttons["shikicinema.open.anime365.7"].isEnabled)
    }

    @MainActor
    func testAnime365SelectionResumesAfterConnecting() throws {
      let app = launchShikicinema("-anime365-active")
      let show = app.buttons["shikicinema.show"]
      XCTAssertTrue(show.waitForExistence(timeout: 10))
      show.click()
      let picker = app.popUpButtons["shikicinema.anime365"]
      XCTAssertTrue(picker.waitForExistence(timeout: 5))
      XCTAssertEqual(picker.value as? String, "Студия · субтитры · русский")
      picker.click()
      let menu = app.menus.containing(.menuItem, identifier: "Дубляж · озвучка").firstMatch
      XCTAssertTrue(menu.waitForExistence(timeout: 3))
      let titles = menu.menuItems.allElementsBoundByIndex.map(\.title).filter { !$0.isEmpty }
      XCTAssertEqual(titles, [
        "Русский", "Дубляж · озвучка", "Студия · субтитры", "Английский", "Studio A · озвучка",
        "Studio B · озвучка", "Японский", "Original · оригинал", "Язык не указан", "Other · озвучка"
      ])
      menu.menuItems["Studio A · озвучка"].click()

      let play = app.buttons["shikicinema.play.12"]
      XCTAssertTrue(play.waitForExistence(timeout: 5))
      XCTAssertEqual(picker.value as? String, "Studio A · озвучка · английский")
      play.click()
      let field = app.secureTextFields["anime365.token"]
      XCTAssertTrue(field.waitForExistence(timeout: 5))
      field.click()
      field.typeText("123456")
      app.buttons["anime365.check"].click()

      XCTAssertTrue(field.waitForNonExistence(timeout: 5))
      XCTAssertTrue(play.waitForNonExistence(timeout: 5))
      XCTAssertTrue(show.isEnabled)
      XCTAssertTrue(app.buttons["translation.picker"].waitForExistence(timeout: 5))
      XCTAssertTrue(app.buttons["translation.watch"].isEnabled)
    }

    @MainActor
    func testSavedAnime365TokenCanBeCheckedOrReplaced() throws {
      let app = launchShikicinema("-anime365-saved")
      let show = app.buttons["shikicinema.show"]
      XCTAssertTrue(show.waitForExistence(timeout: 10))
      show.click()
      let play = app.buttons["shikicinema.play.7"]
      XCTAssertTrue(play.waitForExistence(timeout: 5))
      play.click()

      let saved = app.staticTexts["anime365.saved"]
      let subscribe = app.descendants(matching: .any)["anime365.subscribe"]
      let field = app.secureTextFields["anime365.token"]
      XCTAssertTrue(saved.waitForExistence(timeout: 5))
      XCTAssertTrue(subscribe.exists)
      XCTAssertFalse(field.exists)
      app.buttons["anime365.replace"].click()
      XCTAssertTrue(field.waitForExistence(timeout: 5))
      XCTAssertFalse(subscribe.exists)
      app.buttons["anime365.check"].click()
      XCTAssertTrue(app.staticTexts["anime365.result"].waitForExistence(timeout: 5))
      XCTAssertFalse(subscribe.exists)
      app.buttons["anime365.cancel"].click()
      XCTAssertTrue(saved.waitForExistence(timeout: 5))
      XCTAssertFalse(field.exists)

      app.buttons["anime365.check"].click()
      XCTAssertTrue(subscribe.waitForExistence(timeout: 5))
      XCTAssertTrue(saved.exists)

      let disconnect = app.buttons["anime365.disconnect"]
      XCTAssertEqual(disconnect.frame.height, app.buttons["anime365.replace"].frame.height, accuracy: 1)
      disconnect.click()
      XCTAssertTrue(field.waitForExistence(timeout: 5))
      XCTAssertFalse(saved.exists)
    }

    @MainActor
    func testOtherTranslationsWithEmptyKodik() throws {
      let app = launchShikicinema()
      let show = app.buttons["shikicinema.show"]
      XCTAssertTrue(show.waitForExistence(timeout: 10))
      XCTAssertTrue(show.isEnabled)
      XCTAssertFalse(app.buttons["Kodik недоступен"].exists)
      XCTAssertFalse(app.buttons["translation.picker"].exists)
      XCTAssertFalse(app.buttons["translation.watch"].exists)
      XCTAssertTrue(app.staticTexts["3 эпизода"].exists)
      show.click()

      let field = app.textFields["shikicinema.episode"]
      XCTAssertTrue(field.waitForExistence(timeout: 5))
      let anonymous = app.buttons["shikicinema.open.1"]
      XCTAssertTrue(anonymous.waitForExistence(timeout: 5))
      XCTAssertTrue(anonymous.label.contains("№1"))
      XCTAssertEqual(app.staticTexts["shikicinema.videoSubscription"].value as? String, "Для просмотра видео Anime365 нужна подписка.")
      let play = app.buttons["shikicinema.play.7"]
      XCTAssertTrue(play.label.contains("Студия"))
      XCTAssertTrue(play.label.contains("субтитры"))
      field.click()
      field.typeKey(.rightArrow, modifierFlags: [])
      field.typeKey(.delete, modifierFlags: [])
      field.typeText("2\n")

      let second = app.buttons["shikicinema.open.2"]
      XCTAssertTrue(second.waitForExistence(timeout: 5))
      second.click()
      let error = app.staticTexts["Не удалось открыть браузер"]
      XCTAssertTrue(error.waitForExistence(timeout: 5))
      app.typeKey(.escape, modifierFlags: [])
      XCTAssertTrue(error.waitForNonExistence(timeout: 5))
      app.typeKey(.escape, modifierFlags: [])
      XCTAssertTrue(field.waitForNonExistence(timeout: 5))
      XCTAssertTrue(show.isEnabled)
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

// MARK: - Unified translation picker

extension MyShikiPlayerUITests {
    @MainActor
    func testSubscriberCanHoverAndChooseWithoutSubscriptionNotice() throws {
      let app = launchShikicinema("-with-kodik", "-anime365-saved", "-anime365-active")
      let picker = app.buttons["translation.picker"]
      XCTAssertTrue(picker.waitForExistence(timeout: 10))
      picker.click()

      let video = app.buttons["translation.option.anime365.7"]
      let kodik = app.buttons["translation.option.kodik.7"]
      XCTAssertTrue(kodik.waitForExistence(timeout: 5))
      XCTAssertFalse(video.exists)
      let services = app.descendants(matching: .any)["translation.service"]
      XCTAssertTrue(services.waitForExistence(timeout: 5))
      services.radioButtons["Anime365"].click()

      XCTAssertTrue(video.waitForExistence(timeout: 5))
      XCTAssertFalse(kodik.exists)
      XCTAssertTrue((picker.value as? String)?.contains("Kodik") == true)
      XCTAssertFalse(app.staticTexts["Для просмотра видео Anime365 нужна подписка."].exists)
      app.buttons["translation.option.anime365.8"].hover()
      let before = video.screenshot().pngRepresentation
      video.hover()
      XCTAssertNotEqual(video.screenshot().pngRepresentation, before)
      video.click()
      XCTAssertTrue(video.waitForNonExistence(timeout: 5))
      XCTAssertTrue((picker.value as? String)?.contains("Anime365") == true)

      XCTAssertFalse((picker.value as? String)?.contains("подписке") == true)
      picker.click()
      XCTAssertTrue(video.waitForExistence(timeout: 5))
      XCTAssertFalse(kodik.exists)
      app.typeKey(.escape, modifierFlags: [])
      app.buttons["shikicinema.show"].click()
      XCTAssertTrue(app.buttons["shikicinema.play.7"].waitForExistence(timeout: 5))
      XCTAssertFalse(app.staticTexts["shikicinema.videoSubscription"].exists)
    }

    @MainActor
    func testKeyboardCanSelectAnotherTranslation() throws {
      let app = launchShikicinema("-with-kodik", "-anime365-saved", "-anime365-active")
      let picker = app.buttons["translation.picker"]
      XCTAssertTrue(picker.waitForExistence(timeout: 10))
      picker.click()

      let selected = app.buttons["translation.option.kodik.7"]
      XCTAssertTrue(selected.waitForExistence(timeout: 5))
      app.typeKey(.rightArrow, modifierFlags: [])
      let video = app.buttons["translation.option.anime365.7"]
      XCTAssertTrue(video.waitForExistence(timeout: 5))
      app.typeKey(.downArrow, modifierFlags: [])
      app.typeKey(.return, modifierFlags: [])
      XCTAssertTrue(video.waitForNonExistence(timeout: 5))
      let choice = try XCTUnwrap(picker.value as? String)
      XCTAssertTrue(choice.contains("Anime365") && choice.contains("Студия"), choice)
    }

    @MainActor
    func testMissingTranslationOffersOtherOptionsForEpisode() throws {
      let app = launchShikicinema("-with-kodik", "-anime365-saved", "-anime365-active")
      let episode = app.buttons["translation.episode.2"]
      XCTAssertTrue(episode.waitForExistence(timeout: 10))
      let picker = app.buttons["translation.picker"]
      XCTAssertTrue((picker.value as? String)?.contains("Kodik") == true)
      episode.click()

      XCTAssertTrue(app.buttons["translation.option.anime365.7"].waitForExistence(timeout: 5))
      XCTAssertFalse(app.buttons["translation.option.kodik.7"].exists)
      XCTAssertFalse(app.descendants(matching: .any)["translation.service"].exists)
      XCTAssertFalse(app.secureTextFields["anime365.token"].exists)
      app.typeKey(.escape, modifierFlags: [])
      XCTAssertTrue((picker.value as? String)?.contains("Kodik") == true)
    }

    @MainActor
    func testKodikFailureShowsFriendlyErrorAndRetries() throws {
      let app = launchShikicinema("-kodik-failed")
      let picker = app.buttons["translation.picker"]
      XCTAssertTrue(picker.waitForExistence(timeout: 10))
      XCTAssertEqual(picker.value as? String, "Kodik недоступен")
      picker.click()

      XCTAssertTrue(app.staticTexts["Не удалось загрузить переводы Kodik"].waitForExistence(timeout: 5))
      XCTAssertFalse(app.buttons["translation.retry"].exists)
      let retry = app.buttons["translation.kodikRetry"]
      XCTAssertTrue(retry.waitForExistence(timeout: 5))
      retry.click()

      XCTAssertTrue(app.buttons["translation.option.kodik.7"].waitForExistence(timeout: 5))
      XCTAssertFalse(app.staticTexts["Не удалось загрузить переводы Kodik"].exists)
      XCTAssertFalse(retry.exists)
    }

    @MainActor
    func testRetryKeepsCurrentAnime365Translation() throws {
      let app = launchShikicinema("-kodik-failed", "-anime365-saved", "-anime365-active")
      let picker = app.buttons["translation.picker"]
      XCTAssertTrue(picker.waitForExistence(timeout: 10))
      picker.click()

      let video = app.buttons["translation.option.anime365.7"]
      XCTAssertTrue(video.waitForExistence(timeout: 5))
      let selected = try XCTUnwrap(picker.value as? String)
      XCTAssertTrue(selected.contains("Anime365"))
      app.buttons["translation.kodikRetry"].click()

      let services = app.descendants(matching: .any)["translation.service"]
      XCTAssertTrue(services.waitForExistence(timeout: 5))
      XCTAssertTrue(video.exists)
      XCTAssertEqual(picker.value as? String, selected)
      services.radioButtons["Kodik"].click()
      XCTAssertTrue(app.buttons["translation.option.kodik.7"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testExpiredSubscriptionLeavesAnime365OnlyInShikicinema() throws {
      let app = launchShikicinema("-with-kodik", "-anime365-saved")
      let picker = app.buttons["translation.picker"]
      XCTAssertTrue(picker.waitForExistence(timeout: 10))
      picker.click()

      XCTAssertTrue(app.buttons["translation.option.kodik.7"].waitForExistence(timeout: 5))
      XCTAssertFalse(app.buttons["translation.option.anime365.7"].exists)
      XCTAssertFalse(app.descendants(matching: .any)["translation.service"].exists)
      XCTAssertFalse(app.staticTexts["Для просмотра видео Anime365 нужна подписка."].exists)
      app.typeKey(.escape, modifierFlags: [])

      app.buttons["shikicinema.show"].click()
      XCTAssertTrue(app.buttons["shikicinema.play.7"].waitForExistence(timeout: 5))
      XCTAssertTrue(app.staticTexts["shikicinema.videoSubscription"].exists)
    }
}
