//
//  LocalMissedEpisodesUITests.swift
//  MyShikiPlayerUITests
//

import XCTest

extension MyShikiPlayerUITests {
    @MainActor
    func testDetailsGridMarksLocallyWatchedEpisodeWithoutCountingGap() throws {
        let app = XCUIApplication()
        app.launchArguments += [
            "-library-details-rate-ui-test", "-shikicinema-ui-test",
            "-local-missed-episodes-ui-test",
            "-settings.autoWatchMissedEpisodes", "YES",
            "-AppleLanguages", "(ru)"
        ]
        app.launch()

        let first = app.buttons["translation.episode.1"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        let second = app.buttons["translation.episode.2"]
        let third = app.buttons["translation.episode.3"]
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        XCTAssertTrue(third.waitForExistence(timeout: 5))
        XCTAssertEqual(first.value as? String, "просмотрено")
        XCTAssertNotEqual(second.value as? String, "просмотрено")
        XCTAssertEqual(third.value as? String, "просмотрено")
    }
}
