import XCTest

extension MyShikiPlayerUITests {
    @MainActor
    func testLibraryReordersPinnedCardsRows() throws {
        checkPinnedOrder(variant: "rows")
    }

    @MainActor
    func testLibraryReordersPinnedCardsGrid() throws {
        checkPinnedOrder(variant: "grid")
    }

    @MainActor
    func testLibraryReordersPinnedCardsDense() throws {
        checkPinnedOrder(variant: "dense")
    }

    @MainActor
    private func checkPinnedOrder(variant: String) {
        let app = XCUIApplication()
        app.launchArguments += ["-library-ui-test", "-library.variant", variant]
        app.launch()

        let first = app.buttons["library.card.100"]
        let middle = app.buttons["library.card.101"]
        let last = app.buttons["library.card.102"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))

        for card in [middle, last] {
            card.rightClick()
            let pin = app.menuItems["Закрепить"]
            XCTAssertTrue(pin.waitForExistence(timeout: 4))
            pin.click()
        }

        func position(_ card: XCUIElement) -> CGFloat {
            variant == "rows" ? card.frame.minY : card.frame.minX
        }

        let (top, bottom) = position(middle) < position(last) ? (middle, last) : (last, middle)
        XCTAssertLessThan(position(bottom), position(first))

        bottom.click(forDuration: 0.35, thenDragTo: top)
        XCTAssertTrue(waitUntil(timeout: 3) { position(bottom) < position(top) })
        XCTAssertLessThan(position(top), position(first))

        bottom.click(forDuration: 0.35, thenDragTo: top)
        XCTAssertTrue(waitUntil(timeout: 3) { position(top) < position(bottom) })
        XCTAssertLessThan(position(bottom), position(first))
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'library.fixtureOpenedId.'")).count, 0)

        middle.click()
        XCTAssertTrue(app.staticTexts["library.fixtureOpenedId.101"].waitForExistence(timeout: 5))
    }
}
