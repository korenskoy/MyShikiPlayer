//
//  ScheduleFilteringTests.swift
//  MyShikiPlayerTests
//

import XCTest
@testable import MyShikiPlayer

/// Covers local schedule search and the All / Watching / In lists scope.
final class ScheduleFilteringTests: XCTestCase {

    private let day1 = Date(timeIntervalSince1970: 1_800_000_000)
    private let day2 = Date(timeIntervalSince1970: 1_800_086_400)
    private let day3 = Date(timeIntervalSince1970: 1_800_172_800)

    func testSharedRowFormatters() throws {
        let noon = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 1, hour: 12, minute: 5)))
        XCTAssertEqual(AppFormatters.hhmmRu.string(from: noon), "12:05")
        XCTAssertEqual(AppFormatters.count(1_234_567), "1 234 567")
        XCTAssertEqual(AppFormatters.count(0), "0")
    }

    func testFilterTitles() {
        XCTAssertEqual(ScheduleListFilter.allCases.map(\.title), ["Все", "Смотрю", "В списках"])
    }

    func testSearchMatchesRussianAndOriginalNamesIgnoringCaseAndOuterSpaces() {
        let sections = [
            ScheduleDaySection(day: day1, entries: [
                makeEntry(id: 1, russian: "Атака титанов", name: "Shingeki no Kyojin"),
                makeEntry(id: 2, russian: "Магическая битва", name: "Jujutsu Kaisen"),
                makeEntry(id: 3, russian: nil, name: "Solo Leveling"),
            ]),
        ]

        XCTAssertEqual(ids(query: "  АТАКА ", sections: sections), [1])
        XCTAssertEqual(ids(query: "  shingeki ", sections: sections), [1])
        XCTAssertEqual(ids(query: "  SOLO ", sections: sections), [3])
        XCTAssertEqual(ids(query: "   ", sections: sections), [1, 2, 3])
        XCTAssertEqual(ids(query: "нет такого", sections: sections), [])
    }

    func testWatchingFilterMatchesOnlyWatchingStatus() {
        let sections = [
            ScheduleDaySection(day: day1, entries: (1...7).map { makeEntry(id: $0) }),
        ]
        let statuses: [Int: MyListStatus] = [
            1: .watching,
            2: .rewatching,
            3: .planned,
            4: .completed,
            5: .onHold,
            6: .dropped,
        ]

        let result = ScheduleFiltering.apply(query: "", filter: .watching, statuses: statuses, to: sections)
        XCTAssertEqual(result.flatMap(\.entries).map(\.anime.id), [1])
    }

    func testInListsFilterIncludesAnyRealStatus() {
        let sections = [
            ScheduleDaySection(day: day1, entries: (1...7).map { makeEntry(id: $0) }),
        ]
        let statuses: [Int: MyListStatus] = [
            1: .watching,
            2: .rewatching,
            3: .planned,
            4: .completed,
            5: .onHold,
            6: .dropped,
        ]

        let result = ScheduleFiltering.apply(query: "", filter: .inLists, statuses: statuses, to: sections)
        XCTAssertEqual(result.flatMap(\.entries).map(\.anime.id), [1, 2, 3, 4, 5, 6])
    }

    func testCombinesSearchAndFilterRemovesEmptyDaysAndPreservesOrder() {
        let sections = [
            ScheduleDaySection(day: day1, entries: [
                makeEntry(id: 1, russian: "Атака титанов"),
                makeEntry(id: 2, russian: "Другой сериал"),
                makeEntry(id: 3, russian: "Атака с планом"),
            ]),
            ScheduleDaySection(day: day2, entries: [
                makeEntry(id: 4, russian: "Не подходит"),
            ]),
            ScheduleDaySection(day: day3, entries: [
                makeEntry(id: 6, russian: "Атака вторая"),
                makeEntry(id: 5, russian: "Атака первая"),
            ]),
        ]
        let statuses: [Int: MyListStatus] = [
            1: .watching,
            2: .watching,
            3: .planned,
            4: .watching,
            5: .watching,
            6: .watching,
        ]

        let result = ScheduleFiltering.apply(query: " атака ", filter: .watching, statuses: statuses, to: sections)

        XCTAssertEqual(result.map(\.day), [day1, day3])
        XCTAssertEqual(result[0].entries.map(\.anime.id), [1])
        XCTAssertEqual(result[1].entries.map(\.anime.id), [6, 5])
    }

    func testAllFilterAndBlankQueryPreserveSections() {
        let entries = [makeEntry(id: 2), makeEntry(id: 1)]
        let sections = [ScheduleDaySection(day: day1, entries: entries)]

        let result = ScheduleFiltering.apply(query: "   ", filter: .all, statuses: [:], to: sections)

        XCTAssertEqual(result.map(\.day), [day1])
        XCTAssertEqual(result.flatMap(\.entries).map(\.anime.id), [2, 1])
    }

    func testStatusChangeUpdatesFilteredResultImmediately() {
        let sections = [ScheduleDaySection(day: day1, entries: [makeEntry(id: 1), makeEntry(id: 2)])]

        let before = ScheduleFiltering.apply(query: "", filter: .watching, statuses: [1: .watching, 2: .planned], to: sections)
        XCTAssertEqual(before.flatMap(\.entries).map(\.anime.id), [1])

        let after = ScheduleFiltering.apply(query: "", filter: .watching, statuses: [1: .completed, 2: .watching], to: sections)
        XCTAssertEqual(after.flatMap(\.entries).map(\.anime.id), [2])

        let removed = ScheduleFiltering.apply(query: "", filter: .inLists, statuses: [:], to: sections)
        XCTAssertTrue(removed.isEmpty)
    }

    private func ids(query: String, sections: [ScheduleDaySection]) -> [Int] {
        ScheduleFiltering.apply(query: query, filter: .all, statuses: [:], to: sections)
            .flatMap(\.entries)
            .map(\.anime.id)
    }

    private func makeEntry(id: Int, russian: String? = "Название", name: String = "Original") -> CalendarEntry {
        CalendarEntry(
            nextEpisodeAt: day1.addingTimeInterval(Double(id) * 60),
            duration: 24,
            anime: AnimeListItem(
                id: id,
                name: name,
                russian: russian,
                image: nil,
                url: nil,
                kind: "tv",
                score: nil,
                status: "ongoing",
                episodes: 12,
                episodesAired: 2,
                airedOn: nil,
                releasedOn: nil
            )
        )
    }
}
