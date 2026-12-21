//
//  GuestCatalogUITests.swift
//  MyShikiPlayerUITests
//

import XCTest

extension MyShikiPlayerUITests {
    @MainActor
    func testGuestCatalogBrowseSearchLayoutDetailAndCancelAuthOnLocalFixture() throws {
        let app = XCUIApplication()
        app.launchArguments += [
            "-guest-catalog-ui-test", "-guest-catalog-auth-cancel", "-AppleLanguages", "(ru)"
        ]
        app.launch()

        let enter = app.buttons["guestFixture.enterCatalog"]
        XCTAssertTrue(enter.waitForExistence(timeout: 10))
        enter.click()

        XCTAssertTrue(app.buttons["guest.card.101"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["guest.card.102"].exists)

        let field = app.textFields["guest.searchField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.click()
        field.typeText("Second")
        app.buttons["guest.search"].click()
        XCTAssertTrue(app.buttons["guest.card.102"].waitForExistence(timeout: 5))
        XCTAssertTrue(waitUntil(timeout: 5) { !app.buttons["guest.card.101"].exists })
        app.buttons["guest.searchReset"].click()
        XCTAssertTrue(app.buttons["guest.card.101"].waitForExistence(timeout: 5))

        app.buttons["guest.layout.list"].click()
        XCTAssertTrue(app.buttons["guest.card.101"].exists)
        app.buttons["guest.layout.grid"].click()
        app.buttons["guest.card.101"].click()

        let detailTitle = app.staticTexts["guest.detail.title"]
        XCTAssertTrue(detailTitle.waitForExistence(timeout: 5))
        XCTAssertEqual(detailTitle.label, "Гостевой тайтл")
        XCTAssertTrue(app.staticTexts["guest.detail.rating"].exists)

        app.buttons["guest.detail.addToList"].click()
        let authError = app.staticTexts["guestFixture.authError"]
        XCTAssertTrue(authError.waitForExistence(timeout: 5))
        XCTAssertEqual(authError.label, "Вход отменён")
        XCTAssertTrue(detailTitle.exists)

        app.buttons["guest.detail.back"].click()
        XCTAssertTrue(app.buttons["guest.card.101"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testGuestCatalogAuthSuccessOpensSameDetailAndSignOutClearsItOnLocalFixture() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-guest-catalog-ui-test", "-AppleLanguages", "(ru)"]
        app.launch()

        let enter = app.buttons["guestFixture.enterCatalog"]
        XCTAssertTrue(enter.waitForExistence(timeout: 10))
        enter.click()
        XCTAssertTrue(app.buttons["guest.card.101"].waitForExistence(timeout: 5))
        app.buttons["guest.card.101"].click()
        XCTAssertTrue(app.staticTexts["guest.detail.title"].waitForExistence(timeout: 5))

        app.buttons["guest.detail.addToList"].click()
        let appDetail = app.staticTexts["guestFixture.appDetail"]
        XCTAssertTrue(appDetail.waitForExistence(timeout: 5))
        XCTAssertEqual(appDetail.label, "AppShell detail 101")

        app.buttons["guestFixture.signOut"].click()
        XCTAssertTrue(app.staticTexts["guestFixture.auth"].waitForExistence(timeout: 5))
        app.buttons["guestFixture.enterCatalog"].click()
        XCTAssertTrue(app.buttons["guest.card.101"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["guest.detail.title"].exists)
    }

    @MainActor
    func testGuestCatalogPendingSignInBlocksNavigationAndCancelStaysOnDetailOnLocalFixture() throws {
        let app = XCUIApplication()
        app.launchArguments += [
            "-guest-catalog-ui-test", "-guest-catalog-auth-pending", "-AppleLanguages", "(ru)"
        ]
        app.launch()

        let enter = app.buttons["guestFixture.enterCatalog"]
        XCTAssertTrue(enter.waitForExistence(timeout: 10))
        enter.click()
        XCTAssertTrue(app.buttons["guest.card.101"].waitForExistence(timeout: 5))
        app.buttons["guest.card.101"].click()
        XCTAssertTrue(app.staticTexts["guest.detail.title"].waitForExistence(timeout: 5))
        app.buttons["guest.detail.addToList"].click()

        let cancel = app.buttons["guest.cancelSignIn"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Ожидание входа в Shikimori…"].exists)
        XCTAssertFalse(app.buttons["guest.detail.back"].isEnabled)
        cancel.click()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 5))
        let authError = app.staticTexts["guestFixture.authError"]
        XCTAssertTrue(authError.waitForExistence(timeout: 5))
        XCTAssertEqual(authError.label, "Вход отменён")
        XCTAssertTrue(app.staticTexts["guest.detail.title"].exists)
        XCTAssertTrue(app.buttons["guest.detail.back"].isEnabled)
    }

    @MainActor
    func testGuestCatalogHeaderSignInDoesNotReopenBlockedTitleOnLocalFixture() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-guest-catalog-ui-test", "-AppleLanguages", "(ru)"]
        app.launch()

        let enter = app.buttons["guestFixture.enterCatalog"]
        XCTAssertTrue(enter.waitForExistence(timeout: 10))
        enter.click()
        XCTAssertTrue(app.buttons["guest.card.103"].waitForExistence(timeout: 5))
        app.buttons["guest.card.103"].click()
        XCTAssertTrue(app.staticTexts["guest.detail.error"].waitForExistence(timeout: 5))
        app.buttons["guest.signIn"].click()

        let appDetail = app.staticTexts["guestFixture.appDetail"]
        XCTAssertTrue(appDetail.waitForExistence(timeout: 5))
        XCTAssertEqual(appDetail.label, "AppShell")
    }
}
