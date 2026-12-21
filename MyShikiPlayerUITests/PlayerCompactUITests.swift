//
//  PlayerCompactUITests.swift
//  MyShikiPlayerUITests
//

import XCTest

extension MyShikiPlayerUITests {
    @MainActor
    func testCompactToggleUsesSameWindowAndRestoresFrameOnLocalData() throws {
        let app = XCUIApplication()
        app.launchArguments += [
            "-player-compact-ui-test", "-shikicinema-ui-test", "-AppleLanguages", "(ru)"
        ]
        app.launch()

        let toggle = app.buttons["player.compact.toggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        let originalWindow = app.windows
            .containing(.button, identifier: "player.compact.toggle")
            .firstMatch
        XCTAssertTrue(originalWindow.waitForExistence(timeout: 5))
        let video = app.buttons["player.video.playPause"]
        XCTAssertTrue(video.isHittable)
        let originalFrame = originalWindow.frame
        toggle.click()

        let exit = app.buttons["player.compact.exit"]
        let pauseResume = app.buttons["player.compact.playPause"]
        XCTAssertTrue(exit.waitForExistence(timeout: 5))
        XCTAssertTrue(pauseResume.waitForExistence(timeout: 5))
        XCTAssertTrue(exit.isHittable)
        XCTAssertTrue(pauseResume.isHittable)
        XCTAssertEqual(pauseResume.label, "Возобновить")
        XCTAssertFalse(toggle.exists)

        let compactWindow = app.windows
            .containing(.button, identifier: "player.compact.exit")
            .firstMatch
        XCTAssertTrue(compactWindow.waitForExistence(timeout: 5))
        XCTAssertTrue(waitUntil(timeout: 5) {
            compactWindow.frame.width < originalFrame.width && compactWindow.frame.width <= 520
        })
        XCTAssertTrue(video.isHittable)

        exit.click()
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertTrue(exit.waitForNonExistence(timeout: 5))
        XCTAssertTrue(pauseResume.waitForNonExistence(timeout: 5))
        let restoredWindow = app.windows
            .containing(.button, identifier: "player.compact.toggle")
            .firstMatch
        XCTAssertTrue(restoredWindow.waitForExistence(timeout: 5))
        XCTAssertTrue(waitUntil(timeout: 5) { restoredWindow.frame.width >= 900 })
    }
}
