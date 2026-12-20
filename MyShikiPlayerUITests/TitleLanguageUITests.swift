//
//  TitleLanguageUITests.swift
//  MyShikiPlayerUITests
//

import XCTest

extension MyShikiPlayerUITests {
    @MainActor
    func testTitleLanguageSwitchUpdatesLibraryAndPersistsOnLocalData() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-title-language-ui-test", "-library.variant", "rows"]
        app.launch()

        let card100 = app.buttons["library.card.100"]
        let card101 = app.buttons["library.card.101"]
        let card102 = app.buttons["library.card.102"]
        XCTAssertTrue(card100.waitForExistence(timeout: 10))
        selectTitleLanguage("Русские названия", in: app)

        let title100 = app.staticTexts["catalog.title.100"]
        XCTAssertTrue(title100.waitForExistence(timeout: 5))
        XCTAssertTrue(waitUntil(timeout: 5) { title100.label == "Тестовый сериал" })

        let sortMenu = app.descendants(matching: .any)["library.sortMenu"]
        XCTAssertTrue(sortMenu.waitForExistence(timeout: 5))
        sortMenu.click()
        let nameOption = app.menuItems["Название"]
        XCTAssertTrue(nameOption.waitForExistence(timeout: 5))
        nameOption.click()
        XCTAssertTrue(waitUntil(timeout: 5) {
            card100.frame.minY < card102.frame.minY && card102.frame.minY < card101.frame.minY
        })

        selectTitleLanguage("Ромадзи", in: app)
        XCTAssertTrue(waitUntil(timeout: 5) { title100.label == "Beta Test" })
        XCTAssertTrue(waitUntil(timeout: 5) {
            card101.frame.minY < card100.frame.minY && card100.frame.minY < card102.frame.minY
        })

        app.terminate()
        app.launch()
        let reloadedTitle = app.staticTexts["catalog.title.100"]
        XCTAssertTrue(reloadedTitle.waitForExistence(timeout: 10))
        XCTAssertEqual(reloadedTitle.label, "Beta Test")

        selectTitleLanguage("Русские названия", in: app)
        XCTAssertTrue(waitUntil(timeout: 5) { reloadedTitle.label == "Тестовый сериал" })
    }

    @MainActor
    func testSettingsShowsTitleLanguageInAppearanceOnLocalData() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-update-ui-test", "-AppleLanguages", "(ru)"]
        app.launch()

        let picker = app.descendants(matching: .any)["settings.titleLanguage"].firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 10))
        XCTAssertTrue(
            app.descendants(matching: .any)["settings.titleLanguage.explanation"].firstMatch
                .waitForExistence(timeout: 5)
        )
        for option in ["Русские названия", "Ромадзи"] {
            let element = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label == %@", option))
                .firstMatch
            XCTAssertTrue(element.waitForExistence(timeout: 3), option)
        }
    }

    @MainActor
    private func selectTitleLanguage(_ title: String, in app: XCUIApplication) {
        let radio = app.radioButtons[title]
        if radio.waitForExistence(timeout: 2) {
            radio.click()
            return
        }
        let option = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", title))
            .firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 5), title)
        option.click()
    }
}
