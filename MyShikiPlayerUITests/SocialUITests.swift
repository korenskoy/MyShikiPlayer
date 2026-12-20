//
//  SocialUITests.swift
//  MyShikiPlayerUITests
//

import XCTest

extension MyShikiPlayerUITests {
    @MainActor
    func testDiscussionSectionsAndTopicReturnKeepSelectedSectionOnLocalData() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-social-ui-test", "-AppleLanguages", "(ru)"]
        app.launch()

        let animeTopic = app.buttons["social.topic.1001"]
        XCTAssertTrue(animeTopic.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["social.tab.friends"].exists)
        XCTAssertTrue(app.buttons["social.tab.reviews"].exists)

        let menu = app.descendants(matching: .any)["social.forum.menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.click()
        let newsItem = app.menuItems["Новости"]
        XCTAssertTrue(newsItem.waitForExistence(timeout: 5))
        newsItem.click()

        let newsTopic = app.buttons["social.topic.2001"]
        XCTAssertTrue(newsTopic.waitForExistence(timeout: 5))
        XCTAssertFalse(animeTopic.exists)
        newsTopic.click()

        let back = app.buttons["social.topic.back"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.click()

        XCTAssertTrue(newsTopic.waitForExistence(timeout: 5))
        XCTAssertTrue(menu.label.contains("Новости"))
        menu.click()
        let articlesItem = app.menuItems["Статьи"]
        XCTAssertTrue(articlesItem.waitForExistence(timeout: 5))
        articlesItem.click()

        XCTAssertTrue(app.buttons["social.topic.3001"].waitForExistence(timeout: 5))
        XCTAssertFalse(newsTopic.exists)
    }

    @MainActor
    func testNewsErrorStillAllowsOtherSectionsOnLocalData() throws {
        let app = XCUIApplication()
        app.launchArguments += [
            "-social-ui-test", "-social-news-error-ui-test", "-AppleLanguages", "(ru)"
        ]
        app.launch()

        XCTAssertTrue(app.buttons["social.topic.1001"].waitForExistence(timeout: 10))
        let menu = app.descendants(matching: .any)["social.forum.menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.click()
        let newsItem = app.menuItems["Новости"]
        XCTAssertTrue(newsItem.waitForExistence(timeout: 5))
        newsItem.click()

        XCTAssertTrue(app.staticTexts["Не удалось загрузить ленту"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["social.topic.2001"].exists)
        XCTAssertTrue(menu.exists)
        menu.click()
        let articlesItem = app.menuItems["Статьи"]
        XCTAssertTrue(articlesItem.waitForExistence(timeout: 5))
        articlesItem.click()

        XCTAssertTrue(app.buttons["social.topic.3001"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["social.tab.reviews"].exists)
    }
}
