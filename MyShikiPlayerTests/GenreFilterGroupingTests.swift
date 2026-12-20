//
//  GenreFilterGroupingTests.swift
//  MyShikiPlayerTests
//

import XCTest
@testable import MyShikiPlayer

final class GenreFilterGroupingTests: XCTestCase {
    func testV2GroupsPutSelectedFirstAndSortAlphabetically() {
        let v2 = [
            GenreV2(id: "1", name: "Action", russian: "Экшен", kind: "genre"),
            GenreV2(id: "2", name: "Comedy", russian: "Комедия", kind: "genre"),
            GenreV2(id: "14", name: "Horror", russian: "Ужасы", kind: "theme"),
            GenreV2(id: "16", name: "School", russian: "Школа", kind: "theme"),
            GenreV2(id: "20", name: "Seinen", russian: "Сэйнэн", kind: "demographic"),
        ]

        let groups = GenreFilterGrouping.groups(
            v2Genres: v2,
            selectedLegacyIds: [3],
            excludedV2Ids: ["14"]
        )

        XCTAssertEqual(
            groups.map(\.kind),
            [.selected, .genre, .theme, .demographic]
        )
        XCTAssertEqual(groups[0].title, "Выбрано")
        XCTAssertEqual(groups[0].options.map(\.name), ["Жанр #3", "Ужасы"])
        XCTAssertEqual(groups[1].title, "Жанры")
        XCTAssertEqual(groups[1].options.map(\.name), ["Комедия", "Экшен"])
        XCTAssertEqual(groups[2].title, "Темы")
        XCTAssertEqual(groups[2].options.map(\.name), ["Школа"])
        XCTAssertEqual(groups[3].title, "Аудитория")
        XCTAssertEqual(groups[3].options.map(\.name), ["Сэйнэн"])

        let filtered = GenreFilterGrouping.groups(
            legacyGenres: [],
            v2Genres: v2,
            query: "шк"
        )
        XCTAssertEqual(filtered.map(\.kind), [.theme])
        XCTAssertEqual(filtered.first?.options.first?.name, "Школа")
    }

    func testLegacyFallbackUsesRESTVocabularyWithoutMixingV2Sources() {
        let legacy = [
            Genre(id: 3, name: "Drama", russian: "Драма", kind: "genre", entryType: "anime"),
            Genre(id: 1, name: "Action", russian: "Экшен", kind: "genre", entryType: "anime"),
        ]

        let groups = GenreFilterGrouping.groups(
            legacyGenres: legacy,
            selectedLegacyIds: [3],
            selectedV2Ids: ["14"]
        )

        XCTAssertEqual(groups.map(\.kind), [.selected, .genre])
        XCTAssertEqual(groups[0].options.map(\.name), ["Драма", "Фильтр №14"])
        XCTAssertEqual(groups[1].options.map(\.name), ["Экшен"])
        XCTAssertEqual(groups[1].options.map(\.source), [.legacy(1)])

        let suggestions = GenreFilterGrouping.options(legacyGenres: legacy, v2Genres: [])
        XCTAssertEqual(suggestions.map(\.source), [.legacy(3), .legacy(1)])
        XCTAssertEqual(suggestions.map(\.name), ["Драма", "Экшен"])
    }
}
