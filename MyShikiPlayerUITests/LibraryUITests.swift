//
//  LibraryUITests.swift
//  MyShikiPlayerUITests
//

import XCTest

extension MyShikiPlayerUITests {

    @MainActor
    func testLibraryCardContextMenuRetriesIncrementOnLocalData() throws {
        let app = XCUIApplication()
        app.launchArguments += [
            "-library-ui-test", "-library-mutation-fail-once", "-library.variant", "grid"
        ]
        app.launch()

        let card = app.buttons["library.card.100"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        XCTAssertEqual(card.value as? String, "1 / 3")

        card.rightClick()
        XCTAssertTrue(app.menuItems["Изменить статус"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.menuItems["Оценить"].exists)
        let increment = app.menuItems["+1 серия"]
        XCTAssertTrue(increment.exists)
        increment.click()

        let error = app.staticTexts["Не удалось сохранить изменения для «Тестовый сериал»."]
        XCTAssertTrue(error.waitForExistence(timeout: 5))
        XCTAssertEqual(card.value as? String, "1 / 3")

        let retry = app.descendants(matching: .any)["library.mutationRetry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        retry.click()

        XCTAssertTrue(error.waitForNonExistence(timeout: 5))
        XCTAssertEqual(card.value as? String, "2 / 3")
    }

    @MainActor
    func testLibraryDenseCardRatesAndClearsScore() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-library-ui-test", "-library.variant", "dense"]
        app.launch()
        let card = app.buttons["library.card.100"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))

        func openScores() {
            card.rightClick()
            app.menuItems["Оценить"].hover()
            XCTAssertTrue(app.menuItems["Снять оценку"].waitForExistence(timeout: 3))
        }

        openScores()
        XCTAssertFalse(app.menuItems["7"].isEnabled)
        app.menuItems["9"].click()
        openScores()
        XCTAssertFalse(app.menuItems["9"].isEnabled)
        app.menuItems["Снять оценку"].click()
        openScores()
        XCTAssertFalse(app.menuItems["Снять оценку"].isEnabled)
        app.typeKey(.escape, modifierFlags: [])
    }

    @MainActor
    func testLibraryRowChangesStatusAndStopsAtFinalEpisode() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-library-ui-test", "-library.variant", "rows"]
        app.launch()
        let card = app.buttons["library.card.100"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.rightClick()
        app.menuItems["Изменить статус"].hover()
        app.menuItems["Пересматриваю"].click()
        card.rightClick()
        app.menuItems["Изменить статус"].hover()
        XCTAssertTrue(app.menuItems["Пересматриваю"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.menuItems["Пересматриваю"].isEnabled)
        app.typeKey(.escape, modifierFlags: [])
        app.typeKey(.escape, modifierFlags: [])

        for _ in 1...2 {
            card.rightClick()
            app.menuItems["+1 серия"].click()
        }

        card.rightClick()
        XCTAssertFalse(app.menuItems["+1 серия"].isEnabled)
        app.menuItems["Изменить статус"].hover()
        XCTAssertTrue(app.menuItems["Просмотрено"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.menuItems["Просмотрено"].isEnabled)
        app.typeKey(.escape, modifierFlags: [])
    }

    @MainActor
    func testLibrarySortMenuReordersAfterIncrementOnLocalData() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-library-ui-test", "-library.variant", "rows"]
        app.launch()

        let card100 = app.buttons["library.card.100"]
        let card101 = app.buttons["library.card.101"]
        let card102 = app.buttons["library.card.102"]
        XCTAssertTrue(card100.waitForExistence(timeout: 10))

        let sortMenu = app.descendants(matching: .any)["library.sortMenu"]
        XCTAssertTrue(sortMenu.waitForExistence(timeout: 5))
        sortMenu.click()
        XCTAssertTrue(app.menuItems["Моя оценка"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.menuItems["Просмотрено"].exists)
        XCTAssertTrue(app.menuItems["Название"].exists)
        let remaining = app.menuItems["Осталось"]
        XCTAssertTrue(remaining.exists)
        remaining.click()

        XCTAssertTrue(card101.waitForExistence(timeout: 5))
        XCTAssertTrue(card102.exists)
        XCTAssertLessThan(card101.frame.minY, card100.frame.minY)
        XCTAssertLessThan(card100.frame.minY, card102.frame.minY)

        card100.rightClick()
        XCTAssertTrue(app.menuItems["+1 серия"].waitForExistence(timeout: 5))
        app.menuItems["+1 серия"].click()

        let updatedValue = NSPredicate(format: "value == %@", "2 / 3")
        wait(for: [XCTNSPredicateExpectation(predicate: updatedValue, object: card100)], timeout: 5)
        XCTAssertTrue(waitUntil(timeout: 5) { card102.frame.minY < card100.frame.minY })
        XCTAssertLessThan(card101.frame.minY, card102.frame.minY)

        sortMenu.click()
        remaining.click()
        XCTAssertTrue(waitUntil(timeout: 5) { card100.frame.minY < card101.frame.minY })
        XCTAssertLessThan(card102.frame.minY, card100.frame.minY)
    }

    @MainActor
    func waitUntil(timeout: TimeInterval, condition: @escaping () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return condition()
    }

    @MainActor
    func testLibraryWhatToWatchFollowsSelectedTab() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-library-ui-test", "-library.variant", "grid"]
        app.launch()

        let button = app.buttons["library.whatToWatch"]
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        XCTAssertTrue(button.isEnabled)

        app.buttons["library.tab.rewatching"].click()
        XCTAssertFalse(button.isEnabled)

        app.buttons["library.tab.planned"].click()
        XCTAssertTrue(button.isEnabled)
        button.click()
        XCTAssertTrue(app.staticTexts["library.fixtureOpenedId.101"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testLibraryPinAndUnpinReorderOnLocalData() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-library-ui-test", "-library.variant", "rows"]
        app.launch()

        let card100 = app.buttons["library.card.100"]
        let card102 = app.buttons["library.card.102"]
        XCTAssertTrue(card100.waitForExistence(timeout: 10))
        XCTAssertTrue(card102.exists)
        XCTAssertLessThan(card100.frame.minY, card102.frame.minY)

        card102.rightClick()
        let pin = app.menuItems["Закрепить"]
        XCTAssertTrue(pin.waitForExistence(timeout: 5))
        pin.click()
        XCTAssertTrue(waitUntil(timeout: 5) {
            (card102.value as? String)?.contains("Закреплено") == true
                && card102.frame.minY < card100.frame.minY
        })

        card102.rightClick()
        let unpin = app.menuItems["Открепить"]
        XCTAssertTrue(unpin.waitForExistence(timeout: 5))
        unpin.click()
        XCTAssertTrue(waitUntil(timeout: 5) {
            (card102.value as? String)?.contains("Закреплено") == false
                && card102.frame.minY > card100.frame.minY
        })
    }

    @MainActor
    func testLibraryEditRateFormSavesLocalRewatchesAndExplainsNote() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-library-ui-test", "-library.variant", "rows"]
        app.launch()

        let card = app.buttons["library.card.100"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.rightClick()
        let edit = app.menuItems["Редактировать запись"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        edit.click()

        let title = app.staticTexts["rateEditor.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        let hint = app.staticTexts["rateEditor.noteHint"]
        XCTAssertTrue(hint.waitForExistence(timeout: 5))
        XCTAssertEqual(hint.value as? String, "Заметка сохранится в вашем списке на Shikimori.")

        setRewatches(app)

        let note = app.textViews["rateEditor.note"]
        XCTAssertTrue(note.waitForExistence(timeout: 3))
        let original = try XCTUnwrap(note.value as? String)
        XCTAssertEqual(original, "Старая заметка")
        note.click()
        note.typeKey(.downArrow, modifierFlags: .command)
        for _ in original {
            note.typeKey(.delete, modifierFlags: [])
        }
        XCTAssertEqual(note.value as? String, "")

        let save = app.buttons["rateEditor.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        XCTAssertTrue(waitUntil(timeout: 3) { save.isEnabled })
        save.click()
        XCTAssertTrue(title.waitForNonExistence(timeout: 5))

        card.rightClick()
        let increment = app.menuItems["+1 серия"]
        XCTAssertTrue(increment.waitForExistence(timeout: 5))
        increment.click()
        XCTAssertTrue(waitUntil(timeout: 4) { (card.value as? String) == "2 / 3" })

        card.rightClick()
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        edit.click()
        let reopened = app.textFields["rateEditor.rewatches"]
        XCTAssertTrue(reopened.waitForExistence(timeout: 5))
        XCTAssertEqual(reopened.value as? String, "3")
        XCTAssertTrue(note.waitForExistence(timeout: 3))
        XCTAssertEqual(note.value as? String, "")
        app.buttons["rateEditor.cancel"].click()
    }

    @MainActor
    func testLibraryExcludesKindAndClearsExclusionOnLocalData() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-library-ui-test", "-library.variant", "grid", "-AppleLanguages", "(ru)"]
        app.launch()

        let tv = app.buttons["TV Сериал"]
        if !tv.waitForExistence(timeout: 5) {
            let kindSection = app.buttons["Тип"]
            if kindSection.exists { kindSection.click() }
        }
        XCTAssertTrue(tv.waitForExistence(timeout: 5))

        tv.rightClick()
        let exclude = app.menuItems["Исключить"]
        XCTAssertTrue(exclude.waitForExistence(timeout: 5))
        exclude.click()

        let notice = app.staticTexts["library.filterNotice"]
        XCTAssertTrue(notice.waitForExistence(timeout: 5))
        XCTAssertTrue(notice.label.contains("Без сериалов"))
        XCTAssertTrue(app.buttons["library.card.100"].waitForNonExistence(timeout: 5))

        let excludedRow = app.buttons["Без сериалов"]
        XCTAssertTrue(excludedRow.waitForExistence(timeout: 5))
        excludedRow.click()
        XCTAssertTrue(app.buttons["library.card.100"].waitForExistence(timeout: 5))
        XCTAssertTrue(notice.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testLibraryShowsOnlyWorkingFilterSections() throws {
        let app = XCUIApplication()
        app.launch()

        let myListsTab = app.buttons["Мои списки"]
        try XCTSkipUnless(myListsTab.waitForExistence(timeout: 10), "Тесту нужна активная сессия Shikimori.")
        myListsTab.click()

        XCTAssertTrue(app.staticTexts["Моя библиотека"].waitForExistence(timeout: 5))

        let workingSections = ["Год", "Статус", "Тип", "В моём списке"]
        for title in workingSections {
            XCTAssertTrue(
                app.buttons[title].waitForExistence(timeout: 5) || app.staticTexts[title].exists,
                "В библиотеке нет секции «\(title)»"
            )
        }

        let removedEntries = ["Жанры", "Раньше", "Нет в моём списке"]
        for title in removedEntries {
            XCTAssertFalse(app.buttons[title].exists, "В библиотеке остался пункт «\(title)»")
            XCTAssertFalse(app.staticTexts[title].exists, "В библиотеке остался пункт «\(title)»")
        }
    }

    @MainActor
    private func setRewatches(_ app: XCUIApplication) {
        let rewatches = app.textFields["rateEditor.rewatches"]
        XCTAssertTrue(rewatches.waitForExistence(timeout: 5))
        XCTAssertEqual(rewatches.value as? String, "2")
        rewatches.click()
        rewatches.typeKey(.rightArrow, modifierFlags: [])
        rewatches.typeKey(.delete, modifierFlags: [])
        XCTAssertEqual(rewatches.value as? String, "")
        rewatches.typeText("3")
        XCTAssertEqual(rewatches.value as? String, "3")
    }
}
