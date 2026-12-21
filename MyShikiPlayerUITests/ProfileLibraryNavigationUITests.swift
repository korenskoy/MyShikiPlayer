//
//  ProfileLibraryNavigationUITests.swift
//  MyShikiPlayerUITests
//

import XCTest

extension MyShikiPlayerUITests {
    @MainActor
    func testProfileStatusOpensFilteredLibraryTabAndBackReturnsToProfileOnLocalData() throws {
        let app = XCUIApplication()
        app.launchArguments += [
            "-library-ui-test", "-library-profile-navigation-ui-test",
            "-library-filtered-ui-test", "-AppleLanguages", "(ru)"
        ]
        app.launch()

        let watching = app.buttons["profile.status.watching"]
        XCTAssertTrue(watching.waitForExistence(timeout: 10))
        XCTAssertTrue(watching.label.contains("Смотрю"))
        XCTAssertTrue(watching.label.contains("2"))
        watching.click()

        let notice = app.staticTexts["library.filterNotice"]
        XCTAssertTrue(notice.waitForExistence(timeout: 5))
        XCTAssertTrue((notice.value as? String)?.contains("Показано 1 из 2") == true, notice.debugDescription)
        XCTAssertTrue(app.buttons["library.card.100"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["library.card.102"].exists)

        app.buttons["libraryProfile.back"].click()
        XCTAssertTrue(watching.waitForExistence(timeout: 5))
        app.buttons["libraryProfile.openLibrary"].click()
        XCTAssertTrue(app.buttons["library.card.101"].waitForExistence(timeout: 5))
        XCTAssertTrue(notice.waitForExistence(timeout: 5))
        XCTAssertTrue((notice.value as? String)?.contains("Показано 2 из 3") == true, notice.debugDescription)
    }
}
