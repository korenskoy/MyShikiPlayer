//
//  ImageLightboxUITests.swift
//  MyShikiPlayerUITests
//

import XCTest

extension MyShikiPlayerUITests {
    @MainActor
    func testScreenshotLightboxActionsFollowOriginalAndMissingFramesOnLocalData() throws {
        let app = XCUIApplication()
        app.launchArguments += [
            "-shikicinema-ui-test", "-screenshots-ui-test", "-AppleLanguages", "(ru)"
        ]
        app.launch()

        let tile = app.buttons["screenshots.tile.0"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        tile.click()
        let counter = app.staticTexts["lightbox.counter"]
        XCTAssertTrue(counter.waitForExistence(timeout: 5))
        XCTAssertEqual(counter.label, "1 / 3")

        let copy = app.descendants(matching: .any)["lightbox.copy"]
        let save = app.descendants(matching: .any)["lightbox.save"]
        let share = app.descendants(matching: .any)["lightbox.share"]
        XCTAssertTrue(copy.waitForExistence(timeout: 5))
        XCTAssertTrue(waitUntil(timeout: 5) { copy.isEnabled && save.isEnabled && share.isEnabled })

        let next = app.buttons["lightbox.next"]
        XCTAssertTrue(next.exists)
        next.click()
        XCTAssertEqual(counter.label, "2 / 3")
        XCTAssertTrue(app.staticTexts["lightbox.message"].waitForExistence(timeout: 5))
        XCTAssertFalse(copy.isEnabled)
        XCTAssertFalse(save.isEnabled)
        XCTAssertFalse(share.isEnabled)

        next.click()
        XCTAssertEqual(counter.label, "3 / 3")
        XCTAssertTrue(waitUntil(timeout: 5) { copy.isEnabled && save.isEnabled && share.isEnabled })
    }
}
