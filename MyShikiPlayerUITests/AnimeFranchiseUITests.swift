//
//  AnimeFranchiseUITests.swift
//  MyShikiPlayerUITests
//

import XCTest

extension MyShikiPlayerUITests {
    @MainActor
    func testFranchiseToggleCurrentNextAndSideBranchOnLocalData() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-shikicinema-ui-test", "-franchise-ui-test", "-AppleLanguages", "(ru)"]
        app.launch()

        let current = app.descendants(matching: .any)["details.franchise.current"]
        XCTAssertTrue(current.waitForExistence(timeout: 10))
        for _ in 0..<10 where !current.isHittable {
            app.scrollViews.firstMatch.scroll(byDeltaX: 0, deltaY: -280)
        }
        let next = app.buttons["details.franchise.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertTrue(next.label.contains("Основная линия 2"))

        let part2 = app.descendants(matching: .any)["similar.card.201"]
        let side = app.descendants(matching: .any)["similar.card.202"]
        let part3 = app.descendants(matching: .any)["similar.card.203"]
        XCTAssertTrue(part2.waitForExistence(timeout: 5))
        XCTAssertTrue(part3.exists)
        XCTAssertFalse(side.exists)
        XCTAssertTrue(app.descendants(matching: .any)["details.franchise.manga.70"].exists)

        let allButton = app.buttons["details.franchise.mode.all"]
        XCTAssertTrue(allButton.waitForExistence(timeout: 5))
        for _ in 0..<4 {
            if allButton.isHittable { break }
            app.scrollViews.firstMatch.scroll(byDeltaX: 0, deltaY: -200)
        }
        allButton.click()
        XCTAssertTrue(side.waitForExistence(timeout: 5))
        XCTAssertTrue(part3.exists)

        let mainButton = app.buttons["details.franchise.mode.mainline"]
        XCTAssertTrue(mainButton.exists)
        for _ in 0..<4 {
            if mainButton.isHittable { break }
            app.scrollViews.firstMatch.swipeDown()
        }
        mainButton.click()
        XCTAssertTrue(side.waitForNonExistence(timeout: 5))
        XCTAssertTrue(part2.exists)
    }
}
