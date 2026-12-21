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
        XCTAssertTrue(menu.title.contains("Новости"), menu.debugDescription)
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

    @MainActor
    func testFriendProfileSheetIsReadOnlyAndOpensFavouriteAnimeOnLocalData() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-social-ui-test", "-AppleLanguages", "(ru)"]
        app.launch()

        XCTAssertTrue(app.buttons["social.tab.friends"].waitForExistence(timeout: 10))
        app.buttons["social.tab.friends"].click()
        let friendName = app.buttons["social.friend.name.501"]
        XCTAssertTrue(friendName.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["social.friend.avatar.501"].exists)
        friendName.click()

        let profileTitle = app.staticTexts["publicProfile.title"]
        XCTAssertTrue(profileTitle.waitForExistence(timeout: 5))
        XCTAssertEqual(profileTitle.label, "Друг Фикстур")
        let manage = app.buttons["publicProfile.manageOnSite"]
        XCTAssertTrue(manage.waitForExistence(timeout: 5))
        XCTAssertTrue(manage.label.contains("Дружба и игнорирование"))
        manage.click()
        XCTAssertTrue(profileTitle.exists)
        let favourite = app.buttons["profile.favourite.700"]
        XCTAssertTrue(favourite.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["ТАЙТЛОВ"].exists)
        XCTAssertFalse(app.buttons["profile.status.completed"].exists)
        XCTAssertFalse(app.buttons["Настройки"].exists)

        if !favourite.isHittable {
            app.staticTexts["ТАЙТЛОВ"].scroll(byDeltaX: 0, deltaY: -800)
        }
        favourite.click()
        XCTAssertTrue(app.staticTexts["social.fixtureOpenedAnime.700"].waitForExistence(timeout: 5))
        XCTAssertTrue(friendName.waitForExistence(timeout: 5))
    }

    @MainActor
    func testPublicProfileOpensFavouriteCharacterAndPersonAndReturnsOnLocalData() throws {
        let app = XCUIApplication()
        app.launchArguments += [
            "-social-ui-test", "-entity-ui-test", "-AppleLanguages", "(ru)"
        ]
        app.launch()

        XCTAssertTrue(app.buttons["social.tab.friends"].waitForExistence(timeout: 10))
        app.buttons["social.tab.friends"].click()
        let friendName = app.buttons["social.friend.name.501"]
        XCTAssertTrue(friendName.waitForExistence(timeout: 5))
        friendName.click()

        let profileTitle = app.staticTexts["publicProfile.title"]
        XCTAssertTrue(profileTitle.waitForExistence(timeout: 5))
        XCTAssertEqual(profileTitle.label, "Друг Фикстур")
        let character = app.buttons["profile.favourite.character.501"]
        XCTAssertTrue(character.waitForExistence(timeout: 5))
        reveal(character, in: app)
        XCTAssertTrue(character.isHittable)
        character.click()

        let entityTitle = app.staticTexts["entitySheet.title"].firstMatch
        XCTAssertTrue(entityTitle.waitForExistence(timeout: 5))
        XCTAssertEqual(entityTitle.label, "Наруто Узумаки")
        let closeEntity = app.buttons["entitySheet.close"]
        XCTAssertTrue(closeEntity.waitForExistence(timeout: 5))
        closeEntity.click()
        XCTAssertTrue(profileTitle.waitForExistence(timeout: 5))
        XCTAssertTrue(character.waitForExistence(timeout: 5))

        let person = app.buttons["profile.favourite.person.601"]
        XCTAssertTrue(person.waitForExistence(timeout: 5))
        reveal(person, in: app)
        XCTAssertTrue(person.isHittable)
        person.click()
        XCTAssertTrue(entityTitle.waitForExistence(timeout: 5))
        XCTAssertEqual(entityTitle.label, "Дзюнко Такэути")
        XCTAssertTrue(closeEntity.waitForExistence(timeout: 5))
        closeEntity.click()
        XCTAssertTrue(profileTitle.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["profile.favourite.700"].exists)
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<8 where !element.isHittable {
            if app.staticTexts["ТАЙТЛОВ"].exists {
                app.staticTexts["ТАЙТЛОВ"].scroll(byDeltaX: 0, deltaY: -400)
            } else {
                element.scroll(byDeltaX: 0, deltaY: -400)
            }
        }
    }

    @MainActor
    func testTopicAuthorProfileAccessErrorReturnsToDiscussionOnLocalData() throws {
        let app = XCUIApplication()
        app.launchArguments += [
            "-social-ui-test", "-social-profile-access-error-ui-test", "-AppleLanguages", "(ru)"
        ]
        app.launch()

        let topic = app.buttons["social.topic.1001"]
        XCTAssertTrue(topic.waitForExistence(timeout: 10))
        topic.click()
        let author = app.buttons["social.topic.author.1"]
        XCTAssertTrue(author.waitForExistence(timeout: 5))
        author.click()

        let error = app.staticTexts["publicProfile.error"]
        XCTAssertTrue(error.waitForExistence(timeout: 5))
        XCTAssertEqual(error.label, "Профиль недоступен")
        XCTAssertFalse(app.buttons["publicProfile.manageOnSite"].exists)
        let close = app.buttons["publicProfile.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.click()
        XCTAssertTrue(author.waitForExistence(timeout: 5))
    }
}
