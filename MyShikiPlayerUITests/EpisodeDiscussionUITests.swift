//
//  EpisodeDiscussionUITests.swift
//  MyShikiPlayerUITests
//

import XCTest

extension MyShikiPlayerUITests {
    @MainActor
    func testEpisodeContextMenuOpensExactFixtureTopicWithSafeTitle() throws {
        let app = XCUIApplication()
        app.launchArguments += [
            "-shikicinema-ui-test", "-with-kodik", "-episode-discussion-ui-test",
            "-AppleLanguages", "(ru)"
        ]
        app.launch()

        let episode = app.buttons["translation.episode.1"]
        XCTAssertTrue(episode.waitForExistence(timeout: 10))
        episode.rightClick()
        let discuss = app.menuItems["Обсудить серию 1"]
        XCTAssertTrue(discuss.waitForExistence(timeout: 5))
        discuss.click()

        let opened = app.descendants(matching: .any)["episodeDiscussion.fixtureOpenedTopic"]
        XCTAssertTrue(opened.waitForExistence(timeout: 5))
        XCTAssertTrue(opened.label.contains("777|"))
        XCTAssertTrue(opened.label.contains("Обсуждение серии 1 — Тестовый сериал"))
        XCTAssertFalse(opened.label.contains("СЕКРЕТ"))
    }

    @MainActor
    func testEpisodeContextMenuOffersGeneralTopicWhenNoMatch() throws {
        let app = XCUIApplication()
        app.launchArguments += [
            "-shikicinema-ui-test", "-with-kodik", "-episode-discussion-missing-ui-test",
            "-AppleLanguages", "(ru)"
        ]
        app.launch()

        let episode = app.buttons["translation.episode.1"]
        XCTAssertTrue(episode.waitForExistence(timeout: 10))
        episode.rightClick()
        let discuss = app.menuItems["Обсудить серию 1"]
        XCTAssertTrue(discuss.waitForExistence(timeout: 5))
        discuss.click()

        let alert = app.alerts["Обсуждение серии 1 не найдено"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        let general = alert.buttons["Открыть общую тему"]
        XCTAssertTrue(general.exists)
        general.click()
        let opened = app.descendants(matching: .any)["episodeDiscussion.fixtureOpenedTopic"]
        XCTAssertTrue(opened.waitForExistence(timeout: 5))
        XCTAssertTrue(opened.label.contains("555|Тестовый сериал"))
    }
}
