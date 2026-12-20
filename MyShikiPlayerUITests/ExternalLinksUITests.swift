//
//  ExternalLinksUITests.swift
//  MyShikiPlayerUITests
//

import XCTest

extension MyShikiPlayerUITests {
    @MainActor
    func testExternalLinksPopoverShowsNamesDomainsAndRetriesOnLocalData() throws {
        let app = XCUIApplication()
        app.launchArguments += [
            "-shikicinema-ui-test", "-external-links-ui-test",
            "-external-links-retry-ui-test", "-AppleLanguages", "(ru)"
        ]
        app.launch()

        let button = app.buttons["details.externalLinks.button"]
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        button.click()

        let retry = app.descendants(matching: .any)["details.externalLinks.retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        retry.click()

        for text in ["Википедия", "ru.wikipedia.org", "en.wikipedia.org", "Официальный сайт", "www.example.com"] {
            let element = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
            XCTAssertTrue(element.waitForExistence(timeout: 5), "Missing external link text: \(text)")
        }
    }
}
