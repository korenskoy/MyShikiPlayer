//
//  ThemeSettingsUITests.swift
//  MyShikiPlayerUITests
//

import XCTest

extension MyShikiPlayerUITests {
    @MainActor
    func testCustomDayAndNightThemePairsPersistOnIsolatedData() throws {
        let app = XCUIApplication()
        app.launchArguments += [
            "-theme-settings-ui-test", "-theme-settings-ui-test-reset",
            "-AppleLanguages", "(ru)"
        ]
        app.launch()

        let storedTheme = app.staticTexts["themeSettingsFixture.themeId"]
        let resolvedTheme = app.staticTexts["themeSettingsFixture.resolvedId"]
        XCTAssertTrue(storedTheme.waitForExistence(timeout: 10))
        XCTAssertEqual(storedTheme.label, "auto.otaku")
        XCTAssertTrue(["midnight", "paper"].contains(resolvedTheme.label))

        app.buttons["settings.theme.light.slate"].click()
        XCTAssertTrue(waitUntil(timeout: 5) { storedTheme.label == "auto.midnight-slate" })
        XCTAssertTrue(["midnight", "slate"].contains(resolvedTheme.label))

        app.buttons["settings.theme.dark.plum"].click()
        XCTAssertTrue(waitUntil(timeout: 5) { storedTheme.label == "auto.plum" })
        XCTAssertTrue(["plum", "slate"].contains(resolvedTheme.label))

        app.buttons["settings.theme.light.paper"].click()
        XCTAssertTrue(waitUntil(timeout: 5) { storedTheme.label == "auto.plum-paper" })
        let resolvedBeforeRelaunch = resolvedTheme.label
        XCTAssertTrue(["plum", "paper"].contains(resolvedBeforeRelaunch))

        app.terminate()
        app.launchArguments = [
            "-theme-settings-ui-test", "-AppleLanguages", "(ru)"
        ]
        app.launch()

        let reloadedStoredTheme = app.staticTexts["themeSettingsFixture.themeId"]
        let reloadedResolvedTheme = app.staticTexts["themeSettingsFixture.resolvedId"]
        XCTAssertTrue(reloadedStoredTheme.waitForExistence(timeout: 10))
        XCTAssertEqual(reloadedStoredTheme.label, "auto.plum-paper")
        XCTAssertEqual(reloadedResolvedTheme.label, resolvedBeforeRelaunch)
    }
}
