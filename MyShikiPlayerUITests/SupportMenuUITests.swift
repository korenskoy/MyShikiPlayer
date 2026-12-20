//
//  SupportMenuUITests.swift
//  MyShikiPlayerUITests
//

import XCTest

extension MyShikiPlayerUITests {
    @MainActor
    func testHelpMenuOffersIssueReportingAndVersionCopy() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-update-ui-test", "-AppleLanguages", "(ru)"]
        app.launch()

        let help = app.menuBars.menuBarItems
            .matching(NSPredicate(format: "label == %@ OR label == %@", "Справка", "Help"))
            .firstMatch
        XCTAssertTrue(help.waitForExistence(timeout: 10))
        help.click()
        let report = app.menuItems["Сообщить о проблеме"]
        XCTAssertTrue(report.waitForExistence(timeout: 5))
        XCTAssertTrue(report.isEnabled)
        let copy = app.menuItems["Скопировать версию и номер сборки"]
        XCTAssertTrue(copy.waitForExistence(timeout: 5))
        XCTAssertTrue(copy.isEnabled)
        app.typeKey(.escape, modifierFlags: [])
    }
}
